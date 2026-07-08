# DeepSync 商业化设计方案

> 状态：已定稿 | 日期：2026-06-12 | 作者：付乙 + Claude

---

## 1. 目标

为 DeepSync 引入混合商业化模型：

- **Free 版**：基础功能，满足日常同步需求
- **PRO 版**（付费）：全功能无限制，终身/年付/2年/5年四档
- **免费获取途径**：安装即送 90 天 + 邀请双方各得 90 天 + 社交解锁码 +90 天

**核心哲学**：收费让产品更有价值。不防白嫖，用慷慨换增长。

## 2. 架构总览

```
                         DeepSync App (Delphi/FMX)
┌──────────────────────────────────────────────────────────────┐
│                                                              │
│  PRO 升级 UI           功能门面 (DeepBase.Licensing)         邀请/解锁 UI
│  QR码→扫码→轮询        GetTier / HasFeature / GetQuota       输入码→验证→叠加
│         │                    │                        │      │
│         ▼                    ▼                        ▼      │
│  ┌──────────────┐  ┌──────────────────┐  ┌────────────────┐  │
│  │ Commerce     │  │ License (v2)      │  │ Unlock (v2)    │  │
│  │ SafeClient   │  │ RSA 本地验签      │  │ 社交码验证      │  │
│  │ /dk/* HTTP   │  │ 离线许可快照      │  │ 邀请码验证      │  │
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
│  /dk/commerce/entitlements   → 权益查询 (所有权益状态)          │
│  /dk/license/snapshot/issue  → RSA 签名离线许可               │
│  /dk/invite/generate         → 生成邀请码 (注册时)              │
│  /dk/invite/apply            → 应用邀请码 (双方各 +90天)        │
│  /dk/unlock/validate         → 验证社交解锁码                  │
│                                                              │
│  已就绪：微信商户号 1103517195，APIv3 证书，回调域名           │
└──────────────────────────────────────────────────────────────┘
```

**关键设计原则**：
- 所有用户级别、权益、邀请记录在 deepkit-db4 中，客户端不做授权判定
- 复用已有的 `DeepBase.Commerce.SafeClient` 封装所有 HTTP 调用
- 两层验证：在线时走 SafeClient 查权益；离线时用 RSA 本地验签
- 安装即试用 (90 天)、邀请奖励 (双方 +90 天)、社交解锁码 (+90 天) 三条免费路径

## 3. 定价（4 个 SKU）

| product_id | 名称 | 价格 | 有效期 | entitlement_duration_days |
|------|------|------|------|------|
| `deepsync_lifetime` | DeepSync PRO 终身 | ¥99 | 永久 | 0 |
| `deepsync_1y` | DeepSync PRO 年付 | ¥29 | 365 天 | 365 |
| `deepsync_2y` | DeepSync PRO 2 年 | ¥39 | 730 天 | 730 |
| `deepsync_5y` | DeepSync PRO 5 年 | ¥69 | 1825 天 | 1825 |

**定价逻辑**：终身 = 年付 × 3.4；5年 = 年付 × 2.4——用户一算就知道终身最划算，5 年次之。

## 4. 免费获取路径

### 4.1 安装即送 90 天

```
用户首次启动 → device_anonymous 登录
  → 后端检测 device_id 首次出现
  → 自动下发 deepsync_trial 权益 (90天)
  → 客户端检测到 PRO 权益 → 全功能生效
```

- 同一 device_id 只送一次
- 不防重装：用户愿意折腾，说明他在乎

### 4.2 邀请奖励（双方各 +90 天）

```
用户首次注册 → 后端自动生成邀请码 (基于 user_id)
A 分享邀请码给 B → B 首次启动时在 App 内输入邀请码
  → 后端验证：邀请码有效、B 为首次注册、A ≠ B
  → B 获得 trial 90天 + invitee_bonus 90天 = 共 6 个月
  → A 获得 inviter_bonus 90天，叠加在已有权益上
  → 双方 invite_count 各 +1
```

**规则**：
- 邀请码在用户注册时自动生成，终身不变
- 每个人都只能被一个人邀请（`invited_by` 唯一），但可以邀请无数人
- A 邀请 B，B 邀请 C，C 邀请 D — 邀请链不限深度
- 同一对人不能重复互邀

**后端需记录**：

| 表 | 字段 |
|------|------|
| users | `invite_code`, `invited_by`, `invite_count`, `invite_chain_depth` |
| entitlements | `code` (trial / inviter_bonus / invitee_bonus / pro_lifetime / pro_1y / …), `valid_until` |
| invite_logs | `inviter_user_id`, `invitee_user_id`, `invite_code`, `created_at` |

### 4.3 社交解锁码（+90 天）

- 公司订阅号「和悦」自动回复 / 菜单中发放解锁码
- 格式：`OS2506A`（DeepSync 产品码 + 年月 + 校验字）
- 有效期：当月 + 前 2 个月（3 个月滚动）
- 用户 App 内输入 → 后端验证 → 叠加 +90 天 PRO

### 4.4 公众号「和悦」的角色

| 能力 | 场景 |
|------|------|
| 关注自动回复 | 附带解锁码 + 下载链接 |
| 底部菜单 | 下载 / 升级 PRO / 输入邀请码 |
| 模板消息 | PRO 到期前 7 天推送续费提醒 |
| 分享有奖 | 分享文章到朋友圈 → 截图 → 审核发放解锁码 |
| 新品通知 | 新工具发布时推送 |
| 客服入口 | 留言 → 转发到管理端 |

## 5. PRO 到期降级行为

**原则：已有不舍弃，只限制新建。**

| 场景 | 行为 |
|------|------|
| 同步任务超限 (已建 5 个，Free 限 3 个) | 已建的继续运行；新建的按钮灰掉 + 提示「升级 PRO」 |
| 远程设备超限 | 已有连接保留不中断；新增连接拒绝 + 升级提示 |
| 屏幕共享鼠标超限 | 多余远程光标断开；本机仍可分享给 1 个观看者 |
| 定时调度 | 已有的定时任务继续运行；不能新建/编辑定时规则 |
| 画质/帧率 | 降级到 Free 档位（中等画质 / 15fps） |

## 6. 功能分层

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

## 7. PRO 购买流程

```
用户点击「升级 PRO」
  → SafeClient.EnsureUser (device_anonymous 免密登录)
  → UpgradeFlow.StartPaidUpgrade('deepsync_5y', cppWeChatPay, cpcNative)
  → 后端创建订单 + 支付意图，返回 QR 码
  → App 显示 QR 码 (TQRCode)
  → 用户微信扫码 → 付款
  → App 轮询 Entitlements (每 2 秒，最多 120 秒)
  → 检测到 pro_5y 权益 → 刷新 LicenseSnapshot
  → PRO 功能立即生效
```

**后端改动**：注册 App + 插入 4 个 products 行 + 新增 invite/unlock 端点

**客户端代码量**：约 200 行 Delphi（HTTP + JSON + QR 码 + 轮询）

## 8. 依赖的 DeepBase 基础设施

| 模块 | 用途 |
|------|------|
| `DeepBase.Commerce.SafeClient` | HTTP 客户端，封装 /dk/ 全部 API |
| `DeepBase.Commerce.Permissions` | 功能开关 + Tier 比对 |
| `DeepBase.Commerce.UpgradeFlow` | 客户端升级流程 |
| `DeepBase.License` | RSA 许可签发/验签 (离线) |
| `DeepBase.Unlock` | 社交解锁码验证 |
| `DeepBase.Licensing` (NEW) | 统一门面模块，三合一编排 |

## 9. 待办

- [ ] deepkit-db4 新增 /dk/invite/generate、/dk/invite/apply、/dk/unlock/validate 三个端点
- [ ] 王维端注册 App + 4 个商品
- [ ] 客户端 `DeepBase.Licensing` 模块开发
- [ ] 联调全链路
- [ ] 公众号「和悦」配置自动回复 + 菜单 + 模板消息