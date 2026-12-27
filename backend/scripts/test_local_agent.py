#!/usr/bin/env python3
"""Packaged local acceptance in isolated profiles. Only --provider calls paid models."""

from __future__ import annotations

import argparse
from contextlib import closing
from functools import partial
import json
import os
from pathlib import Path
import queue
import secrets
import shlex
import signal
import sqlite3
import subprocess
import tempfile
import threading
import time
import uuid

from local_inference import ModelRelay, with_account_model, model_columns, offline_model

ROOT = Path(__file__).resolve().parents[1]
TARGET = ROOT / "agent-local" / "target"
LAUNCHER = TARGET / "donts-agent.app/Contents/MacOS/donts-agent"
PROVIDERS = {
    "openai": ("OPENAI_API_KEY", "gpt-6.2-sol"),
    "gemini": ("GEMINI_API_KEY", "gemini-4-hydrogen"),
}


def require(value, check):
    if not value:
        raise RuntimeError("Local acceptance failed at " + check)


def model_key(provider):
    name = PROVIDERS[provider][0]
    if os.environ.get(name):
        return os.environ[name]
    source = ROOT / "agent-model.env"
    if source.is_file() and not source.is_symlink():
        for line in source.read_text(encoding="utf-8").splitlines():
            if line.strip().removeprefix("export ").startswith(name + "="):
                parts = shlex.split(line, comments=True)
                key = parts[-1].partition("=")[2]
                if key:
                    return key
    raise RuntimeError("Provide " + name + " in the process environment or backend/agent-model.env")


def account_database(profile):
    db = profile / "agent.db"
    require(profile.is_dir() and not profile.is_symlink() and profile.stat().st_mode & 0o077 == 0
            and db.is_file() and not db.is_symlink() and db.stat().st_uid == os.getuid(),
            "private local account")
    with db.open("rb") as opened:
        require(opened.read(16) == b"SQLite format 3\0", "SQLite account database")
    return db


def check_profile(profile, credential):
    # Inspect the original bytes before another process can checkpoint a crash WAL.
    # Neither diagnostics nor assertions include the secret or the captured data.
    account_database(profile)
    for path in profile.rglob("*"):
        require(not path.is_symlink(), "private account file")
        if not path.is_file():
            continue
        with path.open("rb") as content:
            previous = b""
            while block := content.read(65536):
                data = previous + block
                require(credential not in data, "private storage confidentiality")
                previous = data[-len(credential):]


class LocalAgent:
    def __init__(self, args, data, key, *, launcher=None):
        self.counter = 0
        self.private = [key.encode()]
        if hasattr(args, "model_service"):
            self.private.append(args.model_service[1].encode())
        self.writer = threading.Lock()
        self.relay = ModelRelay(args, self.write)
        self.lines = queue.Queue()
        self.data = data
        self.interrupted = False
        self.process = subprocess.Popen(
            (launcher or [LAUNCHER]) + ["--data-dir", str(data)],
            stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, start_new_session=True,
            env={k: os.environ[k] for k in ("HOME", "TMPDIR", "LANG", "PATH", "USER") if k in os.environ})
        self.reader = threading.Thread(target=self.read, daemon=True)
        self.reader.start()

    def read(self):
        try:
            for line in self.process.stdout:
                if any(secret in line for secret in self.private):
                    break
                event = json.loads(line)
                if not self.relay.consume(event):
                    self.lines.put(event)
        finally:
            self.lines.put(None)

    def __enter__(self):
        return self

    def interrupt(self):
        # The supervisor and helper share only this test launcher's private process group.
        require(self.process.poll() is None and os.getpgid(self.process.pid) == self.process.pid,
                "isolated local process group")
        os.killpg(self.process.pid, signal.SIGKILL)
        self.interrupted = True

    def __exit__(self, *exc):
        self.relay.close()
        self.process.stdin.close()
        try:
            self.process.wait(timeout=30)
        except subprocess.TimeoutExpired:
            self.process.kill()
            self.process.wait()
            raise RuntimeError("Local helper did not exit on EOF") from None
        diagnostic = self.process.stderr.read()
        self.reader.join(timeout=2)
        for secret in self.private:
            require(secret not in diagnostic, "stderr confidentiality")
            check_profile(self.data, secret)
        require(self.process.returncode == (-signal.SIGKILL if self.interrupted else 0), "agent exit")

    def frame(self):
        try:
            line = self.lines.get(timeout=200)
        except queue.Empty:
            raise RuntimeError("Local helper timed out") from None
        require(line is not None, "protocol transport and confidentiality")
        return line

    def write(self, packet):
        data = (json.dumps(packet, ensure_ascii=False) + "\n").encode()
        require(all(secret not in data for secret in self.private), "IPC input confidentiality")
        with self.writer:
            self.process.stdin.write(data)
            self.process.stdin.flush()

    def request(self, method, **params):
        self.counter += 1
        packet = {"id": str(self.counter), "method": method, "params": params}
        self.write(packet)
        return packet["id"]

    def call(self, method, **params):
        request = self.request(method, **params)
        result = self.frame()
        require(result.get("id") == request, method + " response order")
        require("result" in result, method + " / " + result.get("error", {}).get("code", "unexpected"))
        return result["result"]

    def run(self, params, approval=None):
        started = time.monotonic()
        task = self.call("send", **params)["taskId"]
        first = None
        actions = []
        decisions = set()
        child_events = {}
        content = ""
        approved = []
        approvals = approval if isinstance(approval, tuple) else ((approval,) if approval else ())
        while True:
            frame = self.frame()
            if "id" in frame:
                require(frame["id"] in decisions and "result" in frame, "decision receipt")
                decisions.remove(frame["id"])
                continue
            require(frame.get("taskId") == task and frame["operationId"] == params["operationId"]
                    and frame["conversationId"] == params["conversationId"], "event routing")
            kind = frame["event"]
            if kind == "activity":
                actions.append(frame["action"])
            elif kind == "child":
                child = frame["child"]
                require(child["status"] in ("running", "cancelled", "succeeded", "failed"),
                        "child status")
                child_events[child["childId"]] = child
            elif kind in ("delta", "reset"):
                if first is None:
                    first = time.monotonic()
                content = ("" if kind == "reset" else content) + frame["text"]
            elif kind == "approval":
                # Never approve arbitrary model output, even in an empty temporary directory.
                ok = len(approved) < len(approvals) and approvals[len(approved)](frame)
                decisions.add(self.request("decide", conversationId=params["conversationId"],
                                           taskId=task, operationId=frame["operationId"],
                                           approvalId=frame["approvalId"], approved=ok))
                require(ok, "unexpected proposed operation")
                approved.append(frame["tool"])
            elif kind == "done":
                if frame["status"] != "completed":
                    print(json.dumps({k: frame.get(k) for k in ("status", "code", "requests", "settled")}
                                     | {"approvals": len(approved)}), flush=True)
                    raise RuntimeError("Local acceptance failed at terminal " + frame.get("code", "failure"))
                break
            else:
                raise RuntimeError("Unrecognized event")
        terminal = frame
        while decisions:
            response = self.frame()
            require(response["id"] in decisions and "result" in response, "late decision response")
            decisions.remove(response["id"])
        require(len(approved) == len(approvals), "explicit approval")
        require(first is not None and content, "streamed model answer")
        state = self.call("get", conversationId=params["conversationId"])
        last = state["messages"][-1]
        require(last["text"] == content and state["status"] == "idle", "stream and durable history")
        if not (last["requests"] == last["settled"] > 0 and last["usage"]["inputTokens"] > 0
                and last["usage"]["outputTokens"] > 0):
            print(json.dumps({k: last[k] for k in ("requests", "settled", "usage")}
                             | {"approvals": len(approved)}), flush=True)
            raise RuntimeError("Local acceptance failed at provider usage")
        require(all(last.get(k) == terminal.get(k) for k in
                    ("steps", "effects", "children", "usage", "requests", "settled", "commandMode")), "durable receipts")
        if child_events:
            require(child_events == {child["childId"]: child for child in last["children"]},
                    "terminal child events and persisted records")
        if approved:
            require([effect["tool"] for effect in last["effects"]] == approved
                    and all(effect.get("status") == "success" for effect in last["effects"]),
                    "persisted effect receipts")
        require(all(last["model"][k] == params["model"][k] for k in ("profileId", "version", "modelName")),
                "matching model and receipt")
        print(json.dumps({"protocol": params["model"]["apiStyle"], "model": params["model"]["modelName"], "access": params["access"],
                          "actions": list(dict.fromkeys(actions)), "approved": approved,
                          "requests": last["requests"], "usage": last["usage"],
                          "firstMs": round((first - started) * 1000),
                          "totalMs": round((time.monotonic() - started) * 1000)}), flush=True)
        successful = [s["tool"] for s in last.get("steps", []) if s["status"] == "completed"]
        return task, content, successful


def seed_breakpoints(profile, project, identity):
    """The real helper owns schema creation. Insert only business records in a closed test account."""
    uri = account_database(profile).resolve().as_uri() + "?mode=rw"
    now = int(time.time() * 1000)
    with closing(sqlite3.connect(uri, uri=True)) as db, db:
        db.execute("PRAGMA foreign_keys=ON")
        require(not db.execute("SELECT 1 FROM conversations LIMIT 1").fetchone(), "unused test account")

        def admit(label, *, status="running", shell=False):
            cid, task, operation = (str(uuid.uuid4()) for _ in range(3))
            db.execute("""INSERT INTO conversations
                        (id,title,workspace,workspace_identity,updated_at,revision) VALUES (?,?,?,?,?,1)""",
                       (cid, label, str(project), identity, now))
            db.execute("""INSERT INTO tasks
                        (conversation_id,task_id,user_text,api_style,model,model_profile_id,model_version,model_options,model_effective_efforts,
                         access,command_mode,deadline_millis)
                        VALUES (?,?,?,?,?,?,?,?,?,?,?,?)""",
                       (cid, task, label, *model_columns(offline_model()), "execute" if shell else "read", "shell" if shell else None, now - 1 if status == "awaiting_approval" else now + 300000))
            db.execute("""INSERT INTO turns (conversation_id,task_id,operation_id,ordinal,status,requests)
                        VALUES (?,?,?,1,?,1)""", (cid, task, operation, status))
            return dict(conversationId=cid, taskId=task, operationId=operation)

        pending = admit("approval", status="awaiting_approval", shell=True)
        uncertain = admit("unconfirmed result", shell=True)
        parked = admit("cancel without a model")
        for turn, ordinal, state, git, runtime, code, reason in (
            (pending, 1, "FAILED", None, None, 7, "command_failed"),
            (pending, 2, "APPLIED", 1, None, 0, None),
            (pending, 3, "PENDING", None, "java", None, None),
            (uncertain, 1, "EXECUTING", None, None, None, None),
        ):
            db.execute("""INSERT INTO effects
                        (conversation_id,operation_id,id,ordinal,tool,path,digest,state,call_id,
                         git_read,runtime,exit_code,command_code)
                        VALUES (?,?,?,?,'execute','.',?,?,?,?,?,?,?)""",
                       (turn["conversationId"], turn["operationId"], str(uuid.uuid4()), ordinal,
                        secrets.token_hex(32), state, str(uuid.uuid4()), git, runtime, code, reason))
    return pending, uncertain, parked


def offline_recovery(start, project, *, cold_start=None):
    """Verify the same packaged JVM before embedding and inside the signed sandbox."""
    reopen = cold_start or start
    with start() as app:
        require(app.call("hello") == {"version": 6} and not app.call("list")["conversations"], "fresh IPC account")
        profile = app.data
        identity = app.call("capabilities", workspace=str(project))["workspaceIdentity"]
        before = app.call("memory", action="list")
        require(not before["enabled"] and not before["items"], "fresh memory settings")
        enabled = app.call("memory", action="settings", revision=before["revision"], enabled=True)
        require(enabled["enabled"], "memory settings receipt")

    pending, uncertain, parked = seed_breakpoints(profile, project, identity)

    def history(app, ref):
        view = app.call("get", conversationId=ref["conversationId"])
        last = view["messages"][-1]
        require(view["workspaceIdentity"] == identity and last["taskId"] == ref["taskId"]
                and last["operationId"] == ref["operationId"], "original task and operation")
        return view

    with reopen() as app:
        require(app.call("memory", action="list") == enabled, "cold memory settings")
        recovered = history(app, pending)
        failed, git, expired = recovered["messages"][-1]["effects"]
        require(recovered["status"] == "interrupted" and not recovered.get("resumable")
                and failed["command"]["exitCode"] == 7 and failed["command"]["code"] == "command_failed"
                and not failed.get("gitRead") and git["gitRead"] and git["command"]["exitCode"] == 0
                and expired["state"] == "expired" and expired["runtime"] == "java" and not expired.get("gitRead"),
                "command receipts, single-use grant and expired approval")
        stale = app.request("decide", **pending, approvalId=expired["id"], approved=False)
        result = app.frame()
        require(result.get("id") == stale and result.get("error", {}).get("code") == "approval_expired",
                "old approval cannot be reused")
        unknown = history(app, uncertain)
        last = unknown["messages"][-1]
        require(unknown["status"] == "unknown" and not unknown.get("resumable")
                and last["code"] == "outcome_unknown" and last["effects"][0]["state"] == "unknown",
                "approved command without a receipt never replays")
        suspended = app.call("get", conversationId=parked["conversationId"])
        require(suspended.get("resumable") and suspended["operationId"] == parked["operationId"],
                "recover original operation")
        stop = app.request("cancel", **parked)
        done, ack = app.frame(), app.frame()
        require(done.get("event") == "done" and done["status"] == "cancelled"
                and all(done.get(field) == value for field, value in parked.items())
                and done["requests"] == 1 and done["settled"] == 0, "stop before reauthorization")
        require(ack.get("id") == stop and ack.get("result", {}).get("taskIds") == [], "stop receipt")
        state = profile / (parked["conversationId"] + ".durable")
        require((state / "durable.db").stat().st_size > 0, "bundled Durable backend")

    with reopen() as app:
        saved = history(app, parked)
        require(not saved.get("resumable") and saved["messages"][-1]["status"] == "cancelled",
                "persisted stop and no retries")
        app.call("delete", conversationId=parked["conversationId"])
        require(not state.exists() and history(app, pending) == recovered and history(app, uncertain) == unknown,
                "other conversations survive deletion unchanged")
        for ref in (pending, uncertain):
            app.call("delete", conversationId=ref["conversationId"])
        require(not app.call("list")["conversations"] and app.call("memory", action="list") == enabled,
                "account settings survive conversation deletion")
        app.call("memory", action="settings", revision=enabled["revision"], enabled=False)
    print("Offline SQLite approvals, independent memory, cold restart and cancellation passed.", flush=True)


def exercise_provider(args, provider):
    key = model_key(provider)
    with tempfile.TemporaryDirectory(prefix="local-acceptance-") as temp:
        data = Path(temp) / "profile"
        project = Path(temp) / "project"
        project.mkdir()
        source = project / (uuid.uuid4().hex[:10] + ".txt")
        token = "RIVER-" + uuid.uuid4().hex[:12]
        source.write_text("project code = " + token + "\n", encoding="utf-8")
        cid = str(uuid.uuid4())

        def turn(text, access="read"):
            return dict(conversationId=cid, operationId=str(uuid.uuid4()), model=args.account_model,
                        text=text, workspace=str(project), workspaceIdentity=identity,
                        access=access, **({"commandMode": capabilities["commandMode"]}
                                          if access == "execute" else {}))

        with LocalAgent(args, data, key) as app:
            require(app.call("hello")["version"] == 6 and not app.call("list")["conversations"], "empty profile")
            capabilities = app.call("capabilities", workspace=str(project))
            identity = capabilities["workspaceIdentity"]
            params = turn("请先用 list_files 列出根目录（path 为 .），再用 read_file 读取唯一的 txt 文件。仅回答其中的项目代号。")
            task, answer, actions = app.run(params)
            require(token in answer and all(any(a.endswith(t) for a in actions)
                                          for t in ("list_files", "read_file")), "workspace evidence")
        with LocalAgent(args, data, key) as app:
            require(app.call("list")["conversations"][0]["id"] == cid, "restart")
            require(app.call("send", **params)["taskId"] == task, "first send recovery")
            restored = app.call("get", conversationId=cid)
            require(len(restored["messages"]) == 2 and restored["workspaceIdentity"] == identity,
                    "no duplicate or workspace replacement")
            _, answer, actions = app.run(turn("不要调用工具。只重复上一轮你回答的项目代号。"))
            require(token in answer and "read_file" not in actions, "restored history")
            if args.edits:
                target = project / "answer.txt"
                _, _, _ = app.run(turn("使用 write_file 新建 answer.txt。内容严格为 BLUE，无换行。完成后简短回复。", "edit"),
                                  lambda e: e["tool"] == "write_file" and e["path"] == target.name
                                  and e["preview"].split("\n", 1)[-1] == "BLUE")
                require(target.read_bytes() == b"BLUE", "new file bytes")
                app.run(turn("先 read_file 读 answer.txt，再用 edit_file 把 BLUE 精确替换成 GREEN，不增加换行。", "edit"),
                        lambda e: e["tool"] == "edit_file" and e["path"] == target.name
                        and e["preview"].endswith("\n- BLUE\n+ GREEN"))
                require(target.read_bytes() == b"GREEN", "edited bytes")
            if args.shell:
                require(capabilities.get("commandMode") == "shell", "standalone shell isolation")
                (project / "check.txt").write_text("PINE\n", encoding="utf-8")
                _, answer, _ = app.run(turn("用 execute 执行精确命令 cat check.txt，只返回终端输出。禁止用别的工具。", "execute"),
                                       lambda e: e["tool"] == "execute" and e["path"] == "."
                                       and e.get("commandMode") == "shell"
                                       and e["preview"].split("\n\n", 1)[-1] == "cat check.txt")
                require("PINE" in answer, "shell output")
            if args.features:
                # A fresh conversation has to find the measurements in the project.
                cid = str(uuid.uuid4())
                first, second = (uuid.uuid4().int % 40 + offset for offset in (10, 60))
                survey = project / (uuid.uuid4().hex[:10] + ".md")
                survey.write_text(f"样本分组 甲组={first}人 乙组={second}人。\n", encoding="utf-8")
                query = ("先用 search_files 在本项目搜索“样本分组”获取实际人数。"
                         "用 load_skill 读取 interactive-visual，再调用 tool_search 查找 show_interactive。"
                         "必须调用 show_interactive 做交互数值对比。选项分别是甲组和乙组，"
                         "每个选项只放一条标为“人数”的柱，单位为人。最后用一句话说明比较结果。")
                _, answer, completed = app.run(turn(query))
                tools = {"search_files", "load_skill", "tool_search", "show_interactive"}
                require(tools.issubset(completed), "search, skill, tool discovery and answer receipts")
                _, marker, encoded = answer.rpartition("```dontsapp-interactive\n")
                require(marker and encoded.endswith("\n```"), "verified interactive section")
                try:
                    chart = json.loads(encoded[:-4])
                    counts = [o["bars"][0]["value"] for o in chart["options"]]
                except (ValueError, KeyError, IndexError, TypeError):
                    raise RuntimeError("Invalid interactive answer") from None
                require(sorted(counts) == [first, second], "grounded counts")
                require(len(app.call("list")["conversations"]) == 2, "separate conversations")
        print(provider + " local acceptance passed", flush=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--provider", choices=list(PROVIDERS))
    mode.add_argument("--verify-bundle", type=Path, metavar="LAUNCHER",
                      help="Run approval, receipt and restart checks offline before signing the app.")
    parser.add_argument("--model")
    parser.add_argument("--flutter", action="store_true",
                        help="Use the Flutter controller, actual client transport and packaged helper")
    parser.add_argument("--edits", action="store_true")
    parser.add_argument("--shell", action="store_true")
    parser.add_argument("--features", action="store_true",
                        help="Exercise project search, built-in skills and an interactive answer")
    options = parser.parse_args()
    if options.flutter:
        if not options.provider or options.edits or options.shell or options.features:
            parser.error("--flutter requires --provider and runs its own project scenario")
        from local_inference import exercise_flutter
        with_account_model(options, lambda: exercise_flutter(options, ROOT.parent, LAUNCHER))
        return
    if options.verify_bundle is not None:
        if options.model or options.edits or options.shell or options.features:
            parser.error("Model options require --provider")
        with tempfile.TemporaryDirectory(prefix="local-bundle-") as temp:
            project = Path(temp).resolve() / "project"
            project.mkdir()
            profile = project.parent / "account"
            offline_recovery(partial(LocalAgent, options, profile, secrets.token_hex(20),
                                     launcher=[options.verify_bundle]), project)
        return
    with_account_model(options, lambda: exercise_provider(options, options.provider))


if __name__ == "__main__":
    main()
