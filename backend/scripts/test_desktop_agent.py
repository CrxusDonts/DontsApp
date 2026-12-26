#!/usr/bin/env python3
"""Opt-in desktop acceptance. Uses paid model calls and an isolated synthetic project."""

from __future__ import annotations

import argparse
import json
import os
from pathlib import Path
import queue
import shlex
import subprocess
import tempfile
import threading
import time
import uuid

ROOT = Path(__file__).resolve().parents[1]
TARGET = ROOT / "agent-desktop" / "target"
PROVIDERS = {
    "openai": ("OPENAI_API_KEY", "gpt-6.2-sol"),
    "gemini": ("GEMINI_API_KEY", "gemini-4-hydrogen"),
}


def require(value, check):
    if not value:
        raise RuntimeError("Desktop acceptance failed at " + check)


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


def command(args):
    if args.mode == "native":
        return [str(args.binary)]
    java = Path(os.getenv("GRAALVM_HOME", os.getenv("JAVA_HOME", "/usr"))) / "bin" / "java"
    cp = str(TARGET / "classes") + os.pathsep + (TARGET / "runtime-classpath").read_text().strip()
    flags = []
    if args.mode == "trace":
        metadata = TARGET / "agent-metadata"
        metadata.mkdir(exist_ok=True)
        flags = ["-agentlib:native-image-agent=config-merge-dir=" + str(metadata)]
    return [str(java), "--enable-native-access=ALL-UNNAMED", *flags, "-cp", cp,
            "com.donts.backend.desktop.DesktopMain"]


class Desktop:
    def __init__(self, args, data, key, *, launcher=None):
        self.counter = 0
        self.key = key.encode()
        self.lines = queue.Queue()
        self.data = data
        self.process = subprocess.Popen(
            (launcher or command(args)) + ["--data-dir", str(data)],
            stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
            env={k: os.environ[k] for k in ("HOME", "TMPDIR", "LANG", "PATH", "USER") if k in os.environ})
        self.reader = threading.Thread(target=self.read, daemon=True)
        self.reader.start()

    def read(self):
        for line in self.process.stdout:
            self.lines.put(line)
        self.lines.put(None)

    def __enter__(self):
        return self

    def __exit__(self, *exc):
        self.process.stdin.close()
        try:
            self.process.wait(timeout=30)
        except subprocess.TimeoutExpired:
            self.process.kill()
            self.process.wait()
            raise RuntimeError("Desktop helper did not exit on EOF") from None
        diagnostic = self.process.stderr.read()
        self.reader.join(timeout=2)
        require(self.key not in diagnostic, "stderr confidentiality")
        for file in self.data.iterdir():
            if file.is_file():
                require(self.key not in file.read_bytes(), "private storage confidentiality")
        require(self.process.returncode == 0, "graceful exit")

    def frame(self):
        try:
            line = self.lines.get(timeout=200)
        except queue.Empty:
            raise RuntimeError("Desktop helper timed out") from None
        require(line is not None and self.key not in line, "protocol transport and confidentiality")
        try:
            return json.loads(line)
        except ValueError:
            raise RuntimeError("Unexpected protocol frame") from None

    def request(self, method, **params):
        self.counter += 1
        packet = {"id": str(self.counter), "method": method, "params": params}
        self.process.stdin.write((json.dumps(packet, ensure_ascii=False) + "\n").encode())
        self.process.stdin.flush()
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
                                           approvalId=frame["approvalId"], approved=ok))
                require(ok, "unexpected proposed operation")
                approved.append(frame["tool"])
            elif kind == "done":
                require(frame["status"] == "completed", "terminal " + frame.get("code", "failure"))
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
        require(last["requests"] == last["settled"] > 0 and last["usage"]["inputTokens"] > 0
                and last["usage"]["outputTokens"] > 0, "provider usage")
        require(all(last.get(k) == terminal.get(k) for k in
                    ("steps", "effects", "children", "usage", "requests", "settled", "commandMode")), "durable receipts")
        if child_events:
            require(child_events == {child["childId"]: child for child in last["children"]},
                    "terminal child events and persisted records")
        if approved:
            require([effect["tool"] for effect in last["effects"]] == approved
                    and all(effect.get("status") == "success" for effect in last["effects"]),
                    "persisted effect receipts")
        require(last.get("provider") == params["provider"] and last.get("model") == params["model"],
                "matching model and receipt")
        print(json.dumps({"provider": params["provider"], "model": params["model"], "access": params["access"],
                          "actions": list(dict.fromkeys(actions)), "approved": approved,
                          "requests": last["requests"], "usage": last["usage"],
                          "firstMs": round((first - started) * 1000),
                          "totalMs": round((time.monotonic() - started) * 1000)}), flush=True)
        successful = [s["tool"] for s in last.get("steps", []) if s["status"] == "completed"]
        return task, content, successful


def exercise_provider(args, provider):
    key = model_key(provider)
    name = args.model or PROVIDERS[provider][1]
    with tempfile.TemporaryDirectory(prefix="desktop-acceptance-") as temp:
        data = Path(temp) / "profile"
        project = Path(temp) / "project"
        project.mkdir()
        source = project / (uuid.uuid4().hex[:10] + ".txt")
        token = "RIVER-" + uuid.uuid4().hex[:12]
        source.write_text("project code = " + token + "\n", encoding="utf-8")
        cid = str(uuid.uuid4())

        def turn(text, access="read"):
            return dict(conversationId=cid, operationId=str(uuid.uuid4()), provider=provider,
                        model=name, apiKey=key, text=text, workspace=str(project), workspaceIdentity=identity,
                        access=access, **({"commandMode": capabilities["commandMode"]}
                                          if access == "execute" else {}))

        with Desktop(args, data, key) as app:
            require(app.call("hello")["version"] == 2 and not app.call("list")["conversations"], "empty profile")
            capabilities = app.call("capabilities", workspace=str(project))
            identity = capabilities["workspaceIdentity"]
            params = turn("请先用 list_files 列出根目录（path 为 .），再用 read_file 读取唯一的 txt 文件。仅回答其中的项目代号。")
            task, answer, actions = app.run(params)
            require(token in answer and all(any(a.endswith(t) for a in actions)
                                          for t in ("list_files", "read_file")), "workspace evidence")
        with Desktop(args, data, key) as app:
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
        print(provider + " " + args.mode + " acceptance passed", flush=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--mode", choices=["jvm", "native", "trace"], required=True)
    parser.add_argument("--provider", choices=list(PROVIDERS), required=True)
    parser.add_argument("--binary", type=Path, default=TARGET / "donts-agent")
    parser.add_argument("--model")
    parser.add_argument("--edits", action="store_true")
    parser.add_argument("--shell", action="store_true")
    parser.add_argument("--features", action="store_true",
                        help="Exercise project search, built-in skills and an interactive answer")
    options = parser.parse_args()
    exercise_provider(options, options.provider)


if __name__ == "__main__":
    main()
