![NotePeek — Apple Notes, one click from your menu bar](docs/banner.png)

# NotePeek

Keep a checklist above your browser, take notes during a call, or open a favorite without switching windows. NotePeek edits your existing Apple Notes.

## 01 · Menu bar editing

![Opening Sunday hike from the menu bar, editing the note and seeing the change in a simulated Apple Notes window](docs/demo.gif)

*These demos use the NotePeek editor with fictional notes. The desktop, window movements and Apple Notes sync are simulated. Timing is illustrative. On one Mac the local write and readback took about 0.64 seconds after the 0.65-second autosave pause. iCloud delivery and screen redraw times vary.*

## 02 · Floating notes

Click the arrow beside a timestamp or right-click a note and choose **Float Note**. Drag the window by its Mac title bar. Resize it, pin it above other apps, collapse it, or pick a color. Click its yellow dock icon in the menu to return it. **Dock All** appears when multiple notes are floating. Window placement, color and pin settings are local to this Mac.

![Floating a note from the menu bar, dragging it by its title bar, and docking it from the menu](docs/floating.gif)

## 03 · Formatting and pinning the toolbar

Click **Aa** and choose **Pin toolbar** to keep formatting controls above the title. Select text to apply bold, italics, underline, or strikethrough. With the toolbar pinned, **Aa** still opens text size and color options. Click the crossed-out pin to hide the toolbar again.

![Pinning the formatting toolbar, selecting text, applying bold and underline, then unpinning the toolbar](docs/styling.gif)

## Light and dark mode

<p><img src="docs/light.png" alt="Light menu" width="32%"> <img src="docs/dark.png" alt="Dark menu" width="32%"> <img src="docs/floating.png" alt="Floating note editor" width="32%"></p>

## Getting started

This is an early source release (v0.4). Build it locally using the [build instructions](#build). There is no notarized download. Start with a disposable note. Edits and deletions affect your real Notes account and synced devices.

## Use

Open NotePeek from the build folder or drag it into Applications and launch it there, then click the note symbol in the menu bar. Allow Automation control of Notes if prompted. You can revisit this in System Settings → Privacy & Security → Automation. The app has no Dock window. Reopening NotePeek from Finder also opens the panel.

Search **titles**, choose a recent note or browse folders. Use the star to favorite a note. New notes go to the default Notes account and folder. Select body text and click **Aa** to format it. Pin the toolbar for persistent access. Settings includes appearance, recent note count, timestamps and optional launch at login. Right-click the menu bar icon to quit.

Drag favorites to reorder them. In Settings, choose a menu bar icon and customize the in-app New Note (⌘N) and Float/Dock (⌘D) shortcuts. These work only within NotePeek.

Type `[]` followed by a space to start a checkbox. Click a leading ☐ or ☑ to toggle it. These are portable text symbols in Apple Notes. Use the checklist button at the start of a line, or type `-`, `1.`, `#` or `##` followed by a space for lists and headings.

## Save and recovery

The editor queues saves after a short pause and flushes changes on Back or popover dismissal. Look for the saved indicator. If a save fails or a conflict is detected, copy the unsaved text before reloading. Drafts exist only in memory. If an operation times out, check Apple Notes before recreating a note.

Deletion requires confirmation and affects the original note on synced devices. Use Apple Notes for recovery from Recently Deleted when the account supports it. NotePeek has no separate backup or undo for deletion.

## Limitations

- Apple Notes exposes HTML through automation. Notes can normalize fonts, highlights and lists. Unsupported markup, attachments and shared notes are routed to Apple Notes. Locked notes are excluded. The HTML interface may not expose every special feature, so edit important checklists, collaboration content and complex documents in Notes itself.
- Saves compare the last known HTML with the current note before writing. This is not an atomic lock. Avoid simultaneous edits in multiple apps.
- Large accounts and folder enumeration can take time. Recent titles refresh on reopening the home panel or through Settings. An open editor retains its working copy.
- No analytics or separate on-disk library. Optional GitHub update checks request the latest published release at launch at most once a day, or manually from Settings. They send no notes and never install software. Settings and favorite identifiers use UserDefaults. Apple Notes handles account sync. The local app uses ad hoc signing and is not sandboxed or notarized. Rebuilding can trigger a new Automation prompt.

## Build

Requires macOS with Swift, Xcode command line tools and the macOS SDK. Developed on Apple silicon with macOS 27. The deployment target is macOS 14, untested on older releases.

Clone this repository and run these commands from the project directory.

    ./build.sh
    open "$TMPDIR/NotePeek-build/NotePeek.app"

Quit any running instance before installing a replacement. The build produces a single-architecture app. No Apple Developer account or third-party runtime dependency is required.

## Packaging

Run `./package.sh` for a local DMG under `$TMPDIR/NotePeek-build`. For public distribution set `DEVELOPER_ID` to your Developer ID Application signing identity and `NOTARY_PROFILE` to a configured notarytool keychain profile. This optional signing and notarization path still needs verification with distribution credentials.

## Source and tests

- main.swift implements the AppKit status item, popover, preferences, login option and local WebKit bridge.
- index.html contains the interface and editor. The web view uses a nonpersistent data store, a restrictive content policy and local navigation only.
- Notes.js runs in the macOS JavaScript for Automation environment through osascript. Data is JSON-encoded and passed through a pipe.
- Tests/editor.cjs uses local Chrome and playwright-core with an isolated mock bridge. It does not contact Apple Notes. To run with Node installed, install playwright-core as a development dependency and execute node Tests/editor.cjs here.
- The optional --show --check arguments open the installed panel and check list and folder access. Only a status is written to the temporary NotePeek-check.txt file.

## Changes in 0.2

The panel sizes to its contents and shows progress while loading. Right-click a note row to request deletion and confirm it by name. The companion checks the title and modification date for list deletions, or the original HTML for editor deletions. After Notes accepts the request, the list updates locally. Notes in folders named “Recently Deleted” are excluded. This folder-name check assumes English. Restored items deleted from NotePeek may require reopening the app to reappear.

## Changes in 0.3

Select text in the note body and use Command-B, Command-I or Command-U. The Aa swatches change foreground text color. The eraser clears formatting on selected text. Apple Notes drops HTML background highlights during automation imports. For native highlighting, open the note in Notes using the arrow button.

## License

[MIT](LICENSE). NotePeek is an independent project and is not affiliated with Apple.
