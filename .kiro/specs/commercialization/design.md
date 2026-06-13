# DeepSync 商业化设计方案

> 状态：设计中 | 日期：2026-06-12 | 作者：付乙 + Claude

---

## 1. 目标

为 DeepSync 引入混合商业化模型：

- **Free 版**：基础功能，满足日常同步需求
- **PRO 版**（付费）：全功能无限制，¥299 买断 / 年付待定
- **社交解锁**：通过关注公众号 / 分享获取解锁码，解锁部分 PRO 功能（3个月有效期）

## 2. 架构总览

```
                         DeepSync App (Delphi/FMX)
┌──────────────────────────────────────────────────────────────┐
│                                                              │
│  PRO 升级 UI           功能门面 (DeepBase.Licensing)         社交解锁 UI
│  QR码→扫码→轮询        GetTier / HasFeature / GetQuota       输入码→验证→升级
│         │                    │                        │      │
│         ▼                    ▼                        ▼      │
│  ┌──────────────┐  ┌──────────────────┐  ┌────────────────┐  │
│  │ Commerce     │  │ License (v2)      │  │ Unlock (v2)    │  │
│  │ SafeClient   │  │ RSA 本地验签      │  │ 社交码验证      │  │
│  │ /dk/* HTTP   │  │ 离线许可快照      │  │ 关注/分享码    │  │
│  └──────┬───────┘  └──────────────────┘  └────────────────┘  │
│         │                                                    │
└─────────┼────────────────────────────────────────────────────┘
          │ HTTPS
          ▼
┌──────────────────────────────────────────────────────────────┐
│                   deepkit-db4 (FastAPI + PostgreSQL)          │
│                                                              │
│  /dk/auth/login              → device_anonymous → token       │
│  /dk/commerce/products       → 商品列表 (app_id=deepsync)     │
│  /dk/commerce/orders         → 创建订单                       │
│  /dk/commerce/payments/      → 微信支付 Native QR             │
│  /dk/commerce/entitlements   → 权益查询 (轮询支付结果)        │
│  /dk/license/snapshot/issue  → RSA 签名离线许可               │
│                                                              │
│  已就绪：微信商户号 1103517195，APIv3 证书，回调域名           │
└──────────────────────────────────────────────────────────────┘
```

**关键设计原则**：
- DeepSync 只做客户端集成，**不建新后端**
- 复用已有的 `DeepBase.Commerce.SafeClient` 封装所有 HTTP 调用
- 两层验证：在线时走 SafeClient 查权益；离线时用 RSA 本地验签
- 社交解锁走独立路径，不干扰 PRO 体系

## 3. 依赖的 DeepBase 基础设施

| 模块 | 路径 | 用途 |
|------|------|------|
| `DeepBase.Commerce.SafeClient` | Features/ | HTTP 客户端，封装 /dk/ 全部 API |
| `DeepBase.Commerce.Types` | Features/ | 商品/订单/支付/权益数据结构 |
| `DeepBase.Commerce.Permissions` | Features/ | 功能开关 + Tier 比对 |
| `DeepBase.Commerce.UpgradeFlow` | Features/ | 客户端升级流程 (StartPaidUpgrade) |
| `DeepBase.Commerce.Service` | Features/ | 服务端 Commerce 逻辑 (后端用) |
| `DeepBase.Commerce.Backend.Contract` | Features/ | REST 路由常量定义 |
| `DeepBase.License` | Core/ | RSA 许可签发/验签 (离线) |
| `DeepBase.Unlock` | Features/ | 社交解锁码 (关注/分享) |

**待改造**：
- `DeepBase.Unlock`：当前全功能旁路，需恢复真实校验
- `DeepBase.License`：当前离线自验证，需补在线刷新链路
- 新增 `DeepBase.Licensing`：统一门面模块，三合一��排

## 4. PRO 购买流程

```
用户点击「升级 PRO」
  → SafeClient.EnsureUser (device_anonymous 免密登录)
  → UpgradeFlow.StartPaidUpgrade('deepsync_pro', cppWeChatPay, cpcNative)
  → 后端创建订单 + 支付意图，返回 QR 码
  → App 显示 QR 码 (TQRCode)
  → 用户微信扫码 → 付款
  → App 轮询 Entitlements (每 2 秒，最多 120 秒)
  → 检测到 deepsync_pro 权益 → 刷新 LicenseSnapshot
  → PRO 功能立即生效
```

**后端改动**：`INSERT INTO products ... VALUES ('deepsync', 'deepsync_pro', ...)` 一行 SQL

**客户端代码量**：约 200 行 Delphi（HTTP + JSON + QR 码 + 轮询）

## 5. 功能分层 (Free / PRO / 社交解锁)

> ⚠️ 待确认：product → entitlements → features 映射

### 5.1 已确定维度

| 维度 | Free | PRO |
|------|------|-----|
| 本机同步任务数 | 3 | 无限 |
| 局域网同步任务数 | 3 | 无限 |
| 远程机器互传 | 4 台 | 无限 |
| 快传功能 | 不限 | 不限 |
| 屏幕共享鼠标 | 1 个 | 5 个 |
| 并行传输数 | 2 路 | 无限制 |
| 同步调度 | 仅手动 | 定时/计划 |
| 同时执行任务数 | 2 个 | 无限制 |
| 屏幕共享画质 | 中等 | 高清 |
| 屏幕共享帧率 | 15fps | 30fps |
| 屏幕共享音频 | 支持 | 支持 |

### 5.2 排除项

- 不做云存储备份
- 不做远程代理 (Agent)
- 不做开机自启差异化
- 不做冲突自动处理差异化
- 不做同步历史保留差异化
- 不做文件类型过滤器差异化

### 5.3 社交解锁 (TBD)

社交解锁路径和功能边界待进一步设计。

## 6. 支付与定价

| 属性 | 值 |
|------|-----|
| 产品 ID | `deepsync_pro` |
| 当前定价 | ¥299 买断 |
| 支付渠道 | 微信支付 Native QR |
| 商户号 | 1103517195 |
| 可选渠道 | 支付宝 (待配置)、Stripe (国际版、待配置) |

## 7. 待解决问题

- [ ] Product → Entitlement → Feature 的具体映射设计
- [ ] 社交解锁功能和 PRO 的具体交集/互补
- [ ] 买断 vs 年付的最终决定
- [ ] 国际版 (Stripe) 产品定义
- [ ] 试用期设计 (是否需要 14 天免费试用？)
- [ ] PRO 迁移场景 (换设备后如何恢复 PRO)
