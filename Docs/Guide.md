# Orbit user guide

[Overview and installation](../README.md)

## Mac gestures

Swipe up with three fingers for Mission Control, down for the Mac app switcher or sideways for Spaces. Tap **⌘** for the one-handed swipe pad. The [Mac controls guide](MacControls.md) covers remapping, keyboard shortcuts, Apple Pencil, Trackpad Only and switching sessions.

## Dashboard folders

In Connections, choose **+ → New Folder** or drag one device onto another. Pick a name, colour, symbol and members. Use **… → Move to Folder** on any saved device. See the [folder guide](DashboardFolders.md) for screenshots, search and managing groups.

## Tailscale and device tools

Open **Tailscale** in Connections and choose a saved computer as a directory source, or use read-only Tailscale API access. Select one or several devices. **Device Tools** checks screen service availability over SSH and offers app launch controls. Linux profiles can set up a private TigerVNC and Xfce desktop. For prerequisites, screen behavior and limitations, see [Tailscale and Device Tools](Tailscale.md).

## Appearance and motion

Orbit follows the device appearance. The library, connection options, SSH login and SSH workspaces share the same [light](Gallery.png) and [dark](GalleryDark.png) artwork. Tap a computer to expand it into the connection sheet, then tap a route to move the selection. A selection on this sheet only affects the next connection. The remote framebuffer and terminal stay unobscured.

The interface uses [native Liquid Glass](https://developer.apple.com/documentation/swiftui/applying-liquid-glass-to-custom-views) on iOS 26 and later. Earlier supported versions use system materials. Reduce Motion suppresses the custom zoom, spring and scan effects. Increase Contrast and Reduce Transparency replace Orbit's translucent panels with opaque surfaces. Accessibility text sizes switch to a list.

Open **Settings → Appearance** for the background, a personal photo, the online indicator and alternative Home Screen icons. The editable [Icon Composer document](../Art/AppIcon.icon) provides the layered Home Screen icon. The flat icon remains available for older versions. To regenerate the two backgrounds, run `swiftc -O Art/Horizon.swift -o .build/horizon && .build/horizon` from the project root after creating the .build directory.

## Library

Open **Library** on iPhone or **Connections** in the iPad sidebar. Tap a computer to open [connection options](Connection.png). Keep **Automatic** or choose a specific route, then tap **Screen Sharing**, **SSH**, **Files** or **Tern**. The **Oh My Pi** shortcut underneath Tern reattaches a running agent or opens the new workspace form. Long-press the preview or tap its ellipsis to edit, change the image, set a favorite, observe, copy a shortcut link or remove it.

- Orbit suggests an icon from the name and the local and Tailscale hostnames. A Mac with a built-in display shows your selected wallpaper inside the device icon. To set one yourself, choose **Edit Computer → Device icon** and pick Mac Studio, Mac mini, MacBook Pro, MacBook Air, iMac, Mac Pro or Desktop. The DGX Spark and GB10 section also offers eight hardware options. Choose **Automatic** to follow the name again. Editing an icon preserves saved logins.
- The **lightning bolt** sets what happens when you tap a computer. Choose Screen Sharing, SSH, Files or Tern for one-tap access, or keep Show Options to choose each time. Connection details remain available from the ellipsis.
- The **layout button** switches between the [grid](Gallery.png), large previews and a list with addresses. Choose **Grid Size** to adjust the number of columns. Turn off **Device Icons** in this menu for full wallpaper previews. A desktop thumbnail you explicitly saved takes priority over either style. Sort by name or date added. Your favorite stays first.
- Use **Nearby** or **+ → Find Nearby** to discover computers. New devices appear above **Already added**, where you can create a second login. **Scan Again** restarts discovery. Use Sessions to return to minimized connections, and Search to match names, usernames and addresses. The iPad sidebar also filters by local and Tailscale addresses.
- **Change preview** offers eight original wallpapers. To use a captured desktop, choose **Session controls → Capture screen → Use as Preview** and confirm. The thumbnail is visible to anyone who can open your library. Orbit stores it on this device with file protection and excludes it from profile exports and backups. Choosing a wallpaper, changing the connection address or removing the profile clears the saved image. Orbit never takes a preview automatically.

## Set up a Linux computer

Choose **Add a Computer** in an empty library or **+ → New Connection**. Set **System** to **Linux**, enter your SSH username and a local or Tailscale address, then tap **Save**. Tap the computer and choose **SSH** for a terminal or **Files** for SFTP.

Screen Sharing starts off. To use an existing VNC server, turn on **Screen Sharing** in **Edit Computer** and check the port under **Ports**. For a private desktop on Debian or Ubuntu, see [Device Tools](Tailscale.md#set-up-a-spark).

## Set up your Mac

In **System Settings → General → Sharing**, allow your account to use **Remote Login** for SSH and Tern. For the default screen connection, enable **both Remote Login and Screen Sharing**. Verify the SSH fingerprint on first use. A device passcode is required to open a default installation of Orbit.

- [Screen Sharing](https://support.apple.com/guide/mac-help/mh11848/mac) uses your Mac's short account name and login password by default. If the Mac offers only older Apple authentication, choose **Apple Remote Desktop** in the profile. A Mac with Remote Management enabled may already provide screen control.
- [Remote Login](https://support.apple.com/guide/mac-help/mchlp1066/mac) enables SSH. The username appears in the SSH command under Remote Login. Your Mac needs to be awake and reachable.
- For [Tailscale](https://tailscale.com/docs/how-to/connect-to-devices), connect both devices to the same tailnet and make sure its rules permit the services. Copy the Mac's Tailscale address. Orbit uses the existing Tailscale connection and does not administer it.

Choose **Add a Computer** or **+ → New Connection** and keep **System** set to **macOS**. You can also choose a computer in **Nearby**. Add your local address and your Tailscale address, choose which to try first, then save. The default ports are 5900 for the screen and 22 for SSH. Tap its icon, then choose **Screen Sharing**, **SSH** or **Tern** to log in. If you enable **Save to Keychain**, iOS protects that login on this device with Face ID, Touch ID or your passcode. Login prompts save separately after authentication. Passwords typed in the profile editor save immediately, even offline. The editor can use the Mac password for SSH or store a separate one. Returning to an open session from the background requires device authentication.

### Which route should I use?

SSH, Tern and tunneled Screen Sharing try your preferred address and switch to the second if the first is unreachable. Login rejection and SSH host key mismatches stop the attempt. Select a route in **Connection details** before choosing the service to use just that address. Use the route control in the desktop toolbar or the SSH menu to open a new session on another route.

An explicitly approved direct Mac screen connection stays on the selected or preferred address. Only use automatic local fallback on networks you trust. A private IP can belong to another machine on a different Wi-Fi network. When away, tap the Tailscale address and choose the service to keep the session on that route. Never expose classic VNC to the public internet. If you explicitly choose **VNC password**, turn on the Mac's VNC viewer option, set a dedicated password and keep Remote Login enabled. [Apple warns that classic VNC may transmit unencrypted input](https://support.apple.com/guide/remote-desktop/apde0dd523e/mac).

### Returning to Screen Sharing

Minimizing a desktop inside Orbit keeps it connected. When the window goes into the background, Orbit closes its screen connections and their SSH tunnels, including minimized desktops. This frees the Mac to accept another connection. After you authenticate on your device, the active screen reconnects using its original route settings. Minimized screens show **Paused** until you select them. Brief interruptions such as opening Control Center leave the connection in place.

Finish file transfers before leaving a split workspace. Remote tmux sessions continue on the host. Orbit can reattach to the same workspace on return. Backgrounding does not send the Mac lock shortcut.

If both routes reach SSH but stall at Screen Sharing, check for an older viewer that is still connected. For hosts you administer, [OpenSSH client keepalives](https://man.openbsd.org/sshd_config#ClientAliveInterval) can help clear unresponsive SSH connections. For example, `ClientAliveInterval 30` and `ClientAliveCountMax 4` allow roughly two minutes without a response. This affects other SSH clients covered by the same settings and cannot detect a stalled desktop if SSH still responds. Orbit leaves the server configuration unchanged.

### Screen controls

Choose **Split workspace** on the computer sheet or under the route button in a tunneled screen session. See [Project workspaces](Workspace.md) for project switching, screenshot requests, tests, agent notifications, app shortcuts, diagnostics and Apple Handoff.

Screen Sharing opens in **Fit entire screen** by default. Tap the connection icon on the floating toolbar to change the size for this session. To change the default for new connections, use **Settings → Remote screen → Starting size**.

- **Fit entire screen** shows the whole desktop. It centres the image and may leave equal margins above and below or on both sides.
- **Fill screen** covers the display. If the aspect ratios differ, pan to reach the cropped edges.
- **Reset zoom** restores the current fit or fill setting and centres the desktop. The viewer also recalculates the scale when the available space changes.

Move one finger to steer the trackpad cursor, tap to click, hold and move to drag, tap with two fingers to right-click and swipe with two fingers to scroll. Pinch to zoom. Tap the arrow or hand button to switch between trackpad and direct touch. Rotate the phone for a larger desktop.

Orbit uses the [system keyboard](Keyboard.md) with one row of remote shortcuts. Tap **…** to see the remaining keys and **fn** for F1 through F12. Tap a modifier to arm it for the next key. Tap the toolbar's Command icon to expand undo, redo, cut, copy, paste and select-all shortcuts. The menu includes display controls, shortcuts and clipboard transfers. Clipboard sync starts off. Standard mode is the default for unreliable networks. High performance and audio require a compatible server and a working UDP path.

### Files

Tap a computer and choose **Files**. Open a file and choose **Save to Files** to copy it to your phone. In a remote folder, use **+** to upload files or a folder from the iOS Files picker. See the [file browser guide](Files.md) for multiple selection, previews, conflict handling and transfer limits.

### SSH terminal

The [SSH terminal](SSHTerminal.md) opens in Graphite with compact tabs, a live directory label for compatible shells and local search. Tap the magnifying glass to search previous output, or the active tab to minimize the shell or change sessions.

Check the first SSH fingerprint against the computer before tapping **Trust and connect**. In a terminal on the Mac or Linux host, run this command to display each available host key’s SHA-256 fingerprint.

```sh
for key in /etc/ssh/ssh_host_*_key.pub; do ssh-keygen -lf "$key"; done
```

Orbit remembers the verified fingerprint for both routes of this profile. If the key changes, confirm why before using **Edit Computer → Reset SSH host trust**. After signing in with a password, tap **Set up key** or **Terminal options → Set up SSH key**. Follow the guided setup and choose **Test key and enable**. A second connection verifies the key and saved host fingerprint before Orbit switches the login method. Screen Sharing uses its own credential.

Tap **…** in the [keyboard shortcut row](Keyboard.md) for extra keys. The terminal menu offers paste, text size and four color schemes. Reconnecting opens a fresh shell and never repeats commands. Choose **SSH workspaces** from the terminal menu to start a persistent job.

## Tern and SSH workspaces

On Macs the **Tern** button opens the installed Stencil application and displays its actual window over tunneled Screen Sharing. Allow your account in Remote Login and Screen Sharing and sign in to the graphical desktop. The separate [Stencil iOS client](https://testflight.apple.com/join/YsjtxpR9) has its own pairing flow.

For terminal development, choose **SSH workspaces** in the computer menu. Use **Edit Computer → Tern → Persistent SSH** to make Tern resume a live workspace when available. Spark profiles start in this mode. The workspace browser checks the tools and sessions on the verified SSH account. **Host setup** can install individual missing tools after confirmation. It checks the Tern and OMP installer scripts against pinned digests. tmux uses Homebrew or a local extraction from apt on compatible systems. Configure OMP for the SSH account before starting an agent.

To resume an agent or create one, tap **Oh My Pi** directly below **Tern**. With tmux, the new workspace form defaults to a persistent terminal. Choose **Tern on Mac** to explicitly open a new native tab instead. **Start** launches the agent and **Cancel** returns to the browser.

If you [install the optional Oh My Pi chat extension](../Chat/README.md#set-up-the-mac-once) on your Mac, agent workspaces open in chat. Tap the terminal icon to see the same tmux pane, then tap the speech bubbles to return to chat. Without the extension, Orbit opens the terminal as usual.

### Work on the same task from both devices

1. Choose **New shell** or **Oh My Pi**. Enter a name and a directory such as `~/Projects`. For OMP, choose a model from the host or type a selector. You can continue the latest conversation, use the OMP picker or supply a conversation ID. Model handoff is optional.
2. Tap **Start**. The process runs on the Mac in an Orbit-owned tmux workspace. When Tern is available, the agent uses `tern plain omp` for its text interface. With only OMP and tmux, Orbit can run the CLI directly.
3. Use the display button in the live terminal to open that same running workspace in Tern on the Mac. Orbit requests a Tern window over SSH and switches to your Screen Sharing session. Screen login is separate and may require another prompt. In Screen Sharing, tap the sliders and choose **SSH workspaces** to return.
4. Use the back arrow to detach and keep the process running. Tap a running workspace to reattach. In a shell, type `exit` to end it. A workspace that has ended can be forgotten locally.

**Open Tern on Mac** in the workspace browser brings Tern to the front without selecting a workspace. **SSH** on the library card opens an ordinary interactive shell. The workspace terminal is rendered by SwiftTerm on the phone. Tern's native window is rendered on the Mac and viewed through Screen Sharing.

### Reconnection

Orbit saves a workspace UUID, display name, directory, kind and account under the Mac profile on this device. It never exports this metadata with a profile. Creation runs once. After a lost connection or route change, Orbit checks the same UUID, then reattaches only if the workspace still exists. Requests to start OMP are never replayed. If a start times out, refresh the list before creating another workspace.

Workspaces survive SSH disconnects as long as tmux and the underlying process keep running. They do not survive a Mac reboot. You can explicitly resume a saved OMP conversation in a new workspace. Removing a Mac removes local references and saved logins without terminating processes on the Mac.

## Session controls

Tap the **sliders** on the desktop toolbar to open Session controls. The header shows the active route, the SSH tunnel indicator when applicable, and the framebuffer size. Scroll down for the endpoint, video mode, traffic and connection duration. A route name identifies the saved address that succeeded. It does not certify the current VPN state.

| Task | How to use it |
| --- | --- |
| Watch without sending input | Open the saved Mac's menu and choose **Observe only**, or switch inside Session controls. Pan, pinch or double-tap locally. Tap **Control** to start sending input again. This is a client-side control setting and still requires a normal screen login. |
| Minimize a session | Tap the stacked rectangles in the screen toolbar or choose **Minimize session** in the SSH menu. Tap a session under **Resume** or open **Sessions** to return. See [Returning to Screen Sharing](#returning-to-screen-sharing) for background behavior. |
| Use a second window | On iPad with multiwindow support, choose **Open in new window** from a Mac's menu. |
| Capture the desktop | Choose Capture screen. Copy, share or save the result as a preview without the local keyboard or toolbar. |
| Use a hot corner | Open the three-line menu and choose **Hot corners**. This moves the pointer to the selected corner. The Mac decides what action that triggers. |
| Move text or images | Use **Get Mac clipboard** or **Send clipboard to Mac**. Automatic sync is optional per session. The remote server determines available formats. |
| Transfer files | On a compatible Mac, drag a file from Files onto the remote desktop. To download, drag a remote file toward the target at the top of the viewer. Use **File transfers** to check progress or save a download. |
| Hide a physical display | Use **Hide Mac display** when a compatible server advertises Curtain Mode. Check that the Mac confirms the change. |
| Choose a monitor | A compatible Standard or Full quality one-display session lists individual monitors. Orbit remembers the selection for that Mac. |
| Protect the Mac when leaving | Enable **Lock Mac on disconnect**. Orbit sends the Mac lock shortcut on an explicit disconnect from an active control session. A dropped network connection, minimizing and observe mode do not send the shortcut. |

### Screen options for each Mac

Use Edit Computer → Screen options. You can also adjust picture and pointer settings during a session. Applying a change to the display layout, video quality, audio or Mac login session reconnects the desktop. Avoid doing this during a file transfer.

- **Screen over SSH** is on by default, including for existing and imported profiles. It connects to Remote Login and verifies the host fingerprint before requesting the screen service on the Mac's own loopback interface. Orbit asks for the SSH and screen logins separately. No additional port opens on the phone. If the tunnel fails, Orbit never silently switches to direct VNC. Remote Login must permit forwarding to the Mac's screen port.
- **One display** and **All displays** use physical monitors. **Fit this device** requests a virtual display that follows the available viewport. Fixed sizes are 1280 × 800 and 1920 × 1080. High performance can request two virtual displays. These options depend on the Mac's capabilities.
- **Share console** connects to the existing desktop. **Separate session** requests an independent login when a different user owns the console and macOS allows it.
- **Mac login** is the only screen authentication method that permits direct access. To use it, turn off **Screen over SSH** in the Mac's screen options and confirm. This removes SSH fingerprint verification for the screen and disables its automatic route fallback. Classic VNC and Apple Remote Desktop always use the tunnel.
- **High performance** needs a working UDP route. An SSH tunnel uses Standard or Full quality. Audio, video and display options may vary with the server.
- **Start in observe mode** and **Trackpad speed** apply independently to each Mac.

### Device status

Open a computer and tap **Activity** to expand its readings. Choose **Live activity over SSH** for a fresh sample. Tap the back arrow at the top left to return to your devices. Leaving Device Tools ends its SSH connection. Other open sessions stay connected.

For a Home Screen summary, open **Settings → Status Widgets**, then add **Orbit → Device Status** and edit the widget to choose a computer or folder. The [monitoring guide](../Monitoring/README.md) explains stale data, optional private push reporting and the available power sensors.

### Shortcuts, privacy and moving devices

Set one Mac as a favorite from its menu. The small and medium **Favorite Mac** widgets offer Screen, Observe, SSH and Tern actions for that favorite. These shortcuts contain no profile details. In **Shortcuts**, add Orbit's **Connect to Mac** action and choose a saved computer and connection type. **Copy shortcut link** generates an Orbit URL for a saved record. External session links require confirmation and cannot supply an arbitrary address or commands.

**Lock Orbit** defaults to on and requires device authentication before displaying your library after launch or backgrounding. You can change this in Settings after authentication. **Keep screen awake** and **Save to Keychain** start off. Opt in separately for each login. Minimizing or backgrounding turns off clipboard sync. When you copy a screen capture, it stays on the local pasteboard for up to two minutes. **Show Macs in Spotlight** is optional and indexes saved computer names on this device. Consider name visibility before enabling it.

**Settings → Transfer profiles** exports a JSON file via Files, including iCloud Drive if you choose it. Review and select the new connections to import on the receiving device. Addresses and usernames are visible in the file. Passwords, SSH keys and verified host fingerprints remain local. Imported profiles use fresh identifiers, password SSH login and no automatic Mac lock action. Existing profiles are preserved.

Orbit uses your existing network, including Tailscale, for remote access. It does not provide a hosted connection broker, remote-assistance invitations or automatic iCloud synchronization.

## Resizing

The library follows the available size class. A network filter chosen in the sidebar remains selected when the display narrows. The compact layout menu lets you return to all connections. A live session updates its desktop or terminal as the window changes size. On iOS 27.1 and later, an active fold can put the session and switching controls in separate panes. Opening the device fully returns the session to the entire available area.

## Development

Install [uv](https://docs.astral.sh/uv/) and select an iPhone simulator. The test script prepares the project, checks desktop scaling and starts disposable SSH, SFTP and VNC fixtures on loopback. It generates a new eight-character password each run. The fixtures accept only test operations.

```sh
Tools/test.sh -only-testing:OrbitTests
Tools/test.sh
swift test --package-path Packages/HarborBridge
```

Set `SIMULATOR_ID` to target a particular simulator. [Tools/test-duo.py](../Tools/test-duo.py) uses a dedicated iPhone Duo simulator when that runtime is installed. Set `ORBIT_FIXTURE_WIDE=1` to run the scaling tests with a 16:9 desktop instead of the default 16:10.

The optional Linux desktop tests need separate disposable services on loopback. The desktop integration test reports a skip unless `ORBIT_LINUX_QA=1` is set in the test runner. Supply test-only credentials through the runner environment as `ORBIT_LINUX_SSH_PASSWORD` and `ORBIT_LINUX_VNC_PASSWORD`. Never supply a personal account.

Edit [project.yml](../project.yml) and regenerate with XcodeGen when adding source files. Orbit uses [SwiftNIO SSH](https://github.com/apple/swift-nio-ssh), [SwiftTerm](https://github.com/migueldeicaza/SwiftTerm), [rootshellVNC](https://github.com/kitknox/rootshell-vnc) and the local [HarborBridge](../Packages/HarborBridge/README.md) package. Dependency notices are in [Acknowledgments](../Orbit/Acknowledgments.txt).

Run `python3 Tools/preflight.py` to review the working tree. Run `python3 Tools/preflight.py --staged` to check the exact index before committing. Both require Git and [Gitleaks](https://github.com/gitleaks/gitleaks). Review the diff and images separately. Automated checks cannot determine ownership or spot every personal detail.
