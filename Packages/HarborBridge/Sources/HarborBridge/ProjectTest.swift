import Foundation

public enum ProjectTest: String, Sendable, CaseIterable {
    case swift = "swift test"
    case npm = "npm test"
    case python = "python3 -m unittest discover"

    public func launch(_ workspace: AgentWorkspace, host: UUID, directory: String, alerts: Bool = true) throws -> String {
        let plan = try AgentLaunch(directory: directory)
        let job = workspace.id.uuidString.lowercased()
        let computer = host.uuidString.lowercased()
        let script = """
        umask 077
        root="$HOME/.orbit-job-\(job)"
        mkdir -m 700 "$root" || exit 74
        record() {
          \(alerts ? ":" : "return 0")
          printf '{"host":"\(computer)","job":"\(job)","id":"%s","phase":"%s","time":%s}\\n' "$1" "$2" "$(date +%s)" > "$root/state.tmp" &&
            mv "$root/state.tmp" "$root/status.json"
        }
        record \(UUID().uuidString.lowercased()) running
        \(rawValue)
        code=$?
        if [ "$code" -eq 0 ]; then phase=passed; else phase=failed; fi
        record \(UUID().uuidString.lowercased()) "$phase"
        printf '\\nTests %s · exit %s\\nPress Return to close this workspace.\\n' "$phase" "$code"
        read -r done
        exit "$code"
        """
        return Shell.pathSetup + "cd " + Shell.path(plan.directory) + " && exec tmux -u -L orbit-omp -f /dev/null "
            + "new-session -d -s " + Shell.quote(workspace.name) + " -n tests /bin/sh -c " + Shell.quote(script)
    }
}
