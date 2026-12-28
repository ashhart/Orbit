# Tailscale and Device Tools

## Using a saved Mac

1. Connect Tailscale on your iPhone and on a computer that already has working SSH access in Orbit.
2. In **Connections**, tap the linked dots for **Tailscale**. You can also find **Tailscale Devices** under Nearby or in the layout menu.
3. Choose a saved Mac as the source. Check its SSH fingerprint if prompted. Orbit runs the read-only [Tailscale status command](https://tailscale.com/docs/reference/tailscale-cli) on that computer and lists the devices visible to it, including offline peers. The next time you open Tailscale, Orbit refreshes the list using that source.
4. Tap a device to review the address, username and screen setting before saving. To add several, tap **Select** and mark the ones you want. They keep separate credentials and SSH trust decisions.
5. If a device is already in the library under another address, use **Edit Computer → Tailscale** to add the Tailscale address to the same profile. Review login settings when changing addresses. Matching uses a Tailscale IP or MagicDNS name, never a display name alone.

A green dot in this list means the source reported the node online. It does not confirm that the iPhone can reach SSH or that the remote account permits screen control. Tailnet policy, client connectivity and the account's host permissions still apply. A missing machine might be signed out, using a different tailnet or hidden from the source. Orbit never scans the entire Tailscale address range.

## Use a Tailscale account instead

For a directory independent of a particular computer, use **Connect Tailscale Account** or **… → Change source → Tailscale API**. In the [Tailscale admin console](https://login.tailscale.com/admin/settings/trust-credentials), create a dedicated [OAuth client](https://tailscale.com/docs/features/oauth-clients) with just the [Devices Core read permission](https://tailscale.com/docs/reference/trust-credentials) named `devices:core:read`. Enter its ID and secret in Orbit. Keep the secret private. Do not use a node enrollment key. Your Tailscale administrator may need to create the client.

Orbit handles the token exchange on the phone, requests a read-only scope and keeps the client credential in the device's protected Keychain. The returned access token is temporary. The directory caches only display and address metadata locally, with file protection and backup exclusion. The date on the card is the time of the last successful refresh. **Disconnect Directory** clears the local list and API credential while preserving saved connections. Revoke an unused client separately in Tailscale. Directory access cannot create a VPN connection or turn on a service.

## Set up a Spark

Installing a private desktop requires a regular SSH account on a Debian or Ubuntu machine with apt and permission to use sudo. If SSH is unavailable, enable [OpenSSH Server](https://documentation.ubuntu.com/server/how-to/security/openssh-server/) from a trusted local or management console first. Orbit needs this first login to operate the computer.

1. Tap the device and choose **Set Up Screen**. If you already enabled Screen Sharing, use **Device Tools**. The app checks the operating system, desktop tools and configured screen port after SSH authentication.
2. If you already have VNC, choose **Edit Computer → Screen Sharing → VNC password** and set the port to match. Use a separate VNC password. Orbit sends this connection through SSH.
3. For a new virtual desktop, select **Install TigerVNC and Xfce** and review the confirmation for the named device. This can install desktop packages and dependencies. The terminal prompts for sudo when required, then asks for a separate eight-character VNC password. The first eight characters are significant in [classic VNC](https://manpages.ubuntu.com/manpages/noble/man1/tigervncpasswd.1.html). Answer **n** to the optional view-only password if you do not need one. Keep Orbit in the foreground through setup.
4. Tap **Start Private Desktop**, then **Open Private Desktop**. Approving the switch selects VNC through SSH on port 5909 and preserves the SSH login. If the previous screen method or port changes, Orbit clears the old screen credential. Use the VNC password you just set.
5. **Launch Apps** opens installed applications from a fixed list. On Linux they open on the private desktop. On a Mac they open in the logged-in graphical session. The app reports that a launch request was sent. Use Screen Sharing to check the window.

The [TigerVNC server](https://manpages.ubuntu.com/manpages/noble/man1/tigervncserver.1.html) runs a separate 1920 × 1080 Xfce desktop on display :9, bound to localhost. It does not mirror the physical display. Disconnecting Orbit leaves it running in a dedicated tmux session. **Stop Desktop** closes that session and its applications. Save work first. Host restarts and policies that end user processes can stop the session. Start it again from Device Tools. Orbit never opens a firewall port, enables automatic login or installs a boot service.

For a Mac, enable [Remote Login](https://support.apple.com/guide/mac-help/mchlp1066/mac) and [Screen Sharing](https://support.apple.com/guide/mac-help/mh11848/mac) for your account. Use **Device Tools** to check the configured port and open supported Mac apps. The plus button in [Files](Files.md) uploads files or folders. For long-running terminal work, use **SSH workspaces** or **Oh My Pi**.
