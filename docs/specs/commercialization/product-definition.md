# DeepSync PRO 产品定义

> 配套 deepkit-db4 Commerce 后端，供王维端参考实现

---

## 一、App 注册

```
app_id: deepsync
app_name: DeepSync
type: desktop
default_tier: free
```

## 二、商品定义（4 个 SKU）

### 2.1 终身买断

```sql
INSERT INTO products (app_id, product_id, name, description,
  amount_minor, currency,
  entitlement_code, entitlement_duration_days, initial_quota,
  tier, max_devices, offline_grace_days, is_active)
VALUES ('deepsync', 'deepsync_lifetime', 'DeepSync PRO 终身',
  '买断制，永久解锁全部 PRO 功能', 9900, 'CNY',
  'deepsync_pro', 0, -1, 'pro', 3, 30, true);
```

### 2.2 年付

```sql
INSERT INTO products (app_id, product_id, name, description,
  amount_minor, currency,
  entitlement_code, entitlement_duration_days, initial_quota,
  tier, max_devices, offline_grace_days, is_active)
VALUES ('deepsync', 'deepsync_1y', 'DeepSync PRO 年付',
  '1 年 PRO 全功能', 2900, 'CNY',
  'deepsync_pro', 365, -1, 'pro', 3, 30, true);
```

### 2.3 2 年

```sql
INSERT INTO products (app_id, product_id, name, description,
  amount_minor, currency,
  entitlement_code, entitlement_duration_days, initial_quota,
  tier, max_devices, offline_grace_days, is_active)
VALUES ('deepsync', 'deepsync_2y', 'DeepSync PRO 2 年',
  '2 年 PRO 全功能', 3900, 'CNY',
  'deepsync_pro', 730, -1, 'pro', 3, 30, true);
```

### 2.4 5 年（主推）

```sql
INSERT INTO products (app_id, product_id, name, description,
  amount_minor, currency,
  entitlement_code, entitlement_duration_days, initial_quota,
  tier, max_devices, offline_grace_days, is_active)
VALUES ('deepsync', 'deepsync_5y', 'DeepSync PRO 5 年',
  '5 年 PRO 全功能，最具性价比', 6900, 'CNY',
  'deepsync_pro', 1825, -1, 'pro', 3, 30, true);
```

### 2.5 商品列表验证

```sql
SELECT app_id, product_id, name, amount_minor, entitlement_duration_days
FROM products WHERE app_id = 'deepsync'
ORDER BY amount_minor;
```

预期输出 4 行，价格从低到高：¥29 / ¥39 / ¥69 / ¥99。

## 三、非购买类权益

以下权益由后端自动下发或邀请/解锁触发，不出现在 products 表中：

| 权益码 | 有效期 | 触发条件 |
|------|------|------|
| `deepsync_trial` | 90 天 | 首次 device_anonymous 登录 |
| `deepsync_invitee_bonus` | 90 天 | 作为被邀请方，已叠加在 trial 上 |
| `deepsync_inviter_bonus` | 90 天 | 每成功邀请一个朋友 |
| `deepsync_unlock_XXXXXX` | 90 天 | 社交解锁码验证通过 |

## 四、Feature Code 映射

DeepSync 客户端根据 entitlements 数组中是否包含 `deepsync_pro` 或 trial/invite/unlock 类权益来判断是否处于 PRO 模式。

```json
{
  "features": {
    "sync_local_count":      { "free": 3,  "pro": -1, "desc": "本机同步任务数上限" },
    "sync_lan_count":        { "free": 3,  "pro": -1, "desc": "局域网同步任务数上限" },
    "remote_devices":        { "free": 4,  "pro": -1, "desc": "远程互传设备数上限" },
    "quickshare":            { "free": -1, "pro": -1, "desc": "快传 (所有版本不限制)" },
    "parallel_transfer":     { "free": 2,  "pro": -1, "desc": "并行传输数上限" },
    "concurrent_tasks":      { "free": 2,  "pro": -1, "desc": "同时执行任务数上限" },
    "scheduled_sync":        { "free": false, "pro": true,  "desc": "定时/计划同步" },
    "screen_share_cursors":  { "free": 1,  "pro": 5,  "desc": "屏幕共享远程鼠标数" },
    "screen_share_quality":  { "free": "medium", "pro": "high", "desc": "屏幕共享画质" },
    "screen_share_fps":      { "free": 15, "pro": 30, "desc": "屏幕共享帧率" },
    "screen_share_audio":    { "free": true, "pro": true, "desc": "屏幕共享音频 (全员支持)" }
  }
}
```

## 五、邀请系统新增端点（王维端开发）

### 5.1 生成邀请码

```
POST /dk/invite/generate
Auth: Bearer {token}
{ "app_id": "deepsync" }
→ { "invite_code": "DS-A3F8X2K9" }
```

后端逻辑：首次调用时生成 `{app_prefix}-{8位随机}` 并持久化到 users.invite_code；再次调用返回已有码。

### 5.2 应用邀请码

```
POST /dk/invite/apply
Auth: Bearer {token}
{ "app_id": "deepsync", "invite_code": "DS-A3F8X2K9" }
→ { "success": true, "bonus_days": 90 }
```

后端逻辑：
1. 验证邀请码存在且邀请方 != 当前用户
2. 当前用户的 invited_by 必须为空
3. 写入 invited_by + 双方各创建 90 天权益 + 写入 invite_logs

### 5.3 验证社交解锁码

```
POST /dk/unlock/validate
Auth: Bearer {token}
{ "app_id": "deepsync", "unlock_code": "OS2506A" }
→ { "success": true, "bonus_days": 90, "level": "share" }
```

后端逻辑：复用 DeepBase.Unlock 的验证规则（产品码 + 日期窗口 + 校验字），通过后下发 90 天权益。

### 5.4 邀请统计（可选）

```
GET /dk/invite/stats?app_id=deepsync
Auth: Bearer {token}
→ { "invite_code": "DS-A3F8X2K9", "invite_count": 5, "total_bonus_days": 450 }
```

## 六、客户端调用链

```
1. 设备登录 (首次启动即送 90 天)
   POST /dk/auth/login
   { login_type: "device_anonymous", app_id: "deepsync", device_id: "<UUID>" }
   → access_token

2. 获取商品列表 (PRO 升级页展示 4 个选项)
   GET /dk/commerce/products?app_id=deepsync
   → [deepsync_1y, deepsync_2y, deepsync_5y, deepsync_lifetime]

3. 创建订单
   POST /dk/commerce/orders
   { user_id, app_id: "deepsync", product_id: "deepsync_5y" }
   → order_id, out_trade_no

4. Native 支付
   POST /dk/commerce/payments/intents
   { order_id, provider: "wechat_pay", channel: "native" }
   → qr_code_data

5. 轮询权益 (确认支付)
   GET /dk/commerce/entitlements?app_id=deepsync
   → [deepsync_pro, ...]

6. 邀请
   POST /dk/invite/generate → invite_code
   POST /dk/invite/apply   → 双方各 +90 天

7. 社交解锁
   POST /dk/unlock/validate → +90 天

8. 离线许可
   POST /dk/license/snapshot/issue
   → RSA 签名许可快照，本地验签 + 缓存
```