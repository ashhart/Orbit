"""Exercise an iOS notification with a local payload in an explicitly selected disposable simulator."""
import json
import os
from pathlib import Path
import subprocess
import sys
import time
import uuid

root = Path(__file__).resolve().parents[1]
name = os.environ.get("SIMULATOR_ID")
devices = json.loads(subprocess.check_output(["xcrun", "simctl", "list", "devices", "booted", "-j"]))
if not name or not any(d["udid"] == name for runtime, group in devices["devices"].items()
                       if ".iOS-" in runtime for d in group):
    raise SystemExit("Set SIMULATOR_ID to a booted, disposable iPhone or iPad simulator.")
directory = root / ".build" / "alerts" / str(uuid.uuid4())
directory.mkdir(parents=True)
command = ["xcodebuild", "-project", "Orbit.xcodeproj", "-scheme", "Orbit", "-destination",
           "platform=iOS Simulator,id=" + name, "-derivedDataPath", ".build/Validation",
           "-parallel-testing-enabled", "NO", "-jobs", "6", "-resultBundlePath", str(directory / "Test.xcresult"),
           "-only-testing:OrbitUITests/OrbitUITests/testWorkspaceAlertPresentation", "test"]
print(directory.relative_to(root), flush=True)
with (directory / "test.log").open("w") as log:
    process = subprocess.Popen(command, cwd=root, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                               text=True, env={**os.environ, "TEST_RUNNER_ORBIT_ALERT_QA": "1"})
    sent = False
    for line in process.stdout:
        log.write(line)
        log.flush()
        if "Added attachment named 'Ready for fixture alert'" in line and not sent:
            sent = True
            event = dict(host=str(uuid.uuid4()), job=str(uuid.uuid4()), id=str(uuid.uuid4()),
                         phase="waiting", time=int(time.time()))
            notice = {"aps": {"alert": {"title": "Orbit · Workspace", "body": "Needs input"}},
                      "orbit": json.dumps(event)}
            subprocess.run(["xcrun", "simctl", "push", name, "app.orbit.macremote", "-"],
                           input=json.dumps(notice), text=True, check=True)
    sys.exit(process.wait() or int(not sent))
