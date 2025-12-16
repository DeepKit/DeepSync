# Changelog

All notable changes to this project will be documented in this file.

## v1.1.0 (2025-12-16)

Highlights
- Complete cloud storage integration (S3/Aliyun Drive/OneDrive/Baidu Pan)
- Security enhancement: DPAPI encrypted credential storage
- Performance optimization and stability improvements

Added
- Cloud Storage:
  - `uAliyunDriveClient.pas` - Aliyun Drive (alipan) with OAuth2 PKCE
  - `uOneDriveClient.pas` - Microsoft OneDrive via Graph API
  - `uBaiduPanClient.pas` - Baidu Pan with chunked upload (4MB)
  - `uNewCloudTaskForm.pas` - Cloud sync task creation UI
  - `uCloudPathBrowserForm.pas` - Cloud path browser dialog
  - Recursive directory sync for all cloud providers
  - Incremental sync (file size/time comparison)
- Security:
  - DPAPI encryption for AccessToken, RefreshToken, S3SecretKey
  - Backward compatible with unencrypted legacy format
- Performance:
  - Parallel download with bandwidth adaptation
  - Resume support (.osresum state files)

Changed
- Cloud tasks now stored with `credentialsEncrypted` flag
- Improved memory management (fixed 3 memory leaks)

Fixed
- `TS3ConfigBuilder` destructor memory leak
- `TLogger.FClassLock` not freed in finalization
- `TNetworkRecoveryManager.FLock` not freed in finalization

Tests
- 266 tests total, 252 passed, 14 ignored (require credentials)
- Zero memory leaks reported

---

## v1.1.0-rc.1 (2025-12-14)

Highlights
- Experimental: S3-compatible cloud storage (client + sync provider)
- Security & stability improvements in cloud code

Added
- Cloud Storage (Experimental):
  - `uCloudStorageInterface.pas` unified interfaces
  - `uS3Client.pas` S3 client with AWS Signature V4
  - `uS3SyncProvider.pas` local↔S3 sync (multipart upload, incremental sync)
  - `uCloudStorageFactory.pas` factory and `TS3ConfigBuilder`

Changed
- Thread safety: cancellation flags are now lock-protected (client & provider)
- Batch delete: `TS3Client.DeleteObjects` now uses S3 batch API (`?delete`) with `Content-MD5`
- Secure secrets: SecretAccessKey stored encrypted in memory via DPAPI/AES (UniBase.Security)

Fixed
- Memory ownership: `TS3Client` can own `TS3Config` to avoid leaks
- Multipart cleanup: aborts unfinished uploads on error/cancel
- XML parsing: ensure `TXMLDocument.Active := True` before `LoadFromXML`
- HTTP request body: reset stream position after hashing

Notes
- The S3 feature is marked Experimental in this release. UI for cloud sync tasks will be delivered in a later phase.
- Tests that require external credentials are skipped by default.
