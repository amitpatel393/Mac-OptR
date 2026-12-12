<p align="center"><img src="Resources/AppIcon.png" width="128" alt="OptR icon"></p>

# OptR

**Win+R for the Mac.** Press **Option+R**, type a command, press **Enter**.

OptR is a tiny Run dialog, not a search launcher. If you know Windows' Win+R, you already know how to use it. It also brings a few other Windows habits to the Mac: Option+D to show the desktop, Option+E for Finder, Ctrl+Shift+Esc for Activity Monitor and Option+L to lock.

```
┌─────────────────────────────────────┐
│ Run                               ⋯ │
│                                     │
│ [ calc___________________________ ] │
│                                     │
│             Enter to run            │
└─────────────────────────────────────┘
```

## Install

### One line, no admin password

Paste into Terminal:

```sh
curl -fsSL https://github.com/amitpatel393/Mac-OptR/releases/latest/download/install.sh | sh
```

It installs OptR in your own Applications folder, starts it and turns on Launch at Login. Run the same line to update. To remove OptR and its settings:

```sh
curl -fsSL https://github.com/amitpatel393/Mac-OptR/releases/latest/download/install.sh | sh -s -- --uninstall
```

While the repository is private, use this instead (needs the [GitHub command line tool](https://cli.github.com), signed in with `gh auth login`):

```sh
gh release download -R amitpatel393/Mac-OptR -p install.sh -O - | sh
```

Some company Macs only allow apps signed by a registered Apple developer. If the installer says OptR was blocked, ask your IT team to allow it.

On its first run OptR also turns on macOS's **Minimize windows into application icon** (switch it off in Settings › Dock) and asks for Accessibility, which Option+D and the Dock options use.

### Download

1. Download `OptR-x.y.z.dmg` from [Releases](../../releases).
2. Open it and drag **OptR** to **Applications**.
3. Open OptR. macOS blocks the first launch because OptR isn't signed with an Apple Developer ID: go to **System Settings → Privacy & Security**, scroll down and click **Open Anyway**.

### Build from source

Requires macOS 13 or later and Xcode or the Xcode command line tools.

```sh
git clone https://github.com/amitpatel393/Mac-OptR.git
cd Mac-OptR
./install.sh     # builds, installs and starts OptR
```

OptR runs in the background with a small menu bar icon and no Dock icon.

## What you can type

| Input | What happens |
|---|---|
| `calc`, `notepad`, `cmd`, `excel`, `winword`, `taskmgr` | Windows-style aliases for the Mac equivalent |
| `Safari`, `Activity Monitor` | Opens the app with that exact name |
| `~/Documents`, `Downloads`, `/etc/hosts` | Opens the file or folder |
| `\\fileserver\team` | Connects to the network share and opens it in Finder |
| `github.com`, `https://…`, `localhost:3000` | Opens in your browser |
| `git status`, `top`, `python3` | Runs in a new Terminal window |
| `> anything` | Forces the command to run in Terminal |
| `control`, `control printers`, `ncpa.cpl` | System Settings, or one of its pages |
| `mspaint` | Freeform; a copied image opens in Preview instead |
| `shutdown /s`, `shutdown /r`, `logoff`, `lock`, `sleep` | Asks you to press Enter again, then does it |
| `:settings`, `:help` | OptR's own commands (see below) |

## Keys in the Run box

| Key | Action |
|---|---|
| **Enter** | Run the command |
| **⌘Enter** | Show the file, folder or app in Finder instead of opening it |
| **Ctrl+Shift+Enter** | Run the command as administrator (Terminal asks for your password) |
| **Tab** | Take the highlighted suggestion; on a folder, list what's inside |
| **Up / Down** | Move in the suggestion list, or step through history when there's no list |
| **Escape** | Close the list; again to close Run |

Drag a file onto the box to type its path.

## Shortcuts anywhere

| Key | Action | Like |
|---|---|---|
| **Option+R** | Open or close Run | Win+R |
| **Option+D** | Show the desktop; again to bring everything back | Win+D |
| **Option+E** | Finder at your home folder | Win+E |
| **Ctrl+Shift+Esc** | Activity Monitor | Task Manager |
| **Option+L** | Lock the screen | Win+L |
| **⌘⇧4** | With screenshots set to Clipboard: drag over part of the screen, then paste | Win+Shift+S |

Each can be turned off in Settings. While OptR runs, Option+R, D, E and L no longer type `®`, `∂`, `´` and `¬`.

## Settings

Open **⋯ → Settings…** in the Run box, choose **Settings…** from the menu bar icon, or type `:settings`. Changes apply at once.

| Section | Options |
|---|---|
| Run box | Opens centred, bottom left or where you last left it · empty or with the last command · suggestions off, paths only, or commands and paths · show where a command will go |
| Show desktop | Option+D minimizes windows (like Win+D) or hides apps · take full-screen windows out of full screen first · put them back in full screen afterwards |
| Dock | Minimize windows into their app's icon · show recent apps · show open windows when you hover over a Dock icon · click the active app's icon to minimize it |
| Shortcuts | Option+E, Ctrl+Shift+Esc, Option+L |
| Screenshots | ⌘⇧3 and ⌘⇧4 save to the clipboard or the Desktop |
| Windows names | What `mspaint` opens · whether `control` opens System Settings or OptR Settings · edit aliases |
| General | Launch at login · menu bar icon · Accessibility permission |

The two Dock switches and the screenshot choice are macOS's own settings; OptR just flips them for you.

### Commands

Type these in the Run box. With suggestions on, typing `:` lists them.

| Command | Does |
|---|---|
| `:desktop` | Show the desktop |
| `:settings`, `:aliases`, `:help` | Open Settings, the alias editor, or this list |
| `:shots clipboard` / `:shots file` | Where ⌘⇧3 and ⌘⇧4 screenshots go |
| `:dock merge on` / `off` | Minimize windows into their app's icon |
| `:dock recents on` / `off` | Show or hide recent apps in the Dock |
| `:dock hover on` / `off` | Hover over a Dock icon to list its windows |
| `:dock click on` / `off` | Click the active app's Dock icon to minimize it |
| `:d minimize` / `:d hide` | How Option+D clears the screen |
| `:pos left` / `center` / `free` | Where Run opens |
| `:login on` / `off` | Start OptR at login |
| `:config`, `:quit` | Open the settings file, quit OptR |

### Aliases

**⋯ → Edit Aliases…** adds, changes or removes aliases. An alias can point to an app, a folder, a web address or a command. To open several things at once, separate them with `;`. For example, `work` → `Microsoft Outlook; Microsoft Teams; Visual Studio Code`.

Everything is stored in `~/Library/Application Support/OptR/config.json`.

## Permissions

Most of OptR needs no permission. Three options need **Accessibility**, which macOS asks for the first time you use them:

- Option+D set to **Minimize windows**. Until it's allowed, Option+D hides apps instead.
- **Show open windows when you hover over a Dock icon.** Rest the pointer on an icon for half a second to list its windows; click one to bring it to the front, or its × to close it.
- **Click the active app's Dock icon to minimize it.**

OptR isn't signed with an Apple Developer ID, so macOS asks for Accessibility again after each update.

## Uninstall

Use the `--uninstall` line above, or quit OptR from the ⋯ menu and delete `OptR.app` and `~/Library/Application Support/OptR`.

## Scripts

| Script | Does |
|---|---|
| `./install.sh` | Builds from source, installs and starts OptR |
| `./build.sh` | Builds `build/OptR.app` (Apple silicon and Intel) |
| `./package.sh` | Builds the release files in `dist/` |
| `scripts/install.sh` | The one-line installer, attached to each release |
| `swift scripts/make-icon.swift` | Redraws the app icon |

## License

[MIT](LICENSE)
