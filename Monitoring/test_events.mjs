import assert from "node:assert/strict"
import { randomUUID } from "node:crypto"
import { mkdtemp, mkdir, readFile, writeFile, rm, access } from "node:fs/promises"
import { join } from "node:path"
import { tmpdir } from "node:os"
import { pathToFileURL } from "node:url"

const root = await mkdtemp(join(tmpdir(), "orbit-events-"))
try {
    const job = randomUUID()
    const host = randomUUID()
    const dir = join(root, ".orbit-job-" + job)
    await mkdir(dir)
    const hook = await readFile(new URL("orbit-events.mjs", import.meta.url), "utf8")
    const source = hook.replace("ORBIT_WORKSPACE_ID", job).replace("ORBIT_COMPUTER_ID", host)
        .replace("ORBIT_ALERT_MODE", "alerts")
    const path = join(dir, "events.mjs")
    await writeFile(path, source)
    await writeFile(join(dir, "request.md"), "temporary sample text")
    await writeFile(join(dir, "screen.jpg"), "temporary sample image")
    const handlers = new Map()
    const module = await import(pathToFileURL(path).href)
    module.default({on: (key, fn) => handlers.set(key, fn)})
    const check = async phase => {
        const state = JSON.parse(await readFile(join(dir, "status.json")))
        assert.equal(state.phase, phase)
        assert.equal(state.host, host)
        assert.equal(state.job, job)
        assert.deepEqual(Object.keys(state).sort(), ["host", "id", "job", "phase", "time"])
    }
    handlers.get("agent_start")()
    await check("running")
    await assert.rejects(access(join(dir, "screen.jpg")))
    await assert.rejects(access(join(dir, "request.md")))
    handlers.get("tool_call")({toolName:"ask", toolCallId:"a"})
    await check("waiting")
    handlers.get("tool_approval_requested")({toolCallId:"b"})
    handlers.get("tool_result")({toolCallId:"a"})
    await check("waiting")
    handlers.get("tool_approval_resolved")({toolCallId:"b"})
    await check("running")
    handlers.get("agent_end")({messages:[{stopReason:"stop"}]})
    await check("finished")
    handlers.get("agent_start")()
    handlers.get("agent_end")({messages:[{stopReason:"error"}]})
    await check("stopped")
    console.log("Agent lifecycle, concurrent approvals, payload, and cleanup passed.")
} finally {
    await rm(root, {recursive:true,force:true})
}
