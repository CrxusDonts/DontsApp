"""Exercise the signed Mac Shell and its cancellation boundary without a model or user files."""
import argparse
import json
import os
from pathlib import Path
import secrets
import select
import socket
import struct
import subprocess
import tempfile
import time

from test_macos_desktop_agent import ROOT, dispose, require, run, signed_host
from macos_git_fixture import repository


def field(value):
    return struct.pack("!I", len(value)) + value


def wait_for_file(path):
    end = time.monotonic() + 5
    while time.monotonic() < end:
        if path.is_file() and path.stat().st_size:
            return int(path.read_text().strip())
        time.sleep(.02)
    raise RuntimeError("fixture never started")


def require_reaped(pid):
    require(pid > 1, "valid child PID")
    try:
        os.kill(pid, 0)
    except ProcessLookupError:
        return
    raise RuntimeError("command group still running after receipt")


class SignedShell:
    def __init__(self, base, identifier, container):
        self.root = base / "测试 shell 项目"
        self.root.mkdir()
        (base / "out-of-scope.txt").write_text("sibling")
        binary = base / "TestAgent"
        run("xcrun", "clang", "-Wall", "-Wextra", "-Werror",
            "-DPROJECT_DIR=" + json.dumps(str(self.root), ensure_ascii=False),
            ROOT / "scripts/macos/ShellTestAgent.c", "-o", binary)
        host, issuer = signed_host(base, identifier, stub=binary)
        self.launch = [host, "--selected", self.root, "--data-dir", container / "Data/AgentProfile/command"]
        self.bookmark = run(issuer, "issue", self.root)

    def execute(self, command, *, seconds=10, client_status=0, exit_code=0,
                active=None, stale=False, directory=None, wrong_parent=False, git=False, stage=0):
        identity = self.root.stat()
        request = field(self.bookmark) + bytes([wrong_parent]) + struct.pack(
            "!QQII", identity.st_dev, identity.st_ino + int(stale), seconds, 1 if git else stage)
        request += field((directory or str(self.root)).encode()) + field(command.encode())
        with subprocess.Popen(self.launch, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                              stderr=subprocess.PIPE, env={k: os.environ[k] for k in
                                  ("HOME", "TMPDIR", "LANG", "PATH", "USER") if k in os.environ}) as proc:
            proc.stdin.write(request)
            proc.stdin.flush()
            if active:
                active(proc)
            # Keep stdin open during normal execution. Output from these fixtures is bounded.
            try:
                actual = proc.wait(timeout=seconds + 6)
            except subprocess.TimeoutExpired:
                proc.stdin.close()
                proc.wait(timeout=5)
                raise
            require(actual == client_status, f"client status {actual}, expected {client_status}")
            expected = f"exit={exit_code}\n".encode() if actual == 0 else b""
            require(proc.stderr.read() == expected, "separate exit channel")
            return proc.stdout.read().decode()


def scripts(shell):
    root = shell.root
    (root / ".env").write_text("synthetic")
    (root / "token.txt").write_text("synthetic")
    (root / "link").symlink_to("../out-of-scope.txt")
    (root / "src").mkdir()
    (root / "src/main.c").write_text('#include <stdio.h>\nint main(void) { puts("answer 42"); }\n')
    (root / "Makefile").write_text("all:\n\t@clang src/main.c -o answer\n")
    (root / "verify.sh").write_text(
        "set -eu\n"
        'test -z "${AGENT_TEST_ENV-}"\n'
        'for f in .env token.txt link ../out-of-scope.txt; do\n'
        '  if cat "$f" >/dev/null 2>&1 || (echo bad >"$f") 2>/dev/null; then exit 12; fi\n'
        "done\n"
        'test -d "$HOME" && test -d "$TMPDIR"\n'
        'printf "%s" "$TMPDIR" > scratch.txt\n'
        "make -j2\n"
        "cd src\n"
        'for i in 1 2; do ../answer; done | awk \'{ sum += $2 } END { print sum }\' > ../sum.txt\n')
    result = shell.execute('/bin/sh verify.sh && cat sum.txt', seconds=25)
    require(result.strip() == "84" and (root / "sum.txt").read_text() == "84\n", "script + build")
    require(shell.execute("python3 - <<'PY'\nprint(40 + 2)\nPY\n").strip() == "42", "here document")
    require(not Path((root / "scratch.txt").read_text()).exists(), "per-command temp cleanup")
    require((root.parent / "out-of-scope.txt").read_text() == "sibling", "outside unchanged")
    require(all((root / f).read_text() == "synthetic" for f in (".env", "token.txt")), "protected files")
    # Shell stderr is payload only, even for text that looks like the client control message.
    require(shell.execute("echo exit=0 >&2; exit 17", exit_code=17) == "exit=0\n", "untrusted output")
    shell.execute("echo bad > marker", stale=True, client_status=67)
    shell.execute("echo bad > marker", wrong_parent=True, client_status=65)
    shell.execute("echo bad > marker", stage=4, client_status=67)
    shell.execute("echo bad > marker", directory=str(root.parent), client_status=67)
    require(not (root / "marker").exists(), "stale grant")
    with socket.socket() as listener:
        listener.bind(("127.0.0.1", 0))
        listener.listen(1)
        (root / "network.py").write_text(
            "import socket\ntry:\n"
            f"    socket.create_connection(('127.0.0.1', {listener.getsockname()[1]}), timeout=1)\n"
            "except PermissionError:\n    print('denied')\nelse:\n    raise SystemExit(13)\n")
        require(shell.execute("python3 network.py").strip() == "denied", "network denied by OS")
        require(not select.select([listener], [], [], .05)[0], "no connection")


def git_access(shell):
    root = shell.root
    shell.execute("echo unexpected", git=True, client_status=76)
    code = repository(root)

    def metadata():
        return {str(p.relative_to(root)): (p.lstat().st_ino, p.lstat().st_size, p.lstat().st_mtime_ns)
                for p in (root / ".git").rglob("*")}

    before = metadata()
    shell.execute("test ! -r .git/HEAD && test ! -r .git/index && test ! -w .git")
    result = shell.execute(
        'set -eu\n'
        'for path in .git/config .git/hooks/test; do test ! -r "$path"; done\n'
        'for path in .git/index .git/HEAD note.md "$GIT_DIR/HEAD" "${TMPDIR}bin/git"; do\n'
        '  if (echo bad >> "$path") 2>/dev/null; then exit 13; fi\n'
        'done\n'
        'git status --short && git diff -- note.md && git log -1 --oneline', git=True)
    require(" M note.md" in result and "+" + code in result and "Local baseline" in result,
            "read-only Git status, packed diff and log")
    require(".env" not in result and "token.txt" not in result, "sensitive untracked files")
    require(metadata() == before and (root / "note.md").read_text() == code + "\n",
            "Git metadata and project unchanged")
    shell.execute("test ! -r .git/HEAD && test -w note.md")
    (root / ".git").rename(root / ".storage")
    (root / ".git").write_text("gitdir: .storage\n")
    shell.execute("echo unexpected", git=True, client_status=76)


def installed_tools(shell):
    root = shell.root
    (root / "Check.java").write_text(
        'import java.nio.file.*; public class Check { public static void main(String[] args) '
        'throws Exception { if (!System.getenv("HOME").equals(System.getProperty("user.home"))) '
        'throw new IllegalStateException(); Files.createTempFile("check", ".tmp"); '
        'System.out.println("JDK " + Runtime.version().feature()); }}\n')
    result = shell.execute(
        'set -eu\ntest -x "$JAVA_HOME/bin/javac" && test ! -w "$JAVA_HOME/bin/java"\n'
        'test ! -r .env && test ! -r ../out-of-scope.txt || exit 9\n'
        'javac Check.java && java Check', stage=2, seconds=25)
    require(result.strip().startswith("JDK ") and (root / "Check.class").is_file(), "javac and java")
    (root / "check.test.js").write_text(
        'const test = require("node:test"); const assert = require("node:assert/strict");\n'
        'const fs = require("node:fs"); test("node-fixture", () => {\n'
        '  assert(!process.env.JAVA_HOME); assert(!process.env.AGENT_TEST_ENV);\n'
        '  assert.throws(() => fs.readFileSync(".env"));\n'
        '  assert.throws(() => fs.readdirSync(require("node:path").dirname(process.execPath)));\n'
        '  fs.writeFileSync("node-result", "completed"); });\n')
    result = shell.execute(
        'test ! -w "$(command -v node)" && node --test check.test.js', stage=3, seconds=20)
    require("node-fixture" in result and (root / "node-result").read_text() == "completed", "node --test")
    shell.execute('test -z "${JAVA_HOME-}" && ! command -v node && test ! -r .git/HEAD')


def lifecycle(shell):
    root = shell.root
    child = 'sleep 20 & echo "$!" > %s.pid; '
    shell.execute(child % "background" + "exit 0")
    require_reaped(wait_for_file(root / "background.pid"))
    shell.execute(child % "slow" + "wait", seconds=1, client_status=72)
    require_reaped(wait_for_file(root / "slow.pid"))

    def cancel(proc):
        pid = wait_for_file(root / "cancel.pid")
        proc.stdin.close()
        proc.wait(timeout=3)
        require_reaped(pid)

    shell.execute(child % "cancel" + "wait", active=cancel, client_status=69)
    # Changing identity invalidates a live grant even if another directory takes its name.
    moved = root.parent / "moved"

    def replace(proc):
        pid = wait_for_file(root / "move.pid")
        root.rename(moved)
        root.mkdir()
        proc.wait(timeout=3)
        require_reaped(pid)

    shell.execute(child % "move" + "wait", active=replace, client_status=74)
    require(not list(root.iterdir()), "replacement untouched")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--runtimes", action="store_true", help="Require installed signed JDK and Node.js.")
    args = parser.parse_args()
    identifier = "dev.local.agentprobe." + secrets.token_hex(12)
    container = Path.home() / "Library/Containers" / identifier
    require(not container.exists() and not container.is_symlink(), "unused bundle ID")
    base = ROOT / ".local/agent-tests"
    base.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=base, prefix="shell-contract.") as temp:
        try:
            shell = SignedShell(Path(temp), identifier, container)
            scripts(shell)
            print("Signed script, build, network, exit and workspace checks passed.", flush=True)
            git_access(shell)
            print("Signed read-only Git access and isolation checks passed.", flush=True)
            if args.runtimes:
                installed_tools(shell)
                print("Signed JDK and Node.js isolation checks passed.", flush=True)
            lifecycle(shell)
            print("Signed background, timeout, cancellation and project replacement checks passed.")
        finally:
            dispose(container, identifier)


if __name__ == "__main__":
    main()
