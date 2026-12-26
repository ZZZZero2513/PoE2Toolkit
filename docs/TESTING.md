# Release checks for 2.2.16

Run these additional checks from the project root. They use isolated settings and simulated requests or captures.

    powershell.exe -NoProfile -STA -File _tools/test-background-ocr.ps1
    powershell.exe -NoProfile -STA -File _tools/test-background-ocr.ps1 -English
    powershell.exe -NoProfile -STA -File _tools/test-stash-incremental.ps1
    powershell.exe -NoProfile -STA -File _tools/test-army-worker.ps1 <2560x1440 image with textured card regions>
    powershell.exe -NoProfile -STA -File _tools/test-ritual-incremental.ps1 <before-reroll PNG> <after-reroll PNG>
    powershell.exe -NoProfile -STA -File _tools/test-silent-refresh.ps1
    powershell.exe -NoProfile -STA -File _tools/test-shared-capture.ps1
    powershell.exe -NoProfile -STA -File _tools/test-mini-bar.ps1 en
    powershell.exe -NoProfile -STA -File _tools/test-mini-bar.ps1 zh

Stash uses synthetic glyphs to compare the incremental and full reads. Check removal, touching digits, replacements with the same count, and price refresh. In game, verify a tab switch and a change of resolution. Check the Stash log for changedComponents, reusedDigits and matchedIcons. Unchanged item regions should require zero matches.

The Army worker test samples textured regions, checks duplicate detection and maps them back to the same positions without sending input. For a live check, scan Reserve Troops and compare card counts and weapon types against tooltips. During a Ritual reroll press F9 before recognition finishes and check that previous prices stay hidden.

The OCR test requires Windows OCR, Python and RapidOCR. For the incremental test use the 2560 x 1440 Favours pair with a multi-cell item in column five, row three. Identical frames should require zero comparisons. The changed frame and reroll must produce exactly the same results as a forced full scan. Check the log for OCR elapsed time, cancellation and Ritual reuse counts.

In game, start F10 twice, switch Economy categories and check hotkeys during refresh. Verify the final category, one refresh in the log, and no popup. Switch to another app and back while viewing Stash, Ritual and Souls. Confirm overlays disappear and resume on the right items. Record frame times, memory and handles during a long session.

## Earlier coverage from 2.2.0

Run from the project root with Windows PowerShell 5.1 and STA. Examples follow.

    powershell.exe -NoProfile -STA -File _tools/test-english-ui.ps1
    powershell.exe -NoProfile -STA -File _tools/test-zh-ui.ps1
    powershell.exe -NoProfile -STA -File _tools/test-stash-delirium.ps1 -Screenshot <Delirium PNG>
    powershell.exe -NoProfile -STA -File _tools/test-tw-recognition.ps1 -Screenshots <fixture directory>

## Automated coverage

The 29 test scripts cover both interfaces, clipboard parsing, overlay painting, focus loss, Ritual refresh, Expedition and Traditional Chinese OCR, stash counts, Well tiers and paused trade features. Screenshot tests require the original captures. Passing a layout test does not verify game input.

| Test | Result |
| --- | --- |
| English window bounds with 40 px reserved for the taskbar | Passed at 1280×720, 1366×768, 1920×1080, 1920×1200, 2560×1440, 3440×1440 and 3840×2160 |
| Traditional Chinese Delirium with tab title obscured | 18 stacks and 176 items at 1920×1080, 2304×1440, 2560×1440, 3440×1440 and 3840×2160 using a scaled left-aligned fixture |
| English navigation, controls, selectors, debug export | Eight tabs, no Chinese captions in tested controls, synthetic credentials removed |
| Release | Both executables built. English restarted and responded. |

## Live checks still needed

Repeat at the display sizes above with 100%, 125%, 150% and 200% Windows scaling where available. Test a second monitor with a different scale, borderless and windowed play, and both game languages. Record actual results and attach a reviewed report for failures.

1. Scroll to the bottom of Settings, save, reopen and verify calibration and language. Check sign-in, cancellation and logout.
2. Confirm AutoPot pauses on focus loss. Refresh Economy online, then check cached data offline.
3. Calibrate Ritual and Expedition. Reroll or scroll and confirm new prices align, old labels clear, and the cursor returns. Verify gem lookups and missing prices.
4. Compare Army slot locations and totals manually before allowing any moves. Test cancellation and confirm Your Army is unchanged.
5. Compare each supported stash page against manual stack totals. Verify custom slots are excluded and Delirium warns below 1080p.
6. Open three Well choices, compare tiers against the equipment ranges, then close and reopen with another item. Confirm overlays clear.
7. Verify hidden price checks stay inactive. Confirm debug reports include capture geometry and errors without login details.

## Maintenance

Edit poe2-toolkit.ps1 and the translation catalog _tools/ui-en.json together. The English build expands the Well helpers and translates matching PowerShell string tokens. Keep variable names and format placeholders intact. Run both UI tests after edits. Update the shared version, close the active edition, then run _tools/build-toolkit.ps1 with ps2exe installed. Restart only the previously active edition as administrator.

Previous binaries are stored in rollback. To roll back, close the toolkit, retain the current pair and copy the matching .bak pair back under their original .exe names. Shared helpers also need to match the chosen release. Binary backups alone do not restore helper files.

Future work includes a hybrid Tablet and Waystone estimator, better low-resolution count recognition and live mixed-DPI validation.
