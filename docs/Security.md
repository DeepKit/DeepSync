# OmniSync 安全架构文档

**版本**: v1.1.0  
**更新日期**: 2025-12-28

---

## 概述

OmniSync 采用多层安全机制保护用户数据，包括传输加密、存储加密、完整性校验和防篡改保护。

---

## 1. 加密算法

### 1.1 AES-256-CBC 对称加密

**使用场景**:
- 云存储凭据加密存储
- 快传端到端加密
- 敏感配置数据保护

**实现模块**:
- `uBasicProtection.pas` - Windows CryptoAPI 封装
- `uQuickShareCrypto.pas` - 快传 E2E 加密

**技术细节**:
```
算法: AES-256-CBC
密钥长度: 256 位
IV 长度: 128 位 (16 字节)
填充方式: PKCS7
密钥派生: SHA-256 哈希 或 PBKDF2-SHA256
```

### 1.2 密钥派生

**机器指纹密钥** (默认加密密钥):
- 基于计算机名 + 系统盘卷序列号 + 固定盐值
- 使用 SHA-256 生成 256 位密钥
- 每台机器唯一，无需用户设置密码
- 用于本地敏感数据加密（凭据、配置等）

**PBKDF2-SHA256** (快传 E2E):
- 迭代次数: 100,000 次
- 盐值: 固定字符串 `OmniSync.QuickShare.E2E.Salt.v1`
- 输出: 32 字节 AES 密钥

**SHA-256 迭代哈希** (防篡改模块):
- 迭代次数: 5,000 次 (可配置)
- 盐值: 可配置

---

## 2. 数据完整性

### 2.1 哈希校验

| 算法 | 用途 | 模块 |
|------|------|------|
| SHA-256 | 文件完整性、数据校验 | `uBasicProtection`, `uAntiTamperPackage` |
| HMAC-SHA256 | 防篡改签名 | `uAntiTamperPackage` |
| CRC32 | 传输校验 | `uTransferProtocol` |
| MD5 | 文件同步比对 (ETag) | `uS3SyncProvider` |

### 2.2 防篡改机制

`uAntiTamperPackage.pas` 提供图像数据防篡改保护:

1. **存储时**: 计算 SHA-256 + HMAC-SHA256，加密后存入数据库
2. **加载时**: 解密 → SHA-256 校验 → HMAC 校验
3. **校验失败**: 弹出安全警告，强制退出程序

---

## 3. 凭据安全

### 3.1 云存储凭据

**存储位置**: SQLite 数据库 (UniBase ConfigDB)

**加密方式**:
- AccessToken / RefreshToken: AES-256-CBC 加密
- S3 SecretKey: AES-256-CBC 加密
- 标志字段: `credentialsEncrypted` 标识是否已加密

**向后兼容**: 自动检测旧版明文格式并升级加密

### 3.2 网络凭据

**存储位置**: Windows Credential Manager

**模块**: `uCredentialManager.pas`

**API**:
- `CredWriteW` - 保存凭据
- `CredReadW` - 读取凭据
- `CredDeleteW` - 删除凭据

---

## 4. 传输安全

### 4.1 Syncthing 传输

- TLS 1.2+ 加密
- 设备间端到端加密
- 设备 ID 基于证书指纹

### 4.2 快传 E2E 加密

**启用条件**: 设置页面开启 E2E 开关并配置共享密钥

**加密流程**:
1. 发送端: 文件/文本 → AES-256-CBC 加密 → `.e2e` 文件
2. 接收端: `.e2e` 文件 → AES-256-CBC 解密 → 原始内容

**文件格式**:
```
[IV: 16字节][扩展名长度: 1字节][加密扩展名][加密数据]
```

### 4.3 WebDAV 传输

- 支持 HTTPS (TLS 1.2+)
- 可配置 SSL 证书验证
- Basic 认证凭据安全存储

---

## 5. 安全配置

### 5.1 TLS 版本

**最低版本**: TLS 1.2 (默认)

**配置项**: `TWebDAVConfig.TLSMinVersion`
- 0: 系统默认
- 12: TLS 1.2
- 13: TLS 1.3

### 5.2 防篡改配置

```pascal
TAntiTamperConfig = record
  EncryptionKey: string;      // 加密密钥
  EncryptionType: TEncryptionType; // etXOR 或 etAES256
  Salt: string;               // KDF 盐值
  KdfIterations: Integer;     // KDF 迭代次数 (默认 5000)
  EnableHMAC: Boolean;        // 是否启用 HMAC 校验
end;
```

---

## 6. 安全最佳实践

### 6.1 密钥管理

- 快传共享密钥使用 DPAPI 加密存储 (UniBase.Security)
- 不在日志中记录敏感数据
- 内存中的密钥使用后安全清零

### 6.2 路径安全

**模块**: `uPathSecurity.pas`

- 路径遍历攻击防护
- 符号链接/Junction 跳过
- 源/目标目录嵌套检测

### 6.3 输入验证

- WebDAV URL 格式验证
- 文件路径存在性/可创建性检查
- 网络路径安全验证

---

## 7. 安全响应

### 7.1 篡改检测响应

当检测到数据篡改时:
1. 记录安全日志
2. 显示安全警告对话框
3. 提供官方下载链接
4. 强制退出程序 (`ExitProcess(1)`)

### 7.2 异常处理

**模块**: `uExceptionHandler.pas`

- `ESecurityException` - 安全相关异常
- 统一异常分类和处理
- 敏感信息不暴露给用户

---

## 8. 依赖项

| 组件 | 用途 |
|------|------|
| Windows CryptoAPI | AES 加密、随机数生成 |
| Windows Credential Manager | 网络凭据存储 |
| UniBase.Crypto | PBKDF2、AES 封装 |
| UniBase.Security | DPAPI 密钥存储 |
| System.Hash | SHA-256、HMAC |

---

## 9. 已知限制

1. **XOR 加密** (etXOR) 仅用于兼容旧数据，新数据应使用 AES-256
2. **固定盐值** (E2E) 确保相同密钥产生相同派生密钥，但降低了安全性
3. **PBKDF2 迭代次数** 可根据性能需求调整，建议不低于 10,000

---

## 10. 版本历史

| 版本 | 日期 | 变更 |
|------|------|------|
| 1.0.0 | 2025-12-06 | 基础加密框架 |
| 1.1.0 | 2025-12-16 | 云存储凭据 DPAPI 加密 |
| 1.1.0 | 2025-12-24 | 快传 E2E 加密 |
| 1.1.0 | 2025-12-28 | 移除硬编码密码，改用机器指纹密钥；E2E 扩展名改用 AES 加密 |
