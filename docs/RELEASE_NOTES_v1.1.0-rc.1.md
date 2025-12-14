# OmniSync v1.1.0-rc.1 — Release Notes

Date: 2025-12-14

Highlights
- Experimental: S3-compatible cloud storage (client + sync provider)
- Security & stability improvements for cloud operations

What's new
- Cloud Storage (Experimental)
  - S3 client with AWS Signature V4 (AWS S3 / Aliyun OSS / Tencent COS / MinIO / Huawei OBS)
  - Local↔S3 sync provider with incremental sync and multipart upload
  - Unified cloud storage interfaces and factory + `TS3ConfigBuilder`

Improvements
- Thread-safe cancellation and robust multipart cleanup on failures
- Batch delete support via `?delete` + Content-MD5
- Secure in-memory handling of SecretAccessKey via DPAPI/AES (Windows)

Known limitations
- No UI yet for creating cloud sync tasks; API is available for integrators
- Feature labeled "Experimental"; behavior may change

How to try (developer preview)
- See `docs/API_Reference.md` → Cloud Storage (Experimental) for code samples
- Units: `uCloudStorageInterface`, `uS3Client`, `uS3SyncProvider`, `uCloudStorageFactory`

Localization
- Languages available in ZIP: Simplified Chinese (zh-CN) and English (en-US)
- Additional language packs are distributed separately; see `docs/Language_Packs.md`.

Packaging
- Windows x64 Release build packaged as a ZIP archive

Feedback
- Please report issues and suggestions via your usual channel
