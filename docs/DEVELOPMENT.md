# Development and maintenance

## Run the source

Use Windows PowerShell 5.1 on a Windows desktop. Run commands from the repository root. The script uses Windows Forms, Windows OCR and C# compiled with Add-Type. Start with the UI in demo mode.

```powershell
powershell.exe -NoProfile -STA -File .\poe2-toolkit.ps1 -Demo
```

Close the demo before a normal run. Omit `-Demo` or use `poe2-toolkit.cmd` for the Chinese interface. The default league for this version is Conquerors of Wraeclast. Pass `-League "League name"` for another league. Check the loaded snapshot before relying on prices.

For Chinese OCR, make sure the same Python interpreter is available to the toolkit.

```powershell
python -m pip install rapidocr_onnxruntime
python -c "from rapidocr_onnxruntime import RapidOCR"
```

The Python worker reads images from a local pipe. It tries the bundled OCRv5 model and vocabulary together and falls back to the RapidOCR recognizer if they are incompatible. See the [model provenance](../_tools/ocr-v5/NOTICE.txt).

## Build both interfaces

Close the active edition before replacing executables. Install ps2exe once, then run the builder from the repository root.

```powershell
Install-Module ps2exe -Scope CurrentUser
powershell.exe -NoProfile -STA -File .\_tools\build-toolkit.ps1
Get-ChildItem .\PoE2Toolkit*.exe | Select-Object Name, @{Name='Version';Expression={$_.VersionInfo.FileVersion}}
```

The builder reads the shared version from [poe2-toolkit.ps1](../poe2-toolkit.ps1), stages both executables, checks their versions and backs up any existing pair under `rollback`. The English build expands the Souls helpers and translates source string tokens using [ui-en.json](../_tools/ui-en.json). Preserve placeholders and UTF-8 BOMs in PowerShell sources. Run the [release checks](TESTING.md) after changing code or translations.

## Runtime files and data

| Location | Purpose |
| --- | --- |
| `_tools/poe2-ocr.ps1`, `poe2-zh-ocr.ps1` and `poe2-zh-ocr.py` | Windows and Chinese text recognition |
| `_tools/poe2-ritual-thumbs.bin.gz` | Baseline icon library for matching rewards |
| `_tools/poe2-ritual-prices.json` | Starter price snapshot. F10 can replace it with current poe.ninja data. Review generated changes before committing. |
| `_tools/poe2-well-ranges.json` and `well-icons.txt` | Modifier ranges and item type evidence |
| `%LOCALAPPDATA%\poe2-toolkit` | Settings, stash learning, sign-in data and rotating logs |
| `_tools/poe2-ritual-learned.bin.gz` | Locally learned Ritual icons. Keep a copy when upgrading. |

Automatic Ritual, Stash and Souls checks share a frame. The Forms thread owns overlays. A reusable STA worker reads private captures for OCR, Army and Stash. Ritual scoring runs separately and checks the current grid before showing results. Follow the [test guide](TESTING.md) when changing frame ownership or cache invalidation.

## Upgrade or roll back

1. Close the active edition. Preserve the existing installation directory and local data.
2. Extract the desired release into a separate folder with its matching helpers. Copy your learned Ritual file into the new `_tools` directory if needed.
3. Start one edition and confirm the selected league, settings and calibration. To roll back, close it and reopen the previous installation. A local binary backup alone does not restore older helpers.

Keep sessions, private captures, logs, learned data and rollback files out of commits and release archives. Only share diagnostic reports after reviewing them.
