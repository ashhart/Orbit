# Project workspaces

## Keep the desktop and project open together

Tap a saved computer and select **Split workspace**. A live Screen Sharing session also has **Split workspace** under its route button. Use Control mode with **Screen over SSH** enabled. Both panes use the verified SSH connection. Direct connections and Observe mode keep the desktop alone.

- **Tern** opens the persistent workspace browser. Select a running shell or agent, or start one. Orbit uses tmux for durable sessions. The normal Tern button on the connection sheet continues to open Stencil Tern on the Mac.
- **Files** opens the host’s SFTP browser. Switch back to Tern to continue typing. The folder and terminal stay open when you move between panes.
- **Activity** displays CPU, memory, disk, power and uptime where available, plus the current CPU history and recent jobs. The chart starts when the pane opens.
- Tap the stack to switch projects, refresh the list, start a shell, run tests or switch to a minimized session. Swipe along the tab bar to move between panes. The expand button returns to the full desktop.

Orbit uses the two halves of an active Duo hinge when both panes fit. In an ordinary window the second pane goes below the desktop or beside it according to the available space. Changes in window or keyboard size recalculate the desktop viewport.

## Investigate a failed build

Choose **Run tests…** in the stack menu. Confirm the command, project folder and computer. The available commands are `swift test`, `npm test` and `python3 -m unittest discover`. Run these only in a project you trust. Tests run in a new tmux workspace and use the command exit code for pass or fail. When finished, the output stays in that terminal until you press Return. Enable **Notify when finished** to report the result.

Tap the viewfinder on the project bar to capture the remote display. Choose **Choose a screenshot from Photos** to substitute a picture from this device. Check that the picture contains only material you intend to share. Enter your question, select the project folder, tap **Review** and confirm **Send to OMP**. Cancel before confirmation to discard the draft. Orbit does not automatically send a terminal transcript.

This creates a new persistent OMP workspace using the host’s default model. It uses `tern plain omp` when Tern is installed, or `omp` directly. It requires tmux, OMP, SFTP and a model that supports the chosen content. Orbit uploads a JPEG, a note and the status hook to a new private directory under the host account. The hook attempts to delete both input files at the start of the first agent turn. If launch fails, the files can remain under `~/.orbit-job-<workspace-id>`. OMP and the provider can retain their own copies.

## Continue on another device

Use the same Apple Account and enable Apple Handoff on both devices. In Orbit, enable **Settings → Handoff between devices** and independently verify the same SSH host key and account on both devices. The destination must have a single matching saved profile with the username filled in.

Open the Handoff suggestion while the source session is active, unlock Orbit and confirm the computer. The destination makes its own authenticated connection using its own login. A running Orbit tmux workspace reattaches by UUID after a live inventory check. It never restarts a missing process. A plain SSH shell starts fresh, and Files opens at home. A tunneled desktop reconnects with its panel and Observe choice. The source remains connected.

The ten-minute Handoff record carries a host-and-account digest, a service choice and optional panel and workspace identifiers. It contains no password, SSH private key, raw username, address, screenshot or terminal contents.

## App shortcuts and connection checks

In a Mac screen session tap **⌘** to see app shortcuts. Tap the profile name to override automatic detection. The iOS keyboard also lists the commands under **More keys**. Orbit asks the Mac for a supported application category when you open the controls over SSH. It recognises Xcode, VS Code, supported browsers, Finder and supported terminal apps. If the GUI session is unavailable to SSH, select a profile manually. Check which app is in front before sending a shortcut.

Connection attempts now show their progress by route, including negotiation, host verification, account login, channel opening and screen connection. A failed step gives a relevant next check. The diagnostic follows the connection Orbit was already making. It does not send extra passwords or change host trust.

## Job alerts

Enable **Agent alerts** when starting a persistent OMP workspace, or **Notify when finished** when running tests. Allow notifications in **Settings → Agent notifications**. The OMP extension records when a turn starts, finishes, stops, asks a question or requests tool approval. A completed turn indicates that OMP finished responding. It does not certify the result or the tests.

The standard build checks status files for opted-in jobs over an open SSH connection while Orbit is active. Activity and Watch show recent events. Delivery can be delayed until reconnection. A local alert can open the matching saved project after you confirm. The Watch receives summaries through the paired iPhone. Notification mirroring follows your Apple settings.

For events when Orbit is suspended or closed, follow the [private background delivery setup](../Monitoring/README.md#background-job-alerts). It requires the optional push-signed build, Apple Push Notification service and your own collector.
