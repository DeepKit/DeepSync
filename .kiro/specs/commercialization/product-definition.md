# DeepSync PRO 产品定义

> 配套 deepkit-db4 Commerce 后端设计，供王维端参考实现

---

## 一、App 注册

```
app_id: deepsync
app_name: DeepSync
type: desktop
default_tier: free
```

## 二、商品定义 (products 表)

只有 **一个 SKU**，买断制：

| 字段 | 值 | 说明 |
|------|-----|------|
| app_id | `deepsync` | |
| product_id | `deepsync_pro` | |
| name | `DeepSync PRO` | |
| description | `解锁全部 PRO 功能：无限同步任务、无限远程设备、5 鼠标屏幕共享、高清画质、定时调度` | |
| amount_minor | `29900` | ¥299 (分) |
| currency | `CNY` | |
| entitlement_code | `deepsync_pro` | 购买后下发此权益码 |
| entitlement_duration_days | `0` | 0 = 永久 (买断) |
| initial_quota | `-1` | -1 = 无限配额 |
| tier | `pro` | |
| max_devices | `3` | 一个 PRO 许可最多绑定 3 台设备 |
| offline_grace_days | `30` | 离线宽限期 30 天 |
| is_active | `true` | |

## 三、权益 → 功能开关映射

DeepSync 客户端启动时调用 `GET /dk/commerce/entitlements?app_id=deepsync`，根据返回的 entitlements 数组判断各功能的开关状态。

**规则**：
- 没有 `deepsync_pro` 权益 → Free 模式
- 有 `deepsync_pro` 权益且有效 → PRO 模式
- 有社交解锁权益（如 `unlock_follow_OS2506X`）→ 叠加效果（取上限值）

### Feature Code 定义

DeepSync 客户端调用 `PermissionClient.HasFeature()` 时使用的 feature codes：

```json
{
  "features": {
    "sync_local_count": {
      "free": 3,
      "pro": -1,
      "desc": "本机同步任务数上限"
    },
    "sync_lan_count": {
      "free": 3,
      "pro": -1,
      "desc": "局域网同步任务数上限"
    },
    "remote_devices": {
      "free": 4,
      "pro": -1,
      "desc": "远程互传设备数上限"
    },
    "quickshare": {
      "free": -1,
      "pro": -1,
      "desc": "快传 (所有版本不限制)"
    },
    "parallel_transfer": {
      "free": 2,
      "pro": -1,
      "desc": "并行传输数量上限"
    },
    "concurrent_tasks": {
      "free": 2,
      "pro": -1,
      "desc": "同时执行任务数上限"
    },
    "scheduled_sync": {
      "free": false,
      "pro": true,
      "desc": "定时/计划同步"
    },
    "screen_share_cursors": {
      "free": 1,
      "pro": 5,
      "desc": "屏幕共享远程鼠标数"
    },
    "screen_share_quality": {
      "free": "medium",
      "pro": "high",
      "desc": "屏幕共享画质"
    },
    "screen_share_fps": {
      "free": 15,
      "pro": 30,
      "desc": "屏幕共享帧率"
    },
    "screen_share_audio": {
      "free": true,
      "pro": true,
      "desc": "屏幕共享音频捕获"
    }
  }
}
```

## 四、数据库脚本 (王维端执行)

### 4.1 注册 App

```sql
INSERT INTO apps (app_id, app_name, app_type, default_tier, is_active)
VALUES ('deepsync', 'DeepSync', 'desktop', 'free', true);
```

### 4.2 创建商品

```sql
INSERT INTO products (
  app_id, product_id, name, description,
  amount_minor, currency,
  entitlement_code, entitlement_duration_days, initial_quota,
  tier, max_devices, offline_grace_days,
  is_active
) VALUES (
  'deepsync', 'deepsync_pro', 'DeepSync PRO',
  '解锁全部 PRO 功能：无限同步任务、无限远程设备、5 鼠标屏幕共享、高清画质、定时调度',
  29900, 'CNY',
  'deepsync_pro', 0, -1,
  'pro', 3, 30,
  true
);
```

### 4.3 验证

```sql
-- 确认商品注册成功
SELECT app_id, product_id, name, amount_minor, tier
FROM products WHERE app_id = 'deepsync';
```

## 五、客户端调用链 (联调时确认)

```
1. 设备登录
   POST /dk/auth/login
   { login_type: "device_anonymous", app_id: "deepsync", device_id: "<UUID>" }
   → access_token

2. 获取商品列表
   GET /dk/commerce/products?app_id=deepsync
   Auth: Bearer {token}
   → [deep_sync_pro]

3. 创建订单
   POST /dk/commerce/orders
   Auth: Bearer {token}
   { user_id, app_id: "deepsync", product_id: "deepsync_pro" }
   → order_id, out_trade_no

4. 创建支付意图
   POST /dk/commerce/payments/intents
   Auth: Bearer {token}
   { order_id, provider: "wechat_pay", channel: "native" }
   → qr_code_data (微信扫码链接)

5. 查询权益 (轮询支付结果)
   GET /dk/commerce/entitlements?app_id=deepsync
   Auth: Bearer {token}
   → 数组中的 deepsync_pro 确认权益

6. 刷新许可快照
   POST /dk/license/snapshot/refresh
   Auth: Bearer {token}
   { app_id: "deepsync", device_id: "<UUID>" }
   → RSA 签名许可，客户端本地验签 + 离线缓存
```

---

> **说明**：feature codes 的具体映射逻辑在 DeepSync 客户端实现，后端只负责：
> 1. 管理 products 表
> 2. 处理订单 → 支付 → 下发 entitlement
> 3. 签发 license snapshot (RSA 离线许可)
>
> Feature 值的读取和门控由 `DeepBase.Licensing` 模块在客户端本地完成。
