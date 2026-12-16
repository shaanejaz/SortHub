<p align="center"><img src="docs/icon.png" width="128" alt="SortHub icon"></p>

<h1 align="center">SortHub</h1>

<p align="center">
  <b>Turns a messy folder into a tidy one. You see every move first, and one click undoes it all.</b><br>
  Free and open source. Works entirely offline. For macOS 14 and later.
</p>

<p align="center">
  <a href="https://github.com/shaanejaz/SortHub/releases/latest/download/SortHub.dmg"><b>⬇ Download SortHub for Mac</b></a><br>
  <a href="#install">How to install</a> ・ <a href="#what-it-can-and-cant-do-on-your-mac">Is it safe?</a> ・ <a href="#build-it-yourself">Build it yourself</a><br>
  <sub>Made by <a href="https://www.linkedin.com/in/shaanejaz">Shaan Ejaz</a></sub>
</p>

<p align="center"><img src="docs/sorting.webp" width="860" alt="Files swirl in a storm and fly into folders named Images, Videos, Audio and so on, while a counter runs to 100,000"></p>

<p align="center"><sub>100,000 dummy files being sorted by type. The film is shortened: on an M4 Mac it really takes about 12 seconds.</sub></p>

## What it does

1. **Choose a folder**, such as Downloads, or drop it on the window.
2. **Look at the plan.** SortHub shows which file would go where. Untick anything you want left alone. Nothing has moved yet.
3. **Click Organize.** Files go into their folders. Changed your mind? Click **Undo**, even days later from History.

| Sort by | Folders you get |
| --- | --- |
| **Type** | Images, Videos, Audio, Documents, PDFs, Spreadsheets, Presentations, Archives, Code, Installers, Fonts, Others |
| **Date** | `2026`, `2026-03` or `2026/03`, from the date created, modified or added |
| **Size** | Small, Medium, Large, Huge, with limits you can change |
| **Two at once** | For example `2026/Images` or `Images/Large` |

<p align="center"><img src="docs/review.webp" width="49%" alt="The plan: a card for each folder, with the number of files going in"> <img src="docs/files.webp" width="49%" alt="The list of files going into Images, each with a checkbox"></p>

## Install

1. **[Download SortHub](https://github.com/shaanejaz/SortHub/releases/latest/download/SortHub.dmg)**, open it, and drag SortHub into **Applications**.
2. The first time you open it, macOS stops it. **That's expected**, and the reason is below. Let it open once like this:

<p align="center"><img src="docs/install.webp" width="860" alt="Three windows. First alert: click Done, not the blue Move to Bin button. System Settings, Privacy and Security: click Open Anyway. Second alert: click Open Anyway, not the blue button."></p>

- **Don't click the blue button.** In both alerts it's **Move to Bin** (or **Move to Trash**), which removes SortHub.
- **Open Anyway** is in **System Settings → Privacy & Security**, near the bottom. It's there for about an hour after macOS stops the app. If it's gone, open SortHub again.
- **On macOS 14** there's a shorter way: right-click SortHub in Applications, choose **Open**, then **Open** again.

From then on it opens like any other app. To update, download the new version and replace the old one. macOS may ask once more.

### Why does macOS warn me?

To have an app checked by Apple, its developer needs a paid yearly Apple Developer membership. SortHub is free and doesn't have one, so macOS can't tell you who made it. The warning doesn't mean something bad was found. It means **nobody at Apple has looked**.

You don't have to take our word for it. You can:

- **Read the code.** All of it is in this repository.
- **Build it yourself.** Apps you build on your own Mac open without the warning. [Here's how](#build-it-yourself).
- **Check the download.** Each [release](https://github.com/shaanejaz/SortHub/releases) lists the SHA-256 of its download. Compare it with yours:

  ```bash
  shasum -a 256 ~/Downloads/SortHub.dmg
  ```

If that doesn't convince you, don't install it. That's a reasonable choice.

## What it can and can't do on your Mac

SortHub runs in the macOS App Sandbox, so macOS itself enforces the first two. The rest is how the app is written, and you can check it in the code.

| What | What SortHub does |
| --- | --- |
| **Internet** | None. It has no network permission, so macOS blocks any connection. No accounts, analytics or automatic update checks. The links under Support open in your browser |
| **Your folders** | Only the ones you choose. It remembers them so that undo and recent folders work |
| **File contents** | Never read. It looks at names, sizes and dates |
| **Screen Recording, Accessibility, Full Disk Access** | Never asked for |
| **Overwriting** | Never. If a name is taken, the file becomes `name 2.ext` |
| **Deleting** | Never your files. After sorting it offers to move emptied folders to the Trash, and asks first. Undo also removes the folders SortHub made, if they're empty |
| **What it saves** | A list of moves, with file names and locations, so it can undo them. It stays on your Mac and you can remove entries in History |

To see the permissions for yourself, run this. The list has no `network` entry:

```bash
codesign -d --entitlements - /Applications/SortHub.app
```

**It leaves these alone:** hidden files, apps, links, unfinished downloads and code projects. It refuses to sort system folders, your Library and your whole home folder.

## Good to know before you use it

- **This is an early version.** It has automated tests, including moving 100,000 files and putting them back, but few people have used it yet. Keep a backup of anything you can't lose, as with any app that moves files.
- **Tested on** an Apple silicon Mac with macOS 15. The download also contains an Intel version, which hasn't been tried on a real Intel Mac.
- **Undo can't find files you've since moved elsewhere or deleted.** It puts back the rest and tells you which ones it missed. Files you only renamed go back under their new name, except on USB sticks and network disks, where SortHub can't be sure it's the same file. If you've sorted a folder twice, undo the later one first.
- **Subfolders are included** unless you turn that off in Settings. Files come out of their old subfolders into the new ones.

Found a problem? [Open an issue](https://github.com/shaanejaz/SortHub/issues) and say what you sorted, what you expected and what happened. Leave out private file names.

## Uninstall

Click **Undo** first if you want files back where they were, as the list of moves goes too. Then move SortHub to the Trash, and delete its saved data:

```bash
rm -rf ~/Library/Containers/app.sorthub.SortHub
```

## Build it yourself

Needs Xcode 16 or later, and nothing else. It was made with Xcode 26, so use that if an older one gives you trouble.

```bash
git clone https://github.com/shaanejaz/SortHub.git
cd SortHub
./Scripts/run.sh
```

To try it on dummy files first, this makes a messy folder in `SampleData/`:

```bash
./Scripts/make-sample-folder.sh
```

<details>
<summary><b>For developers: how it works, and the tests</b></summary>

<br>

`FileScanner → FileCategorizer → SortPlanner → (you review) → FileMover → UndoManagerService`

| Folder | Holds |
| --- | --- |
| `SortHub/Models` | Plain data: files, rules, plans, history |
| `SortHub/Services` | Scanning, planning, moving and undoing. Only `DiskOperations` and `EmptyFolderCleaner` change your files |
| `SortHub/ViewModels` | State for the window |
| `SortHub/Views` | The interface, in SwiftUI. `Views/Storm` is the animation, in Metal |

- **Moves are logged before they happen.** If the log can't be written, nothing moves. After a crash, the next launch works out what was done, so it can still be undone.
- **Checking for an existing file and renaming are a single step** (`renamex_np` with `RENAME_EXCL`), so a file that appears at the last moment can't be overwritten. Some USB and network disks don't support that. There, SortHub checks first and then moves.
- **The animation runs on its own thread** and is worked out from the time alone, so moving files can't make it stutter.

```bash
xcodebuild test -project SortHub.xcodeproj -scheme SortHub -derivedDataPath build
```

Tests run inside the app's sandbox on temporary files, so they can't reach your own folders. They take about two minutes. Put `TEST_RUNNER_FULL_SIZE=1` in front to run the large ones with 100,000 files instead of 5,000.

`Scripts/make-dmg.sh` packs the app for download, with the install steps in its window. `Scripts/make-icon.sh` redraws the icon and `Scripts/make-readme-pictures.sh` the pictures above, both from the app's own artwork.

</details>

## Made by

**Shaan Ejaz** ・ [LinkedIn](https://www.linkedin.com/in/shaanejaz) ・ [GitHub](https://github.com/shaanejaz)

I believe an app should earn your trust before it touches your files. So SortHub shows you every move before making it, lets you take it all back, and keeps everything on your Mac. Tidying up should also be a little fun, which is why there's a storm.

**Let's talk.** If SortHub cleaned up a folder you'd been avoiding, or you have an idea for what it should do next, [message me on LinkedIn](https://www.linkedin.com/in/shaanejaz). If you'd like more people to find it, give this page a ⭐ at the top.

## License

[MIT](LICENSE). Use it, change it and share it, as long as you keep the license notice. It comes without any warranty.
