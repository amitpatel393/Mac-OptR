<p align="center">
  <img src="Resources/AppIcon.png" width="112" alt="OptR app icon">
</p>

<h1 align="center">OptR</h1>

<p align="center">
  <strong>The Windows Run dialog, on your Mac.</strong><br>
  Press <kbd>Option</kbd>+<kbd>R</kbd>, type a command, press <kbd>Enter</kbd>.
</p>

<p align="center">
  <a href="https://github.com/amitpatel393/Mac-OptR/releases/latest"><img src="https://img.shields.io/github/v/release/amitpatel393/Mac-OptR?label=release" alt="Latest release"></a>
  <img src="https://img.shields.io/badge/macOS-13%2B-blue" alt="macOS 13 or later">
  <img src="https://img.shields.io/badge/Apple%20silicon%20%26%20Intel-universal-lightgrey" alt="Universal app">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-green" alt="MIT license"></a>
</p>

<p align="center">
  <img src="docs/images/run.png" width="520" alt="The OptR Run box">
</p>

OptR is a small Run box, not a search launcher. If you have used <kbd>Win</kbd>+<kbd>R</kbd>, you already know how it works: `calc`, `notepad`, `excel`, `control`, `\\server\share` and `cmd` all do what you expect. OptR also brings other Windows habits to the Mac: show the desktop, a taskbar-style Dock, a Task Manager shortcut and screen lock.

It runs quietly in the menu bar, uses about 20 MB of memory and no CPU while idle, needs no admin password to install, and makes no network connections of its own.

---

## Contents

- [Install](#install)
- [Features](#features)
- [Keyboard reference](#keyboard-reference)
- [Settings](#settings)
- [Commands and aliases](#commands-and-aliases)
- [Permissions and privacy](#permissions-and-privacy)
- [Troubleshooting](#troubleshooting)
- [Update and uninstall](#update-and-uninstall)
- [Building from source](#building-from-source)

---

## Install

### Option 1: one-line installer (recommended)

Open **Terminal** and paste:

```sh
curl -fsSL https://github.com/amitpatel393/Mac-OptR/releases/latest/download/install.sh | sh
```

This downloads the latest release, installs it to `~/Applications`, starts OptR and turns on Launch at Login. No admin password is needed, so it works on most work Macs.

### Option 2: disk image

1. Download **`OptR-<version>.dmg`** from the [latest release](https://github.com/amitpatel393/Mac-OptR/releases/latest).
2. Open it and drag **OptR** onto **Applications**.
3. Open OptR from Applications. Because OptR is not notarized by Apple, macOS blocks the first launch. Open **System Settings → Privacy & Security**, scroll down, and click **Open Anyway**.

### Option 3: build from source

See [Building from source](#building-from-source).

### First launch

- OptR appears as an icon in the menu bar. It has no Dock icon.
- macOS asks you to allow OptR under **Accessibility**. Option+D's minimize mode and the Dock features need it; everything else works without it.
- OptR turns on macOS's **Minimize windows into application icon**, so minimized windows stay with their app instead of piling up beside the Trash. You can switch this off in Settings.

---

## Features

### Run anything by name

| Type | What happens |
|---|---|
| `calc`, `notepad`, `cmd`, `excel`, `winword`, `powerpnt`, `taskmgr` | Opens the Mac equivalent, using Windows names |
| `Safari`, `Activity Monitor` | Opens any installed app by name |
| `~/Documents`, `Downloads`, `/etc/hosts` | Opens the file or folder |
| `\\fileserver\team` | Connects to the network share and opens it in Finder |
| `github.com`, `https://…`, `localhost:3000` | Opens in your default browser |
| `git status`, `top`, `python3` | Runs in a new Terminal window |
| `> anything` | Forces the text to run in Terminal |
| `control`, `control printers`, `ncpa.cpl`, `appwiz.cpl` | Opens System Settings, or the matching page |
| `mspaint` | Opens Freeform. If an image is on the clipboard, opens it in Preview, ready to edit |
| `shutdown /s`, `shutdown /r`, `logoff`, `lock`, `sleep` | Asks you to press Enter again, then does it |

You can also drag a file onto the box to type its path. The box keeps your history, and closes once a command has started.

### Suggestions as you type

A short list appears under the box as you type. Press <kbd>Tab</kbd> to take the highlighted line, or keep typing to ignore it. In Settings you can limit suggestions to paths or turn them off.

<table>
  <tr>
    <td align="center"><img src="docs/images/autofill-commands.png" width="400" alt="Command suggestions for 'ex'"><br><sub>Commands, aliases and apps</sub></td>
    <td align="center"><img src="docs/images/autofill-paths.png" width="400" alt="Folder suggestions for '~/Do'"><br><sub>Files and folders, one level at a time</sub></td>
  </tr>
</table>

### An app's windows, from its Dock icon

Rest the pointer on a Dock icon for half a second to see that app's open windows, including minimized ones. Click a line to bring that window to the front, or click **×** to close it.

<p align="center">
  <img src="docs/images/dock-hover.png" width="360" alt="Window list shown over a Dock icon">
</p>

Clicking the icon of the app you're using minimizes its windows. Click again to bring them back, as on the Windows taskbar.

### Windows shortcuts, anywhere

| Shortcut | Does | Windows equivalent |
|---|---|---|
| <kbd>Option</kbd>+<kbd>R</kbd> | Open or close the Run box | <kbd>Win</kbd>+<kbd>R</kbd> |
| <kbd>Option</kbd>+<kbd>D</kbd> | Minimize every window; press again to bring them all back. Full-screen windows leave full screen first and return to it afterwards | <kbd>Win</kbd>+<kbd>D</kbd> |
| <kbd>Option</kbd>+<kbd>E</kbd> | Open Finder at your home folder | <kbd>Win</kbd>+<kbd>E</kbd> |
| <kbd>Ctrl</kbd>+<kbd>Shift</kbd>+<kbd>Esc</kbd> | Open Activity Monitor | Task Manager |
| <kbd>Option</kbd>+<kbd>L</kbd> | Lock the screen | <kbd>Win</kbd>+<kbd>L</kbd> |
| <kbd>⌘</kbd><kbd>⇧</kbd><kbd>4</kbd> | Drag over part of the screen; the screenshot goes to the clipboard, ready to paste | <kbd>Win</kbd>+<kbd>Shift</kbd>+<kbd>S</kbd> |

Each shortcut can be turned off in Settings. While OptR is running, Option+R, D, E and L no longer type `®`, `∂`, `´` and `¬`.

---

## Keyboard reference

Inside the Run box:

| Key | Action |
|---|---|
| <kbd>Enter</kbd> | Run the command |
| <kbd>⌘</kbd>+<kbd>Enter</kbd> | Show the file, folder or app in Finder instead of opening it |
| <kbd>Ctrl</kbd>+<kbd>Shift</kbd>+<kbd>Enter</kbd> | Run as administrator (Terminal asks for your password) |
| <kbd>Tab</kbd> | Take the highlighted suggestion; on a folder, list what's inside |
| <kbd>↑</kbd> <kbd>↓</kbd> | Move through suggestions, or through history when no list is shown |
| <kbd>Esc</kbd> | Close the suggestion list, then the Run box |

---

## Settings

Open Settings from the **⋯** button in the Run box or from the menu bar icon, or type `:settings`. Changes take effect immediately.

<p align="center">
  <img src="docs/images/settings.png" width="480" alt="OptR Settings window">
</p>

| Section | Options |
|---|---|
| **Run box** | Opens bottom left, in the centre, or where you last left it · starts empty or with the last command selected · suggestions for commands and paths, paths only, or off · show where a command will go |
| **Show desktop** | Option+D minimizes windows or hides apps · take full-screen windows out of full screen first · put them back afterwards |
| **Dock** | Minimize windows into their app's icon · show recent apps · list windows on hover · click the active app's icon to minimize it |
| **Shortcuts** | Option+E, Ctrl+Shift+Esc, Option+L |
| **Screenshots** | <kbd>⌘</kbd><kbd>⇧</kbd><kbd>3</kbd> and <kbd>⌘</kbd><kbd>⇧</kbd><kbd>4</kbd> save to the clipboard or the Desktop |
| **Windows names** | What `mspaint` opens · what `control` opens · edit aliases |
| **General** | Launch at login · menu bar icon · Accessibility status · open the settings file |

The Dock and screenshot options change macOS's own settings, so they stay in effect when OptR isn't running.

---

## Commands and aliases

### Colon commands

Change settings without leaving the keyboard. Type `:` to list them all.

<p align="center">
  <img src="docs/images/autofill-colon.png" width="440" alt="List of colon commands">
</p>

| Command | Does |
|---|---|
| `:desktop` | Show the desktop |
| `:settings` · `:aliases` · `:help` | Open Settings, the alias editor, or the list of commands |
| `:shots clipboard` · `:shots file` | Where screenshots are saved |
| `:dock merge on` · `off` | Minimize windows into their app's icon |
| `:dock recents on` · `off` | Show or hide recent apps in the Dock |
| `:dock hover on` · `off` | List an app's windows when you hover over its icon |
| `:dock click on` · `off` | Click the active app's icon to minimize it |
| `:d minimize` · `:d hide` | How Option+D clears the screen |
| `:pos left` · `center` · `free` | Where the Run box opens |
| `:login on` · `off` | Start OptR at login |
| `:config` · `:quit` | Open the settings file · quit OptR |

### Aliases

OptR comes with about 40 Windows names already set up. To add your own, open **⋯ → Edit Aliases…**. An alias can point to an app, a folder, a web address or a command.

To open several things at once, separate them with `;`. For example, this alias opens a whole work set-up:

```
work  →  Microsoft Outlook; Microsoft Teams; Visual Studio Code
```

Settings, aliases and history are stored in `~/Library/Application Support/OptR/`.

---

## Permissions and privacy

| Feature | Permission |
|---|---|
| Run box, aliases, Option+E, Ctrl+Shift+Esc, Option+L, screenshots | None |
| Option+D set to **Minimize windows** | Accessibility (until it's allowed, Option+D hides apps instead) |
| Window list on Dock hover | Accessibility |
| Click the active app's Dock icon to minimize it | Accessibility |

OptR has no analytics and makes no network connections of its own. It only opens the web addresses you type, in your browser.

---

## Troubleshooting

**"OptR can't be opened because Apple cannot check it for malicious software."**
Open **System Settings → Privacy & Security** and click **Open Anyway**. This only happens on the first launch.

**The installer says OptR was blocked.**
Some company Macs only allow apps approved by IT. Ask your IT team to allow OptR (bundle ID `io.github.amitpatel393.OptR`).

**Option+D or the Dock features stopped working after an update.**
macOS can reset the Accessibility permission when an app without an Apple Developer ID changes. Open **System Settings → Privacy & Security → Accessibility**, remove OptR with **−**, and add it again.

**Option+R types ® instead of opening OptR.**
OptR isn't running. Open it from Applications, and check that **Launch at login** is on in Settings.

---

## Update and uninstall

**Update:** run the [install command](#option-1-one-line-installer-recommended) again. Your settings and aliases are kept.

**Uninstall** OptR along with its settings and permissions:

```sh
curl -fsSL https://github.com/amitpatel393/Mac-OptR/releases/latest/download/install.sh | sh -s -- --uninstall
```

If you installed from the disk image, you can instead quit OptR from the menu bar, then delete **OptR.app** and `~/Library/Application Support/OptR`.

---

## Building from source

You need macOS 13 or later and Xcode or the Xcode Command Line Tools (`xcode-select --install`).

```sh
git clone https://github.com/amitpatel393/Mac-OptR.git
cd Mac-OptR
./install.sh
```

| Script | Purpose |
|---|---|
| `./install.sh` | Build, install to Applications and start OptR |
| `./build.sh` | Build `build/OptR.app` as a universal app (Apple silicon and Intel) |
| `./package.sh` | Build the release files (`.dmg`, `.zip`, installer) in `dist/` |
| `swift scripts/make-icon.swift` | Redraw the app icon |

Pushing a tag such as `v1.2` builds and publishes a release through GitHub Actions.

---

## License

[MIT](LICENSE)
