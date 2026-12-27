"""One authenticated generation can suggest tools. A server cannot execute the Mac's tools."""
import http.client
import json
import uuid

PATH = '/api/v1/agent/model-invocations'


def respond(handler, payload):
    handler.server.inference.append({
        'authorized': handler.headers.get('Authorization') == 'Bearer synthetic-contract-only',
        'name': payload['model'],
        'limit': payload['max_output_tokens'],
    })
    prompt = handler.task_payload(payload)['messages'][-1]['content']
    if prompt == 'read-local':
        return handler.emit(tool=('call_1', 'read_file', {'path': 'draft.md'}))
    handler.send_response(200)
    handler.send_header('Content-Type', 'text/event-stream')
    handler.end_headers()
    handler.response_event('response.output_text.delta', delta='核对结果', item_id='msg_1',
                           output_index=0, content_index=0)
    if prompt != 'cut-off':
        handler.response_event('response.completed', response={
            'id': 'resp_synthetic', 'object': 'response', 'created_at': 1,
            'status': 'completed', 'model': 'contract-only', 'output': [],
            'usage': {'input_tokens': 16, 'output_tokens': 6, 'total_tokens': 22,
                      'input_tokens_details': {'cached_tokens': 4},
                      'output_tokens_details': {'reasoning_tokens': 0}}})


def exercise(runtime, token, other, model, checks):
    catalog = runtime.call('GET', '/api/v1/agent/model-profiles', token)
    profile, = catalog['items']
    operation = dict(profileId=profile['id'], version=profile['configurationVersionId'],
                     limits=dict(maxOutputTokens=512, timeoutMillis=60000), tools=[
                         dict(name='read_file', description='读取本机项目文件', parameters=dict(
                             type='object', properties=dict(path=dict(type='string'))))])

    def body(prompt):
        return dict(operation, messages=[dict(role='USER', content=[dict(kind='text', text=prompt)])])

    def stream(session, request):
        connection = http.client.HTTPConnection('127.0.0.1', runtime.port, timeout=30)
        try:
            connection.request('POST', PATH, json.dumps(request).encode(),
                               headers={'Authorization': 'Bearer ' + session,
                                        'Content-Type': 'application/json', 'Accept': 'text/event-stream'})
            with connection.getresponse() as response:
                assert response.status == 200 and 'no-store' in response.getheader('Cache-Control', '')
                assert response.getheader('Content-Type', '').startswith('text/event-stream')
                raw = response.read().decode()
                assert 'synthetic-contract-only' not in raw and session not in raw
                frames = [json.loads(line[5:]) for line in raw.splitlines() if line.startswith('data:')]
                assert frames and all(part['type'] == 'chunk' for part in frames[:-1])
                return [block for p in frames[:-1] for block in p['chunk']['content']], frames[-1]
        finally:
            connection.close()

    model.inference = []
    try:
        request = body('read-local')
        runtime.call('POST', PATH, None, request, status=401)
        runtime.call('POST', PATH, token, dict(request, baseUrl='https://invalid.example'), status=400)
        runtime.call('POST', PATH, token, dict(request, limits=dict(request['limits'], apiKey='invalid')), status=400)
        for session, content in [(other, request), (token, dict(request, version=str(uuid.uuid4())))]:
            blocks, terminal = stream(session, content)
            assert not blocks and terminal['type'] == 'error' and terminal['failure']['code'] == 'model_changed'
        assert not model.inference, 'unauthorized upstream call'
        before = runtime.call('GET', '/api/v1/agent/conversations', token)
        activity = '/api/v1/workspace/activity?range=all&timeZone=UTC'
        initial = runtime.call('GET', activity, token)
        assert initial['modelRequests'] == 0
        blocks, terminal = stream(token, request)
        assert any(b['kind'] == 'call' and b.get('name') == 'read_file' for b in blocks)
        assert terminal['type'] == 'complete' and not any(b['kind'] == 'result' for b in blocks)
        blocks, terminal = stream(token, body('finish'))
        assert ''.join(b['text'] for b in blocks if b['kind'] == 'text') == '核对结果'
        assert terminal['type'] == 'complete' and terminal['usage'] == dict(
            inputTokens=16, outputTokens=6, cachedTokens=4)
        blocks, terminal = stream(token, body('cut-off'))
        assert terminal['type'] == 'error' and terminal['failure']['code'] == 'incomplete'
        assert model.inference == [dict(authorized=True, name='contract-only', limit=512)] * 3
        assert before == runtime.call('GET', '/api/v1/agent/conversations', token)
        summary = runtime.call('GET', activity, token)
        assert summary['modelRequests'] == 3 and summary['unknownRequests'] == 2
        assert summary['knownTokens'] == 22 and summary['topModel'] == profile['name']
        assert summary['activeConversations'] == 0 and summary['days'] == initial['days']
        assert runtime.call('GET', activity, other)['modelRequests'] == 0
        checks.append('account inference checks owner and version, streams tool calls without executing them, '
                      'settles terminal usage, refuses truncated output and creates no cloud thread')
    finally:
        del model.inference
