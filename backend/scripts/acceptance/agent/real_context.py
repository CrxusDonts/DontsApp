"""Opt-in real inference: fold a chain of receipts, restart at approval, check one write."""
from contextlib import closing
import json
import secrets
import sqlite3
import tempfile
import uuid
from pathlib import Path
from types import SimpleNamespace

from local_inference import account_model
from test_local_agent import LocalAgent, account_database, model_key
from test_macos_local_agent import approval_event, approval_ledger

from .behavior.evidence import text
from .queue import new_chat
from .real_core import API, configure


def chain(write):
    # Each lookup discloses only the next identifier. The answer isn't in the user prompt.
    result = 'FACT-' + secrets.token_hex(6)
    link = '这是终点。最终回执是 ' + result
    for index in reversed(range(5)):
        filler = ''.join(f'line {n:04} batch {index} green park observation. ' for n in range(220))
        start = write(f'{link}\n{filler}\n{link}')
        link = '下一份档案 ID 或文件名为 ' + start
    return start, result


def cloud(runtime, token, pg, restart):
    def write(body):
        content = {'schemaVersion': 4, 'editor': {'type': 'doc', 'content': [{
            'type': 'paragraph', 'attrs': {'blockId': str(uuid.uuid4())},
            'content': [{'type': 'text', 'text': body}]}]}}
        return runtime.call('POST', '/api/v1/documents', token, {
            'operationId': str(uuid.uuid4()), 'title': '验收档案-' + secrets.token_hex(4),
            'content': content}, 201)['id']

    start, result = chain(write)
    chat = new_chat(runtime, token)
    goal = (f'依次用 read_doc 读取我的五篇档案，起点文档 ID 是 {start}。每篇首句给出下一篇 ID。'
            '每份只读取一次，不搜索，不委派。读到第五篇的最终回执后，新建标题为「验收结论」的文章，'
            '正文只写最终回执编号。等待批准。批准后只回答编号。')
    task = str(uuid.UUID(runtime.submit(token, chat, goal)['id']))

    def ledger():
        return runtime.sql(pg, "SELECT count(*), count(*) FILTER (WHERE settled) "
                           f"FROM agent_model_calls WHERE task_id='{task}'")

    parked = runtime.task(token, chat, task, 'waiting_confirmation', timeout=260)
    proposal, = parked['proposals']
    assert proposal['kind'] == 'document_create' and proposal['status'] == 'pending'
    path = API + '/proposals/' + proposal['id']
    review = runtime.call('GET', path, token)
    assert result in text(review['afterContent']['editor'])
    folds = int(runtime.sql(pg, f"SELECT count(*) FROM agent_execution_items WHERE task_id='{task}' "
                            "AND kind='compaction' AND summary->>'status'='completed'"))
    assert folds > 0, 'missing completed compaction before approval'
    before = ledger()
    restart()
    recovered = runtime.task(token, chat, task, 'waiting_confirmation', timeout=45)
    restored, = recovered['proposals']
    assert restored['id'] == proposal['id'] and restored['digest'] == proposal['digest']
    assert restored['status'] == 'pending' and ledger() == before
    decision = {'operationId': str(uuid.uuid4()), 'digest': restored['digest']}
    applied = runtime.call('POST', path + '/confirm', token, decision)
    replay = runtime.call('POST', path + '/confirm', token, decision)
    assert applied['status'] == 'applied' and applied['receipt'] == replay['receipt']
    done = runtime.task(token, chat, task, 'completed', timeout=180)
    assert result in done['answer'] and len(done['proposals']) == 1
    document = runtime.call('GET', '/api/v1/documents/' + applied['receipt']['targetId'], token)
    assert result in text(document['content']['editor'])
    requests, settled = map(int, ledger().split('|'))
    assert requests == settled > folds
    reads = int(runtime.sql(pg, f"SELECT count(*) FROM agent_execution_items WHERE task_id='{task}' "
                            "AND summary->>'name'='read_doc' AND summary->>'status'='completed'"))
    assert reads == 5
    return {'beforeApprovalCompactions': folds, 'reads': reads, 'requests': requests, 'settled': settled,
            'sameApproval': True, 'sameWriteReceipt': True}


def local(args, key, directory):
    project, data = directory / 'project', directory / 'profile'
    project.mkdir()

    def write(content):
        name = 'archive-' + secrets.token_hex(5) + '.txt'
        (project / name).write_text(content)
        return name

    start, result = chain(write)
    cid, operation = str(uuid.uuid4()), str(uuid.uuid4())
    target = project / 'result.txt'
    goal = (f'用 read_file 从 {start} 开始，依次读取五份档案。每份第一行给出下一份文件名。'
            '每份只读取一次，不搜索，不委派。读到第五份后，用 write_file 新建 result.txt 文件，'
            '内容严格为最终回执编号，无换行。批准后只回复该编号。')
    with LocalAgent(args, data, key) as app:
        identity = app.call('capabilities', workspace=str(project))['workspaceIdentity']
        auth = dict(conversationId=cid, workspace=str(project), workspaceIdentity=identity, model=args.account_model)
        task = app.call('send', **auth, operationId=operation, access='edit', text=goal)['taskId']
        route = dict(conversationId=cid, taskId=task, operationId=operation)
        proposal = approval_event(app, route, 'approval')
        assert proposal['tool'] == 'write_file' and proposal['path'] == target.name
        assert proposal['preview'].split('\n', 1)[-1] == result and not target.exists()
        before = approval_ledger(app, route)
        uri = account_database(app.data).resolve().as_uri() + '?mode=ro'
        with closing(sqlite3.connect(uri, uri=True)) as db:
            folds_before, = db.execute(
                "SELECT count(*) FROM steps WHERE conversation_id=:conversationId "
                "AND operation_id=:operationId AND child_id='' AND tool='context_compaction' "
                "AND status='completed'", route).fetchone()
        assert folds_before > 0, 'missing persisted Mac compaction before approval'
        app.interrupt()

    with LocalAgent(args, data, key) as app:
        assert app.call('get', conversationId=cid)['resumable']
        restored = approval_event(app, route, 'approval', app.request('resume', **auth))
        assert restored == proposal and approval_ledger(app, route) == before and not target.exists()
        confirmation = app.request('decide', **route, approvalId=restored['approvalId'], approved=True)
        done = approval_event(app, route, 'done', confirmation)
        assert done['status'] == 'completed' and target.read_text() == result
        assert done['requests'] == done['settled'] > 0
        answer = app.call('get', conversationId=cid)['messages'][-1]
        assert result in answer['text'] and answer['steps'] == done['steps']
        folds = [s for s in answer['steps'] if s['tool'] == 'context_compaction' and s['status'] == 'completed']
        reads = sum(s['tool'] == 'read_file' and s['status'] == 'completed' for s in answer['steps'])
        assert len(folds) >= folds_before and reads == 5
        return {'beforeApprovalCompactions': folds_before, 'reads': reads, 'requests': done['requests'],
                'settled': done['settled'], 'sameApproval': True}


def verify_context(runtime, token, pg, model, restart):
    configure(runtime, token, model, context_window=22000)
    profile = account_model(runtime, token)
    assert profile['options']['contextWindowTokens'] == 22000
    report = {'model': profile['modelName'], 'cloud': cloud(runtime, token, pg, restart)}
    args = SimpleNamespace(account_model=profile, model_service=(runtime.port, token))
    with tempfile.TemporaryDirectory(prefix='donts-context-') as temp:
        report['mac'] = local(args, model_key(runtime.real_provider), Path(temp))
    (runtime.directory / 'report.json').write_text(json.dumps(report, indent=2))
    print(json.dumps(report), flush=True)
