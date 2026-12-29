# EyeBar

**English** | [简体中文](README.md)

A black floating bar centered at the top of the screen on macOS, with a built-in app switcher and clipboard history panel:

- **By default**: shows the current time `HH:mm` (hours:minutes)
- **Hover**: the bar smoothly expands; by default it opens the **clipboard history** (see step 2 under "Usage"), or change "Top bar expanded content" to "Background apps" in Settings to show a switchable app list matching `Command + Tab` — each app card shows a **window preview** as its main area, with the app icon **centered** on top of the preview and an order number (1, 2, 3…) in the top-left corner
- **Clipboard history (default expanded content)**: automatically keeps the 9 most recent clipboard entries (text / image / file / other), with an "All / Text / Images / Files" category bar at the top; clicking an entry writes it back to the system clipboard and pastes it into the current app (simulated `⌘V`, requires Accessibility permission; without it the item is only copied); while hovered you can also press `1`–`9` to pick an entry. Text is trimmed of leading/trailing whitespace and deduplicated by displayed content; history lives only in memory and is cleared when EyeBar quits
- **Click a card**: switches directly to that app
- **Move the mouse away**: collapses back to the time capsule
- **Hotkey panel**: `⌥Tab` by default opens the top bar panel; when the top bar expanded content is "Background apps" it is the app switcher — hold `⌥` and tap `Tab` to move forward (the first app is selected by default), release `⌥` to switch immediately, and press `⌥+number` while open to switch directly; when it is "Clipboard" (default) it opens the clipboard history panel, and every hotkey open starts from the "All" category, where `Tab` cycles through the four categories
- **Take over `⌘Tab`**: intercepts events (CGEventTap) to swallow `⌘Tab` before the system does and opens EyeBar's own switcher in the **center of the screen**, so the **system app switcher no longer appears**; hold `⌘` and tap `Tab` to move forward, `⌘⇧Tab` to move backward, release `⌘` to switch, `⌘+number` to switch directly. Requires Accessibility permission (plus Input Monitoring on macOS 15+); without it, EyeBar falls back to `⌥Tab` only. The `⌘Tab` panel always shows background apps, regardless of "Top bar expanded content"
- **Layout**: Settings lets you choose the layout for the "Top bar" and the "⌘Tab panel" separately, horizontal by default (the top bar layout only applies in Background apps mode). Horizontal is a row of preview cards; vertical is one row per app with "preview thumbnail on the left (number in the top-left + centered icon) + app name on the right"
- **Launch at login**: registers itself as a login item on first launch (`SMAppService`); can be toggled in the Settings window afterwards
- **Hover number-key switching**: once the hover panel is expanded, pressing `1`–`9` switches immediately to the app with that number (in clipboard mode it selects and pastes that clipboard entry); when the panel is collapsed (hidden), number keys do nothing
- **Preview cards (Background apps mode / `⌘Tab` panel)**: shows all regular running apps (apps without visible windows are no longer hidden), up to 9, with no app names; apps with a visible window show a window preview (app icon centered on top), while apps without a visible window / without Screen Recording permission / whose capture fails show only the app icon
- **Top-attached translucent style**: sits flush against the top edge of the screen, square top-left/top-right corners and rounded bottom corners, no border, shadow, or dividers; background is 85% opaque by default (slightly showing the desktop), adjustable in Settings (30%–100%, 100% is solid black)
- **Switchable to "dynamic little eyes"**: they blink, look left and right, occasionally spin, and turn into rounded rectangles
- **Settings window**: grouped into four sections by function: "Appearance" (display content / background opacity / top bar expanded content / layout), "Hotkeys" (top bar hotkey / ⌘Tab takeover), "Permissions" (Accessibility / Screen Recording), and "General" (launch at login)

The `⌥Tab` hotkey is based on Carbon global hotkeys, requires no Accessibility permission, and does not steal focus from the current app. **Taking over `⌘Tab`** requires Accessibility permission (plus Input Monitoring on macOS 15+): a system permission prompt appears at launch, or click "Open System Settings" in the Settings window and then "Check Again" after granting; without permission no keys are intercepted and the system switcher keeps working, with `⌥Tab` unaffected. **App previews** require Screen Recording permission (macOS 14+): the first time a panel expands, a system prompt appears, or click "Open System Settings" in the Settings window and grant it (restart EyeBar afterwards); without it cards show only app icons. **Clipboard auto-paste** (simulated `⌘V`) also requires Accessibility permission; without it, clicking a clipboard entry only writes it back to the system clipboard without pasting — recording clipboard history itself requires no permissions.

## Previews

| Collapsed (default `HH:mm`) | Hover (default: clipboard history) |
| --- | --- |
| ![Collapsed](docs/preview-collapsed-black.png) | ![Clipboard history](docs/preview-clipboard.png) |

| Background apps mode (window previews + centered icons) | Clipboard category (Text) |
| --- | --- |
| ![Background apps mode](docs/preview-expanded-centered.png) | ![Clipboard category](docs/preview-clipboard-text.png) |

| Dynamic little eyes | Settings |
| --- | --- |
| ![Dynamic little eyes](docs/preview-eyes-black.png) | ![Settings](docs/preview-settings-previews.png) |

## Usage

1. Run it (see "Build & Run" below)
2. The bar appears centered at the top of the main screen:
   - Shows `HH:mm` by default
   - Hover over the bar → it expands and opens a panel. By default it shows **clipboard history**; after changing Settings → Appearance → Top bar expanded content to **Background apps**, it shows app preview cards
   - **Clipboard history (default)**:
     - Keeps the 9 most recent copied items (text / image / file / other); history lives only in memory and is cleared when EyeBar quits
     - Text has leading/trailing whitespace stripped (spaces / newlines / tabs): the list display, character count, and text written back to the clipboard all use the trimmed content; RTF / HTML are trimmed in sync while preserving the rest of the rich-text styles
     - Deduplicated by displayed content: copying the same content again does not add a new entry; the old entry is removed and the new copy goes to the top with a refreshed time
     - The "All / Text / Images / Files" category bar at the top filters on click; numbers re-number per current category and the window height adjusts accordingly; after the panel collapses, hovering in again returns to the "All" category
     - Text rows show title, relative time, and character count; image rows show a thumbnail, relative time, and dimensions; empty categories show placeholder text
     - Hover an item → highlight; click an item → writes it back to the system clipboard and collapses the panel, then pastes into the current app (simulated `⌘V`, requires Accessibility permission; without it only copies, no paste)
     - Press `1`–`9` while the panel is open → selects that clipboard entry (also writes back and pastes); number keys do nothing when the panel is collapsed (hidden)
     - The list refreshes live while the panel is open and the clipboard changes
     - Hovering the bar or pressing the top bar hotkey (default `⌥Tab`) in clipboard mode opens the clipboard panel: every open starts from the "All" category with the first entry selected; hold `⌥` and tap `Tab` to cycle categories "All → Text → Images → Files → All", release `⌥` to select and paste the current entry; while open, `⌥` + `1`–`9` selects that entry directly, `Esc` cancels. When the clipboard is empty the panel still opens with placeholder text; if you press the hotkey right after copying, the entry is synced into the open panel and selected as soon as background parsing finishes
   - **Background apps (set "Top bar expanded content" to "Background apps" in Settings)**:
     - Shows app preview cards when expanded (ordered like `Command + Tab`, most recently used on the left)
     - Each card's main area is the preview of the app's frontmost visible window, with the app icon centered on top, a 1-based order number in the top-left corner, and no app names
     - Shows all regular running apps, up to 9; apps without visible windows are no longer hidden and show only the app icon
     - Hover a card → the card enlarges and gets a white highlight border
     - Click a card → switches to that app immediately and collapses the bar
     - Press `1`–`9` while the panel is open → switches to that app immediately; number keys do nothing when the panel is collapsed (hidden)
     - Without Screen Recording permission: the first expansion triggers a system prompt and cards show only app icons; after granting and restarting EyeBar, window previews appear
3. Hotkey panel (default `⌥Tab`):
   - When top bar expanded content is "Clipboard" (default), `⌥Tab` opens the clipboard history panel (`Tab` switches categories, see above)
   - When it is "Background apps", `⌥Tab` opens the app switcher panel with the first app selected by default
   - Hold `⌥` and each `Tab` press moves forward one (wrapping from the last back to the first)
   - Release `⌥` → switches immediately to the selected app (in clipboard mode selects and pastes the current entry)
   - While open, `⌥` + `1`–`9` → switches immediately to that app (in clipboard mode selects and pastes that entry), without releasing `⌥`; the number key used for selection is swallowed by EyeBar and is not typed into the focused app's input field
   - Press `Esc` while open to cancel this switch
   - Global hotkeys are based on Carbon Event HotKey; no Accessibility permission needed
4. Take over `⌘Tab` (on by default, can be turned off in Settings):
   - `⌘Tab` opens EyeBar's switcher in the **center of the screen** (rounded corners, floating above all windows, same position as the system switcher), second app selected by default (the first is usually the current frontmost app, so releasing `⌘` immediately switches back to the previous app; with fewer than 2 apps the first is selected); the key is swallowed by EyeBar so the **system app switcher no longer appears**
   - The `⌘Tab` panel always shows background apps, unaffected by the "Top bar expanded content" setting
   - Hold `⌘` and each `Tab` press moves forward one (wrapping to the first at the end); `⌘⇧Tab` moves backward
   - Release `⌘` → switches immediately to the selected app
   - While open, `⌘` + `1`–`9` → switches immediately to that app, without releasing `⌘`
   - Press `Esc` while open to cancel this switch
   - Requires Accessibility permission (plus Input Monitoring on macOS 15+); without it no keys are intercepted and the system switcher keeps working
   - Only `⌘Tab` / `⌘⇧Tab` are taken over; Tab combos with `⌃` or `⌥`, and `⌘Tab` while recording a hotkey, pass through untouched
   - Not intercepted while the bar is hidden (menu bar "Hide Bar"); `⌘Tab` reverts to system behavior
5. There is an **eye icon** in the menu bar; its menu lets you:
   - Hide / Show the bar
   - Refresh app list
   - **Settings…** (shortcut `⌘,`)
   - Quit EyeBar
6. Settings window, grouped into four sections:
   - **Appearance**
     - **Display content**: **Time** (shows `HH:mm` by default; tick "Show seconds" for `HH:mm:ss`, capsule width adapts automatically) or **Dynamic little eyes** (shows two little white eyes instead of time: random blinking, occasional single-eye wink; gaze left/right / up/down and an occasional full spin; occasional head tilt; the small dots smoothly morph into rounded-rectangle eyes)
     - **Background opacity**: slider 30%–100%, default 85% (slightly showing the desktop; 100% is solid black)
     - **Top bar expanded content**: **Background apps** / **Clipboard**, default Clipboard
       - **Clipboard**: hover or the top bar hotkey expands the 9 most recent clipboard entries (text / image / file / other); the "All / Text / Images / Files" category bar at the top filters on click (numbers re-number per current category, window height adjusts accordingly); whether opened by hovering or via the top bar hotkey (`⌥Tab`), it always returns to the "All" category first, and `Tab` then cycles through the four categories. Text is trimmed of leading/trailing whitespace and deduplicated by displayed content; history lives only in memory and is cleared when EyeBar quits, never written to disk. Each row has a vertically centered circular number badge on the left (17pt large monospaced digits), a 15pt title, and a small time and character-count hint. Clicking an entry (or pressing `1`–`9` while expanded) writes it back to the system clipboard and auto-pastes into the current app (simulated `⌘V`, requires Accessibility permission; without it only copies); the list refreshes live while the panel is open and the clipboard changes
       - **Background apps**: shows running apps; the ⌘Tab panel always shows background apps and is unaffected by this setting
     - **Layout**
       - **Top bar**: the panel expanded by hover / hotkey, horizontal / vertical, horizontal by default (shown only in Background apps mode)
       - **⌘Tab panel**: the panel in the center of the screen, horizontal / vertical, horizontal by default
       - Horizontal: a row of preview cards (preview + centered icon + number in the top-left); vertical: each row has the preview thumbnail on the left (number in the top-left + centered icon) and the app name on the right
       - Changes apply immediately; an open panel re-lays out in the new style
   - **Hotkeys**
     - **Top bar hotkey** (same rules as SnapBar hotkeys)
       - Click the record button and press a key combo to set it; regular keys need at least one modifier (`⌘⌥⌃⇧`), `F1`–`F20` work alone
       - `Delete` clears the current hotkey, `Esc` cancels recording, conflicts are detected automatically
       - After "Clear", the global hotkey is off (hover switching still works); "Restore Default Hotkey" restores `⌥Tab`
       - Config is saved to `~/Library/Application Support/EyeBar/hotkeys.json`
     - **⌘Tab takeover**
       - Tick "Take over ⌘Tab (use EyeBar instead of the system app switcher)", on by default
   - **Permissions**
     - **Accessibility permission**: needed both for ⌘Tab takeover and for clipboard auto-paste (simulated `⌘V`); shows "Granted, ⌘Tab active / Granted, click 'Check Again' to apply / Not granted"; "Open System Settings" jumps to "Privacy & Security → Accessibility"; after granting, click "Check Again" to enable immediately without a restart (clipboard auto-paste also takes effect immediately; without it only copies, no paste)
     - **Screen Recording permission**: only needed for window previews in Background apps mode / the `⌘Tab` panel; shows "Granted / Not granted"; "Open System Settings" jumps to "Privacy & Security → Screen Recording", "Check Again" refreshes the status (restart EyeBar after granting)
   - **General**
     - **Launch EyeBar at login**: ticking registers / unregisters the login item (macOS 13+ `SMAppService`); the state follows the system
   - All changes apply immediately and are saved automatically, no restart needed (except Screen Recording permission changes)
   - First launch turns on "Launch at login" automatically; running directly from the `build/` directory does not register a login item

> On regular displays the bar sits flush against the very top of the screen (covering the center of the menu bar, solid black with no border); on MacBooks with a notch it is placed just below the notch so the notch does not cover it.

## Build & Run

Requirements: macOS 13 or later with Xcode Command Line Tools installed (`xcode-select --install`). Window previews use ScreenCaptureKit (macOS 14+ API) and require Screen Recording permission; on macOS 13 cards show only app icons. The `⌥Tab` hotkey needs no permissions; taking over `⌘Tab` requires Accessibility permission (plus Input Monitoring on macOS 15+). Recording clipboard history needs no permissions; clicking a clipboard entry to auto-paste (simulated `⌘V`) requires Accessibility permission, and without it only copies.

```bash
# Build and launch (development; quits any old EyeBar process first)
./run.sh

# Build only; output at build/EyeBar.app
./build.sh

# Install to /Applications and launch
./install.sh
```

You can also just double-click `build/EyeBar.app` to run it.

Launch at login: the first launch from `/Applications/EyeBar.app` registers it as a login item automatically; you can also tick "Launch EyeBar at login" in the EyeBar Settings window, or add it manually in "System Settings → General → Login Items & Extensions".

## Implementation Notes

- **Pure native AppKit**: no third-party dependencies; compiled and bundled directly with `swiftc`.
- **Non-activating**: the bar uses `NSPanel` (`.nonactivatingPanel`, `canBecomeKey = false`), so hovering/clicking never steals focus from the current app.
- **Hover detection**: periodically reads the global mouse position (`NSEvent.mouseLocation`) to detect enter/leave, avoiding lost events from transparent views or window animations. Hover is evaluated against the animation's final target frame, with a 0.2 s leave grace period so expanding/collapsing does not bounce.
- **Card hover highlight**: mouse coordinates are converted via `NSWindow.convertPoint(fromScreen:)` into window coordinates and then content-view coordinates to hit-test cards (`iconIndex`, with a 3pt buffer at card boundaries to keep the highlight from flickering); the hovered card enlarges slightly with a white border, cleared as soon as the mouse leaves.
- **Stable, flicker-free**: expand/collapse uses an ease-out curve without overshoot; window frames are quantized to even widths and integer heights anchored at the top center, and the clock text fills the width centered, eliminating per-frame rounding jitter.
- **Top-attached translucent style**: the window's top is anchored at the screen's top edge; the content layer background is black with adjustable alpha (`NSColor.black.withAlphaComponent`, default 0.85), no border, `maskedCorners` keeps only the bottom corners, which adapt to height while expanding/collapsing. Window shadow is off (`hasShadow = false`) to avoid the system shadow showing a 1pt gray line at the top. Collapsed height is 24pt with a 13pt clock font. Hover detection includes the very top edge of the screen, so moving the mouse to the top triggers expansion.
- **App list and cap**: `currentApps()` returns all regular running apps (`activationPolicy == .regular` in `NSWorkspace.runningApplications`), sorted by MRU and capped at 9, matching numbers 1–9 and `⌥number` quick selection; apps without visible windows are no longer hidden. `CGWindowListCopyWindowInfo(.optionOnScreenOnly)` records each app's frontmost visible window ID (layer 0, non-transparent, reasonable size) purely for fetching previews.
- **Window preview cards**: `WindowPreviewProvider` uses ScreenCaptureKit (`SCShareableContent` + `SCScreenshotManager`, macOS 14+) to fetch thumbnails by window ID asynchronously (proportionally scaled to at most 264×176 px), cached in memory by window ID; expanding a panel shows the cache first and refreshes after. `AppIconView` is rewritten as a preview card: the main area is the preview (only the app icon when there is no visible window / not ready / not permitted), a 40pt app icon is centered on top with a shadow (visible even on bright previews), the order number is in the top-left, and hovering slightly enlarges the card with a white border. Requires Screen Recording permission: checked via `CGPreflightScreenCaptureAccess()`, and when not granted `CGRequestScreenCaptureAccess()` triggers the system prompt once.
- **App order**: the system has no public API for `Command + Tab`'s MRU order, so a most-recently-used list is maintained from `NSWorkspace` app-activation notifications (persisted to UserDefaults) and seeded at launch from the on-screen window order. In everyday use it closely matches the system `Command + Tab`.
- **Switching apps**: macOS 14+ uses `NSWorkspace.openApplication(configuration.activates = true)`; older systems fall back to `NSRunningApplication.activate(options:)`.
- **Hotkey panel**: registers global hotkeys with Carbon `RegisterEventHotKey` (default `⌥Tab`, no Accessibility permission); while the panel is open it temporarily registers `⌥1–9` and `ESC` hotkeys and unregisters them on close (a temporary hotkey that triggered an action stays registered until its key is released, with a 1.5 s fallback check — if the physical key is still held down at that point the timeout is extended until it is actually released — so the key never leaks into the focused app and types a digit into its input field; before a new session registers its own, remaining temporary hotkeys are released unless their physical key is still held down; if the new session registers the same combo, it reuses that temporary hotkey ID and replaces the handler, so Carbon never rejects a duplicate registration; if the key is still physically held when a session ends and would unregister it, it is moved back to waiting-for-release instead; a modifier+digit hotkey that triggered also temporarily registers the same digit with every proper subset of its modifiers (including none), so key repeats stay swallowed if all or some modifiers are released first); polls physical modifier state via `CGEventSource.flagsState` and commits the selected app on `⌥` release (selects the current entry in clipboard mode). Hotkey config follows SnapBar: record button, `Delete` to clear, `ESC` to cancel, modifier validation (regular keys need a modifier, `F1`–`F20` can stand alone), conflict detection, restore defaults, JSON persistence. When the clipboard history is empty the hotkey still opens the panel (showing placeholder text); if `switcherHotKeyEvent` finds a stale top-bar session whose panel is no longer expanded it ends it and opens a fresh one, so the hotkey never appears to do nothing; after waking from sleep `restoreHotKeysAfterWake` re-registers global hotkeys and reconfigures the ⌘Tab interceptor (`reconfigureCommandTabInterceptor()`, so a tap that was never started or had stopped is started again).
- **⌘Tab takeover**: `CommandTabInterceptor` uses `CGEvent.tapCreate` (`.cgSessionEventTap` + `.headInsertEventTap` + `.defaultTap`) to intercept keyboard events before the system; on `⌘Tab` / `⌘⇧Tab` it **returns `nil` to swallow the event**, so the system app switcher never appears; the callback only dispatches "down / up" to the main queue and does no UI work (avoiding tap timeouts), and immediately re-enables the tap on `tapDisabledByTimeout` / `tapDisabledByUserInput`. The switching session shares one state machine with `⌥Tab` (`openSwitcherSession`, using `target` to choose the top bar or the screen center; the centered ⌘Tab panel selects the second app by default, falling back to the first when fewer than 2 apps exist, while the top bar hotkey panel still selects the first), commits on `⌘` release, and the temporary number hotkeys carry the `⌘` modifier. Permission is checked with `AXIsProcessTrusted()` / `CGPreflightListenEventAccess()`; when not granted, `AXIsProcessTrustedWithOptions` and `CGRequestListenEventAccess()` trigger a system prompt once, and clicking "Check Again" after granting starts it immediately without a restart. Keys pass through while the bar is hidden, the toggle is off, or a hotkey is being recorded. In addition the tap health is checked every 2 seconds (`ensureRunning()`): an invalidated port is recreated and a disabled tap is re-enabled, and right after wake the interceptor is reconfigured and checked, so `⌘Tab` does not silently stop working after lock / sleep.
- **Hover number-key switching**: while the hover panel is expanded, number keys `1`–`9` without modifiers are temporarily registered via `RegisterEventHotKey`; pressing one switches to that app immediately (in clipboard mode selects that clipboard entry, writes it back, and pastes); on collapse / hide untriggered hotkeys are unregistered right away, so number keys do nothing while hidden; a digit that triggered a selection stays registered until its key is released (with a 1.5 s fallback check, extended while the physical key is still held down) and is then unregistered, so it never leaks into the focused input field. Entering an `⌥Tab` hotkey session first unregisters these hover number keys and hands over to `⌥number`.
- **Clipboard panel**: `ClipboardStore` first records the current clipboard contents as the first entry at init, then polls `NSPasteboard.general.changeCount` every 0.35 s, saving each copied item (text / image / file / other) as an in-memory entry with all original pasteboard types (max 9 entries, 64 MB payload cap per entry). The raw payload is read on a serial I/O queue (`ioQueue`) and parsing (`NSAttributedString` HTML / RTF import, image decoding and thumbnails) runs on a background serial parse queue (`parseQueue`); the result is written to history on the main thread: importing large rich text can take seconds, and moving it off the main thread keeps hotkeys and the UI responsive right after a copy; only one capture runs at a time, and if more changes arrive meanwhile a pending flag makes it run once more for the latest content when done. The same `ioQueue` serializes the `write()` write-back with capture reads, so a read always sees complete old or new contents; a write bumps `writeGeneration` and clears pending, and a capture started before the write that finishes afterwards sees its generation is stale and is dropped, so the write-back itself is never recorded as a new copy. File detection takes priority over text: when Finder copies a file the pasteboard carries both `public.file-url` and the filename as plain text, so `makeItem` checks for a file first to avoid misclassifying it as text (with legacy `NSFilenamesPboardType` as fallback). Text entries have leading/trailing whitespace stripped (spaces / newlines / tabs): list display, character count, and text written back to the clipboard all use the trimmed content, and RTF / HTML are trimmed in sync while preserving the rest of the rich-text styles; whitespace-only text is not recorded by itself, but if the same pasteboard also carries an image (blank text + image data) it falls through to image detection. Deduplication is by **displayed content**: text by displayed text, images by a pixel-content digest (the same image copied as PNG / TIFF etc. is recognized as one entry), files by standardized path, others by types and data digest; if the list already has the same content, no new entry is added — the old entry is removed and this copy goes to the top with a refreshed time. `ClipboardListView` has a four-way category bar at the top and renders text rows or image preview rows by entry type below; each row has a circular number badge on the left (`17pt` monospaced digits, white border), with the body starting to its right. When hovering expands the clipboard (`expand()`) or the top bar hotkey opens it (`beginKeyboardSwitcher()`), `ClipboardStore.filter` is first silently reset to "All", so the category from the previous expansion / session is not kept; `Tab` within a session no longer moves between entries but calls `cycleClipboardCategory()` to cycle "All → Text → Images → Files → All", rebuilding the visible list, resetting selection to the first entry, re-registering number hotkeys for the new count, and animating the window height after a category switch. When the clipboard is empty the hotkey still expands the panel with placeholder text; if a new entry is captured in the background while a hotkey session is open (`syncOpenClipboardSessionItems`), the latest list is synced into the session and the first entry selected, so copying and immediately pressing the hotkey still shows and pastes the newest content.
- **Clipboard auto-paste**: after a click or hotkey commit, `selectClipboardItem` first calls `ClipboardStore.write` to write the saved original payload back to the system clipboard (`writeObjects` only appends and does not clear, so `clearContents()` must come first; both run on `ioQueue` serialized with background capture reads, so multi-type entries never interleave with a read; all types are packed into an `NSPasteboardItem` and written with one `writeObjects`, and `lastChangeCount` is synced so the write-back is not recorded as a new copy) and collapses the panel; 0.24 s later `ClipboardPaster` uses `CGEvent` (with a `.combinedSessionState` source and a 15 ms gap between key down and key up) to send a simulated `⌘V` to the frontmost app; if `⌥` / `⌃` / `⇧` are still physically held (for example right after picking with `⌥number`), it retries every 0.08 s until the modifiers are released before pasting (up to about 0.8 s; if the modifiers are still held after that, the automatic paste is abandoned rather than risking an `⌥⌘V`-style shortcut — the entry is already written to the clipboard and can be pasted manually); each new selection bumps a paste generation so any pending retry chain from a previous selection is discarded and never pastes twice. Simulated key presses require Accessibility or system-granted event-posting permission (`AXIsProcessTrusted()` / `CGPreflightPostEventAccess()`); without it only the clipboard is written and no key is sent.
- **Dynamic little eyes**: two `CALayer`s are driven by a 30fps `Timer` state machine, running only while "little eyes" mode is visible; the timer stops in time mode, using no extra CPU.
- **Center-of-screen panel**: `CenterSwitcherPanel` is a separate `NSPanel` (borderless, non-activating, same level as the top bar) centered on the main screen according to content size; `SwitcherListView` handles item layout (horizontal card row / vertical "thumbnail + app name" list) shared by the top bar and the centered panel. During a ⌘Tab session, moving the mouse in the panel follows the highlight (it does not override keyboard selection while the mouse is still), and clicking a card switches directly too.
- **Settings persistence**: display mode, "Show seconds", "Background opacity", "Take over ⌘Tab", "Top bar expanded content", and the top / center layouts are stored in UserDefaults and notify the bar via `NotificationCenter` for live refresh; hotkey config is stored in `~/Library/Application Support/EyeBar/hotkeys.json`; launch-at-login state is stored by the system (`SMAppService.mainApp.status`).
- **Multiple displays**: the bar is always shown centered at the top of the main screen.

## Project Structure

```
EyeBar/
├── Sources/
│   ├── main.swift                     # Entry point (accessory mode, no Dock icon)
│   ├── AppDelegate.swift              # Menu bar icon and menu
│   ├── BarPanel.swift                 # Floating window (non-activating, always on top, visible over full screen)
│   ├── BarController.swift            # Positioning, clock, hover/expand/collapse, frame animation, hotkey switching, settings wiring
│   ├── BarContentView.swift           # Bar content layout (clock, dynamic little eyes, preview card row / clipboard list)
│   ├── EyesView.swift                 # Dynamic little eyes (blink, gaze, morph, tilt)
│   ├── AppIconView.swift              # A single app item (card / vertical row styles; preview, centered icon, number, hover highlight)
│   ├── AppListProvider.swift          # MRU app list in Cmd+Tab order + visible window IDs
│   ├── WindowPreviewProvider.swift    # ScreenCaptureKit window preview fetch / cache / permission check
│   ├── AppActivator.swift             # Bring frontmost app to front
│   ├── ClipboardStore.swift           # Clipboard history (poll changes, trim whitespace, dedupe by content, in-memory only, max 9)
│   ├── ClipboardListView.swift        # Clipboard panel (category bar at top + text rows / image preview rows)
│   ├── ClipboardPaster.swift          # Simulate ⌘V paste into the current app
│   ├── HotKey.swift                   # Hotkey config / record validation / conflict detection / persistence / Carbon global hotkeys
│   ├── CommandTabInterceptor.swift    # Event interception to take over ⌘Tab (swallow key, block system switcher)
│   ├── CenterSwitcherPanel.swift      # ⌘Tab switcher panel centered on screen
│   ├── SwitcherListView.swift         # App item list (horizontal cards / vertical thumbnail + app name)
│   ├── SwitcherMetrics.swift          # Geometry constants for cards and vertical rows
│   ├── AppSettings.swift              # ⌘Tab takeover toggle + layout + top content + launch at login (SMAppService)
│   ├── DisplaySettings.swift          # Display mode / show seconds / background opacity settings and persistence
│   └── SettingsWindowController.swift # Settings window (Appearance / Hotkeys / Permissions / General sections)
├── Resources/
│   ├── Info.plist
│   └── AppIcon.icns
├── Tools/
│   └── make_icon.swift                # Script to generate the app icon
├── docs/                              # UI preview screenshots
├── build.sh / run.sh / install.sh
├── README.md                          # 简体中文
└── README.en.md                       # English
```

## Debug Environment Variables

For development verification only:

| Variable | Purpose |
| --- | --- |
| `EYEBAR_DEBUG=1` | Print expand/collapse debug logs to stderr |
| `EYEBAR_DEBUG_HOLD_EXPANDED=1` | Force the expanded state (for screenshots) |
| `EYEBAR_DEBUG_HOVER=n` | With the above, force-highlight the nth icon |
| `EYEBAR_DEBUG_OPEN_SETTINGS=1` | Open the Settings window automatically at launch (for screenshots) |
| `EYEBAR_DEBUG_SWITCHER_TEST=cycle` | Open the app switcher automatically, cycle selection twice, then cancel (verify keyboard switching state) |
| `EYEBAR_DEBUG_SWITCHER_TEST=digit` | Open the app switcher and simulate pressing number 3 to switch immediately |
| `EYEBAR_DEBUG_SWITCHER_TEST=hoverdigit` | Expand via hover and simulate pressing number 2 to switch immediately (verify hover number-key path) |
| `EYEBAR_DEBUG_SWITCHER_TEST=cmdtab` | Simulate `⌘Tab` to open the center panel, forward 2, backward 1, then cancel (verify ⌘Tab session logic) |
| `EYEBAR_DEBUG_SWITCHER_TEST=centerhold` | Open the center panel and hold it (for screenshots, no auto-cancel) |
| `EYEBAR_DEBUG_SWITCHER_TEST=clipdigit` | Wait 4 s (you can copy something manually meanwhile), open the clipboard panel, and press number 3 |
| `EYEBAR_DEBUG_SWITCHER_TEST=cliptab` | Wait 6 s, open the clipboard panel and simulate 2 Tab presses cycling categories, keep expanded (for screenshots) |
| `EYEBAR_DEBUG_CLIP_CATEGORY=text\|image\|file` | Switch the clipboard panel to the given category 5 s after launch (for screenshots) |
| `EYEBAR_DEBUG_SKIP_PERMISSION_PROMPT=1` | Skip the Accessibility / Input Monitoring permission prompts at launch (for debug copies, keeps the permission list clean) |

## Uninstall

- Delete `/Applications/EyeBar.app` (or the `build/` directory);
- Clipboard history lives only in memory and is cleared when EyeBar quits; nothing is written to disk;
- Clear preferences: `defaults delete com.eyebar.EyeBar` (also clears display settings and recent app history);
- Remove hotkey config: delete `~/Library/Application Support/EyeBar/hotkeys.json`;
- Turn off launch at login: untick it in the EyeBar Settings window, or remove it in "System Settings → General → Login Items & Extensions";
- If you granted Screen Recording / Accessibility / Input Monitoring, remove EyeBar from the corresponding entries in "System Settings → Privacy & Security";
- Or reset permissions from the command line: `tccutil reset ScreenCapture com.eyebar.EyeBar`, `tccutil reset Accessibility com.eyebar.EyeBar`, `tccutil reset ListenEvent com.eyebar.EyeBar`.
