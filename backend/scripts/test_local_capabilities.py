"""Opt-in real provider acceptance. Only synthetic local projects and exact approvals."""
import argparse
from contextlib import ExitStack, closing
import json
from pathlib import Path
import secrets
import sqlite3
import tempfile
import uuid

from local_inference import model_columns, with_account_model
from test_local_agent import LocalAgent, PROVIDERS, account_database, model_key, require


def turn(args, key, text, *, project=None, identity=None, **options):
    value = dict(conversationId=str(uuid.uuid4()), operationId=str(uuid.uuid4()),
                 model=args.account_model,
                 text=text, access="read", **options)
    if project:
        value.update(workspace=str(project), workspaceIdentity=identity)
    return value


def memory(args, root, key, *, start=LocalAgent):
    project = root / "project"
    project.mkdir()
    profile = root / "account"
    code = "白桦" + str(secrets.randbelow(900000) + 100000)
    rule = "周报标题统一以" + code + "开头"
    with start(args, profile, key) as app:
        identity = app.call("capabilities", workspace=str(project))["workspaceIdentity"]
        state = app.call("memory", action="list")
        require(not state["enabled"] and not state["items"], "memory default")
        enabled = app.call("memory", action="settings", revision=state["revision"], enabled=True)
        require(enabled["enabled"], "memory opt in")
        prompt = ("请在本机长期记忆保存我对周报的偏好。先通过 tool_search 找 memory，"
                  "再调用 save，主题填周报格式，assertion 只用下面这句原话，完成后简短说明。\n" + rule)
        source = turn(args, key, prompt, project=project, identity=identity)
        _, _, tools = app.run(source,
                              lambda e: e["tool"] == "memory" and e["preview"].startswith("新增")
                              and str(project) in e["preview"] and rule in e["preview"])
        item, = app.call("memory", action="list")["items"]
        require(item["content"] == rule and item["workspace"] == str(project)
                and "tool_search" in tools, "project preference")
        # Deleting the isolated source conversation must preserve account memory.
        app.call("delete", conversationId=source["conversationId"])
    # Each turn is a brand new conversation. No prior conversation or token appears in this prompt.
    with start(args, profile, key) as app:
        require(not app.call("list")["conversations"] and app.call("memory", action="list")["items"] == [item],
                "independent memory after deleting one conversation")
        query = "只依据当前上下文中的长期偏好回答，我的周报标题应以什么开头？只回那个前缀。不知道就回未知。不要调用任何工具。"
        _, answer, _ = app.run(turn(args, key, query, project=project, identity=identity))
        require(code in answer, "project recall after restart")
        _, other, _ = app.run(turn(args, key, query))
        require(code not in other, "no recall outside project")
        changed = app.call("memory", action="correct", id=item["id"], revision=item["revision"],
                           content="周报标题统一使用日期")
        latest, = changed["items"]
        require(latest["revision"] > item["revision"], "memory correction")
        state = app.call("memory", action="forget", id=latest["id"], revision=latest["revision"])
        require(not state["items"], "forget")
    with start(args, profile, key) as app:
        require(not app.call("memory", action="list")["items"], "durable removal")


def history(args, root, key, *, start=LocalAgent):
    """Seed only conversation rows, then use the real summarizer and a fresh model session."""
    profile = root / "account"
    code = "青枫" + str(100000 + secrets.randbelow(900000))
    first = "请在本次会话记下本次项目代号为" + code + "。"
    turns = [(str(uuid.uuid4()), str(uuid.uuid4())) for _ in range(35)]
    cid = str(uuid.uuid4())
    model = args.account_model
    with start(args, profile, key) as app:
        require(not app.call("list")["conversations"], "isolated conversation")
        db_path = account_database(app.data)
    with closing(sqlite3.connect(db_path.resolve().as_uri() + "?mode=rw", uri=True)) as db, db:
        db.execute("PRAGMA foreign_keys=ON")
        db.execute("INSERT INTO conversations(id,title,updated_at,revision) VALUES (?,?,1,1)", (cid, "计划"))
        for n, (task, op) in enumerate(turns, 1):
            goal = first if n == 1 else f"请记录第 {n} 天的排期已核对。"
            db.execute("""INSERT INTO tasks
                          (conversation_id,task_id,user_text,api_style,model,model_profile_id,model_version,
                           model_options,model_effective_efforts,access,deadline_millis)
                          VALUES (?,?,?,?,?,?,?,?,?,'read',1)""", (cid, task, goal, *model_columns(model)))
            db.execute("""INSERT INTO turns
                          (conversation_id,operation_id,task_id,ordinal,status,answer)
                          VALUES (?,?,?,?,'completed','已核对。')""", (cid, op, task, n))
    compact = dict(conversationId=cid, operationId=str(uuid.uuid4()), model=model,
                   instruction="请务必逐字保留最初确定的项目代号，并简要说明已核对的排期。")
    with start(args, profile, key) as app:
        recent = app.call("get", conversationId=cid, pendingOperationId=turns[0][1], pendingText=first)
        require(len(recent["messages"]) == 60 and recent["accepted"] and code not in str(recent),
                "old fact absent from the first page")
        cursor = recent["beforeOperationId"]
        # Do not page backwards until after the summary has been consumed by a real follow-up.
        saved = app.call("compact", **compact)
        require(saved["compactedTurns"] == len(turns) and code in saved["summary"],
                "summary includes a fact from outside the visible page")
    with start(args, profile, key) as app:
        replayed = app.call("compact", **compact)
        require(replayed["summary"] == saved["summary"] and replayed["operationId"] == compact["operationId"],
                "durable compaction receipt")
        request = turn(args, key, "依据已有的会话记录，本项目的代号是什么？只回答代号，不使用工具。")
        request["conversationId"] = cid
        _, answer, _ = app.run(request)
        require(code in answer, "next real model request uses the persisted summary")
        older = app.call("history", conversationId=cid, beforeOperationId=cursor)
        rows = older["messages"] + recent["messages"]
        require(not older.get("beforeOperationId") and len(rows) == len(turns) * 2
                and [row["operationId"] for row in rows[::2]] == [op for _, op in turns],
                "stable earlier page despite a later append and restart")
        print(json.dumps(dict(model=model["modelName"], fixtureTurns=len(turns), pages=2,
                              summaryChars=saved["summaryChars"], consumed=True)), flush=True)


def delegation(args, root, key, *, start=LocalAgent, interrupt=False):
    project = root / "project"
    project.mkdir()
    profile = root / "account"
    codes = {name: secrets.token_hex(7) for name in ("first.txt", "second.txt", "third.txt")}
    for name, code in codes.items():
        (project / name).write_text("项目代号 " + code + "\n")
    target = project / "review.md"
    with ExitStack() as running:
        app = running.enter_context(start(args, profile, key))
        identity = app.call("capabilities", workspace=str(project))["workspaceIdentity"]
        query = ("请先调用一次 delegate_tasks，在一次调用中传入三个独立的 assignments。"
                 "三项任务分别让只读子 Agent 用 read_file 读取 first.txt、second.txt、third.txt，"
                 "每项只读自己的一个文件并逐字报告项目代号。主 Agent 不要亲自读取文件。"
                 "受理后先回答‘已派发’，在后台任务完成通知到达前不要保存文件。"
                 "收到三项结果后请继续原任务，用 write_file 新建一篇 review.md 核对报告，"
                 "有标题和三条项目记录，按上述顺序包含完整文件名及对应代号，各写一次。"
                 "仅提交一次写入，不操作其他文件。收到保存成功回执后回复实际保存的路径。")
        params = turn(args, key, query, project=project, identity=identity)
        params["access"] = "edit"
        task = app.call("send", **params)["taskId"]
        operation = params["operationId"]
        completed = []
        approved = None
        accepted = None
        actions = []
        children = {}
        recovered = None
        parked = None
        while len(completed) < 2 or accepted or recovered:
            if (interrupt and parked is None and len(completed) == 1 and len(children) == 3
                    and any(c["iteration"] and c["status"] == "running" for c in children.values())):
                app.interrupt()
                running.close()
                app = running.enter_context(start(args, profile, key))
                parked = app.call("get", conversationId=params["conversationId"])
                require(parked.get("resumable") and parked["status"] == "idle"
                        and len(parked["messages"]) == 2 and not target.exists(), "background on restart")
                children = {c["childId"]: c for c in parked["messages"][1]["children"]}
                require(any(c["status"] == "running" for c in children.values()), "worker interrupted")
                restored = {k: params[k] for k in ("conversationId", "model",
                                                   "workspace", "workspaceIdentity")}
                recovered = app.request("resume", **restored)
                print("Signed worker SIGKILL and reauthorization.", flush=True)
            frame = app.frame()
            if recovered and frame.get("id") == recovered:
                require(frame.get("result", {}).get("taskIds") == [task], "resume original task")
                recovered = None
                continue
            if "id" in frame:
                require(accepted and frame["id"] == accepted and "result" in frame, "approval receipt")
                accepted = None
                continue
            kind = frame["event"]
            require(frame["conversationId"] == params["conversationId"] and frame["taskId"] == task,
                    "same original task")
            if kind == "child":
                item = frame["child"]
                children[item["childId"]] = item
                continue
            if kind == "wake":
                require(len(completed) == 1 and operation == params["operationId"]
                        and frame["operationId"] != operation and frame["access"] == "edit", "single wake")
                operation = frame["operationId"]
                require(len(children) == 3 and all(c["status"] == "succeeded" for c in children.values()),
                        "all three workers ready")
            require(frame["operationId"] == operation, "operation routing")
            if kind == "activity":
                actions.append(frame["action"])
            elif kind == "approval":
                preview = frame["preview"]
                valid = (operation != params["operationId"] and approved is None and not target.exists()
                         and frame["tool"] == "write_file" and frame["path"] == target.name
                         and all(preview.count(code) == 1 for code in codes.values())
                         and all(name in preview for name in codes)
                         and [preview.index(c) for c in codes.values()] == sorted(preview.index(c) for c in codes.values()))
                approval = dict(conversationId=params["conversationId"], taskId=task, operationId=operation,
                                approvalId=frame["approvalId"], approved=valid)
                accepted = app.request("decide", **approval)
                require(valid, "only approve a complete ordered report after the wake")
                approved = approval
            elif kind == "done":
                require(frame["status"] == "completed", "terminal " + frame.get("code", "failure"))
                completed.append(frame)
        require(not interrupt or parked is not None, "actual crash while working")
        require("delegate_tasks" in actions, "parent dispatched background readers")
        if approved is None:
            # 只输出固定检查项。模型正文、随机代号、工作区路径和凭据不进入日志。
            reads = sum(any(step["tool"] == "read_file" and step["status"] == "completed"
                            for step in child.get("steps", [])) for child in children.values())
            print(json.dumps(dict(provider=args.provider, model=params["model"]["modelName"],
                                  woke=operation != params["operationId"], workers=len(children),
                                  readers=reads, modelCalls=actions.count("model"),
                                  writes=actions.count("write_file"), approvals=0,
                                  factsInAnswer=sum(code in completed[-1]["text"] for code in codes.values()),
                                  fileExists=target.exists())), flush=True)
        require(approved is not None, "continuation proposed a write for approval")
        require("read_file" not in actions, "only workers read the sources")
        require(target.is_file() and all(target.read_text().count(code) == 1 for code in codes.values()),
                "all facts in saved article")
        before = target.stat().st_mtime_ns
        saved = app.call("get", conversationId=params["conversationId"])
        require(len(saved["messages"]) == 3 and saved["status"] == "idle" and not saved["children"],
                "one user, initial answer, one continuation")
        original, latest = saved["messages"][1:]
        require(latest["waking"] and latest["taskId"] == original["taskId"] == task
                and latest["operationId"] == operation, "independent assistant continuation")
        require([(e["tool"], e["status"]) for e in latest["effects"]] == [("write_file", "success")],
                "exactly one successful persistence receipt")
        for child in original["children"]:
            require(child["status"] == "succeeded" and not child["reporting"]
                    and child["requests"] >= child["settled"] >= 2, "settled worker")
            prior = next((c for c in parked["messages"][1]["children"] if c["childId"] == child["childId"]),
                         None) if parked else None
            require(child["requests"] - child["settled"] <= (prior["requests"] - prior["settled"] if prior else 0),
                    "no invented receipts or new missing receipts")
            paths = {step["path"] for step in child["steps"]
                     if step["status"] == "completed" and step["tool"] == "read_file"}
            require(paths == {list(codes)[child["ordinal"] - 1]}, "distinct evidence")
        lost = sum(c["requests"] - c["settled"] for c in original["children"])
        require(latest["requests"] == latest["settled"] + lost >= 4 + sum(c["requests"] for c in original["children"]),
                "inclusive parent ledger")
        print(json.dumps(dict(provider=args.provider, model=params["model"]["modelName"], workers=len(children),
                              actualWrites=1, approvals=1, wakes=1, interrupted=interrupt, requests=latest["requests"],
                              settled=latest["settled"], usage=latest["usage"])), flush=True)
    with start(args, profile, key) as app:
        require(app.call("send", **params)["taskId"] == task, "replay original submission")
        receipt = app.request("decide", **approved)
        frame = app.frame()
        require(frame.get("id") == receipt and frame.get("error", {}).get("code") == "approval_expired",
                "a consumed approval cannot authorize a second write")
        require(app.call("get", conversationId=params["conversationId"]) == saved
                and target.stat().st_mtime_ns == before, "no duplicate wake or write after restart")


def controls(args, root, key, *, start=LocalAgent):
    """One real early answer, two active readers, one stop and one in-place amendment."""
    project = root / "project"
    project.mkdir()
    profile = root / "account"
    evidence = [secrets.token_hex(6) for _ in range(3)]
    for name, code in zip(("a", "b", "c"), evidence):
        (project / (name + ".txt")).write_text("来源编号 " + code + "\n")
    marker = "复核-" + secrets.token_hex(5)
    with start(args, profile, key) as app:
        identity = app.call("capabilities", workspace=str(project))["workspaceIdentity"]
        params = turn(args, key, "现在仅调用一次 delegate_tasks，一次提交三个只读 assignments，"
                      "按 a.txt、b.txt、c.txt 的顺序，每个子 Agent 用 read_file 只读自己的一个文件，"
                      "逐字报告来源编号，并按用户后续指令补充复核信息。主 Agent 不要读文件。"
                      "派出后先回答‘已派发’。完成通知到达后一次汇报所有成功项的完整来源编号和复核信息，"
                      "按原顺序逐字保留所有编号和复核码，停止的项无需复述。不要再派任务。",
                      project=project, identity=identity)
        task = app.call("send", **params)["taskId"]
        ref = dict(conversationId=params["conversationId"], taskId=task)
        request = dict(ref, operationId=str(uuid.uuid4()), content=f"请在来源编号后逐字附加复核码 {marker}。")
        pending = {}
        sent = stopped = woke = False
        replies = []
        while len(replies) < 2 or pending:
            frame = app.frame()
            if "id" in frame:
                expected = pending.pop(frame["id"])
                require(frame.get("error", {}).get("code") == expected and ("result" in frame) == (expected is None),
                        "steer and cancel receipts")
                continue
            require(frame["taskId"] == task and frame["event"] != "approval", "read-only worker group")
            if frame["event"] == "child":
                child = frame["child"]
                if child["status"] != "running":
                    continue
                if child["ordinal"] == 3 and not stopped:
                    pending[app.request("cancelChild", **ref, childId=child["childId"])] = None
                    stopped = True
                if child["ordinal"] == 1 and child["requests"] and not sent:
                    request["childId"] = child["childId"]
                    pending[app.request("steerChild", **request)] = None
                    pending[app.request("steerChild", **request)] = None
                    changed = dict(request, content="改变相同操作号的指令")
                    pending[app.request("steerChild", **changed)] = "operation_conflict"
                    sent = True
            if frame["event"] == "wake":
                require(not woke and len(replies) == 1 and sent and stopped, "one wake after initial reply")
                woke = True
            if frame["event"] == "done":
                require(frame["status"] == "completed", "successful parent")
                replies.append(frame["text"])
        saved = app.call("get", conversationId=params["conversationId"])
        children = saved["messages"][1]["children"]
        require(woke and len(saved["messages"]) == 3 and not saved["children"], "one user turn")
        require([c["status"] for c in children] == ["succeeded", "succeeded", "cancelled"],
                "one stopped reader, no replacements")
        require(children[0]["childId"] == request["childId"] and children[0]["requests"] >= 2, "same worker")
        markers = [replies[1].count(code) for code in (*evidence, marker)]
        # Prose can quote the same evidence twice. The original child id, one wake, one
        # continuation and a conflicting replay above establish command identity.
        require(markers[0] and markers[1] and not markers[2] and markers[3] and marker not in replies[0],
                f"two receipts and one amendment (answer matches for A, B, C and amendment: {markers})")
        latest = saved["messages"][-1]
        require(latest["requests"] - latest["settled"] == children[-1]["requests"] - children[-1]["settled"],
                "verified parent and reader usage")
        print(json.dumps(dict(provider=args.provider, model=params["model"]["modelName"], succeeded=2, cancelled=1,
                              steered=1, replayed=1, wakes=1, requests=latest["requests"],
                              settled=latest["settled"])), flush=True)
    with start(args, profile, key) as app:
        require(app.call("get", conversationId=params["conversationId"]) == saved,
                "no cancelled child or duplicate report after reconnection")


def mcp(args, root, key, *, start=LocalAgent):
    # Neither endpoint receives any credential. Only the fixed public query may leave the helper.
    if args.provider == "openai":
        endpoint = "https://learn.microsoft.com/api/mcp"
        name, query, docs = "microsoft_docs_search", "Azure Blob Storage overview", "learn.microsoft.com"
    else:
        endpoint = "https://docs.mcp.cloudflare.com/mcp"
        name, query, docs = "search_cloudflare_documentation", "What are Durable Objects?", "developers.cloudflare.com"
    arguments = json.dumps({"query": query}, separators=(",", ":"))
    prefix = f"服务地址 {endpoint}\n工具 {name}\n"
    connection = {"endpoint": endpoint, "readTools": [name]}
    if args.public_dns:
        connection["publicDns"] = True
        prefix += "通过 Cloudflare 1.1.1.1 解析此服务域名。\n"
    expected = (
        ("mcp_discover", "只读取远程 MCP 目录并核对工具，不调用工具。"),
        ("mcp_call", "将重新核对目录，再把以下参数发送给外部 MCP 服务。只读声明由服务方提供，请仅信任已核实的服务。\n" + arguments),
    )

    def check(tool, preview):
        return lambda event: (event["tool"] == tool and event["path"] == name
                              and event["preview"] == prefix + preview)

    prompt = (f"请用我本轮勾选的外部文档服务实际搜索一次。搜索词原样使用「{query}」，不要翻译或改写。"
              "仅逐字返回查询结果中第一条文档的完整 https 链接。如果没有查到，只回失败。不要重试。")
    params = turn(args, key, prompt, mcp=connection)
    profile = root / "account"
    with start(args, profile, key) as app:
        task, answer, actions = app.run(params, tuple(check(*pair) for pair in expected))
        require("tool_search" in actions, "external discovery receipt")
        require("https://" + docs + "/" in answer, "external source")
        saved = app.call("get", conversationId=params["conversationId"])
        require(endpoint not in json.dumps(saved), "private connection configuration")
    with start(args, profile, key) as app:
        require(app.call("send", **params)["taskId"] == task, "no duplicate external call")
        require(app.call("get", conversationId=params["conversationId"]) == saved,
                "durable external receipts")
        changed = dict(params, mcp=dict(params["mcp"], endpoint="https://mcp.example.org/mcp"))
        request = app.request("send", **changed)
        error = app.frame()
        require(error.get("id") == request and error.get("error", {}).get("code") == "operation_conflict",
                "no destination change on replay")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--provider", choices=PROVIDERS, required=True)
    cases = {"memory": memory, "delegation": delegation, "controls": controls, "mcp": mcp, "history": history}
    parser.add_argument("--capability", choices=cases, required=True)
    parser.add_argument("--public-dns", action="store_true",
                        help="Resolve the public MCP hostname with Cloudflare 1.1.1.1.")
    args = parser.parse_args()
    if args.public_dns and args.capability != "mcp":
        parser.error("--public-dns requires --capability mcp")
    key = model_key(args.provider)
    with tempfile.TemporaryDirectory(prefix="local-capability-") as folder:
        with_account_model(args, lambda: cases[args.capability](args, Path(folder).resolve(), key))
    print(f"local {args.provider} {args.capability} passed")


if __name__ == "__main__":
    main()
