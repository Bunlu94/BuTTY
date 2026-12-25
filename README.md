# BuTTY

**A native macOS terminal for network engineers who miss the PuTTY workflow.**

[Turkish guide / Türkçe rehber](README.tr.md) · **0.5.0** · Experimental · Apple Silicon · macOS 14+

Enter an IP address, choose **SSH**, and click **Open**. BuTTY asks for your username in the terminal. If a switch is still on the bench, choose **Serial** instead, select your USB console cable, and set the baud rate.

You can keep the serial console open while you test the management IP over SSH. A second SSH tab lets you check the device from a fresh session without closing your first one.

## Install and update

[Download BuTTY 0.5.0 for Apple Silicon](https://github.com/Bunlu94/BuTTY/releases/download/v0.5.0/BuTTY-0.5.0-macOS-arm64.dmg). Open the disk image and drag BuTTY to Applications. If you already have 0.3.1, quit it and replace the existing app in the same folder once. Eject the image before opening BuTTY. This experimental build is ad hoc signed and has no Apple notarization. macOS may block first launch. [Apple’s guidance](https://support.apple.com/en-us/102445) explains the warning.

From 0.4.0 onward, BuTTY checks GitHub for a signed feed daily while running. Use **BuTTY → Check for Updates…** at any time, or toggle **Automatically Check for Updates** in the same menu. Review the release notes and choose whether to install. A restart waits for all sessions and transfers to finish. Profiles and preferences stay in place. This feed includes the project's experimental releases selected by the maintainer.

The feed and update archive each require a valid signature. GitHub receives the update request. No connection profiles, hostnames from your sessions or terminal content are sent to the update service.

## Changes in 0.5.0

- **Session settings.** Save a font, colours, keyboard behaviour and scrollback with each profile. Existing sessions inherit the app defaults until edited. Use **⌘,** to change those defaults.
- **Live changes.** Press **⌘K** in the target tab and choose **Apply**. Tick **Also save** to reuse the settings next time. Choose **Use App Defaults** to restore inheritance. Regional indicator width takes effect in a new terminal.
- **Restart Session** reconnects an ended session in its original tab, retaining scrollback and split panes. Choose **Never** under **Close window on exit** to keep tabs after normal exits too.
- **Session → Event Log** keeps up to 256 events per tab in memory, including exit status and possible causes inferred from recent client messages. It keeps no transcript. Terminal recording is separate.
- **Connection** sets the SSH keepalive interval for Plink, PSFTP and OpenSSH. Use 0 to switch it off. Each Plink or PSFTP session gets an independent temporary settings file. Existing PuTTY host keys stay in place.

## Changes in 0.4.1

- **Usernames.** SSH, SFTP, SCP and Rlogin ask for the destination username with `login as:` when it is blank. Type the name and press Return, or press Control-C to cancel before the client starts. An explicit username still connects directly. Legacy SCP remains available.
- **SFTP.** **Use OpenSSH** on the Proxy page switches the SFTP client independently of the SSH selection. Convert a PPK key to OpenSSH format before using ProxyJump.
- **Terminal output.** **Copy All to Clipboard** and **Export Terminal Output** join lines wrapped by the terminal and preserve line breaks from the device. **Reset Terminal** resets terminal modes while keeping the normal screen history. Use **Clear Scrollback** to discard history.
- **Disconnects.** With **Only on clean exit**, an unexpected serial disconnect or a TCP reset in Raw or Telnet leaves the tab open with a diagnostic and the last received output.

## Connect to a device

| Task | How to do it |
| --- | --- |
| Open an SSH session | Enter a host such as `192.0.2.10`. With no username in the profile, BuTTY shows `login as:` before it connects. To specify the user up front, enter `operator@192.0.2.10` or set **Connection → Data → Auto-login username**. |
| Connect a console cable | Choose **Serial** and check **Serial line** and **Speed**. For devices that require 9600 baud, 8 data bits, no parity, 1 stop bit and no flow control, choose **Connection → Serial → 9600 · 8N1**. Check the device manual first. |
| Keep two sessions in view | Use **+ New Session** for a different target or **Duplicate Session** for the same one. Right-click another tab and choose **Show Side by Side**. |
| Reuse settings | Enter a name under **Saved Sessions** and click **Save**. Double-click the saved entry to connect again. |
| Adjust text size | Open **Window → Appearance → Font settings**. New installations start at **14 pt**. Updates preserve your chosen size. |

## What’s included

- **SSH and tunnels.** Use PuTTY Plink or macOS OpenSSH. Configure local, remote, or dynamic port forwarding. Choose OpenSSH for ProxyJump.
- **File transfers and keys.** Open an interactive SFTP session or use the transfer panel for SCP and SFTP. PuTTYgen handles PPK and OpenSSH key conversions.
- **Session imports.** Bring over basic settings from a Windows PuTTY Sessions registry export, an OpenSSH config, or a BuTTY JSON backup. Review the imported settings and select the Mac’s serial device for each Windows COM port.
- **Terminal tools.** Search scrollback, copy a selection, keep command snippets, export terminal output, or enable logging per session. The tools panel also includes ping and DNS lookups.
- **Other connections.** Open a local shell, Telnet, Rlogin, or Raw TCP session. Telnet, Rlogin, and Raw TCP do not encrypt traffic.

## Keyboard shortcuts

| Action | Shortcut |
| --- | --- |
| New session | ⌘ N |
| Duplicate session | ⇧ ⌘ D |
| Change terminal settings in the current tab | ⌘ K |
| Close the selected session | ⇧ ⌘ W |
| Open a serial connection setup | ⌥ ⌘ S |
| Find in the terminal | ⌘ F |
| File transfers, keys, and network tools | ⇧ ⌘ U |
| Local terminal | ⌘ T |

The **×** on a tab closes that session. The red window button quits BuTTY and asks for confirmation if sessions are running.

## Build and run

Use an Apple Silicon Mac with macOS 14 or later, Xcode Command Line Tools with Swift 6.4, and Python 3. The first build downloads pinned dependencies. You do not need to install Homebrew.

```sh
git clone https://github.com/Bunlu94/BuTTY.git
cd BuTTY
bash build.sh
bash test.sh
```

Extract `dist/BuTTY-macOS-arm64.zip` in your preferred applications folder. The local build is ad hoc signed and has no Apple notarization. Most UI labels are in English, with some tools and prompts in Turkish.

If your existing installation is at `../Uygulamalar/BuTTY.app` relative to the project, quit BuTTY and run `bash build.sh --update`. The updater verifies both bundles and replaces the existing one in place. It stops if the target is missing or running.

### Publishing an update

Increment both bundle versions in `build.sh`, build, run the tests, then use `bash Tools/package-release.sh notes.txt` with UTF-8 release notes. This requires the matching Sparkle signing key in the maintainer’s Keychain (account `BuTTY`) or an absolute path in `BUTTY_ED_KEY_FILE` pointing to a protected key outside this repository. Keep a secure backup of that key. Forks should replace the public key, feed and release URLs before distribution.

Run `bash Tests/feed_test.sh` to test the signed feed, archive and version selection locally. Attach the versioned DMG and ZIP in `dist/` to the corresponding GitHub release. After the ZIP is publicly downloadable, copy `dist/appcast.xml` unchanged to the root of the main branch. Run `bash Tests/feed_test.sh dist --live` to confirm that Sparkle can read the published feed.

## Before using BuTTY on a live network

Verify the server’s host key fingerprint through a trusted channel on first connection. Plink and OpenSSH keep separate host key records. Profiles, snippets, and terminal logs are stored locally without application-level encryption. Keep passwords and private key contents out of them.

The test suite covers profile validation, SSH username prompts, simultaneous connections over loopback, virtual serial ports, file transfer client startup, key conversion, and in-place updates. It stops before remote authentication. Physical cables and end-to-end transfers still need testing with your equipment.

## Project and credits

BuTTY is an independent macOS application built with SwiftUI and AppKit. Its configuration layout follows PuTTY 0.85. It uses [Sparkle 2.11.1](https://github.com/sparkle-project/Sparkle/releases/tag/2.11.1) for signed updates. The Sparkle license is bundled in Contents/Resources. It uses [SwiftTerm 1.99.6](Licenses/SwiftTerm.txt) for terminal emulation and includes [PuTTY tools and artwork](Licenses/PuTTY.txt). BuTTY supports a subset of PuTTY’s features and is unaffiliated with the PuTTY project.
