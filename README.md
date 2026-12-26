# PoE2 Toolkit

A Windows desktop companion for Path of Exile 2. Check Ritual rewards, value Stash stacks, read Expedition combinations and compare Well of Souls modifier tiers in the game window.

[Download v2.2.16](https://github.com/ZZZZero2513/PoE2Toolkit/releases/tag/v2.2.16) · [User guide and hotkeys](docs/USER_GUIDE.md) · [繁體中文](docs/QUICKSTART-TW.md) · [Build from source](docs/DEVELOPMENT.md)

## Get started

1. Download **PoE2Toolkit-2.2.16-Windows.zip** from the release and extract the whole archive to a writable folder. Keep `_tools` beside the launchers.
2. Open **PoE2Toolkit.exe** for English or **PoE2Toolkit-ZH.exe** for Chinese. Run one edition at a time.
3. Choose the game text language in **Settings**. For Chinese OCR, install Python and run `python -m pip install rapidocr_onnxruntime`. Check that `python.exe` is on PATH.
4. Open the game, select the relevant toolkit tab and follow its hotkey hints. Press **F10** on Ritual, Expedition or Stash to update the bundled price snapshot.

The source archive has no prebuilt launchers. Use the [development guide](docs/DEVELOPMENT.md) to run the script or build both editions with Windows PowerShell 5.1.

## What you can do

| Feature | What to expect |
| --- | --- |
| Economy | Search market prices and switch display currency. Check the league and update time. |
| Ritual | See prices for currency, Ritual currency and uniques. The grid updates after rerolls and retains labels during defer selection. |
| Expedition | Select the Runeshape panel once with F8, then toggle scanning with F7. |
| Stash | Track fixed Currency slots, Ritual, Breach Catalysts, Abyss and Delirium. Only changed digit shapes and icon regions need recognition after the first scan. |
| Well of Souls | Compare three modifier choices. Select equipment manually if detection is ambiguous. |
| Army | Review a proposed arrangement before using F8 to move units to allied armies. |
| AutoPot | Configure flask thresholds and toggle with F8 on the AutoPot tab. |
| Settings | Select game language, control the floating bar and export diagnostics. |

Tablet and Waystone pricing are disabled. Prices are estimates. Check valuable items in game, especially after a league change.

## Before you run it

This unofficial tool captures game frames. Some features read process memory or send keyboard and mouse input. Review the code and the game rules before enabling automation. Logs can contain recognized text and display details. Review any [debug report](docs/USER_GUIDE.md#display-and-troubleshooting) before sharing it.

## Project resources

- [Setup, calibration, performance and troubleshooting](docs/USER_GUIDE.md)
- [Development, data files and rollback](docs/DEVELOPMENT.md)
- [Regression tests and in-game checks](docs/TESTING.md)
- [Roadmap](docs/TODO.md)
- [OCR model notice](_tools/ocr-v5/NOTICE.txt) and [model license](_tools/ocr-v5/LICENSE.txt)
