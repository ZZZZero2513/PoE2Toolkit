# User guide · PoE2 Toolkit 2.2.16

Run **PoE2Toolkit.exe** for English or **PoE2Toolkit-ZH.exe** for Chinese. Keep the matching _tools directory beside the executables. Run one edition at a time so only one copy handles hotkeys. The .cmd launcher runs the original Chinese PowerShell source.

Choose the game text language in Settings. The executable controls the interface language. OCR results, item names and game text may retain their original language. Chinese OCR requires Python and rapidocr_onnxruntime. Keep the game visible during scans.

Minimize the toolkit to show a compact, always-on-top bar. Drag its title to save a new position. Click the title or chevron to restore, the gear to open Settings, or X to hide the bar until the next minimize. You can still restore from the taskbar. To disable the bar, uncheck **Settings > Show floating bar when minimized**.

## Features

| Tab | How to use it |
| --- | --- |
| AutoPot | Set flask thresholds in Settings, then start AutoPot. It pauses input while the game is in the background. |
| Economy | Search prices and check the selected league and currency. Refresh before relying on cached values. |
| Ritual | Only currency, Ritual currency and uniques are priced. Ritual reads the lower-right II and III marks for Greater and Perfect orbs. Uncertain matches are hidden. Favours scans automatically on opening and rerolling. Move the cursor off the grid to reveal obscured items. While open, the toolkit checks every 160 ms and requests a confirmation frame after 80 ms when rewards change. Previous labels remain visible until the replacement scan finishes. Empty scans retry twice. Prices stay visible during Defer Item selection. Automatic updates resume when selection ends. F7 scans, F8 calibrates, F9 clears and F10 updates prices. |
| Expedition | Use F8 to select the entire Runeshape Combinations panel. F7 toggles refresh. F9 clears and F10 refreshes prices. |
| Army | Open the Island Stronghold army screen. F7 scans. Check the result before F8 moves units to allied armies. Keep the mouse still. F7 or F9 stops filling. |
| Stash | Open Currency, Ritual, Breach, Abyss or Delirium. F7 scans. Currency excludes the two customizable rows. F8 moves the cursor over unknown stacks and remembers their names locally. |
| Souls | Display all three Well of Souls choices. F7 rescans and F9 clears. Select the equipment type manually if detection is ambiguous. A dash means no tier could be assigned. |
| Settings | Choose the game language, configure flasks, manage sign-in and export a debug report. |

Tablet and Waystone price checks remain disabled and hidden.

## First scan

1. Set the game text language in Settings. In Economy, verify the league and refresh the price feed.
2. Select Stash and open the Currency tab in the game. Press **F10** to update overlay prices, then **F7** to scan. Compare a fixed stack with its count in the game.
3. Change a single stack. With automatic scanning enabled, the next update should reflect the new total. Unrecognized stacks do not contribute to it.

## Hotkeys

Select a tab before using a shortcut. F7 can also recognize a visible Favours or Runeshape panel. F9 clears a visible Souls overlay first. A dash indicates no action on that tab.

| Tab | F7 | F8 | F9 | F10 |
| --- | --- | --- | --- | --- |
| AutoPot | Debug | Start or stop | — | — |
| Economy | — | — | — | Refresh market data |
| Ritual | Scan | Select grid | Clear | Refresh overlay prices |
| Expedition | Toggle scan | Select panel | Clear | Refresh overlay prices |
| Army | Scan or stop | Fill allied armies | Clear or stop | — |
| Stash | Scan | Learn unknown icons | — | Refresh overlay prices |
| Souls | Rescan | — | Clear | — |

**F8 on Army moves units.** Confirm the scan and the proposed arrangement first. If an item tooltip covers a price label or a reward, move the cursor away and wait for another capture.

## Performance

Expedition, Well of Souls and Stash run OCR in a background worker. Tooltip actions wait for their own reading before moving the cursor. The UI continues to process events during this wait. Clearing Expedition or Souls discards pending results.

Stash checks the active tab and compares pixels with the last frame. Only changed digit shapes and learned icon regions need recognition. Tab, resolution or font changes reset this cache. F10 and newly learned names refresh totals even when the stacks stay the same.

Army compares card images and reads ambiguous stack counts from the same capture in the background. Cursor actions wait for those results.

Ritual loads its icon library and scores items in the background. Automatic results require a matching current grid. F9 clears pending results. Ritual reuses icon matches when every cell in a candidate is unchanged. Replacing part of a large item invalidates all overlapping comparisons. A new grid layout, changed icon pool or newly learned icon requires fresh comparisons. A full reroll can still take as long as a first scan.

Economy data, icons and F10 downloads run in the background. Repeated requests of the same kind share the in-progress operation. Switching categories queues the latest selection. F10 keeps the last database available during the download.

Ritual, Souls and Stash share one automatic capture. These scans and automatic Expedition scans pause when the game is minimized or another application has focus. Bringing the game or toolkit forward resumes checks. Minimizing only the toolkit keeps scanning while you play. AutoPot retains its own timer.

See the [prioritized to-do list](TODO.md) for remaining work.

## Display and troubleshooting

The window scrolls on shorter desktops. Recalibrate Ritual and Expedition after changing game resolution, UI scale or window position. Delirium requires at least 1080 pixels of game height. Keep other windows clear of the game during screen capture. Check Army scan alignment before filling at a new resolution.

To report a problem, reproduce it once, then use **Settings → Export log**. Include the approximate time, active tab, game resolution, display scaling and expected result. Review the report before sharing. It includes settings, OCR text, equipment types, display geometry, capture method and recent errors. Credential filtering cannot guarantee removal of all personal information.

Settings and toolkit.log are under %LOCALAPPDATA%\poe2-toolkit. The log rotates at 256 KiB with one previous copy. Keep this directory when updating.

See [release checks](TESTING.md) for coverage and remaining live checks.
