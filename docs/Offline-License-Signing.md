# DeepSync 离线许可证签发说明（只读）

> 本文只说明签发流程与安全边界，不包含签发私钥。生产私钥仅保存在仓库外的凭据管理位置，严禁提交、复制到工作目录或写入日志。

## 1. 密钥边界

| 用途 | 公钥 | 私钥 | 客户端行为 |
|---|---|---|---|
| 生产许可 | `deepsync-license-public.pem` | `deepsync-license-signing-private.pem` | 接受 |
| 自动化测试 | `deepsync-test-public.pem` | `deepsync-test-signing-private.pem` | 生产构建拒绝；仅 DEBUG 测试入口使用测试公钥与固定测试指纹 |

生产公钥以只读 SPKI 形式内嵌于 `src/core/uDeepSyncUnlock.pas`。测试公钥与静态签名夹具仅存在于 `Tests/TestCompatibility.pas`；测试私钥只保存在仓库外的隔离环境，严禁入仓、复制到工作目录或写入日志。生产构建不包含测试指纹注入入口。

公钥指纹（SPKI DER SHA-256）：

```text
aa602754f0e75d7f6a14f17941ad50d3121d06c38fa146909d8727029298af5e
```

## 2. 许可证载荷

签名对象是移除非 `signature` 字段后的规范载荷 JSON。该载荷必须保持以下字段顺序，并使用紧凑 UTF-8 JSON：

```json
{
  "app_id": "deepsync",
  "edition": "pro",
  "max_devices": 1,
  "machine_fingerprint": "<64 位十六进制 SHA-256>",
  "site_id": "",
  "issued_at": "<UTC ISO-8601>",
  "expires_at": "",
  "features": ["s3_sync", "airgap", "config_transfer"],
  "signature": "<Base64 RSA-SHA256 签名>"
}
```

- `edition` 允许值：`pro`、`enterprise`；公用免费版不签发付费许可证。
- `features` 允许值：`s3_sync`、`airgap`、`config_transfer`、`service_install`、`audit_export`、`private_discovery`、`unlimited_sync`。
- 专业版必须包含 `s3_sync`、`airgap`、`config_transfer`，不得包含企业专属功能；企业版必须包含全部七项功能。
- `machine_fingerprint` 必填，必须为 64 位十六进制，且与目标机器的 `TMachineIdentityProvider.Fingerprint` 匹配；`site_id` 仅作为签名元数据，不能替代机器绑定。
- `expires_at` 为空字符串表示买断；非空时必须晚于 `issued_at`。
客户端验签实现见 `src/core/uDeepSyncUnlock.pas`，载荷契约与负向用例见 `Tests/TestCompatibility.pas`。

## 3. 签发流程

在隔离签发机上使用生产私钥和 RSA PKCS#1 v1.5 / SHA-256 完成签名。完整 `.lic` 文件是单个 JSON 对象：上述八个字段加上 `signature`。`signature` 为对规范载荷 UTF-8 字节进行签名后的 Base64 文本。规范载荷字段顺序固定为：

```text
app_id, edition, max_devices, machine_fingerprint, site_id, issued_at, expires_at, features
```

操作步骤：

1. 按上表生成规范载荷 JSON；再次核对 `app_id`、版本、设备绑定、签发时间和功能集。
2. 从凭据管理器取出生产私钥，禁止将私钥写入批处理文件、环境变量或命令历史。
3. 对不含 `signature` 的规范载荷 UTF-8 字节签名，将 Base64 签名写入 `signature` 字段并保存为 `.lic` 文件。
4. 使用 DeepSync 的许可证导入界面验证；验证成功后再交付客户。
5. 签发后按组织凭据策略轮换/封存私钥，不在签发机以外的任何环境使用。

自动化回归使用 `Tests/TestCompatibility.pas` 内的静态签名夹具；不得把生产签名当作测试夹具，也不得让测试持有生产私钥。
