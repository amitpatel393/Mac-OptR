<p align="center"><img src="Resources/AppIcon.png" width="128" alt="OptR icon"></p>

# OptR

**Win+R for the Mac.** Press **Option+R**, type a command, press **Enter**.

OptR is a tiny Run dialog, not a search launcher: no result lists, no suggestions, no icons. If you know Windows' Win+R, you already know how to use it.

```
┌─────────────────────────────────────┐
│ Run                               ⋯ │
│                                     │
│ [ calc___________________________ ] │
│                                     │
│             Enter to run            │
└─────────────────────────────────────┘
```

## What you can type

| Input | What happens |
|---|---|
| `calc`, `notepad`, `cmd`, `excel`, `winword`, `taskmgr` | Windows-style aliases for the Mac equivalent |
| `Safari`, `Activity Monitor` | Opens the app with that exact name |
| `~/Documents`, `Downloads`, `/etc/hosts` | Opens the file or folder |
| `github.com`, `https://…`, `localhost:3000` | Opens in your browser |
| `git status`, `top`, `python3` | Runs in a new Terminal window |
| `> anything` | Forces the command to run in Terminal |
| `ncpa.cpl`, `appwiz.cpl`, `shell:startup`, `%appdata%` | The matching System Settings page or folder |

## Keys

| Key | Action |
|---|---|
| **Option+R** | Open or close the Run dialog |
| **Enter** | Run the command |
| **Escape** | Close |
| **Up / Down** | Previous / next command from history |
| **Option+D** | Show desktop: hide all apps; press again to bring them back |

## Aliases and settings

Click **⋯** in the dialog, or the menu bar icon, and choose **Edit Aliases…** to add, change or remove aliases.

Other settings live in `~/Library/Application Support/OptR/config.json` (**⋯ → Open Settings File**) and apply the next time the dialog opens:

| Setting | Default | Meaning |
|---|---|---|
| `width`, `height` | `450`, `124` | Dialog size in points |
| `clearOnOpen` | `true` | Start with an empty field each time |
| `showMenuBarIcon` | `true` | Show the icon in the menu bar |
| `showDesktopHotKey` | `true` | Enable Option+D (restart OptR after changing) |
| `terminalApp` | `"Terminal"` | App used for command-line programs, e.g. `"iTerm"` |
| `historyLimit` | `200` | Commands kept for Up/Down |
| `aliases` | Windows names | Word → what it opens |

## Install

### Download

1. Download `OptR-x.y.z.dmg` from [Releases](../../releases).
2. Open it and drag **OptR** to **Applications**.
3. Open OptR from Applications. Because OptR isn't signed with an Apple Developer ID, macOS blocks the first launch: go to **System Settings → Privacy & Security**, scroll down, and click **Open Anyway** next to OptR.

OptR runs in the background with a small menu bar icon and no Dock icon. The first time it runs from Applications it turns on **Launch at Login**; switch that off in the ⋯ menu or in **System Settings → General → Login Items**.

### Build from source

Requires macOS 13 or later and Xcode (or the Xcode command line tools).

```sh
git clone https://github.com/amitpatel393/Mac-OptR.git
cd Mac-OptR
./install.sh     # builds, copies to /Applications and starts OptR
```

Other scripts:

| Script | Does |
|---|---|
| `./build.sh` | Builds `build/OptR.app` (universal: Apple silicon and Intel) |
| `./package.sh` | Builds and creates `dist/OptR-<version>.dmg` and `.zip` |
| `swift scripts/make-icon.swift` | Redraws `Resources/AppIcon.icns` |

## Uninstall

Quit OptR from the ⋯ menu, then delete `/Applications/OptR.app` and `~/Library/Application Support/OptR`.

## Permissions

None. OptR uses the standard hotkey API, so it needs no Accessibility or Input Monitoring access. Option+R and Option+D no longer type `®` and `∂` while it runs.

## License

[MIT](LICENSE)
