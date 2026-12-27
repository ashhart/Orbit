# Orbit status widgets

## Start on your iPhone

1. Open Orbit and unlock your library. Open a computer and tap **Activity → Live activity over SSH**. Review the SSH fingerprint on first use. The Activity panel in Device Tools samples the remote host about every ten seconds while visible.
2. Open **Settings → Status Widgets** to preview a saved machine or folder. Status sharing is on by default. The preview selector only changes the preview.
3. Add **Orbit → Device Status** to your Home Screen. Touch and hold the widget, choose **Edit Widget**, then select a computer or folder. Repeat for any number of widgets. The separate **Favorite Mac** widget still opens your connection shortcuts.
4. Tap a device to open its details after unlocking Orbit. Tap a folder heading for the group, or tap an individual row on a medium or large folder widget. Opening details does not automatically log in.

Without a collector, widgets show the last checks from Orbit. Fresh measurements come from an open Device Tools view or an already verified, minimized SSH connection when you view the device. Visible dashboard tiles use limited reachability checks. The phone never opens a separate SSH connection to every machine in a folder.

**Online** means the saved service responded or a reporter checked in. **Offline** means the app could not reach that service, or a responsive collector confirmed three minutes without a heartbeat. A machine can still be powered on. **Unknown** means there has been no check. **Stale** means the last check is over three minutes old. Expired or missing readings show a dash. A successful reachability check alone cannot renew an old CPU reading. Folder averages cover only current samples, with equal weight per reporting machine.

## iPad and Apple Watch

On iPad, select **Activity** in the sidebar or the compact tab bar. Filter by folder or search by computer name. Tap a card to open connection details. Use **Activity → Live activity over SSH** for a live sample. The extra-large Home Screen widget can show ten computers from a folder. The iPad keeps its own library. To copy saved profiles, use **Settings → Transfer profiles** on each device and sign in again on the iPad.

The Apple Watch companion uses the paired iPhone’s library. Open Orbit on iPhone, unlock the library and check **Settings → Status Widgets → Show on Apple Watch**. Open Orbit on the Watch. Swipe left or right between computers or tap the list icon to jump to one by name. Tap the gauges for storage, memory, power, uptime and **Refresh**.

Orbit sends display names, folder labels, device identifiers, symbols and readings through Watch Connectivity. SSH credentials, connection settings and collector keys stay on the phone. The Watch can show its last snapshot without the iPhone. It requests an update when opened and about once per minute while active. New results depend on the iPhone being reachable and able to read its protected data. Enable the optional collector below for measurements between SSH sessions. Turning off Watch sharing clears Watch data on the next successful sync.

## Optional private collector

To get readings without opening each machine, run one collector on an always-on Mac or Linux computer and one reporter on each monitored machine. The collector can also run its own reporter. Use Python 3.9 or later. Keep `orbit.py` and `sample.sh` together. No extra Python packages are required.

### 1. Start the collector

Run these commands inside the Monitoring folder on the always-on computer.

```sh
python3 orbit.py init
python3 orbit.py serve
```

The collector listens only on the loopback interface at port 8765. Provide a private HTTPS endpoint with a trusted certificate. For an existing tailnet, review its access policy and [Tailscale Serve configuration](https://tailscale.com/docs/reference/tailscale-cli/serve) before assigning a route. On a machine with an unused default Serve route, run the following in a second terminal.

```sh
tailscale serve status
tailscale serve --bg http://127.0.0.1:8765
```

Use the private HTTPS URL printed by Serve. Do not use Funnel or expose the collector on the public internet. Keep the collector process running. Serve only forwards traffic.

### 2. Connect Orbit

In **Settings → Status Widgets → Private collector**, enter the HTTPS base URL and the contents of the collector's `~/.config/orbit-monitor/reader.key`. Transfer that file privately. Choose **Verify and connect**. The reader can see all reporting devices on this collector and cannot submit measurements.

### 3. Pair a reporter

In Orbit, tap the machine, expand **Activity** and choose **Copy monitoring ID**. The ID is a reference to the saved profile, separate from its address, host key and password. In a terminal on the collector, set the following variable to that ID and pair it.

```sh
DEVICE_ID='replace-with-the-monitoring-id'
python3 orbit.py pair "$DEVICE_ID"
```

Use Orbit Files or another private file transfer to take the generated device JSON file and the two scripts to **that machine only**. Keep the JSON in a private folder outside the source tree. Use the same ID and your own HTTPS base URL in the following commands on the reporting machine.

```sh
DEVICE_ID='replace-with-the-monitoring-id'
COLLECTOR='https://collector.example'
DEVICE_FILE="$HOME/.config/orbit-monitor/$DEVICE_ID.json"
chmod 600 "$DEVICE_FILE"
python3 orbit.py sample
python3 orbit.py report "$DEVICE_FILE" "$COLLECTOR" --once
python3 orbit.py report "$DEVICE_FILE" "$COLLECTOR"
```

The single report verifies delivery. Wait at least five seconds before starting the continuous reporter to avoid its first request being rate limited. To keep the collector and reporters available after logout, run the foreground commands under your usual service manager with absolute paths. Do not run them as root. Each device key only permits writes for its own ID. To revoke a reporter, stop it and remove its corresponding JSON file on the collector. Restart the collector to clear old values from memory. To revoke readers, stop the collector, remove its reader key, run `init` again and reconnect the phone with the new key.

## What updates and when

Each reporter samples locally about every 15 seconds, sends changes in CPU, memory, storage or power, and sends a heartbeat after roughly a minute of quiet. A failed delivery backs off with jitter. The collector keeps only the latest numeric counters and power source per ID in memory. It does not collect usernames, SSH credentials, file listings or process names.

Orbit receives an initial snapshot and then waits for changes on one HTTPS feed. Updates use a cursor and send only changed records while the app is active. Widgets share cached results and fetch a combined snapshot when iOS grants a refresh. The refresh button on medium and large widgets requests an immediate collector check. [WidgetKit controls background refresh timing](https://developer.apple.com/documentation/widgetkit/keeping-a-widget-up-to-date). The Home Screen is a snapshot, and the live SSH view is best for watching a running job.

The phone shares display names, folder membership, status and the optional collector connection through a separate device-only Keychain group. Widget content is marked privacy sensitive. Keep personal information out of display names if you share your Home Screen. Disabling **Status widgets** clears the shared directory, collector key and cached feed on the phone.

## Measurements

- CPU is the busy percentage across logical processors over a one-second interval.
- macOS memory counts physical RAM less free and speculative pages. Linux uses total RAM less available RAM. These operating systems account for caches differently.
- Disk covers the root filesystem. On macOS the reported use includes space unavailable to the startup volume in its shared APFS container.
- Power reports the available source, battery percentage, supported battery discharge readings and, where available, NVIDIA GPU watts. GPU watts cover the GPUs only. A desktop without a power sensor cannot report total wall power through Orbit.
- Uptime is the time since the host booted.

Run `python3 test_orbit.py` to check the change thresholds, 500-device updates, reporting and read/write permissions with temporary data on loopback. The checks use no saved profiles.

## Background job alerts

Orbit can show local job alerts while its workspace is connected and the app is active. The following setup adds delivery when the app is closed. It is optional. You need your own paired Orbit collector, an Apple Developer team with Push Notifications, the matching app identifier and an APNs provider key.

### Report changes

Keep `alerts.py` next to `orbit.py` on the host and collector. In the same remote user account that runs your workspaces, add `--jobs` to the existing reporter command.

```sh
python3 orbit.py report "$DEVICE_FILE" "$COLLECTOR" --jobs
```

The reporter reads only the status files in the Orbit job directories for the paired host. It sends up to 32 recent job states per report, including opaque identifiers and event times. It never reads terminal output, the staged JPEG or the request text. Only jobs launched with alerts enabled produce states. As with any sampled feed, short intermediate states can be superseded before a report. When OMP asks a question or needs tool approval, the decision stays in the session.

### Enable Apple delivery

1. In Xcode, configure an explicit app ID with Push Notifications. Use the corresponding development provisioning profile and set the Orbit target's `ORBIT_PUSH` build setting to `YES`. This selects `Signing/OrbitPush.entitlements`. Keep the default `NO` for local builds without that capability.
2. In a private Python environment on the collector, install the optional packages with `python3 -m pip install 'httpx[http2]' 'PyJWT[crypto]'`. Configure `ORBIT_APNS_KEY` as the absolute path of your APNs signing key, `ORBIT_APNS_TEAM` as the team ID, `ORBIT_APNS_KEY_ID` as the key ID and `ORBIT_APNS_TOPIC` as the app bundle identifier. Keep all private material outside the project. Never copy the signing key to the phone or reporter. The default destination is Apple's sandbox. Set `ORBIT_APNS_PRODUCTION=1` only for a matching production build.
3. Run `python3 orbit.py enroll "$DEVICE_ID"` on the collector. To include more computers, append their paired IDs to that command. Use a separate enrollment for each phone or tablet. Keep the resulting JSON private. Transfer only its `key` value to the device.
4. Run `python3 orbit.py serve --push` in place of the existing collector process. Keep the same private HTTPS endpoint. In Orbit, connect the collector under Status Widgets, then open **Settings → Agent notifications**, allow notifications and register with the alerts pairing key. The collector keeps the APNs device token in that enrollment file.
5. Enable alerts when starting an OMP agent or running tests. The push includes a generic outcome, timestamp and IDs. The enrolled computers and your collector can generate alerts, so only register a collector you control. To revoke push delivery, choose **Disconnect background alerts** before removing the collector, or remove the corresponding enrollment file on the collector. Turning off widget sharing is separate from notification enrollment.

The iPhone and Watch follow Apple's notification delivery rules. A Watch may mirror an iPhone notification according to the user's settings. APNs delivery is best effort. For setup details see [Apple’s APNs documentation](https://developer.apple.com/documentation/usernotifications/sending-notification-requests-to-apns).

Run `python3 -m unittest discover -s Monitoring` and `bun Monitoring/test_events.mjs` from the Orbit project root to check the collector, notification routing and OMP lifecycle locally. These tests use a substitute sender and do not send Apple notifications.
