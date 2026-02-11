# OmniSync Language Packs

This document describes how to install and manage optional language packs.

Built-in languages
- English (en-US)
- Simplified Chinese (zh-CN)

Additional languages (distributed separately)
- ar-SA, de-DE, es-ES, fr-FR, hi-IN, id-ID, it-IT, ja-JP, ko-KR
- nl-NL, pl-PL, pt-BR, ru-RU, sv-SE, th-TH, tr-TR, vi-VN, zh-TW

Download location (local builds)
- Packed ZIPs per language are created under: `dist/langs-packs/<lang>/OmniSync-<lang>.zip`
- Aggregated checksums: `dist/langs-packs/SHA256SUMS.txt`

Install a language pack
1. Download the ZIP for your locale (e.g., `OmniSync-fr-FR.zip`).
2. Extract the ZIP; copy the `.ini` file into `langs/` next to `OmniSync.exe` (create if missing).
3. Restart OmniSync. The app auto-imports `.ini` files into UniBase I18nTexts on startup.
4. Choose the language in Settings → Language (or it auto-detects at first launch).

Verify integrity
- On Windows PowerShell:
  ```powershell
  Get-FileHash -Algorithm SHA256 .\\OmniSync-fr-FR.zip
  # Compare with dist\\langs-packs\\SHA256SUMS.txt
  ```

Notes
- Missing keys fall back to English.
- RTL languages (ar) will enable right-to-left layout automatically.
- `.ini` files are auto-imported into UniBase on each version upgrade; you can also edit them and restart.
- Some language files may be machine-translated drafts and marked "Needs Review" in the header.
