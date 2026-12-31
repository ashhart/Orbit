# Native Oh My Pi chat

With the optional Mac extension installed, Orbit opens **Oh My Pi** workspaces in chat on iPhone and iPad. The terminal button at the top switches to the same tmux pane. Tap the speech bubbles in the terminal to return to your draft. Shell workspaces and hosts without the extension still open directly in the terminal.

[![Orbit on iPhone showing an Oh My Pi chat with trail.csv attached, context usage at 42% and the Git diff for Trail.swift](../Docs/OrbitChat.png)](../Docs/OrbitChat.png)

## Set up the Mac once

This version targets an Apple silicon Mac with Homebrew tmux at `/opt/homebrew/bin/tmux`, Node.js 20 or newer in the standard Homebrew or local path (including Homebrew’s versioned Node 24 and 22 directories), and OMP with extension support. Tested combinations include Oh My Pi 19.8.15 with Node.js 26 and Oh My Pi 19.9.1 with Node.js 24.

1. Set up [SSH in Orbit](../Docs/SSHTerminal.md) and verify the host key. Use the same account for OMP and the installation.
2. From the root of this checkout on the Mac, run `sh Chat/install.sh`. The installer places [one entry point](orbit-chat.ts) in `~/.omp/agent/extensions` and nine modules in `~/.local/lib/orbit-chat`. It leaves SSH keys and OMP settings alone.
3. On your iPhone or iPad, select the computer, **Oh My Pi**, a folder and **Start**. For an existing workspace, run `/reload` in the terminal while OMP is idle, then detach and reopen the workspace. If OMP says extension hooks are unchanged (as on 19.8.6), start a new workspace instead. The previous workspace stays available in the terminal.

Choose the regular tmux workspace for chat. A native Tern desktop tab uses screen sharing. If OMP is waiting at its conversation picker, tap **Open Terminal** to select a conversation. If chat cannot connect, check the three host tools, run the installer under the SSH account and use **Reconnect**.

## Work in chat

- Scroll up and tap **Earlier Messages** to load more history from the current branch. Replies stream into the same message. Markdown, code, links, file changes and expandable tool results have native views. Copy buttons use a local pasteboard item that expires after two minutes.
- The microphone fills the draft using on-device speech recognition in the system language when available. Review the draft and tap send. If local recognition is unavailable, use the keyboard's dictation button under your system settings.
- The photo picker accepts one image per message. Orbit resizes it to at most 2048 pixels on its longest side, re-encodes it as JPEG, and asks before sending. History shows an attachment count. The model must support images.
- Use **+ → Attach Files** to attach documents from the iOS Files picker. Open an attachment to preview it or tap **×** to remove it. See [Attachments](#attachments) for limits and storage.
- During a turn, confirm **Queue** to send a follow-up. With an empty composer, use the stop button and confirm to cancel the current turn. Stopping a turn does not undo work already done.
- Review the Mac, workspace and full tool prompt before choosing **Allow Once** or **Deny**. Host-only checks stay in the terminal. Chat cannot grant session-wide permissions.
- For a supported OMP question, tap **Question from OMP**, select one or more options or enter your own answer, and confirm. Orbit sends the displayed answers together as a user message. OMP closes its terminal form when the message arrives. Forms with media, swipe cards, subagent prompts or unsupported fields still use the terminal.
- Tap **Review Plan** to review the text, send feedback or choose an action offered by OMP. Executing a plan requires confirmation. **Run with Fresh Context** starts with just the plan. Saving a copy leaves the review open. Orbit checks for an existing file with the proposed name before it asks OMP to save. If the original has changed or the text is incomplete, Orbit leaves execution to the terminal. Check simultaneous edits in OMP before approving.
- If a connection drops before confirmation, check the conversation before sending again. Orbit keeps the unsent draft in memory during a reconnect to the same dialog. Leaving a workspace, changing conversations or closing the app can discard a draft.

## Attachments

Choose one or more documents in **+ → Attach Files**. Orbit prepares protected local copies on the phone. You can add a caption and one photo, or send just the files. The limit is 12 files and 256 MiB of documents per message. A picker image is transferred as a file in its original format. The separate photo button uses the JPEG flow described above.

Tap send and review the destination, files and sizes. Orbit flags some filenames commonly used for credentials. It does not inspect file contents for secrets. Confirm **Upload and Send**. Keep Orbit open while it transfers the files via SFTP over the existing SSH connection. Orbit hands off the message only when every file has arrived. When OMP is busy, you can choose to queue it. Cancel during transfer to keep the draft. Return to the chat to check the result if the connection goes down before the acknowledgement arrives.

Each upload gets a private directory under `~/.orbit-chat/attachments/<id>/` on the Mac. Filenames on disk have a sequence number and a sanitized name. A message includes the original filenames, sizes and Mac paths. The chat shows file cards in place of those paths. Hold the message to copy the paths. OMP can use its own tools to open the files. Available formats depend on the tools on the Mac and the selected model. OMP and its provider may retain names and content.

Completed uploads stay on the Mac so older conversations and queued turns can still use them. If you no longer need a copy, remove its directory on the Mac after any active work has finished. Orbit tries to remove files from an incomplete upload. A network interruption or lost acknowledgement may leave copies on the Mac. The original file in Files is unchanged.

To reference a file already in the project, use **+ → Project File** or type `@`. This only inserts a path. No new Mac extension or key is required for uploads on hosts already running Orbit chat with SFTP enabled.

## Project and model controls

Tap the chat title to browse saved OMP conversations for this project. Search by name or the beginning of the first prompt. Picking a running Orbit conversation returns to its workspace when it belongs to this device. Opening a saved one launches OMP with its session ID in a new tmux workspace. A new conversation gets a fresh ID. Your earlier workspace continues on the Mac. Orbit temporarily keeps up to eight unsent drafts in memory for this connection. A draft belongs to one workspace and one dialog instance.

The model button next to the composer lists the models OMP makes available. Changing the model may send the current context to another provider on the next prompt. Reasoning levels come from the selected model. The ring at the top shows the fraction of context in use. Tap it for the token breakdown. Compaction needs confirmation and can incur normal model charges.

Type `/` and pick a shortcut, or use **+**. These are Orbit actions backed by the OMP API and the SSH workspace.

| Shortcut | Action |
| --- | --- |
| `/new`, `/resume`, `/rename` | Start a dialog, continue one from the project or rename the current conversation. |
| `/model`, `/thinking` | Select a model or reasoning level while OMP is idle. |
| `/context`, `/compact` | Inspect token counts or request compaction. |
| `/plan` | Start or leave planning, or open a draft for review. OMP's mode-control setting applies. |
| `/files`, `@` | Search file paths and insert a reference in your draft. |
| `/diff` | Inspect working, staged and untracked changes for one file at a time. |
| `/alerts` | Opt in to local notifications for this workspace. |
| `/help` | See all native shortcuts. |

Use the terminal for other slash commands. File search reads names from Git or a bounded directory scan. Selecting a file inserts its path. OMP can read the file on the Mac when processing your message. Git diffs are for local review over SSH. Large diffs may be shortened. Common credential files are filtered, but review project data before sharing it.

## Local alerts

Use **… → Notifications** or `/alerts` and allow iOS notifications. For a chat with existing Agent alerts, Orbit uses the original workspace setting. While connected, Orbit reports when OMP needs input or finishes a turn. After returning to the app and reconnecting, it checks the latest workspace status from the last day. iOS can suspend the app and delay delivery. These chat alerts require no external collector or push service. They contain only the event type, without prompt or reply text.

## Transport and privacy

The app opens a second SSH channel over the verified connection. The command contains a workspace UUID. Text, images and decisions travel as newline-delimited JSON on standard input. The Mac [relay](connect.mjs) connects to an account-private Unix socket under `~/.orbit-chat`. There is no additional TCP listener, API key or external chat service.

The [extension](extension.mjs) checks the Orbit tmux server, workspace name and pane owner before serving the main OMP process. It uses the OMP extension API to read the current branch and send messages. It does not scrape terminal output. OMP's own model, provider, tools, history settings and permissions apply. Text, photos and project data sent to OMP may reach the configured provider. Tool results shown in chat can include sensitive data. Anyone with access to the same Mac account can use its sockets.

The extension atomically updates a private status file in `~/.orbit-chat` beside each socket. It contains workspace, session and event IDs, a status and a timestamp. Orbit checks status for the workspaces you follow. Conversation contents remain in OMP's existing storage.

Each dialog instance has a new ID. Requests to change state carry a timestamp and a unique ticket. A stop is also bound to the active turn. Tool decisions reference a pending approval in that session. The extension ignores hidden messages, internal reasoning blocks and image payloads when building history. Messages are limited to 32,000 UTF-8 bytes and JPEG files to 2,500,000 bytes. Older pages contain up to 40 entries. Very long replies and tool output are shortened for display.

To disable chat, move `~/.omp/agent/extensions/orbit-chat.ts` outside the extensions directory and close the corresponding OMP sessions or reload them on versions that refresh extensions. The modules under `~/.local/lib/orbit-chat` can then be removed.

## Verify

From the project root on the Mac, run the protocol tests and the isolated OMP test.

```sh
node --test Chat/protocol.test.mjs Chat/features.test.mjs
node Chat/live-test.mjs
node Chat/live-test.mjs --upgrade
node Chat/live-test.mjs --controls
node Chat/live-test.mjs --documents
```

The reload checks require a version of OMP that refreshes extensions on `/reload`. Check `omp --version` if you have several installations. The live test creates a temporary home directory, a separate tmux server and a loopback model fixture. It exercises real OMP streaming, reconnects, approvals, images, cancellation, follow-ups and reload. The upgrade variant starts OMP before installing the extension. The controls variant exercises real model selection, answers, plan feedback and resuming saved sessions. The documents variant verifies that the model receives a path and can read a sample CSV through OMP. These checks need no provider credentials.

[Tools/test.sh](../Tools/test.sh) runs the Xcode suite with synthetic SSH and screen-sharing services. On a disposable simulator set to English, set `TEST_RUNNER_ORBIT_FILES_QA=1` to save and select a sample file in Files and `TEST_RUNNER_ORBIT_ALERT_QA=1` to allow and check local notifications.
