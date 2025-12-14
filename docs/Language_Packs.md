# OmniSync Language Packs

This document describes how to install and manage optional language packs.

Built-in languages
- English (en-US)
- Simplified Chinese (zh-CN)

Additional languages (distributed separately)
- fr-FR, de-DE, es-ES, it-IT, pt-BR, nl-NL, pl-PL, tr-TR, ru-RU
- zh-TW, ja-JP, ko-KR, th-TH, vi-VN, id-ID, hi-IN
- ar-SA, he-IL (RTL)

Install a language pack
1. Download the `.ini` file for your locale (e.g., `fr-FR.ini`).
2. Create a `langs` folder next to `OmniSync.exe` if it does not exist.
3. Copy the `.ini` file into `langs/`.
4. Restart OmniSync and choose the language in Settings → Language (or it auto-detects at first launch).

Notes
- Missing keys fall back to English.
- RTL languages (ar/he) will enable right-to-left layout automatically.
- If a translation looks off, you can edit the `.ini` and restart the app (safe to customize).
