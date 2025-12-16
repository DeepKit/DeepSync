# OmniSync v1.1.0 Release Notes

**Release Date:** 2025-12-16

## Overview

OmniSync v1.1.0 is a major release that brings complete cloud storage integration, enhanced security, and significant performance improvements.

## What's New

### 🌥️ Cloud Storage Integration

Full support for 4 cloud storage providers:

| Provider | Features |
|----------|----------|
| **S3 Compatible** | AWS S3, Aliyun OSS, Tencent COS, MinIO, Huawei OBS |
| **Aliyun Drive** | OAuth2 PKCE, recursive sync, incremental download |
| **OneDrive** | Microsoft Graph API, chunked upload (>4MB files) |
| **Baidu Pan** | OAuth2, 4MB chunked upload, path-based sync |

Key capabilities:
- Recursive directory synchronization
- Incremental sync (only changed files transferred)
- Conflict resolution strategies (local/remote/newer wins/manual)
- Token auto-refresh for OAuth providers

### 🔒 Security Enhancement

All sensitive credentials are now encrypted using Windows DPAPI:
- OAuth Access Tokens
- OAuth Refresh Tokens
- S3 Secret Access Keys

The encryption is transparent to users and backward compatible with existing configurations.

### ⚡ Performance Optimization

- **Parallel Downloads:** Multi-threaded file downloads with bandwidth adaptation
- **Resume Support:** Interrupted downloads can be resumed from `.osresum` state files
- **Memory Efficiency:** Fixed 3 memory leaks for improved stability

### 🧪 Quality Assurance

- 266 unit tests (252 passed, 14 ignored for credential requirements)
- Zero memory leaks detected
- Comprehensive stress and compatibility testing

## Supported Cloud Services

### S3-Compatible Storage
- Amazon S3
- Aliyun OSS (阿里云 OSS)
- Tencent COS (腾讯云 COS)
- MinIO
- Huawei OBS (华为云 OBS)

### Chinese Cloud Drives
- Aliyun Drive (阿里云盘)
- Baidu Pan (百度网盘)

### International Cloud Services
- Microsoft OneDrive

## Upgrade Notes

### From v1.0.x

1. **Credential Migration:** Existing cloud task credentials will be automatically encrypted on first save
2. **Configuration:** No manual changes required
3. **Compatibility:** Old unencrypted configs remain readable

### System Requirements

- Windows 10/11 (64-bit)
- .NET Framework 4.7.2+ (for DPAPI)
- 100 MB free disk space

## Known Limitations

- Google Drive integration is not yet implemented (planned for future release)
- WebRTC screen sharing requires manual port configuration
- Relay-based Syncthing connections may have higher latency

## Getting Started

### Creating a Cloud Sync Task

1. Click the **New Task** button while holding **Shift**
2. Select your cloud provider
3. Authenticate using OAuth (for Aliyun Drive, OneDrive, Baidu Pan)
4. Or enter credentials directly (for S3-compatible storage)
5. Choose local and remote paths
6. Configure sync direction and conflict strategy

## Feedback

Please report issues at the project repository or contact the development team.

---

*OmniSync - 全能同步*
