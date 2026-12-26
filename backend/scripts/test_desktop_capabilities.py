"""Opt-in real provider acceptance. Only synthetic local projects and exact approvals."""
import argparse
from pathlib import Path
import secrets
import tempfile
import uuid

from test_desktop_agent import Desktop, PROVIDERS, TARGET, model_key, require


def turn(args, key, text, *, project=None, identity=None, **options):
    value = dict(conversationId=str(uuid.uuid4()), operationId=str(uuid.uuid4()),
                 provider=args.provider, model=PROVIDERS[args.provider][1], apiKey=key,
                 text=text, access="read", **options)
    if project:
        value.update(workspace=str(project), workspaceIdentity=identity)
    return value


def memory(args, root, key):
    project = root / "project"
    project.mkdir()
    profile = root / "account"
    code = "白桦" + str(secrets.randbelow(900000) + 100000)
    rule = "周报标题统一以" + code + "开头"
    with Desktop(args, profile, key) as app:
        identity = app.call("capabilities", workspace=str(project))["workspaceIdentity"]
        state = app.call("memory", action="list")
        require(not state["enabled"] and not state["items"], "memory default")
        enabled = app.call("memory", action="settings", revision=state["revision"], enabled=True)
        require(enabled["enabled"], "memory opt in")
        prompt = ("请在本机长期记忆保存我对周报的偏好。先通过 tool_search 找 memory，"
                  "再调用 save，主题填周报格式，assertion 只用下面这句原话，完成后简短说明。\n" + rule)
        _, _, tools = app.run(turn(args, key, prompt, project=project, identity=identity),
                              lambda e: e["tool"] == "memory" and e["preview"].startswith("新增")
                              and str(project) in e["preview"] and rule in e["preview"])
        item, = app.call("memory", action="list")["items"]
        require(item["content"] == rule and item["workspace"] == str(project)
                and "tool_search" in tools, "project preference")
    # Each turn is a brand new conversation. No prior conversation or token appears in this prompt.
    with Desktop(args, profile, key) as app:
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
    with Desktop(args, profile, key) as app:
        require(not app.call("memory", action="list")["items"], "durable removal")


def delegation(args, root, key):
    project = root / "project"
    project.mkdir()
    profile = root / "account"
    codes = {name: secrets.token_hex(7) for name in ("first.txt", "second.txt")}
    for name, code in codes.items():
        (project / name).write_text("项目代号 " + code + "\n")
    with Desktop(args, profile, key) as app:
        identity = app.call("capabilities", workspace=str(project))["workspaceIdentity"]
        query = ("请实际调用一次 delegate_tasks，同时传入两个独立的 assignments。"
                 "第一项让子 Agent 使用 read_file 读取 first.txt，第二项让另一个子 Agent 使用 read_file 读取 second.txt。"
                 "每个子任务必须报告自己文件中的项目代号原文。父任务不要自行读文件，只按先后次序汇总两个代号。")
        params = turn(args, key, query, project=project, identity=identity)
        _, answer, actions = app.run(params)
        require(all(code in answer for code in codes.values()), "actual delegated answers")
        require("delegate_tasks" in actions and "read_file" not in actions, "parent used delegation")
        saved = app.call("get", conversationId=params["conversationId"])["messages"][-1]
        children = saved["children"]
        require(len(children) == 2 and sorted(c["ordinal"] for c in children) == [1, 2],
                "distinct assignments")
        for child in children:
            require(child["status"] == "succeeded"
                    and child["requests"] == child["settled"] >= 2, "settled child")
            require(any(step["status"] == "completed" and step["tool"] == "read_file"
                        and step["path"] == list(codes)[child["ordinal"] - 1]
                        for step in child["steps"]), "evidence per child")
        require(saved["requests"] >= 2 + sum(c["requests"] for c in children)
                and all(saved["usage"][k] > sum(c["usage"][k] for c in children)
                        for k in ("inputTokens", "outputTokens")), "inclusive parent ledger")
    with Desktop(args, profile, key) as app:
        restored = app.call("get", conversationId=params["conversationId"])["messages"][-1]
        require(restored["children"] == children and restored["usage"] == saved["usage"],
                "reopened child statuses and usage")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--mode", choices=["native", "jvm", "trace"], default="native")
    parser.add_argument("--binary", type=Path, default=TARGET / "donts-agent")
    parser.add_argument("--provider", choices=PROVIDERS, required=True)
    cases = {"memory": memory, "delegation": delegation}
    parser.add_argument("--capability", choices=cases, required=True)
    args = parser.parse_args()
    key = model_key(args.provider)
    with tempfile.TemporaryDirectory(prefix="desktop-capability-") as folder:
        cases[args.capability](args, Path(folder).resolve(), key)
    print(f"{args.mode} {args.provider} {args.capability} passed")


if __name__ == "__main__":
    main()
