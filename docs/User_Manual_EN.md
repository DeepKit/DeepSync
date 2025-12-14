# OmniSync - User Manual

**Version**: v1.1.0-rc.1  
**Last Updated**: 2025-12-14  
**Language**: English | [简体中文](./用户手册.md)

---

## 📖 Table of Contents

1. [Getting Started](#getting-started)
2. [Quick Share](#quick-share)
3. [Screen Sharing](#screen-sharing)
4. [FAQ](#faq)
5. [Troubleshooting](#troubleshooting)
6. [Advanced Settings](#advanced-settings)

---

## Getting Started

### Installation & Launch

1. **Download & Install**
   - Download the latest version from [OmniSync Official Website](https://omnisync.example.com)
   - Extract to any directory
   - Double-click `OmniSync.exe` to launch

2. **First Time Use**
   - The app will automatically extract the built-in Syncthing engine
   - Wait for initialization (typically 10-30 seconds)
   - "✓ Syncthing Ready" message indicates successful initialization

3. **Basic Configuration**
   - Click "⚙️ Settings" in the left menu to enter configuration
   - Set device nickname (for identification)
   - Adjust other options as needed

---

## Quick Share

### What is Quick Share?

Quick Share is OmniSync's core feature, allowing fast transfers between devices:
- 📝 **Text Content**: Paste or type text to send directly
- 📷 **Image Files**: Screenshots, photos, and other visual content
- 📦 **Regular Files**: Any file type (Free: <100MB)

### Using Quick Share

#### 1. Send Text

**Method 1: Type and Send**
```
1. Click "⚡ Quick Share" in the left menu
2. Switch to "📝 Text" tab
3. Type or paste text in the input box
4. Click [Send] button
5. Text appears instantly on connected devices
```

**Method 2: Direct Image Paste**
```
1. Copy an image to clipboard
2. Press Ctrl+V in the Quick Share text area
3. Auto-detected and sent
```

#### 2. Send Files

**Method 1: Select Files**
```
1. Switch to "📁 Files" tab
2. Click [Select File] button
3. Choose files in the dialog
4. Click [Send] button
5. Progress bar shows transfer status
```

**Method 2: Drag and Drop**
```
1. Drag files directly from file explorer to Quick Share area
2. Files are automatically added to the list
3. Click [Send] to complete transfer
```

#### 3. View History

```
1. Click [📜 View History] button at the top
2. History list pops up
3. Click on history item:
   - [Yes] Copy/Open file
   - [No] Resend
   - [Cancel] Delete record
```

### Quick Share Limits

| Feature | Free | Pro |
|---------|------|-----|
| History | Max 10 items | Max 1000 items |
| File Size | <100MB | Unlimited |
| Transfer Speed | LAN Priority | LAN Priority |

**Upgrade Tip**: When limits are reached, an "Upgrade" prompt appears.

---

## Screen Sharing

### What is Screen Sharing?

Screen Sharing displays your desktop on other devices with multi-viewer support:
- 🖥️ **Remote Demo**: Show your screen to the team
- 🤝 **Remote Assistance**: Let others see your problem
- 👥 **Multi-viewer**: Multiple devices receive simultaneously
- 🖱️ **Multi-cursor Display**: See other viewers' mouse positions

### Starting Screen Sharing

#### 1. Broadcasting (Sender)

```
1. Click "🖥 Screen Share" in the left menu
2. Select the monitor to share in "🖥 All Screens"
3. (Optional) Check "✓ Include Audio" to share sound
4. Click [Start Sharing] button
5. Status shows "Sharing | 30 FPS | 256 kbps"
```

#### 2. Viewing (Receiver)

```
1. Ensure both devices are connected via Syncthing
2. Open OmniSync on the receiving device
3. Devices sharing screens appear in the left menu
4. Click [Connect] button next to the device name
5. Wait for connection (typically 1-3 seconds)
6. View the other screen's content
```

### Screen Sharing Controls

**While Sharing**
- 🖱️ **View Multi-cursors**: Check "Enable Multi-cursor" in the top toolbar
- 📊 **View Performance**: LblFPS shows frame rate and bandwidth
- ⏹️ **Stop Sharing**: Click [Stop Sharing] button

**While Viewing**
- 🖼️ **Fullscreen Mode**: Click [Fullscreen] button
- 🎬 **Picture-in-Picture**: Click [Pin] to keep window on top
- ❌ **Disconnect**: Close viewing window to disconnect

### Multi-cursor Feature

**Free Version**: Display up to 1 remote cursor (your own mouse)  
**Pro Version**: Display up to 3 remote cursors (other viewers' mice)

**Cursor Color Meanings**
- 🔴 **Red**: Device A
- 🟢 **Green**: Device B
- 🟠 **Orange**: Device C

Cursors fade out after 2 seconds of inactivity and reappear when moved.

---

## FAQ

### Q1: How to connect devices on LAN?

**A:**
1. Both devices must be on the same LAN (WiFi or Ethernet)
2. Both devices running OmniSync
3. Auto-discovered devices appear in the device list
4. Click [Add] button next to the device name

### Q2: Why can't I see other devices?

**A:**
- ❌ **Firewall Blocking**: Check Windows Firewall settings, allow OmniSync
- ❌ **Network Isolation**: Ensure devices are on the same LAN
- ❌ **Syncthing Not Started**: Check if "✓ Syncthing Ready" is shown
- ✅ **Restart**: Close and restart OmniSync

### Q3: Quick Share file transfer failed?

**A:**
1. Check both devices are online
2. Check file size doesn't exceed limits (Free: <100MB)
3. Check sufficient disk space
4. Try sending again
5. If still failing, check [Log] page for errors

### Q4: Screen sharing is laggy?

**A:**
1. **Check Network**
   - Same LAN uses TCP direct (fastest)
   - Cross-network uses Syncthing relay (higher latency)

2. **Adjust Quality**
   - Lower "Quality" in screen sharing panel (↓ CPU usage)
   - Or reduce "Frame Rate" to decrease data

3. **Close Other Apps**
   - End apps using CPU and network
   - Free more resources for OmniSync

### Q5: How to uninstall OmniSync?

**A:**
1. Close OmniSync application
2. Open Windows "Control Panel" → "Programs and Features"
3. Find OmniSync, click "Uninstall"
4. Follow prompts to complete
5. Optional: Delete `%APPDATA%/OmniSync/` folder for config cleanup

---

## Troubleshooting

### Issue 1: App stuck on "Initializing"

**Symptoms**: Main window shows loading animation, no features available  
**Cause**: Syncthing engine initialization failed

**Solution:**
```
1. Close OmniSync
2. Open file explorer, navigate to OmniSync install directory
3. Delete syncthing/ folder
4. Restart OmniSync
5. Wait for automatic re-download and initialization
```

### Issue 2: Cannot receive Quick Share files

**Symptoms**: Files from other devices don't appear in history  
**Cause**: Quick Share directory permission issue or disk full

**Solution:**
```
1. Go to Settings, check "Data Storage Location"
2. Ensure the directory has write permission
3. Check remaining disk space
4. If disk is full, delete some files
5. Restart OmniSync
```

### Issue 3: Screen sharing connection timeout

**Symptoms**: Click [Connect] and wait 30 seconds with no response, then "Connection Failed"  
**Cause**: High network latency or no direct route between devices

**Solution:**
```
1. Check connection type in device list
   - 🟢 (Direct): Should be fast
   - 🔄 (Relay): May be slower
2. If relay connection, may need 5-10 seconds
3. Ensure firewall allows OmniSync (TCP port 22000)
4. If persistent failure, restart router
```

### Issue 4: High CPU usage

**Symptoms**: Screen sharing shows OmniSync using 50%+ CPU in Task Manager  
**Cause**: JPEG encoding overhead, or resolution too high

**Solution:**
```
1. Open screen sharing panel
2. Drag "Quality" slider left (lower quality)
3. Change "Frame Rate" from 30 to 15
4. If still high, reselect capture source
5. Check [Log] for errors
```

---

## Cloud Storage (Experimental)

> Status: Experimental (S3-compatible only in this release). UI for cloud tasks will arrive in a later phase. Advanced users and integrators can already use the API.

What you can do now
- Connect to S3-compatible storage (AWS S3, Aliyun OSS, Tencent COS, MinIO, Huawei OBS)
- List objects, download/upload (incl. multipart for large files), delete, copy

How to try (developer preview)
1. In your Delphi code, use `uCloudStorageFactory` and `TS3ConfigBuilder` to create a client.
2. Use `uS3SyncProvider` to run sync tasks (local ↔ S3) programmatically.
3. See API_Reference (Cloud Storage) for examples.

Limitations in v1.1.0-rc.1
- No UI for creating cloud sync tasks yet.
- Credentials stored securely via DPAPI AES (Windows). Provide AccessKey/Secret and Endpoint/Region.
- Feature may change without notice; please treat as preview.

---

## Advanced Settings

### Performance Tuning

**Quick Share Optimization**
```
Settings → Sync Settings → File Copy
- "Buffer Size": Default 4MB, change to 1MB for poor network
- "Parallel Threads": Default 4, can use 8 on powerful machines
- "Retry Count": Default 3, change to 5 for unstable network
```

**Screen Sharing Optimization**
```
Screen Share Panel → Advanced Options
- "Frame Rate": LAN 30FPS, remote 15FPS
- "Quality": LAN 80%, remote 40%
- "Include Audio": Disable to save 30% bandwidth
```

### Log Management

**View Logs**
```
Left Menu → 📝 Sync Log
- Real-time display of all operation logs
- Click [Export Log] to save as text file
- Click [Clear Log] to clean old logs
```

**Log Levels**
```
Settings → Log Settings
- "Debug Output": Check to show detailed debug info
- "File Logging": Check to also save to logs/ directory
```

### Network Configuration

**Modify Syncthing Port**
```
1. Close OmniSync
2. Edit config/syncthing-config.xml
3. Find <address>tcp://*******:22000</address>
4. Change to <address>tcp://*******:YOUR_PORT</address>
5. Restart OmniSync
```

**Enable IPv6**
```
Settings → Remote Sync → Advanced
- "Enable IPv6": Check to support IPv6 networks
```

---

## Appendix

### Default Shortcuts

| Shortcut | Function |
|----------|----------|
| `Ctrl+A` | Select all text |
| `Ctrl+C` | Copy text |
| `Ctrl+V` | Paste text/image |
| `Ctrl+Q` | Exit application |
| `F1` | Open help documentation |
| `F5` | Refresh device list |

### System Requirements

- **OS**: Windows 7/10/11 64-bit
- **CPU**: Intel Core i3 or equivalent
- **RAM**: 2GB minimum, 4GB recommended
- **Network**: Any network connection (LAN optimal)
- **Disk**: At least 100MB free space

### Get Help

- 📧 **Email**: support@omnisync.example.com
- 💬 **Forum**: https://forum.omnisync.example.com
- 🐛 **Report Bug**: https://github.com/omnisync/issues
- 💡 **Feature Request**: https://github.com/omnisync/discussions

---

**Thank you for using OmniSync!** Feedback is welcome.
