"""Isolated test host for the signed helper. Only the authenticated client speaks HTTP."""
import http.client
import json
import os
import subprocess
from pathlib import Path
import secrets
import tempfile
import threading
import uuid


def offline_model():
    return dict(profileId=str(uuid.uuid4()), version=str(uuid.uuid4()), modelName="probe", apiStyle="responses",
                effectiveSupportedEfforts=[],
                options=dict(requestTimeoutSeconds=180, maxOutputTokens=8192, outputCapSource="explicit"))


def model_columns(model):
    return (model["apiStyle"], model["modelName"], model["profileId"], model["version"],
            json.dumps(model["options"]), json.dumps(model["effectiveSupportedEfforts"]))


def account_model(runtime, token):
    catalog = runtime.call("GET", "/api/v1/agent/model-profiles", token)
    profile, = catalog["items"]
    providers = runtime.call("GET", "/api/v1/agent/model-providers", token)
    provider, = [p for p in providers["items"] if p["id"] == profile["providerId"]]
    return dict(profileId=profile["id"], version=profile["configurationVersionId"],
                apiStyle=provider["apiStyle"], modelName=profile["modelName"],
                options=profile["options"],
                effectiveSupportedEfforts=profile["effectiveSupportedEfforts"])


def with_account_model(args, exercise):
    if not args.provider:
        args.account_model = offline_model()
        return exercise()

    from test_agent import AgentRuntime, ROOT
    from scripts.acceptance.agent.real_core import configure

    def run(runtime, token, other, pg, model):
        configure(runtime, token, model, model_name=getattr(args, "model", None))
        args.account_model = account_model(runtime, token)
        args.model_service = runtime.port, token
        try:
            result = exercise()
            assert runtime.sql(pg, "SELECT count(*) FROM agent_conversations") == "0", "unexpected cloud history"
            return result
        finally:
            del args.model_service

    base = ROOT / ".local/agent-tests"
    base.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=base, prefix="model-service.") as directory:
        runtime = AgentRuntime(Path(directory), ROOT.parent, secrets.token_hex(6))
        runtime.scenario = "real-core"
        runtime.real_provider = args.provider
        try:
            return runtime.exercise_agent(False, False, account_check=run)
        finally:
            runtime.close()


def exercise_flutter(args, root, launcher):
    # Only an ephemeral session for this fixture. Never put credentials in build definitions.
    port, session = args.model_service
    env = {k: v for k, v in os.environ.items() if k in (
        "PATH", "HOME", "TMPDIR", "LANG", "USER", "PUB_CACHE", "FLUTTER_ROOT")}
    env.update(DONTS_TEST_MODEL_PORT=str(port), DONTS_TEST_DEVICE_SESSION=session)
    subprocess.run(["flutter", "test", "--no-pub", "--reporter=expanded",
                    "--dart-define=DONTS_AGENT_EXECUTABLE=" + str(launcher),
                    "test/features/agent/local_model_transport_test.dart"],
                   cwd=root / "apps/flutter_client", env=env, timeout=320, check=True)
    print("Authenticated Flutter and local Agent passed:", args.account_model["modelName"])


class ModelRelay:
    """Multiplex the same single-generation SSE calls as the Flutter transport, without redirects."""

    def __init__(self, args, write):
        self.service = getattr(args, "model_service", None)
        self.write = write
        self.calls = {}
        self.lock = threading.Lock()

    def consume(self, event):
        kind = event.get("event")
        if kind not in ("modelRequest", "modelCancel"):
            return False
        cid = event["callId"]
        if kind == "modelCancel":
            self.cancel(cid)
        else:
            assert self.service is not None, "unexpected offline inference"
            connection = http.client.HTTPConnection("127.0.0.1", self.service[0], timeout=210)
            with self.lock:
                assert cid not in self.calls
                self.calls[cid] = connection
            threading.Thread(target=self.stream, args=(cid, connection, event["request"]), daemon=True).start()
        return True

    def cancel(self, cid):
        with self.lock:
            connection = self.calls.pop(cid, None)
        if connection:
            connection.close()

    def close(self):
        with self.lock:
            ids = list(self.calls)
        for cid in ids:
            self.cancel(cid)

    def stream(self, cid, connection, request):
        def emit(data):
            with self.lock:
                if cid in self.calls:
                    self.write(dict(id=cid, method="modelFrame", params=dict(callId=cid, data=data)))

        terminal = False
        try:
            connection.request("POST", "/api/v1/agent/model-invocations", json.dumps(request).encode(),
                               headers={"Authorization": "Bearer " + self.service[1],
                                        "Content-Type": "application/json", "Accept": "text/event-stream"})
            with connection.getresponse() as response:
                if response.status != 200:
                    print("Account inference HTTP", response.status, flush=True)
                else:
                    for line in response:
                        if not line.startswith(b"data:"):
                            continue
                        data = line[5:].strip().decode()
                        evt = json.loads(data)
                        emit(data)
                        if evt.get("type") in ("complete", "error"):
                            terminal = True
                            return
        except (http.client.HTTPException, OSError, ValueError):
            pass
        finally:
            try:
                if not terminal:
                    emit('{"type":"error","failure":{"code":"model"}}')
            except (OSError, ValueError):
                pass
            self.cancel(cid)
