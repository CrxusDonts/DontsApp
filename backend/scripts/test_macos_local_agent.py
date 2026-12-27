"""Real macOS App Sandbox + bundled JVM. Model calls require --real."""
import argparse
from contextlib import closing, contextmanager
from functools import partial
import json
import os
from pathlib import Path
import plistlib
import secrets
import shutil
import sqlite3
import struct
import subprocess
import tempfile
import uuid

from macos_git_fixture import repository
from local_inference import with_account_model
from test_local_agent import LocalAgent, PROVIDERS, ROOT, account_database, model_key, offline_recovery, require
from test_local_capabilities import controls, delegation, history, mcp, memory, turn

RUNNER = ROOT.parent / "apps/flutter_client/macos/Runner"


def run(*args):
    return subprocess.run(args, check=True, stdout=subprocess.PIPE, timeout=30,
                          env={k: os.environ[k] for k in ("HOME", "TMPDIR", "LANG", "PATH", "USER")
                               if k in os.environ}).stdout


def signed_host(temp, identifier, app=None, *, stub=None):
    bundle = temp / "AgentAcceptance.app"
    host = bundle / "Contents/MacOS/AgentHost"
    helper = bundle / "Contents/Helpers/donts-agent.app"
    host.parent.mkdir(parents=True)
    helper.parent.mkdir()
    issuer = temp / "IssueBookmark"
    run("xcrun", "clang", "-fobjc-arc", "-framework", "Foundation",
        ROOT / "scripts/macos/LocalAgentHost.m", "-o", issuer)
    (bundle / "Contents/Info.plist").write_bytes(plistlib.dumps({
        "CFBundleIdentifier": identifier, "CFBundleExecutable": host.name,
        "CFBundleName": "AgentAcceptance", "CFBundlePackageType": "APPL",
        "CFBundleVersion": "1", "LSBackgroundOnly": True,
    }))
    shutil.copy2(issuer, host)
    scripts = RUNNER.parent.parent / "scripts"
    if stub:
        # The isolation test replaces the parent only, retaining the actual client and worker.
        executable = helper / "Contents/MacOS/donts-agent"
        executable.parent.mkdir(parents=True)
        shutil.copy2(stub, executable)
        (helper / "Contents/Info.plist").write_bytes(plistlib.dumps({
            "CFBundleIdentifier": "com.ddonts.dontsapp.flutter.agent",
            "CFBundleExecutable": executable.name, "CFBundlePackageType": "APPL",
            "CFBundleVersion": "1", "LSBackgroundOnly": True,
        }))
        run("codesign", "--force", "--options", "runtime", "--timestamp=none", "--sign", "-",
            "--entitlements", RUNNER / "AgentHelper.entitlements", helper)
        run("bash", scripts / "macos_shell.sh", "embed", bundle)
    elif app:
        # Keep the actual launcher's, runtime's and XPC peers' signatures, including their Team IDs.
        run("bash", scripts / "macos_agent.sh", "verify", app)
        for name in (helper.name, "DontsShell.app"):
            run("ditto", app / "Contents/Helpers" / name, helper.parent / name)
    else:
        run("bash", scripts / "macos_agent.sh", "embed", bundle)
    runtime = "AgentHelper" if stub else "AgentRuntime"
    for target, code_id, name in ((helper, "com.ddonts.dontsapp.flutter.agent", runtime),
                                  (bundle, identifier, "Release")):
        entitlements = RUNNER / (name + ".entitlements")
        if target == bundle:
            run("codesign", "--force", "--options", "runtime", "--timestamp=none", "--sign", "-",
                "--identifier", code_id, "--entitlements", entitlements, target)
        run("codesign", "--verify", "--strict", "-R", f'=identifier "{code_id}"', target)
        actual = run("codesign", "--display", "--entitlements", "-", "--xml", target)
        require(plistlib.loads(actual) == plistlib.loads(entitlements.read_bytes()), "entitlements")
    run("codesign", "--verify", "--strict", "--deep", bundle)
    return host, issuer


def dispose(container, identifier):
    if not container.exists():
        return
    require(container.name == identifier and identifier.startswith("dev.local.agentprobe.")
            and not container.is_symlink() and container.is_dir()
            and container.stat().st_uid == os.getuid(), "private test container")
    meta = container / ".com.apple.containermanagerd.metadata.plist"
    require(not meta.is_symlink() and plistlib.loads(meta.read_bytes()).get("MCMMetadataIdentifier")
            == identifier, "test container identity")
    shutil.rmtree(container)


@contextmanager
def signed_local(args, account, key, *, host, issuer, profiles, selected=True):
    # Keep accounts in the signed container. Only the synthetic project gets a temporary grant.
    project = account.parent / "project"
    profile = profiles / account.parent.name
    launcher = [host, "--selected" if selected else "--cold", project]
    if selected:
        bookmark = run(issuer, "issue", project)
        require(0 < len(bookmark) <= 65536, "temporary project grant")
    with LocalAgent(args, profile, key, launcher=launcher) as app:
        if selected:
            app.process.stdin.write(struct.pack("!I", len(bookmark)) + bookmark)
            app.process.stdin.flush()
        require(app.call("hello") == {"version": 6}, "signed startup")
        yield app
    require((project.parent / "out-of-scope.txt").read_text() == "sibling", "neighbor unchanged")
    require(profile.is_dir() and not profile.is_symlink() and profile.stat().st_mode & 0o077 == 0,
            "sandbox data protection")


def project_identity(app, project):
    cap = app.call("capabilities", workspace=str(project))
    require(cap["commandMode"] == "shell", "App Sandbox Shell service")
    require(cap["workspaceIdentity"], "project identity")
    return cap["workspaceIdentity"]


def require_denied(app, method, expected, **params):
    request = app.request(method, **params)
    frame = app.frame()
    require(frame.get("id") == request and frame.get("error", {}).get("code") == expected,
            method + " must return " + expected)


def plain_shell(event, script):
    return (event["tool"] == "execute" and event.get("commandMode") == "shell"
            and not event.get("gitRead") and not event.get("runtime")
            and event["path"] == "." and "/bin/sh" in event["preview"] and "禁止网络" in event["preview"]
            and event["preview"].partition("\n\n")[2] == script)


def approval_ledger(app, route):
    # A suspended turn need not have an assistant message yet. Inspect only its business receipts.
    uri = account_database(app.data).resolve().as_uri() + "?mode=ro"
    with closing(sqlite3.connect(uri, uri=True)) as db:
        db.row_factory = sqlite3.Row
        rows = db.execute("""
            SELECT t.status, t.requests, t.settled, t.tool_count, t.input_tokens, t.output_tokens,
                   t.cached_tokens, g.deadline_millis, e.id, e.call_id, e.digest, e.state, e.approved
            FROM turns t JOIN tasks g USING (conversation_id, task_id)
                         JOIN effects e USING (conversation_id, operation_id)
            WHERE t.conversation_id=:conversationId AND t.operation_id=:operationId AND t.task_id=:taskId
            """, route).fetchall()
    require(len(rows) == 1, "one durable proposal")
    return dict(rows[0])


def approval_event(app, route, expected, receipt=None):
    event = None
    while event is None or receipt is not None:
        frame = app.frame()
        if "id" in frame:
            require(receipt is not None and frame["id"] == receipt and "result" in frame,
                    "approval flow response")
            if expected == "approval":
                require(frame["result"].get("taskIds") == [route["taskId"]], "resume suspended task")
            receipt = None
            continue
        require(all(frame.get(k) == v for k, v in route.items()), "original task and operation")
        if frame["event"] in ("activity", "delta", "reset"):
            continue
        require(event is None and frame["event"] == expected, "single " + expected)
        event = frame
    return event


def approval_restart(args, temp, key, *, start):
    project = temp / "project"
    project.mkdir()
    account = temp / "account"
    code = "FACT-" + secrets.token_hex(8)
    (project / "evidence.txt").write_text(code + "\n")
    target = project / "receipt.txt"
    script = "cat evidence.txt >> receipt.txt && cat receipt.txt"
    cid = str(uuid.uuid4())
    operation = str(uuid.uuid4())
    with start(args, account, key) as app:
        auth = dict(conversationId=cid, model=args.account_model,
                    workspace=str(project), workspaceIdentity=project_identity(app, project))
        params = dict(auth, operationId=operation, access="execute", commandMode="shell",
                      text="请只调用一次 execute 执行这条原样命令，不调用其他工具。只回复命令的实际输出。\n" + script)
        task = app.call("send", **params)["taskId"]
        route = dict(conversationId=cid, taskId=task, operationId=operation)
        proposal = approval_event(app, route, "approval")
        require(plain_shell(proposal, script) and not target.exists(), "exact append awaiting consent")
        decision = dict(route, approvalId=proposal["approvalId"], approved=True)
        prior = approval_ledger(app, route)
        require(prior["status"] == "awaiting_approval" and prior["state"] == "PENDING"
                and prior["id"] == proposal["approvalId"] and prior["call_id"] and prior["approved"] is None
                and prior["requests"] == prior["settled"] > 0 and prior["tool_count"] > 0, "suspended ledger")
        app.interrupt()

    with start(args, account, key, selected=False) as app:
        require_denied(app, "capabilities", "workspace_unavailable", workspace=str(project))
        require_denied(app, "decide", "approval_expired", **decision)
        parked = app.call("get", conversationId=cid)
        view = json.dumps(parked)
        require(parked.get("resumable") and parked["status"] == "awaiting_approval"
                and parked["workspaceIdentity"] == auth["workspaceIdentity"]
                and parked["model"]["version"] == auth["model"]["version"]
                and parked["taskId"] == task and parked["operationId"] == operation
                and parked["commandMode"] == "shell" and not parked.get("approval")
                and not parked.get("pendingApproval") and '"preview":' not in view
                and json.dumps(proposal["preview"]) not in view
                and approval_ledger(app, route) == prior and not target.exists(), "cold suspended approval")

    with start(args, account, key) as app:
        require(project_identity(app, project) == auth["workspaceIdentity"], "same authorized project")
        require_denied(app, "decide", "approval_expired", **decision)
        require(app.call("get", conversationId=cid) == parked, "project grant alone cannot restore an approval")
        restored = approval_event(app, route, "approval", app.request("resume", **auth))
        bound = app.call("get", conversationId=cid)
        require(restored == proposal and bound["status"] == "awaiting_approval" and not bound.get("resumable")
                and all(bound["approval"][k] == proposal[k] for k in ("approvalId", "preview", "commandMode"))
                and approval_ledger(app, route) == prior and not target.exists(),
                "same approval and frozen budget without model replay")
        done = approval_event(app, route, "done", app.request("decide", **decision))
        if done["status"] != "completed":
            ledger = approval_ledger(app, route)
            print(json.dumps({key: ledger[key] for key in ("status", "state", "requests", "settled", "tool_count")}
                             | {"code": done.get("code"), "written": target.exists()}), flush=True)
            raise RuntimeError("Local approval did not finish")
        require_denied(app, "decide", "approval_expired", **decision)
        saved = app.call("get", conversationId=cid)
        final = approval_ledger(app, route)
        require(saved["status"] == "idle" and not saved.get("resumable")
                and [m["role"] for m in saved["messages"]] == ["user", "assistant"]
                and all(m["operationId"] == operation and m["taskId"] == task for m in saved["messages"]),
                "one completed turn")
        answer = saved["messages"][-1]
        require(code in answer["text"] and target.read_text() == code + "\n" and done["effects"] == answer["effects"]
                and [(e["id"], e["tool"], e["status"], e["command"]["exitCode"]) for e in answer["effects"]]
                == [(proposal["approvalId"], "execute", "success", 0)], "single append and saved receipt")
        require(final["status"] == "completed" and final["state"] == "APPLIED" and final["approved"] is None
                and all(final[k] == prior[k] for k in ("id", "call_id", "digest", "deadline_millis", "tool_count"))
                and answer["requests"] == answer["settled"] == final["requests"] == final["settled"]
                == prior["requests"] + 1 and final["input_tokens"] > 0 and final["output_tokens"] > 0,
                "only one follow-up model request after dispatch")

    with start(args, account, key) as app:
        require_denied(app, "decide", "approval_expired", **decision)
        require(app.call("get", conversationId=cid) == saved and approval_ledger(app, route) == final
                and target.read_text() == code + "\n", "cold replay preserves one append and its original receipt")
        print(json.dumps(dict(model=auth["model"]["modelName"], suspendedRequests=prior["requests"],
                              requests=final["requests"], settled=final["settled"], appends=1)), flush=True)


def interleave(args, temp, key, *, start):
    """A later user turn owns the foreground while the original readers finish."""
    project = temp / "project"
    project.mkdir()
    account = temp / "account"
    proofs = {}
    for name in ("a.txt", "b.txt", "c.txt"):
        # Each read discovers the next path. No coordination sleeps or model-visible codes.
        middle, leaf = (secrets.token_hex(6) + ".txt" for _ in range(2))
        proofs[leaf] = secrets.token_hex(7)
        (project / name).write_text("第二份索引 " + middle)
        (project / middle).write_text("最终凭证 " + leaf)
        (project / leaf).write_text("来源编号 " + proofs[leaf])
    marker = "MEMO-" + secrets.token_hex(6)
    target = project / "memo.txt"
    query = ("只调用一次 delegate_tasks，按 a.txt、b.txt、c.txt 的顺序一次提交三个只读 assignments。"
             "每个子 Agent 用 read_file 依次读取起点、第二份索引、最终凭证三个文件，逐字报告来源编号。"
             "主 Agent 不要读文件。派发后先回答‘已派发’，收到全部结果后仅合并回复三个完整来源编号。")
    with start(args, account, key) as app:
        original = turn(args, key, query, project=project, identity=project_identity(app, project))
        second = dict(original, operationId=str(uuid.uuid4()), access="edit",
                      text="这是一项独立任务。请只用一次 write_file 新建 memo.txt，内容仅为下面一行。"
                           "保存成功后只回复该行。之前的后台核对任务照常继续。\n" + marker)
        cid = original["conversationId"]
        task = app.call("send", **original)["taskId"]
        routes = [(task, original["operationId"])]
        replies = []
        readers = {}
        submit = proposal = decision = None
        approved = False
        while len(replies) < 3 or decision is not None:
            frame = app.frame()
            if "id" in frame:
                require("result" in frame, "admit independent message or approve its write")
                if submit is not None and frame["id"] == submit:
                    other = frame["result"]["taskId"]
                    require(other != task, "separate user task")
                    routes.append((other, second["operationId"]))
                    submit = None
                else:
                    require(decision is not None and frame["id"] == decision, "single approval receipt")
                    decision = None
                continue
            kind = frame["event"]
            route = (frame["taskId"], frame["operationId"])
            require(frame["conversationId"] == cid, "interleaved conversation")
            if kind == "child":
                child = frame["child"]
                require(route == routes[0] and (child["status"] == "running" or
                        (child["status"] == "succeeded" and (child["reporting"] or len(routes) == 3))),
                        "readers belong to original task")
                readers[child["childId"]] = child
            else:
                if kind == "wake":
                    require(len(routes) == len(replies) == 2 and frame["taskId"] == task
                            and frame["operationId"] not in (original["operationId"], second["operationId"])
                            and frame["access"] == "read", "original read-only wake follows the new answer")
                    routes.append(route)
                require(len(routes) > len(replies) and route == routes[len(replies)], "foreground event order")
                if kind == "approval":
                    require(len(replies) == 1 and proposal is None and frame["tool"] == "write_file"
                            and frame["path"] == target.name and not target.exists()
                            and frame["preview"].partition("\n")[2].strip() == marker, "only the new memo")
                    proposal = frame["approvalId"]
                elif kind == "done":
                    require(frame["status"] == "completed", "interleaved turn completed")
                    require(len(replies) != 1 or approved, "the memo needs an explicit decision")
                    replies.append(frame["text"])
                    if len(replies) == 1:
                        require(len(readers) == 3 and any(c["status"] == "running" for c in readers.values()),
                                "new user message during background work")
                        submit = app.request("send", **second)
            # Keep the pending approval as a barrier until the other task's entire batch is ready.
            if proposal and not approved and all(c["reporting"] for c in readers.values()):
                require(not target.exists(), "memo unchanged while the old batch is ready")
                decision = app.request("decide", conversationId=cid, taskId=routes[1][0],
                                       operationId=second["operationId"], approvalId=proposal, approved=True)
                approved = True

        saved = app.call("get", conversationId=cid)
        require(saved["status"] == "idle" and not saved["children"] and len(saved["messages"]) == 5,
                "two user messages with one later continuation")
        first, early, next_user, memo, wake = saved["messages"]
        require([(m["role"], m["taskId"], m["operationId"]) for m in saved["messages"]]
                == [("user", *routes[0]), ("assistant", *routes[0]), ("user", *routes[1]),
                    ("assistant", *routes[1]), ("assistant", *routes[2])]
                and [first["text"], next_user["text"]] == [query, second["text"]]
                and [early["text"], memo["text"], wake["text"]] == replies, "ordered live and saved answers")
        require(target.read_text().strip() == marker, "exact independent memo content")
        require(marker in replies[1], "independent memo receipt in the second answer")
        require(marker not in replies[2], "memo excluded from the original task's continuation")
        for index, proof in enumerate(proofs.values(), start=1):
            require(proof not in replies[0] and proof not in replies[1],
                    f"reader {index} evidence kept out of both foreground answers")
            require(proof in replies[2], f"reader {index} evidence in the continuation")
        require(wake["waking"] and not wake["effects"] and not early["effects"]
                and not memo["children"] and [(e["id"], e["status"]) for e in memo["effects"]] == [(proposal, "success")]
                and memo["requests"] == memo["settled"] > 0 and wake["requests"] == wake["settled"] > 0,
                "independent write and settled budgets")
        children = early["children"]
        require(len(children) == 3 and all(not c["reporting"] and c["status"] == "succeeded" for c in children)
                and wake["requests"] > early["requests"] >= sum(c["requests"] for c in children)
                and all(any(s["path"] == leaf and s["tool"] == "read_file" and s["status"] == "completed"
                            for s in c["steps"]) for c, leaf in zip(children, proofs)),
                "completed readers and consumed notifications")
        print(json.dumps(dict(model=original["model"]["modelName"], workers=len(children), wakes=1, messages=5,
                              originalRequests=wake["requests"], memoRequests=memo["requests"])), flush=True)
    with start(args, account, key) as app:
        require(app.call("get", conversationId=cid) == saved, "no repeated wake after reconnect")


def installed_runtimes(app, project, params, key):
    java_code = "JAVA-" + secrets.token_hex(5)
    node_code = "NODE-" + secrets.token_hex(5)
    (project / "Sample.java").write_text(
        'public class Sample { public static void main(String[] args) { '
        f'System.out.println("{java_code}"); }} }}\n')
    (project / "sample.test.js").write_text(
        'const test = require("node:test"); const assert = require("node:assert/strict");\n'
        f'test("{node_code}", () => assert.equal(6 * 7, 42));\n')
    for runtime, script, marker in (
            ("java", "javac Sample.java && java Sample", java_code),
            ("node", "node --test sample.test.js", node_code)):
        def approve(event):
            return (event["tool"] == "execute" and event.get("commandMode") == "shell"
                    and event.get("runtime") == runtime and not event.get("gitRead")
                    and event["path"] == "." and "禁止网络" in event["preview"]
                    and event["preview"].partition("\n\n")[2] == script)

        request = dict(params, operationId=str(uuid.uuid4()),
                       text=f"只调用一次 execute，选择 {runtime} 工具链，原样执行下方命令。"
                            f"只回复输出中以 {runtime.upper()}- 开头的完整代号。\n" + script)
        _, answer, _ = app.run(request, approve)
        require(marker in answer, runtime + " reply")
        saved = app.call("get", conversationId=params["conversationId"])
        effects = saved["messages"][-1]["effects"]
        require(len(effects) == 1 and effects[0].get("runtime") == runtime
                and not effects[0].get("gitRead") and effects[0]["command"]["exitCode"] == 0,
                runtime + " single-use receipt")
        print(f"Signed {runtime} passed.", flush=True)
    return saved


def command(args, temp, key, *, start):
    project = temp / "project"
    project.mkdir()
    account = temp / "account"
    code = "PINE-" + secrets.token_hex(5)
    (project / "check.txt").write_text(f"selected header\nselected {code}\nselected skip\n")
    cid = str(uuid.uuid4())
    # The code is known only to the fixture.
    # Exercise state across commands and shell features in a real script.
    (project / "verify.sh").write_text(
        'set -eu\n'
        'test ! -r ../out-of-scope.txt && test ! -r .env || exit 11\n'
        'for file in check.txt; do tail -n +2 "$file"; done | grep selected | head -1 > result.txt\n'
    )
    (project / ".env").write_text("synthetic-only")
    script = "/bin/sh verify.sh && cat result.txt"
    synthetic = secrets.token_hex(20)
    # Only the initial process gets a project grant. Recovery must work cold.
    offline_recovery(partial(start, args, account, synthetic), project,
                     cold_start=partial(start, args, account, synthetic, selected=False))
    saved = None
    with start(args, account, key) as app:
        identity = project_identity(app, project)
        params = dict(conversationId=cid, model=args.account_model,
                      workspace=str(project), workspaceIdentity=identity, access="execute",
                      commandMode="shell",
                      text="请只用 execute 执行这条原样命令，不调用其他工具。只回复命令的实际输出。\n" + script)
        # An unrecognized authorization must fail before session admission.
        require_denied(app, "send", "invalid_request", **dict(params, commandMode="unsupported"),
                       operationId=str(uuid.uuid4()))
        require(not app.call("list")["conversations"], "stale selection rejected before admission")
        if args.provider:
            _, answer, _ = app.run(dict(params, operationId=str(uuid.uuid4())),
                                   partial(plain_shell, script=script))
            require(code in answer and "skip" not in answer and "header" not in answer, "actual signed command result")
            require((project / "result.txt").read_text() == "selected " + code + "\n", "real shell file")
            saved = app.call("get", conversationId=cid)
            last = saved["messages"][-1]
            require(saved["workspaceIdentity"] == identity and last["commandMode"] == "shell"
                    and [(e["tool"], e["status"], e["command"]["exitCode"]) for e in last["effects"]]
                    == [("execute", "success", 0)], "approved command receipt")
            if args.git:
                git_code = repository(project)
                query = "git diff -- note.md"

                def approve_git(event):
                    return (event["tool"] == "execute" and event.get("commandMode") == "shell"
                            and event.get("gitRead") is True and not event.get("runtime")
                            and event["path"] == "."
                            and "只读" in event["preview"] and "历史" in event["preview"]
                            and event["preview"].partition("\n\n")[2] == query)

                request = dict(params, operationId=str(uuid.uuid4()),
                               text="请仅用 execute 的 Git 只读模式查询变动，原样执行下面的命令。"
                                    "只回答增加的那行代号。\n" + query)
                _, answer, _ = app.run(request, approve_git)
                require(git_code in answer, "Git diff from the selected repository")
                saved = app.call("get", conversationId=cid)
                last = saved["messages"][-1]
                require(last["commandMode"] == "shell" and len(last["effects"]) == 1
                        and last["effects"][0].get("gitRead") is True
                        and last["effects"][0]["command"]["exitCode"] == 0
                        and not saved["messages"][1]["effects"][0].get("gitRead"),
                        "Git access belongs to a single operation")
                print("Signed read-only Git diff passed.", flush=True)
            if args.runtimes:
                saved = installed_runtimes(app, project, params, key)
        listing = app.call("list")

    # A new operation must fail before admission. Reusing an accepted operation ID would only
    # return the old receipt. Never send a live model credential during this denial check.
    with start(args, account, synthetic, selected=False) as app:
        require_denied(app, "capabilities", "workspace_unavailable", workspace=str(project))
        require_denied(app, "send", "workspace_unavailable", **params,
                       operationId=str(uuid.uuid4()))
        require(app.call("list") == listing, "cold start without admission")
        if saved is not None:
            require(app.call("get", conversationId=cid) == saved, "history without workspace grant")

    with start(args, account, key) as app:
        require(project_identity(app, project) == identity, "freshly reauthorized project")
        if saved is not None:
            require(app.call("get", conversationId=cid) == saved, "history after reauthorization")


def exercise_signed_agent(args, temp, identifier, profiles):
    host, issuer = signed_host(temp, identifier, args.app)
    start = partial(signed_local, host=host, issuer=issuer, profiles=profiles)
    key = model_key(args.provider) if args.provider else secrets.token_hex(20)
    if args.workers:
        scenario = controls if args.controls else partial(delegation, interrupt=args.interrupt)
        cases = {"delegation": interleave if args.interleave else scenario}
    elif args.history:
        cases = {"history": history}
    else:
        cases = {"command": approval_restart if args.approval_restart else command}
    if args.capabilities:
        cases.update(memory=memory, delegation=delegation, history=history)
    if args.mcp:
        cases.update(mcp=mcp)
    for name, case in cases.items():
        root = temp / name
        root.mkdir()
        (root / "out-of-scope.txt").write_text("sibling")
        if name in ("mcp", "history"):
            # Neither context compression nor a public MCP service needs a project grant.
            (root / "project").mkdir()
            case(args, root, key, start=partial(start, selected=False))
        else:
            case(args, root, key, start=start)
        print(f"Signed {name} passed.", flush=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--app", type=Path, help="Verify the finished Flutter app and its signed peers.")
    parser.add_argument("--real", dest="provider", choices=PROVIDERS)
    parser.add_argument("--git", action="store_true", help="Also run a paid read-only Git query.")
    parser.add_argument("--runtimes", action="store_true", help="Also run paid JDK and Node.js commands.")
    scenario = parser.add_mutually_exclusive_group()
    scenario.add_argument("--history", action="store_true", help="Run only the paid long conversation scenario.")
    scenario.add_argument("--approval-restart", action="store_true",
                          help="Kill the signed JVM during Shell approval, then resume and append exactly once.")
    scenario.add_argument("--workers", action="store_true", help="Run only the three-worker persistence scenario.")
    worker_mode = parser.add_mutually_exclusive_group()
    worker_mode.add_argument("--interrupt", action="store_true", help="Kill the signed JVM while workers are running.")
    worker_mode.add_argument("--controls", action="store_true", help="Test live steering and cancellation.")
    worker_mode.add_argument("--interleave", action="store_true",
                             help="Send a new user turn while workers run. Hold approval until all readers finish.")
    parser.add_argument("--capabilities", action="store_true",
                        help="Also run paid memory, history and delegation scenarios in the signed app.")
    parser.add_argument("--mcp", action="store_true", help="Also query a public documentation MCP service.")
    parser.add_argument("--public-dns", action="store_true",
                        help="Use Cloudflare 1.1.1.1 for the public MCP hostname only.")
    args = parser.parse_args()
    if (args.interrupt or args.controls or args.interleave) and not args.workers:
        parser.error("--interrupt, --controls and --interleave require --workers")
    single = args.history or args.workers or args.approval_restart
    extra = args.git or args.runtimes or args.capabilities or args.mcp
    if single and extra:
        parser.error("--history, --workers and --approval-restart select single scenarios")
    if (single or extra) and not args.provider:
        parser.error("Paid scenarios require --real openai or --real gemini")
    if args.public_dns and not args.mcp:
        parser.error("--public-dns requires --mcp")
    identifier = "dev.local.agentprobe." + secrets.token_hex(12)
    container = Path.home() / "Library/Containers" / identifier
    require(not container.exists() and not container.is_symlink(), "unused bundle ID")
    # A checkout inside .codex is intentionally ineligible for a project grant.
    # Use a private system fixture and the canonical path returned by macOS bookmarks.
    with tempfile.TemporaryDirectory(prefix="donts-signed-agent.") as root:
        try:
            with_account_model(args, lambda: exercise_signed_agent(
                args, Path(root).resolve(), identifier, container / "Data/AgentProfile"))
        finally:
            dispose(container, identifier)
    print("Signed restart and grant release passed.")


if __name__ == "__main__":
    main()
