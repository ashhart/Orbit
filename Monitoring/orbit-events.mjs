import { randomUUID } from "node:crypto"
import { renameSync, unlinkSync, writeFileSync } from "node:fs"
import { dirname, join } from "node:path"
import { fileURLToPath } from "node:url"

const root = dirname(fileURLToPath(import.meta.url))
const host = "ORBIT_COMPUTER_ID"
const job = "ORBIT_WORKSPACE_ID"

export default function orbitEvents(api) {
    if (!root.endsWith("/.orbit-job-" + job) || !/^[a-f0-9-]{36}$/.test(job)) return
    const questions = new Set()
    let state
    function emit(phase) {
        if ("ORBIT_ALERT_MODE" !== "alerts" || state === phase) return
        const event = { job, host, phase, id: randomUUID(), time: Math.floor(Date.now() / 1000) }
        const tmp = join(root, event.id + ".tmp")
        try {
            writeFileSync(tmp, JSON.stringify(event), { encoding: "utf8", flag: "wx", mode: 0o600 })
            renameSync(tmp, join(root, "status.json"))
            state = phase
        } catch {
            try { unlinkSync(tmp) } catch {}
        }
    }
    api.on("agent_start", () => {
        questions.clear()
        emit("running")
        for (const name of ["screen.jpg", "request.md"]) {
            try { unlinkSync(join(root, name)) } catch {}
        }
    })
    api.on("tool_call", event => {
        if (event.toolName !== "ask") return
        questions.add(event.toolCallId)
        emit("waiting")
    })
    api.on("tool_result", event => {
        if (questions.delete(event.toolCallId) && !questions.size) emit("running")
    })
    api.on("tool_approval_requested", event => {
        questions.add(event.toolCallId)
        emit("waiting")
    })
    api.on("tool_approval_resolved", event => {
        if (questions.delete(event.toolCallId) && !questions.size) emit("running")
    })
    api.on("agent_end", event => {
        questions.clear()
        const stop = event.messages?.at(-1)?.stopReason
        emit(stop === "error" || stop === "aborted" ? "stopped" : "finished")
    })
    api.on("session_shutdown", () => {
        if (state === "running" || state === "waiting") emit("stopped")
    })
}
