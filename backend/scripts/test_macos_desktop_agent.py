"""Real macOS App Sandbox + bundled JVM. Model calls require --real."""
import argparse
from contextlib import contextmanager
from functools import partial
import json
import os
from pathlib import Path
import plistlib
import secrets
import shutil
import struct
import subprocess
import tempfile
import time
import uuid

from macos_git_fixture import repository
from test_desktop_agent import Desktop, PROVIDERS, ROOT, model_key, require
from test_desktop_capabilities import controls, delegation, mcp, memory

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
        ROOT / "scripts/macos/DesktopAgentHost.m", "-o", issuer)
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
def signed_desktop(args, account, key, *, host, issuer, profiles, selected=True):
    # Keep accounts in the signed container. Only the synthetic project gets a temporary grant.
    project = account.parent / "project"
    profile = profiles / account.parent.name
    launcher = [host, "--selected" if selected else "--cold", project]
    if selected:
        bookmark = run(issuer, "issue", project)
        require(0 < len(bookmark) <= 65536, "temporary project grant")
    with Desktop(args, profile, key, launcher=launcher) as app:
        if selected:
            app.process.stdin.write(struct.pack("!I", len(bookmark)) + bookmark)
            app.process.stdin.flush()
        require(app.call("hello") == {"version": 3}, "signed startup")
        yield app
    require((project.parent / "out-of-scope.txt").read_text() == "sibling", "neighbor unchanged")
    require(profile.is_dir() and not profile.is_symlink() and profile.stat().st_mode & 0o077 == 0,
            "sandbox data protection")


def project_identity(app, project):
    cap = app.call("capabilities", workspace=str(project))
    require(cap["execute"] and cap["commandMode"] == "shell", "App Sandbox Shell service")
    require(cap["workspaceIdentity"], "project identity")
    return cap["workspaceIdentity"]


def require_denied(app, method, expected, **params):
    request = app.request(method, **params)
    frame = app.frame()
    require(frame.get("id") == request and frame.get("error", {}).get("code") == expected,
            method + " must return " + expected)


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

        request = dict(params, operationId=str(uuid.uuid4()), apiKey=key,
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


def stopped_before_resume(args, account, key, start, profile):
    # Open the real SQLite backend with no grant, model credential or network.
    # This also exercises signed JNI loading under library validation in release CI.
    cid, task, operation = (str(uuid.uuid4()) for _ in range(3))
    turn = dict(input=dict(operationId=operation, text="stop", provider="openai", model="probe", access="read"),
                taskId=task, status="running", answer="", steps=[], children=[], effects=[],
                requests=1, settled=0, deadlineMillis=int(time.time() * 1000) + 60000, toolCount=0)
    file = profile / (cid + ".json")
    with file.open("x") as out:
        file.chmod(0o600)
        json.dump(dict(version=2, id=cid, updatedAt=1, turns=[turn]), out)
    with start(args, account, key, selected=False) as app:
        parked = app.call("get", conversationId=cid)
        require(parked["resumable"] and parked["operationId"] == operation, "recover original operation")
        stop = app.request("cancel", conversationId=cid, taskId=task, operationId=operation)
        done, ack = app.frame(), app.frame()
        require(done.get("event") == "done" and done["status"] == "cancelled"
                and done["operationId"] == operation and done["taskId"] == task
                and done["requests"] == 1 and done["settled"] == 0, "stop before reauthorization")
        require(ack.get("id") == stop and ack.get("result", {}).get("taskIds") == [], "stop receipt")
        state = profile / (cid + ".durable")
        require((state / "durable.db").stat().st_size > 0, "bundled SQLite backend")
    with start(args, account, key, selected=False) as app:
        saved = app.call("get", conversationId=cid)
        require(not saved.get("resumable") and saved["messages"][-1]["status"] == "cancelled",
                "persisted stop and no retries")
        app.call("delete", conversationId=cid)
        require(not file.exists() and not state.exists(), "only this conversation was removed")
    print("Signed SQLite and stop before reauthorization passed.", flush=True)


def command(args, temp, key, *, start):
    project = temp / "project"
    project.mkdir()
    account = temp / "account"
    code = "PINE-" + secrets.token_hex(5)
    (project / "check.txt").write_text(f"selected header\nselected {code}\nselected skip\n")
    cid = str(uuid.uuid4())
    provider = args.provider or "openai"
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
    saved = None
    with start(args, account, key) as app:
        identity = project_identity(app, project)
        params = dict(conversationId=cid, provider=provider, model=PROVIDERS[provider][1],
                      workspace=str(project), workspaceIdentity=identity, access="execute",
                      commandMode="shell",
                      text="请只用 execute 执行这条原样命令，不调用其他工具。只回复命令的实际输出。\n" + script)
        # An unrecognized authorization must fail before session admission.
        require_denied(app, "send", "invalid_request", **dict(params, commandMode="unsupported"),
                       operationId=str(uuid.uuid4()), apiKey=synthetic)
        require(not app.call("list")["conversations"], "stale selection rejected before admission")
        if args.provider:
            def approve(event):
                return (event["tool"] == "execute" and event.get("commandMode") == "shell"
                        and not event.get("gitRead") and not event.get("runtime")
                        and event["path"] == "." and "/bin/sh" in event["preview"] and "禁止网络" in event["preview"]
                        and event["preview"].partition("\n\n")[2] == script)

            _, answer, _ = app.run(dict(params, operationId=str(uuid.uuid4()), apiKey=key), approve)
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

                request = dict(params, operationId=str(uuid.uuid4()), apiKey=key,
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

    stopped_before_resume(args, account, synthetic, start, app.data)
    # A new operation must fail before admission. Reusing an accepted operation ID would only
    # return the old receipt. Never send a live model credential during this denial check.
    with start(args, account, synthetic, selected=False) as app:
        require_denied(app, "capabilities", "workspace_unavailable", workspace=str(project))
        require_denied(app, "send", "workspace_unavailable", **params,
                       operationId=str(uuid.uuid4()), apiKey=synthetic)
        require(app.call("list") == listing, "cold start without admission")
        if saved is not None:
            require(app.call("get", conversationId=cid) == saved, "history without workspace grant")

    with start(args, account, key) as app:
        require(project_identity(app, project) == identity, "freshly reauthorized project")
        if saved is not None:
            require(app.call("get", conversationId=cid) == saved, "history after reauthorization")


def exercise_signed_agent(args, temp, identifier, profiles):
    host, issuer = signed_host(temp, identifier, args.app)
    start = partial(signed_desktop, host=host, issuer=issuer, profiles=profiles)
    key = model_key(args.provider) if args.provider else secrets.token_hex(20)
    scenario = controls if args.controls else partial(delegation, interrupt=args.interrupt)
    cases = {"delegation": scenario} if args.workers else {"command": command}
    if args.capabilities:
        cases.update(memory=memory, delegation=delegation)
    if args.mcp:
        cases.update(mcp=mcp)
    for name, case in cases.items():
        root = temp / name
        root.mkdir()
        (root / "out-of-scope.txt").write_text("sibling")
        if name == "mcp":
            # Assert that the signed helper can query a public service without any project grant.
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
    parser.add_argument("--workers", action="store_true", help="Run only the three-worker persistence scenario.")
    worker_mode = parser.add_mutually_exclusive_group()
    worker_mode.add_argument("--interrupt", action="store_true", help="Kill the signed JVM while workers are running.")
    worker_mode.add_argument("--controls", action="store_true", help="Test live steering and cancellation.")
    parser.add_argument("--capabilities", action="store_true",
                        help="Also run paid memory and delegation scenarios in the signed app.")
    parser.add_argument("--mcp", action="store_true", help="Also query a public documentation MCP service.")
    parser.add_argument("--public-dns", action="store_true",
                        help="Use Cloudflare 1.1.1.1 for the public MCP hostname only.")
    args = parser.parse_args()
    if (args.interrupt or args.controls) and not args.workers:
        parser.error("--interrupt and --controls require --workers")
    if args.workers and (args.git or args.runtimes or args.capabilities or args.mcp):
        parser.error("--workers selects a single scenario")
    if (args.git or args.runtimes or args.capabilities or args.mcp or args.workers) and not args.provider:
        parser.error("Paid scenarios require --real openai or --real gemini")
    if args.public_dns and not args.mcp:
        parser.error("--public-dns requires --mcp")
    identifier = "dev.local.agentprobe." + secrets.token_hex(12)
    container = Path.home() / "Library/Containers" / identifier
    require(not container.exists() and not container.is_symlink(), "unused bundle ID")
    base = ROOT / ".local/agent-tests"
    base.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=base, prefix="signed-agent.") as root:
        try:
            exercise_signed_agent(args, Path(root), identifier, container / "Data/AgentProfile")
        finally:
            dispose(container, identifier)
    print("Signed restart and grant release passed.")


if __name__ == "__main__":
    main()
