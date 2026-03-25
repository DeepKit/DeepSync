# OmniSync UI/UX Guidelines 2.0
**Status**: Draft / Blueprint
**Target Stack**: Delphi FMX + Skia4Delphi

## 1. Core Philosophy: Device-Centric & "Zero-Click" Readiness
OmniSync's UI must shift from "Feature-First" (Sync vs. Share) to **"Device-First"**. 
- **The primary view is a list/grid of known devices (PCs/Phones).**
- Users think: *"I want to send this to my MacBook"*, not *"I want to open a file transfer protocol"*.
- **No initial configuration should block the user.** Launching the app should immediately display nearby devices using zero-conf (mDNS/UDP broadcast) where possible.

## 2. The Big Three Core Features
We will ruthlessly prioritize these three main interactions:
1. **QuickShare (局域网极速快传)**: Drag, drop, and send. Peer-to-peer, no cloud routing.
2. **Folder Sync (双向/单向目录同步)**: Silent background synchronization built on the Syncthing engine. 
3. **ScreenShare (实时屏幕协作)**: Multi-cursor collaboration over direct TCP/OSSP.

## 3. FMX + Skia Execution Rules

### Rule 1: The Breathing Device Card
- Use `TFrame` for Device Cards. 
- Avoid harsh borders. Use subtle `TShadowEffect`.
- **Transmission State**: Use Skia to render a slow, animated gradient or soft pulse around the card when sending/receiving. Never use a full-width blocky progress bar. 

### Rule 2: Cards Over Dialogs (No Modals)
- Never use `ShowMessage` or pop up new OS-level windows (`TForm`).
- Use FMX overlays (transparent backgrounds with central framed content) for Pairing Codes or Settings.
- Use large, mono-spaced Skia fonts for pairing codes (`SYNC-A3F7`).

### Rule 3: Drag-and-Drop is King
- Fully implement `OnDragOver` and `OnDragDrop` on the main form.
- The entire window should dim and valid target devices should softly highlight when a file is dragged in. 

### Rule 4: The Viral "Web Drop"
- Built-in mini HTTP server to display a Skia-rendered QR code. Users without the app can scan to receive/send files via browser, driving viral adoption.

### Rule 5: Crisp Typography
- Enforce `GlobalUseSkia := True`. Make sure device names are perfectly anti-aliased. Leverage Skia for all SVG rendering. Do not use raster images (PNG/JPG) for UI elements.
