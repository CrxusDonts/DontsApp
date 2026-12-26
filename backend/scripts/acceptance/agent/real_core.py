"""Paid, explicit cloud-host parity checks. Fresh users and a read-only loopback MCP."""
import hashlib
import json
import re
import secrets
import time
import uuid

from test_desktop_agent import PROVIDERS, model_key

from .behavior.evidence import ledger
from .delegation import GOALS, await_reports, seed_fixture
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

    if getattr(runtime, 'real_delegation_only', False):
        exercise_delegation(runtime, token, other, pg, report, record)
        report['passed'] = True
        record()
        return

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

    exercise_delegation(runtime, token, other, pg, report, record)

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


def exercise_delegation(runtime, token, other, pg, report, record):
    """Exercise one real, detached batch. Only fixtures created by this run reach the provider."""
    fixture = seed_fixture(runtime, token)
    conversation = new_chat(runtime, token)
    assignments = [
        f'分工一「{GOALS[0]}」只读文档 {fixture.documents[GOALS[0]]}，返回原文回执编号。',
        f'分工二「{GOALS[1]}」只读文档 {fixture.documents[GOALS[1]]}，返回原文回执编号。',
        '分工三「备用核验」在知识库中检索采摘和装箱两项记录，核对标题。'
    ]
    prompt = (
        '请现在只调用一次 delegate_tasks，按顺序一次提交下列三个相互独立的后台只读分工。'
        '将每项的名称和专属文档 ID 写到各自的 goal 或 context。子任务直接用 read_doc 读取指定文档。'
        '主任务不要自行查询。交给后台后立即简短确认，后续每项汇报时请逐字保留收到的所有编号和复核码。'
        + ' '.join(assignments)
    )
    task = runtime.submit(token, conversation, prompt)
    task_id = task['id']
    case = report['cases']['delegation'] = {'status': 'submitted'}
    record()
    key = '复核码-' + secrets.token_hex(4)
    command = {'operationId': str(uuid.uuid4()), 'content': '请在回执编号后逐字加上 ' + key + '。'}
    first = stopped = None
    deadline = time.monotonic() + 180
    while time.monotonic() < deadline:
        snapshot = runtime.snapshot(token, conversation)
        parent = next(item for item in snapshot['tasks'] if item['id'] == task_id)
        children = parent['delegatedTasks']
        if len(children) == 3:
            first, _, last = children
            if stopped is None:
                url = f"{API}/tasks/{task_id}/delegated/{last['id']}/cancel"
                runtime.call('POST', url, other, status=404)
                stopped = runtime.call('POST', url, token)
                assert stopped['id'] == last['id'] and stopped['status'] == 'cancelled', 'single cancel failed'
                case.update(children=3, cancelled=1)
                record()
            if first['status'] == 'running' and first['iterationCount'] > 0:
                url = f"{API}/tasks/{task_id}/delegated/{first['id']}/steer"
                runtime.call('POST', url, other, command, 404)
                for _ in range(2):
                    updated = runtime.call('POST', url, token, command)
                    assert updated['id'] == first['id'], 'wrong worker accepted steering'
                case['steered'] = True
                record()
                break
            if first['status'] != 'running':
                raise AssertionError('first reader finished before steering')
        elif parent['status'] not in {'running', 'queued'}:
            raise AssertionError('expected three delegated tasks in one batch')
        time.sleep(0.1)
    else:
        raise TimeoutError('waiting for active reader')

    # The original answer remains the immediate receipt. Each reader wakes the same conversation.
    parent, messages = await_reports(runtime, token, conversation, task_id, 2, timeout=210)
    children = parent['delegatedTasks']
    assert [child['status'] for child in children] == ['succeeded', 'succeeded', 'cancelled']
    assert children[2]['errorCode'] == 'cancelled_by_user'
    assert first['id'] == children[0]['id'] and stopped['id'] == children[2]['id']
    assert runtime.call('POST', url, token, command)['status'] == 'succeeded'
    runtime.call('POST', url, token, {**command, 'operationId': str(uuid.uuid4())}, 409)
    stats = ledger(runtime, token, pg, parent, None)
    case.update({k: stats[k] for k in ('tools', 'usage', 'activeMillis')})
    case.update(status=parent['status'], reports=len(messages),
                verifiedSteer=key in children[0]['summary'] and key not in children[1]['summary'],
                verifiedReports=sum(any(value in message for message in messages)
                                    for value in fixture.values.values()),
                verifiedReads=len(set(stats['readIds']) & set(fixture.documents.values())))
    record()
    assert stats['tools'].count('delegate_tasks') == 1, 'unexpected repeat delegation'
    assert case['verifiedSteer'], 'added instruction not reflected on exactly the intended worker'
    assert case['verifiedReads'] == 2, 'missing read evidence for assigned documents'
    for goal, child in zip(GOALS, children[:2]):
        value = fixture.values[goal]
        assert child['toolCallCount'] > 0 and value in child['summary'], 'missing independent evidence'
        assert sum(value in item['summary'] for item in children[:2]) == 1, 'reader evidence leaked'
        assert sum(value in message for message in messages) == 1, 'missing or duplicate completion reply'
        assert value not in parent['answer'], 'premature receipt from parent'
    # An interrupted network call may have only its original reservation; every completed call settles.
    owner_task = str(uuid.UUID(task_id))
    cancelled = str(uuid.UUID(stopped['id']))
    missing = runtime.sql(pg, f"""
        SELECT count(*) FROM agent_model_calls WHERE task_id='{owner_task}' AND NOT settled
            AND delegated_child_id IS DISTINCT FROM '{cancelled}'
    """)
    assert int(missing) == 0 and stats['usage']['settled'] >= 8, 'missing paid model receipts'
    case['passed'] = True
    record()
