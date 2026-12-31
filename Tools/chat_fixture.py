"""Synthetic chat for the loopback-only Orbit SSH server. Never execute test input."""

import asyncio
import json
import time
import uuid

dialogs = {}


def entry(kind, text, **extra):
    return dict(id=str(uuid.uuid4()), kind=kind, body=text, time=int(time.time() * 1000), **extra)


def sample():
    return [
        entry("user", "How do I remember the last project I opened?"),
        entry("tool", "struct Project: Identifiable { … }", name="read", phase="done", input="Models/Project.swift"),
        entry("assistant", "Use **AppStorage** in SwiftUI. Store the project ID and look it up the next time the app starts.\n\n```swift\n@AppStorage(\"lastProject\")\nprivate var lastID = \"\"\n```\n\nIf the project was deleted, show the project list."),
    ]


async def requests(reader):
    # A maximum-sized photo crosses the SSH receive window. Drain it incrementally.
    pending = ""
    while block := await reader.read(32768):
        pending += block
        while "\n" in pending:
            line, pending = pending.split("\n", 1)
            yield json.loads(line)
        if len(pending) > 4 * 1024 * 1024:
            return


async def conversation(process, workspace):
    dialog = dialogs.setdefault(workspace, dict(epoch=str(uuid.uuid4()), rows=sample(), approvals=[]))
    rows = dialog["rows"]
    epoch = dialog["epoch"]
    run = None
    prompt = None
    plan = None
    panel = dialog.setdefault("panel", dict(version=2, session=str(uuid.uuid4()), title="",
                           folder="~/Projects/Orbit", project="Orbit", provider="studio",
                           selector="studio/demo-model", effort="medium", levels=["low","medium","high"],
                           tokens=8100, window=24000, planning=False))
    model = panel["selector"].split("/")[-1]
    panel.setdefault("activity", dict(job=workspace, session=panel["session"], id=str(uuid.uuid4()),
                                      phase="idle", time=time.time()))
    if dialog.pop("return_event", False):
        rows.append(entry("assistant", "Reply after reconnecting."))
        panel["activity"] = dict(job=workspace, session=panel["session"], id=str(uuid.uuid4()), time=time.time(),
                                 phase="finished")

    def write(kind, **fields):
        process.stdout.write(json.dumps(dict(type=kind, epoch=epoch, **fields), ensure_ascii=False) + "\n")

    def state(running=False):
        panel["question"], panel["plan"] = prompt, plan
        phase = "waiting" if prompt or plan or dialog["approvals"] else "running" if running else "finished"
        if phase == "finished" and panel["activity"]["phase"] == "idle":
            phase = "idle"
        if panel["activity"]["phase"] != phase:
            panel["activity"] = dict(id=str(uuid.uuid4()), job=workspace, session=panel["session"], phase=phase, time=time.time())
        write("state", model=model, panel=panel, running=running, run=run,
              waiting=bool(plan or prompt), approvals=dialog["approvals"])

    write("ready", version=1, workspace=workspace, model=model, panel=panel, running=False, waiting=False,
          items=rows, more=True, approvals=dialog["approvals"])
    async for request in requests(process.stdin):
        if request.get("epoch", "").lower() != epoch:
            write("error", code="changed")
            break
        action = request["op"]
        if action == "ping":
            state(run is not None)
        elif action == "control":
            command = request["command"]
            data = {}
            if command == "models":
                data["entries"] = [dict(id="studio/" + name, title=name, detail="studio/" + name,
                                        selected=model == name) for name in ["demo-model", "swift-pro", "fast"]]
            elif command == "model":
                panel["selector"] = request["target"]
                model = request["target"].split("/")[-1]
            elif command == "effort":
                panel["effort"] = request["value"]
            elif command == "context":
                data["entries"] = [dict(id=key, title=key, count=amount) for key, amount in
                                   [("messages", 4300), ("systemPrompt", 2200), ("systemTools", 1600)]]
            elif command == "sessions":
                data["entries"] = [dict(id=panel["session"], title=panel["title"] or "Current conversation",
                                        selected=True, workspace=workspace),
                                   dict(id=str(uuid.uuid4()), title="Saving a project", count=12,
                                        time=int(time.time())-86400)]
            elif command == "files":
                data["entries"] = [dict(id=path,title=path) for path in ["Models/Project.swift", "Views/Project List.swift"]]
            elif command == "changes":
                data["entries"] = [dict(id="w:Model.swift", title="Model.swift", detail="M", side="w"),
                                   dict(id="i:App.swift", title="App.swift", detail="A", side="i")]
            elif command == "diff":
                data["text"] = "@@ -2 +2 @@\n-let visible = false\n+let visible = true"
            elif command == "rename":
                panel["title"] = request["value"]
            elif command == "plan":
                panel["planning"] = request["choice"] == "enter"
            elif command == "question":
                data["form"] = dict(text="Choose how the project should look.", fields=[
                    dict(id="0", kind="single", title="Which theme should I use?", required=True, other=True,
                         options=[dict(id="0", title="Light", selected=True), dict(id="1", title="Dark")]),
                    dict(id="1", kind="text", title="Comment", placeholder="Optional")])
            elif command == "review":
                data = dict(title="Save the project", token="current", text="1. Save the ID.\n2. Test restoration.",
                            entries=[dict(id="execute", title="Start editing"),dict(id="save", title="PROJECT_PLAN.md")])
            elif command in ["answer","decidePlan"]:
                if command == "decidePlan" and request.get("choice") == "save":
                    write("result", code="ok", payload={}, ticket=request["ticket"])
                    state(run is not None)
                    continue
                if command == "answer" and request["answers"][0]["options"] != ["1"]:
                    write("result", code="invalid", ticket=request["ticket"])
                    continue
                prompt, plan, run = None, None, None
                msg = entry("assistant", "Got it." if command == "answer" else "I’ll revise the plan.")
                rows.append(msg)
                write("item", item=msg)
            if "entries" in data and request.get("value"):
                data["entries"] = [item for item in data["entries"] if request["value"].lower() in item["title"].lower()]
            write("result", code="ok", payload=data, ticket=request["ticket"])
            state(run is not None)
        elif action == "older":
            write("page", items=[entry("assistant", "This is the start of the conversation.")], more=False)
        elif action == "stop":
            if run and run == request["run"].lower():
                run = None
                write("ack", code="stopping", ticket=request["ticket"])
                answer = entry("assistant", "", error="Stopped")
                rows.append(answer)
                write("item", item=answer)
                state()
            else:
                write("ack", code="stale", ticket=request["ticket"])
        elif action == "send":
            text = request["text"]
            if run and request.get("queue"):
                write("ack", code="queued", ticket=request["ticket"])
                continue
            if text.startswith("busy-documents\n\nOrbit attachments"):
                write("ack", code="busy", ticket=request["ticket"])
                continue
            if text == "drop-test" or text.startswith("drop-documents\n\nOrbit attachments"):
                process.exit(78)
                return
            user = entry("user", text, images=int("photo" in request))
            rows.append(user)
            write("item", item=user)
            write("ack", code="accepted", ticket=request["ticket"])
            run = str(uuid.uuid4())
            state(True)
            if text in ["ask-test", "plan-test"]:
                if text == "ask-test":
                    prompt = dict(id="ask-fixture",title="Which theme should I use?")
                else:
                    plan = dict(id="plan-fixture",title="Save the project")
                state(True)
                continue
            if text == "resume-test":
                dialog["return_event"] = True
                continue
            if text == "hold-test":
                continue
            if text == "approval-test":
                dialog["approvals"] = [dict(id=str(uuid.uuid4()), name="write", text="Add a test to ProjectTests.swift?",
                                             command="", answerable=True)]
                state(True)
                continue
            answer = entry("assistant", "Checking…", live=True)
            write("item", item=answer)
            await asyncio.sleep(0.45)
            answer.update(body="Done. Project restored.", live=False)
            run = None
            rows.append(answer)
            write("item", item=answer)
            state()
        elif action == "approve":
            if dialog["approvals"] and dialog["approvals"][0]["id"] == request["approval"]:
                run = None
                dialog["approvals"] = []
                write("ack", code="resolved", ticket=request["ticket"])
                answer = entry("assistant", "Approved." if request["choice"] == "once" else "Denied.")
                rows.append(answer)
                write("item", item=answer)
                state()
            else:
                write("ack", code="stale", ticket=request["ticket"])
    process.exit(0)
