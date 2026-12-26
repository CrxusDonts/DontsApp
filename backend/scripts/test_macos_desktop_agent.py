"""Real macOS App Sandbox + inherited GraalVM helper. Model calls require --real."""
import argparse
import os
from pathlib import Path
import plistlib
import secrets
import shutil
import struct
import subprocess
import tempfile
import uuid

from test_desktop_agent import Desktop, PROVIDERS, ROOT, TARGET, model_key, require

RUNNER = ROOT.parent / "apps/flutter_client/macos/Runner"


def run(*args):
    return subprocess.run(args, check=True, stdout=subprocess.PIPE, timeout=30,
                          env={k: os.environ[k] for k in ("HOME", "TMPDIR", "LANG", "PATH", "USER")
                               if k in os.environ}).stdout


def signed_host(temp, identifier, binary):
    bundle = temp / "AgentAcceptance.app"
    host = bundle / "Contents/MacOS/AgentHost"
    helper = bundle / "Contents/Helpers/donts-agent"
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
    shutil.copy2(binary, helper)
    for target, code_id, name in ((helper, "com.ddonts.dontsapp.flutter.agent", "AgentHelper"),
                                  (bundle, identifier, "Release")):
        entitlements = RUNNER / (name + ".entitlements")
        run("codesign", "--force", "--options", "runtime", "--timestamp=none", "--sign", "-",
            "--identifier", code_id, "--entitlements", entitlements, target)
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


def exercise_signed_agent(args, temp, identifier, profile):
    host, issuer = signed_host(temp, identifier, args.binary)
    project = temp / "project"
    project.mkdir()
    neighbor = temp / "out-of-scope.txt"
    neighbor.write_text("sibling")
    code = "PINE-" + secrets.token_hex(5)
    (project / "check.txt").write_text(f"unrelated\nselected {code}\nselected skip\n")
    bookmark = run(issuer, "issue", project)
    require(0 < len(bookmark) <= 65536, "temporary project grant")
    identity = None
    cid = str(uuid.uuid4())
    for attempt in range(3 if args.real else 2):
        paid = bool(args.real) and attempt == 1
        key = model_key(args.real) if paid else secrets.token_hex(20)
        with Desktop(args, profile, key, launcher=[host, project]) as app:
            app.process.stdin.write(struct.pack("!I", len(bookmark)) + bookmark)
            app.process.stdin.flush()
            require(app.call("hello") == {"version": 2}, "signed startup")
            cap = app.call("capabilities", workspace=str(project))
            require(cap["execute"] and cap["commandMode"] == "pipeline", "App Sandbox pipeline")
            require(cap["workspaceIdentity"] and identity in (None, cap["workspaceIdentity"]),
                    "restored authorization")
            identity = cap["workspaceIdentity"]
            if attempt == 0:
                require(not app.call("list")["conversations"], "fresh account")
                print("Signed helper and workspace probe passed.", flush=True)
            if paid:
                pipeline = "grep selected check.txt | head -n 1"
                params = dict(conversationId=cid, operationId=str(uuid.uuid4()), provider=args.real,
                              model=PROVIDERS[args.real][1], apiKey=key, workspace=str(project),
                              workspaceIdentity=identity, access="execute",
                              text=("请只用 execute 执行这条原样命令，不调用其他工具。只回复命令的实际输出。\n" + pipeline))
                _, answer, _ = app.run(params, lambda event: event["tool"] == "execute"
                                            and event["path"] == "." and "只读" in event["preview"]
                                            and event["preview"].split("\n\n", 1)[-1] == pipeline)
                require(code in answer and "skip" not in answer, "actual signed command result")
                effects = app.call("get", conversationId=cid)["messages"][-1]["effects"]
                require([(e["tool"], e["status"]) for e in effects] == [("execute", "success")],
                        "approved command receipt")
            if attempt == 2:
                state = app.call("get", conversationId=cid)
                require(code in state["messages"][-1]["text"] and state["workspaceIdentity"] == identity,
                        "signed restart")
        require(neighbor.read_text() == "sibling", "neighbor unchanged")
        require(profile.is_dir() and not profile.is_symlink() and profile.stat().st_mode & 0o077 == 0,
                "sandbox data protection")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--binary", type=Path, default=TARGET / "donts-agent")
    parser.add_argument("--real", choices=PROVIDERS)
    args = parser.parse_args()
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
