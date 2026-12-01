# MyLaunchpad (我的Launchpad)

A Launchpad replacement for macOS. It lives in the menu bar and offers a full-screen app grid with pages, search, folders, a hot corner, a global shortcut, and customizable backgrounds and animations. On macOS 26 and later it can use the Liquid Glass effect.

> **Disclaimer:** This is a personal project. It is not affiliated with, endorsed by, or sponsored by Apple Inc. "Launchpad", "macOS" and "Liquid Glass" are trademarks or names of Apple Inc.
>
> **AI assistance:** Most of this project's code was written with the help of AI (Claude). See [AI Assistance Disclosure](#ai-assistance-disclosure).
>
> **Language:** The app's interface (menus and labels) is currently in Traditional Chinese. The documentation is in English, with a short [Traditional Chinese summary](#繁體中文簡介) at the end.

## Features

- Full-screen app grid with multiple pages; swipe with two fingers, drag, or use the arrow keys to turn pages
- Search: type to filter instantly, press Enter to open the first result
- Long-press to enter edit mode and drag to reorder; hold one app over another to merge them into a folder
- Rename folders and move apps out of them
- In edit mode, move apps in `/Applications` and `~/Applications` to the Trash (with a confirmation dialog; recoverable from the Trash)
- Drag an icon to the Dock edge to hand it over to the system drag-and-drop (for example, to add it to the Dock)
- Hot corner trigger (configurable corner, speed and size), plus an option to close when the pointer moves to another corner
- Global shortcut: **⌃⌥Space** (Control + Option + Space)
- Background: "wallpaper + Liquid Glass" or "see-through to the windows behind", with several blur and darkness levels
- Adjustable animation speed, or none at all
- Optional launch at login

## Requirements

- macOS 14 or later
- To build from source: Xcode or the Xcode command line tools (`xcode-select --install`)
- The **Liquid Glass** effect requires running on macOS 26 or later **and** building with an Xcode that includes the macOS 26 SDK (Xcode 26). Otherwise the app falls back to a standard blur and everything else works the same.

## Installation

### Option 1: Build from source (recommended)

```bash
git clone https://github.com/joshualu1216/MyLaunchpad.git
cd MyLaunchpad
./build.sh --install
```

This builds the app and copies `我的Launchpad.app` to `/Applications`. To build the app inside the project folder without installing it, run `./build.sh` instead.

Options:

| Option | Description |
| --- | --- |
| `--install` | Copy the app to `/Applications` when done |
| `--universal` | Build for both Apple Silicon and Intel (takes longer) |

Without git, click **Code → Download ZIP** on GitHub, unzip it, open Terminal in that folder, and run `./build.sh`.

An app you build yourself is not quarantined by macOS, so it opens normally.

### Option 2: Download a prebuilt app

If the [Releases](../../releases) page provides one, download the zip, unzip it, and drag the app into your Applications folder.

The app is ad-hoc signed and not notarized by Apple, so macOS may block it the first time. You can either:

- Right-click the app → **Open**, then click **Open** again; or
- Run this in Terminal (adjust the path if needed):

  ```bash
  xattr -dr com.apple.quarantine "/Applications/我的Launchpad.app"
  ```

Only download builds from this repository's Releases page, and never from unknown sources.

## Usage

After launching, a grid icon appears in the menu bar. The app has no Dock icon.

| Action | How |
| --- | --- |
| Show / hide | ⌃⌥Space, the hot corner (top-right by default), or the menu bar icon → Show Launchpad |
| Change page | Two-finger swipe, mouse drag, ← → keys, or click the dots at the bottom |
| Search | Just start typing after opening |
| Enter edit mode | Long-press any icon |
| Leave edit mode | Click "Done" (top-right), press Esc, or click an empty area |
| Create a folder | In edit mode, hold one app over another for a moment |
| Remove from a folder | Open the folder, right-click the app → remove from folder |
| Move to Trash | In edit mode, click the minus badge on the icon's top-left |
| Close | Esc or click an empty area |

All settings are in the menu bar icon's menu: hot corner, trigger speed and size, animation speed, Liquid Glass level, background source, wallpaper blur, and launch at login.

## Data and Privacy

- The app **does not access the network** and has no analytics or tracking.
- It scans `/Applications`, `/System/Applications` and `~/Applications` to build the app list, and reads your current wallpaper image to render the background.
- Your layout (order and folders) is stored only on your Mac at `~/Library/Application Support/MyLaunchpad/layout.json`. Settings are stored in the system preferences.

## Uninstall

1. In the menu bar menu, turn off "launch at login", then choose Quit.
2. Move `我的Launchpad.app` to the Trash.
3. (Optional) Delete the layout data at `~/Library/Application Support/MyLaunchpad` and the preferences file at `~/Library/Preferences/local.mylaunchpad.plist`.

## Troubleshooting

**"Cannot be opened because the developer cannot be verified"**: see Option 2 above.

**No Liquid Glass effect**: you need macOS 26 or later and a build made with Xcode 26. Otherwise the app uses a standard blur, which is expected.

**The background isn't my wallpaper**: in the menu bar menu, set the background source to "wallpaper + Liquid Glass". Dynamic wallpapers and folder slideshows may not be readable.

**I need debug output**: launch with an environment variable and the app prints log lines beginning with `[LP]` to the terminal:

```bash
LP_DEBUG=1 "/Applications/我的Launchpad.app/Contents/MacOS/MyLaunchpad"
```

## Project Structure

```
.
├── main.swift      # All of the code (SwiftUI + AppKit)
├── build.sh        # Builds and packages the .app
├── LICENSE
├── CONTRIBUTING.md
├── CONTRIBUTORS.md
└── .github/        # Issue and PR templates
```

## AI Assistance Disclosure

Most of this project's code was **written with the help of AI**. [JoshuaLu](https://github.com/joshualu1216) provided the requirements and direction and worked iteratively with **Claude**, an AI assistant made by Anthropic, which wrote and revised the code and drafted the documentation.

This means:

- The code may contain bugs that neither the author nor the AI has found. Please evaluate the risk yourself.
- Under the MIT License, the software is provided "as is", without warranty of any kind.
- Bug reports are welcome in Issues, and fixes are even better as pull requests.

## Contributing and Contact

Bug reports, ideas and pull requests are all welcome. Please read [CONTRIBUTING.md](CONTRIBUTING.md) first. Contributors are listed in [CONTRIBUTORS.md](CONTRIBUTORS.md).

- Questions and suggestions: [GitHub Issues](../../issues)
- Other discussion: [GitHub Discussions](../../discussions)

<!-- If you later want to publish an email address, add a line here. -->

**About commercial use:** This project is MIT-licensed, so commercial use does **not** require permission. If you plan to use it in a commercial product or service, we would still appreciate it if you got in touch first, and acknowledged the people who contributed. This is a request, not a condition of the license.

## License

Released under the [MIT License](LICENSE). Copyright (c) 2026 JoshuaLu and contributors.

---

## 繁體中文簡介

**我的Launchpad（MyLaunchpad）** 是 macOS 的 Launchpad 替代品，使用 Swift（SwiftUI + AppKit）撰寫，需要 macOS 14 以上。它常駐在選單列，提供全螢幕 App 格狀畫面、多頁、搜尋、資料夾、拖曳排序、熱角、全域快捷鍵（⌃⌥空白鍵），以及 Liquid Glass 背景（需 macOS 26 以上，並以 Xcode 26 編譯，否則自動退回一般毛玻璃）。

**安裝：**

```bash
git clone https://github.com/joshualu1216/MyLaunchpad.git
cd MyLaunchpad
./build.sh --install      # 加上 --universal 可同時支援 Apple Silicon 與 Intel
```

需要 Xcode 或命令列工具（`xcode-select --install`）。App 介面目前為繁體中文。

**隱私：** 不連網、無追蹤；排版只存在本機。

**AI 輔助聲明：** 本專案的程式碼大部分由 Claude（Anthropic）在 JoshuaLu 的指示下協助產生，可能含有未被發現的錯誤。

**與 Apple 無關。** 「Launchpad」、「macOS」與「Liquid Glass」是 Apple Inc. 的商標或名稱。

**授權：** MIT。商業使用不需要許可；若打算商用，希望你能先聯絡我們並向貢獻者致意，這只是請求，不是授權條件。
