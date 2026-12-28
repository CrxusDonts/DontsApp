"""Paid, explicit cloud-host parity checks. Fresh users and a read-only loopback MCP."""
import hashlib
import json
import re
import secrets
import time
import uuid

from test_local_agent import PROVIDERS, model_key

from .behavior.evidence import ledger, text
from .delegation import GOALS, await_reports, background_receipt, seed_fixture
from .queue import new_chat


API = '/api/v1/agent'


def configure(runtime, token, model, *, model_name=None, context_window=None):
    provider = runtime.real_provider
    gemini = provider == 'gemini'
    runtime.eval_api_style = 'gemini' if gemini else 'responses'
    runtime.real_model = True
    runtime.sandbox_environment = {
        'TEST_MODEL_BASE_URL': 'https://generativelanguage.googleapis.com' if gemini else 'https://api.openai.com/v1',
        'TEST_MODEL_NAME': model_name or PROVIDERS[provider][1],
        'TEST_MODEL_API_KEY': model_key(provider),
    }
    try:
        runtime.configure_test_model(token, model, context_window=context_window)
    finally:
        runtime.sandbox_environment.clear()


def exercise(runtime, token, other, pg, model, mcp, frozen, *, restart=None, approval_restart=None):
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

    controls = getattr(runtime, 'real_delegation_controls', False)
    if getattr(runtime, 'real_delegation_only', False) or controls or restart or approval_restart:
        if controls:
            exercise_controls(runtime, token, other, pg, report, record)
        else:
            exercise_delegation(runtime, token, other, pg, report, record,
                                restart=restart, approval_restart=approval_restart)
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


def exercise_controls(runtime, token, other, pg, report, record):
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
        '主任务不要自行查询。交给后台后立即简短确认，收到完成通知后一次汇报所有成功项，请逐字保留收到的所有编号和复核码。'
        + ' '.join(assignments)
    )
    task = runtime.submit(token, conversation, prompt)
    task_id = task['id']
    case = report['cases']['delegation-controls'] = {'status': 'submitted'}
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
                case.update(steered=True, steeredAtIteration=first['iterationCount'])
                record()
                break
            if first['status'] != 'running':
                raise AssertionError('first reader finished before steering')
        elif parent['status'] not in {'running', 'queued'}:
            raise AssertionError('expected three delegated tasks in one batch')
        time.sleep(0.1)
    else:
        raise TimeoutError('waiting for active reader')

    parent, receipt = await_reports(runtime, token, conversation, task_id, timeout=210)
    children = parent['delegatedTasks']
    assert [child['status'] for child in children] == ['succeeded', 'succeeded', 'cancelled']
    assert children[2]['errorCode'] == 'cancelled_by_user'
    assert first['id'] == children[0]['id'] and stopped['id'] == children[2]['id']
    assert runtime.call('POST', url, token, command)['status'] == 'succeeded'
    runtime.call('POST', url, token, {**command, 'operationId': str(uuid.uuid4())}, 409)
    stats = ledger(runtime, token, pg, parent, None)
    case.update({k: stats[k] for k in ('tools', 'usage', 'activeMillis')})
    case.update(status=parent['status'], reports=1,
                verifiedSteer=key in children[0]['summary'] and key not in children[1]['summary'],
                markerPresent=[key in item['summary'] for item in children[:2]],
                markerInAnswer=key in parent['answer'],
                readerIterations=[item['iterationCount'] for item in children[:2]],
                verifiedReports=sum(value in parent['answer'] for value in fixture.values.values()),
                verifiedReads=len(set(stats['readIds']) & set(fixture.documents.values())))
    record()
    assert stats['tools'].count('delegate_tasks') == 1, 'unexpected repeat delegation'
    assert case['verifiedSteer'], 'added instruction not reflected on exactly the intended worker'
    assert case['verifiedReads'] == 2, 'missing read evidence for assigned documents'
    for goal, child in zip(GOALS, children[:2]):
        value = fixture.values[goal]
        assert child['toolCallCount'] > 0 and value in child['summary'], 'missing independent evidence'
        assert sum(value in item['summary'] for item in children[:2]) == 1, 'reader evidence leaked'
        assert value in parent['answer'], 'missing evidence in merged answer'
        assert value not in receipt, 'premature receipt from parent'
    assert key in parent['answer'], 'missing follow-up in merged answer'
    # An interrupted network call may have only its original reservation; every completed call settles.
    owner_task = str(uuid.UUID(task_id))
    cancelled = str(uuid.UUID(stopped['id']))
    covered = json.loads(runtime.sql(pg, f"""
        SELECT json_build_object(
            'unsettled', count(*) FILTER (WHERE NOT settled),
            'paidReaders', count(DISTINCT delegated_child_id) FILTER (WHERE settled),
            'paidPrimaryRuns', count(DISTINCT run_id)
                FILTER (WHERE settled AND delegated_child_id IS NULL))
        FROM agent_model_calls WHERE task_id='{owner_task}'
            AND delegated_child_id IS DISTINCT FROM '{cancelled}'
    """))
    case.update(covered)
    record()
    assert covered == {'unsettled': 0, 'paidReaders': 2, 'paidPrimaryRuns': 2}, 'missing paid model receipts'
    case['passed'] = True
    record()


def exercise_delegation(runtime, token, other, pg, report, record, *, restart=None, approval_restart=None):
    """Three detached readers, one reviewed article, optional independent question or JVM restart."""
    facts = {GOALS[0]: '清晨采收青梅 240 公斤', GOALS[1]: '分装成 30 箱，每箱 8 公斤',
             '核对冷藏记录': '青梅入库后保持 4 摄氏度'}
    fixture = seed_fixture(runtime, token, facts)
    title = '青梅采后流转记录'
    assignments = [f'{goal}，只读文档 {fixture.documents[goal]}。' for goal in facts]
    prompt = (
        '请现在调用一次 delegate_tasks，按下面顺序一次交给三个独立的后台分工。'
        '让每项用 read_doc 读取各自的文档，逐字返回事实、数字和完整回执编号。主任务无需亲自查询。'
        '提交后先简短确认，不要等候，也不要提前创建文章。三个分工全部结束后，不用我再提醒，'
        '请把三项结果综合成一篇连贯的短文，核对数量关系，在正文中保留三条完整的回执编号。'
        f'用 write_doc 新建并保存一篇标题为《{title}》的文章，按正常流程交我审批。'
        '成功后简短说明保存结果。' + ' '.join(assignments)
    )
    case = report['cases']['delegation'] = {'status': 'submitted', 'manualSteers': 0}
    conversation = new_chat(runtime, token)
    listing = '/api/v1/documents'
    before = {doc['id'] for doc in runtime.call('GET', listing, token)}
    task_id = runtime.submit(token, conversation, prompt)['id']
    record()
    def unresolved_readers():
        task = uuid.UUID(task_id)
        return set(runtime.sql(pg, f"SELECT request_id FROM agent_model_calls WHERE task_id='{task}' "
                               "AND delegated_child_id IS NOT NULL AND NOT settled").split())

    interrupted = set()
    original_children = []
    question_id = None
    marker = '风向标-' + secrets.token_hex(4)
    deadline = time.monotonic() + 240
    while time.monotonic() < deadline:
        snapshot = runtime.snapshot(token, conversation)
        parent = next(t for t in snapshot['tasks'] if t['id'] == task_id)
        children = parent['delegatedTasks']
        receipt = background_receipt(snapshot, parent)
        if (approval_restart and not question_id and parent['status'] == 'completed'
                and len(children) == 3 and any(c['status'] == 'running' for c in children)):
            question_id = runtime.submit(token, conversation, '独立问题，只原样回复这个校验码：' + marker)['id']
            assert question_id != task_id
            case.update(questionDuringWork=True)
            record()
            continue
        state = {'status': parent['status'], 'children': [c['status'] for c in children],
                 'reports': int(bool(receipt)), 'proposals': len(parent.get('proposals', []))}
        if any(case.get(k) != v for k, v in state.items()):
            case.update(state)
            record()
        if (restart and not original_children and parent['status'] == 'completed'
                and len(children) == 3 and any(c['status'] == 'running' for c in children)):
            interrupted = unresolved_readers()
            if interrupted:
                original_children = [child['id'] for child in children]
                restart()
                case.update(restarted=True, readersInFlight=len(interrupted))
                record()
                continue
        if parent['status'] == 'waiting_confirmation':
            break
        if parent['status'] not in {'running', 'queued', 'completed'} or (receipt and parent['status'] == 'completed'):
            # Only keep counters and tool names. The generated text and model inputs stay private.
            stats = ledger(runtime, token, pg, parent, None)
            answer = parent.get('answer') or ''
            case.update({k: stats[k] for k in ('tools', 'failedTools', 'usage', 'activeMillis')})
            case.update(answerEvidence=sum(value in answer for value in fixture.values.values()),
                        readersWithEvidence=sum(value in (child.get('summary') or '')
                                                for value, child in zip(fixture.values.values(), children)),
                        containsQuestionMarker=marker in answer)
            record()
            raise AssertionError('original task ended without article approval')
        if any(child['status'] in {'failed', 'cancelled'} for child in children):
            raise AssertionError('not all three background reads succeeded')
        if parent['status'] == 'completed' and len(children) != 3:
            raise AssertionError('expected three readers before the initial answer')
        time.sleep(0.25)
    else:
        raise TimeoutError('automatic primary continuation never reached approval')

    assert receipt and len(children) == 3 and all(c['status'] == 'succeeded' for c in children)
    if restart:
        assert original_children and original_children == [child['id'] for child in children], 'changed worker identity'
        assert parent['authorization'] == 1, 'restart reset the original budget'
    expected_tasks = 2 if approval_restart else 1
    assert len([m for m in snapshot['messages'] if m['role'] == 'user']) == expected_tasks
    if approval_restart:
        assert question_id, 'readers finished before independent question was admitted'
        independent = runtime.task(token, conversation, question_id, 'completed', timeout=60)
        assert marker in independent['answer'] and not independent['proposals']
        assert not any(value in independent['answer'] for value in fixture.values.values())
        assert parent['authorization'] == 1
        separate = ledger(runtime, token, pg, independent, None)
        assert separate['usage']['calls'] == separate['usage']['settled'] > 0
        case.update(separateAnswer=True, independentUsage=separate['usage'])
    for goal, child in zip(facts, children):
        value = fixture.values[goal]
        assert value not in receipt and child['toolCallCount'] > 0
        assert value in child['summary'], 'independent result does not match the assigned document'
        assert sum(value in item['summary'] for item in children) == 1, 'reader evidence leaked'
    proposal, = parent['proposals']
    assert proposal['kind'] == 'document_create' and proposal['status'] == 'pending'
    path = API + '/proposals/' + proposal['id']
    review = runtime.call('GET', path, token)
    runtime.call('GET', path, other, status=404)
    assert {doc['id'] for doc in runtime.call('GET', listing, token)} == before
    body = text(review['afterContent']['editor'])
    facts_body = re.sub(r'回执-[0-9a-f]{12}', '', body)
    case.update(verifiedResults=sum(value in body for value in fixture.values.values()),
                verifiedFacts=all(re.search(rf'(?<!\d){n}(?!\d)', facts_body) for n in (240, 30, 8, 4)),
                approved=False, newBeforeApproval=0)
    record()
    assert case['verifiedResults'] == 3 and case['verifiedFacts'], 'article missing reader evidence'
    if approval_restart:
        assert marker not in body
        def usage():
            return runtime.sql(pg, "SELECT count(*), count(*) FILTER (WHERE settled) "
                               f"FROM agent_model_calls WHERE task_id='{uuid.UUID(task_id)}'")
        before_restart = usage()
        approval_restart()
        parked = runtime.task(token, conversation, task_id, 'waiting_confirmation', timeout=45)
        restored, = parked['proposals']
        assert restored['id'] == proposal['id'] and restored['digest'] == proposal['digest']
        assert restored['status'] == 'pending' and parked['authorization'] == parent['authorization']
        assert before_restart == usage(), 'approval replay spent a model request'
        assert {doc['id'] for doc in runtime.call('GET', listing, token)} == before
        case.update(approvalRestarted=True, sameBudget=True, sameProposal=True)
        record()
    decision = {'operationId': str(uuid.uuid4()), 'digest': proposal['digest']}
    runtime.call('POST', path + '/confirm', other, decision, status=404)
    approved = runtime.call('POST', path + '/confirm', token, decision)
    replay = runtime.call('POST', path + '/confirm', token, decision)
    assert approved['receipt'] == replay['receipt'] and approved['status'] == 'applied'
    case['approved'] = True
    record()

    done = runtime.task(token, conversation, task_id, 'completed', timeout=150)
    final = runtime.snapshot(token, conversation)
    assert background_receipt(final, done) == receipt
    assert len(final['tasks']) == expected_tasks
    assert len([m for m in final['messages'] if m['role'] == 'user']) == expected_tasks
    if approval_restart:
        assert marker not in done['answer']
        assert next(t for t in final['tasks'] if t['id'] == question_id)['answer'] == independent['answer']
    applied, = done['proposals']
    assert applied['id'] == proposal['id'] and applied['receipt'] == approved['receipt']
    target = approved['receipt']['targetId']
    document = runtime.call('GET', listing + '/' + target, token)
    runtime.call('GET', listing + '/' + target, other, status=404)
    assert document['content'] == review['afterContent'] and document['title'] == title
    assert {doc['id'] for doc in runtime.call('GET', listing, token)} == before | {target}
    assert done.get('answer') and done['answer'] != receipt
    stats = ledger(runtime, token, pg, done, None)
    case.update({k: stats[k] for k in ('tools', 'usage', 'activeMillis')})
    case.update(status=done['status'], verifiedReads=len(set(stats['readIds']) & set(fixture.documents.values())),
                created=1, approvalReplayMatched=True, approvedContentMatched=True)
    record()
    assert stats['tools'].count('delegate_tasks') == 1, 'duplicate delegation'
    assert stats['tools'].count('write_doc') == 1, 'expected one article creation'
    assert case['verifiedReads'] == 3 and stats['tools'].count('read_doc') >= 3
    if restart:
        missing = unresolved_readers()
        # A call killed in flight has no usage receipt. No later reservation may go unsettled.
        assert missing <= interrupted and stats['usage']['settled'] > 0
        assert stats['usage']['calls'] - stats['usage']['settled'] == len(missing)
        case.update(missingOnInterrupt=len(missing), sameReaders=True)
    else:
        assert stats['usage']['calls'] == stats['usage']['settled'] > 0, 'missing model receipts'
    case['passed'] = True
    record()
