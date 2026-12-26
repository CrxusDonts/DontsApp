"""Paid, explicit cloud-host parity checks. Fresh users and a read-only loopback MCP."""
import hashlib
import json
import re
import secrets
import time
import uuid

from test_desktop_agent import PROVIDERS, model_key

from .behavior.evidence import ledger
from .delegation import seed_fixture
from .queue import new_chat


API = '/api/v1/agent'


def configure(runtime, token, model):
    provider = runtime.real_provider
    gemini = provider == 'gemini'
    runtime.eval_api_style = 'gemini' if gemini else 'responses'
    runtime.real_model = True
    runtime.sandbox_environment = {
        'TEST_MODEL_BASE_URL': 'https://generativelanguage.googleapis.com' if gemini else 'https://api.openai.com/v1',
        'TEST_MODEL_NAME': PROVIDERS[provider][1],
        'TEST_MODEL_API_KEY': model_key(provider),
    }
    try:
        runtime.configure_test_model(token, model)
    finally:
        runtime.sandbox_environment.clear()


def exercise(runtime, token, other, pg, model, mcp, frozen):
    # JDBC acceptance may have exercised this same loopback service before the app launched.
    prior_reads, prior_writes = mcp.query_count, mcp.write_count
    configure(runtime, token, model)
    with frozen.open('rb') as jar:
        report = {
            'model': PROVIDERS[runtime.real_provider][1],
            'jarSha256': hashlib.file_digest(jar, 'sha256').hexdigest(),
            'realHttp': True, 'realDatabase': True, 'realModel': True, 'mcp': 'loopback',
            'mcpBeforeScenario': {'queries': prior_reads, 'writes': prior_writes},
            'cases': {},
        }

    def record():
        (runtime.directory / 'report.json').write_text(json.dumps(report, ensure_ascii=False, indent=2))

    def ask(name, text, connection=None):
        chat = new_chat(runtime, token)
        task_id = runtime.submit(token, chat, text)['id']
        authorized = False
        deadline = time.monotonic() + 180
        while time.monotonic() < deadline:
            task, = runtime.snapshot(token, chat)['tasks']
            assert task['id'] == task_id
            if task['status'] not in {'running', 'queued', 'waiting_confirmation'}:
                break
            if task['status'] == 'waiting_confirmation':
                proposal, = [p for p in task['proposals'] if p['status'] == 'pending']
                assert connection and not authorized and proposal['kind'] == 'mcp_access', 'unexpected proposal'
                path = API + '/proposals/' + proposal['id']
                detail = runtime.call('GET', path, token)
                assert detail['mcpAccess']['service'].lower() == 'contract', 'unrecognized MCP service'
                assert (mcp.query_count, mcp.write_count) == (prior_reads, prior_writes), 'premature MCP call'
                runtime.call('GET', path, other, status=404)
                grant = {'operationId': str(uuid.uuid4()), 'digest': proposal['digest'],
                         'connectionId': connection, 'resource': 'connection'}
                result = runtime.call('POST', path + '/authorize-mcp', token, grant)
                assert result['status'] == 'applied'
                authorized = True
            time.sleep(0.25)
        else:
            raise TimeoutError(name)
        stats = ledger(runtime, token, pg, task, None)
        report['cases'][name] = {key: stats[key] for key in ('tools', 'usage', 'activeMillis')}
        report['cases'][name].update(status=task['status'], children=len(task['delegatedTasks']))
        if connection:
            report['cases'][name].update(authorized=authorized, queries=mcp.query_count - prior_reads,
                                         writes=mcp.write_count - prior_writes)
        record()
        assert task['status'] == 'completed', name + ' did not complete'
        assert stats['usage']['calls'] == stats['usage']['settled'] > 0, 'missing model receipts'
        assert authorized == bool(connection), 'unexpected approval state'
        return task, stats['tools']

    memories = API + '/memories'
    code = '白桦' + str(secrets.randbelow(900000) + 100000)
    saved, tools = ask('memory-save', '请现在用长期记忆工具保存我对周报的偏好，保存成功后简短确认。'
                       '以后我的周报标题统一以' + code + '开头。')
    item, = runtime.call('GET', memories, token)
    assert 'memory' in tools and code in item['content'] and item['sourceTaskId'] == saved['id']
    assert runtime.call('GET', memories, other) == []
    recalled, _ = ask('memory-recall', '根据我的长期偏好，我的周报标题统一以什么开头？只回复前缀。')
    assert code in recalled['answer'], 'preference missing in a new conversation'
    runtime.call('DELETE', memories + '/' + item['id'], token,
                 {'operationId': str(uuid.uuid4()), 'baseRevision': item['revision']})
    assert runtime.call('GET', memories, token) == []

    fixture = seed_fixture(runtime, token)
    sources = '；'.join(title + ' ' + doc for title, doc in fixture.documents.items())
    parent, tools = ask('delegation', '请派两个并行子任务，每个只读取一篇指定的知识库文章并返回文中的回执编号。'
                        '主任务不要直接读取。两项完成后，逐字列出两个回执编号。文章 ID 分别为：' + sources)
    children = parent['delegatedTasks']
    assert 'delegate_tasks' in tools and len(children) == 2, 'expected two children'
    assert all(c['status'] == 'succeeded' and c['toolCallCount'] for c in children)
    for value in fixture.values.values():
        assert value in parent['answer'] and sum(value in c['summary'] for c in children) == 1
    assert all(sum(value in child['summary'] for value in fixture.values.values()) == 1 for child in children)

    conn = runtime.call('POST', API + '/connections', token, {
        'operationId': str(uuid.uuid4()), 'name': 'contract', 'profile': 'contract',
        'authMode': 'bearer', 'credential': 'synthetic-mcp-only',
    })
    url = API + '/connections/' + conn['id']
    verified = runtime.call('POST', url + '/probe', token)
    assert verified['testedAt'] and not verified.get('errorCode')
    assert 'lookup' in {t['name'] for t in verified['tools']}
    assert not runtime.call('GET', url + '/grants', token), 'unexpected prior access'
    assert mcp.query_count == prior_reads, 'catalog probe dispatched a query'
    question = '青梅' + secrets.token_hex(4)
    try:
        answer, tools = ask('mcp', '请从外部 MCP 服务 contract 查询一次。先申请 contract 服务的连接访问授权，'
                            '获准后用只读工具 lookup 查询，参数 q 原样填「' + question + '」，'
                            '逐字回复服务返回的全文和调用序号。', conn['id'])
        assert mcp.write_count == prior_writes, 'unexpected MCP write'
        assert 'mcp_call' in tools and mcp.query_count == prior_reads + 1, 'expected exactly one authorized query'
        assert mcp.last_query == {'q': question}, 'MCP query arguments changed'
        assert question in answer['answer'] and re.search(rf'call {mcp.query_count}\b', answer['answer']), 'missing MCP receipt'
    finally:
        grants = runtime.call('GET', url + '/grants', token)
        for grant in grants:
            runtime.call('DELETE', API + '/connection-grants/' + grant['id'], token)
        active = [item for item in runtime.call('GET', url + '/grants', token) if not item.get('revokedAt')]
        report['cases'].setdefault('mcp', {}).update(grants=len(grants), activeAfterRevoke=len(active))
        record()
    assert len(grants) == 1 and not active, 'MCP approval or revocation mismatch'
    report['passed'] = True
    record()
