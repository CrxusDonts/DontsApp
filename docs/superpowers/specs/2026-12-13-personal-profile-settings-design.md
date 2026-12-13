# DontsApp 个人资料、登录邮箱与用户名设计规格（方案 A + 方案 1）

> **日期**：2026-12-13
> **状态**：已批准并实施（头像方案 A + 登录邮箱/用户名方案 1，覆盖全栈）
> **关联文档**：[架构与数据模型](../../architecture.md) · [后端架构现状](../../../backend/docs/architecture.md) · [HTTP 与正文契约](../../../backend/docs/contracts.md) · [Native 设计系统](../../design/design-system.md)

---

## 1. 背景与目标

### 1.1 设计意图

DontsApp 原先在数据库 `identity_accounts` 与登录接口 `/api/v1/auth/login`、`/api/v1/auth/me` 中使用 `username` 作为登录标识（之前曾临时放宽正则允许 `@`），界面上称作「登录用户名（不可修改）」，同时在个人资料设置里又新增了一个「昵称（`displayName`）」概念。这导致日常以邮箱作为登录账号使用时出现概念拧巴：真正的邮箱不能用标准邮箱格式且仍叫「用户名」，而用户真正想随时修改的对外名称其实是「用户名」。

本次改造将产品模型理顺并贯彻全栈：
- **登录邮箱（底层字段 `email`，不可修改）**：作为唯一的账号登录标识，全栈彻底移除历史 `username` 命名并统一为 `email`，支持标准邮箱格式校验。
- **用户名（底层字段 `displayName`，可随时修改与清空）**：作为工作区展示名称，不要求唯一、支持中文与最多 50 个 Unicode 码点，在 Web、macOS、Android 全端即时同步；未设置或清空时自动回退显示登录邮箱 `@` 前缀。
- **头像（`avatarAssetId`）**：沿用 S3 私有附件直传与权限校验。
- **修改密码**：支持应用内校验当前密码后改密，保留当前会话并吊销其他全部浏览器与已授权设备会话。

### 1.2 目标（Goals）

- **全栈正名登录邮箱**：数据库列、后端接口、OpenAPI 契约、SDK、CLI、浏览器扩展、Web、Flutter 与测试文档统一将 `username` 重命名为 `email`（不可在应用内修改）。
- **标准邮箱格式校验**：登录与本地账号初始化统一归一化并校验标准邮箱（支持 `+` 别名、单字符本地名、最长 254 个字符）。
- **设置页顶部新增「个人资料」分类**：支持从侧栏账户菜单与移动端头像菜单直达，管理工作区「头像」与可随时修改/清空的「用户名」（`displayName`）。
- **一致的展示回退**：侧栏账户区、首页问候语、移动端顶栏/抽屉及头像首字母回退优先显示 `displayName`，留空时回退显示登录邮箱 `@` 前缀（如 `lin@example.com` → `lin`）。
- **账号与安全区**：展示只读「登录邮箱」（完整邮箱地址）与「创建时间」，支持展开「修改密码」（校验当前密码、限流、保留当前会话并吊销其余全部会话），提供跳转「设备与会话」与「退出登录」入口。

### 1.3 非目标（Non-Goals）

- **不支持应用内修改登录邮箱**：登录邮箱作为只读凭证，不提供修改邮箱端点、发信验证码或换绑流程。
- **不扩展多余账号体系能力**：不做公开注册、邮箱验证、找回/重置密码、个人简介或社交外链字段。
- **不改动博客「站长资料」**：工作区个人资料与「博客管理 → 站长资料」完全独立，互不同步或覆盖。
- **不重组既有设置分类**：外观偏好（主题、正文字体、正文宽度）继续留在「通用」；已授权设备列表继续留在「设备与会话」。
- **不改动 Agent 提示词与对话气泡样式**：不将头像或用户名注入 Agent 系统提示词或修改消息气泡组件。

### 1.4 底线与反目标（Anti-Goals）

- 严禁破坏 Maven 单向无环模块拓扑（`asset → identity → common`），严禁绕过或豁免 ArchUnit / Checkstyle 守卫。
- 严禁在 PostgreSQL 新增外键、CHECK 约束、触发器、存储过程或业务视图（遵守 `V3` 去业务逻辑化约束），所有业务校验与关联清理收口在 Java 应用层与事务中。
- 严禁改写已提交的 `V1`–`V7` 迁移基线；本次仅修订尚未提交发布的 `V8__identity_account_profile.sql`。
- 严禁让明文密码或应用 Bearer 凭据进入 URL、日志、S3 请求头或本地错误上报。
- 严禁手改 `@dontsapp/api-client` 生成代码，必须由服务端 `openapi.yaml` 重新生成。
- 所有新增与修改的生产源文件须控制在 600 行以内（受 Checkstyle 与 `check:file-length` 守卫）。

---

## 2. 方案对比与选型

### 2.1 头像存储方案

| 方案 | 做法 | 优点 | 代价 | 结论 |
| --- | --- | --- | --- | --- |
| **方案 A（选定）** | 复用现有 S3 私有附件；`identity` 定义窄 SPI 端口，由 `asset` 实现归属与安全图片校验 | 完整复用 S3 预签名直传、SHA-256 校验与 Web/Flutter 图片缓存；不往数据库存二进制；个人资料与改密内聚在 `identity` | 未开启 `backend.asset.enabled` 时无法上传头像（自动降级首字母头像，用户名与改密照常可用） | **采用** |
| 方案 B | 裁剪压缩成小图直接存进 PostgreSQL 并新增二进制下载端点 | 不依赖 S3 | 引入第二套图片上传、安全校验与鉴权缓存链路；增大备份体积 | 放弃 |
| 方案 C | 在 `backend-app` 编排层同时调用 `AssetApi` 与 `IdentityApi` | 无需定义 SPI | 将个人资料逻辑拆离出 `identity`，内聚性差 | 放弃 |

### 2.2 登录邮箱与用户名字段建模

| 方案 | 做法 | 优点 | 代价 | 结论 |
| --- | --- | --- | --- | --- |
| **方案 1（选定）** | 底层 DB / API / SDK / 客户端模型统一为 `email`（原 `username` 重命名）+ `displayName`（工作区用户名），全端 UI 文案统一为「登录邮箱」+「用户名」 | 历史 `username` 概念彻底退场，源码与日志无语义歧义；DB 迁移直观；直接复用已有 `displayName` 逻辑 | 代码字段 `displayName` 与界面文案「用户名」为业务映射关系，需在契约与注释中明确 | **采用** |
| 方案 2 | 底层也将展示名命名为 `username`，即 `{ email, username }` | 字段名与界面词 1:1 同名 | `username` 语义发生 180° 翻转（从必填唯一登录账号变成可空非唯一展示名），极易与历史迁移、日志和脚本混淆，且须全量返工已有 `displayName` 代码 | 放弃 |

---

## 3. 后端设计（Java 25 / Spring Boot）

### 3.1 数据库增量迁移（更新 `V8__identity_account_profile.sql`）

- 修订尚未提交发布的 `backend/backend-app/src/main/resources/db/migration/V8__identity_account_profile.sql`（绝不修改 `V1`–`V7`）：
  - `ALTER TABLE public.identity_accounts RENAME COLUMN username TO email;`
  - `ALTER TABLE public.identity_accounts ALTER COLUMN email TYPE character varying(254);`
  - `ALTER TABLE public.identity_accounts RENAME CONSTRAINT identity_accounts_username_key TO identity_accounts_email_key;`
  - `ALTER TABLE public.identity_accounts ADD COLUMN display_name character varying(64), ADD COLUMN avatar_asset_id character varying(36);`
  - `CREATE INDEX IF NOT EXISTS idx_identity_accounts_avatar_asset_id ON public.identity_accounts (avatar_asset_id, id) WHERE avatar_asset_id IS NOT NULL;`
- 遵守 `V3` 数据库规则：不新增外键、CHECK 约束、触发器、函数或视图。
- 同步更新 `MigrationBaselineContractTest`，校验 `V8` 包含列重命名、扩长到 `254`、唯一约束重命名、`display_name` / `avatar_asset_id` 新增及部分索引，且不含禁止的约束/触发器/视图。
- 历史迁移基线测试说明：`EmailUsernameMigrationIT`（显式 `flyway("1")` 验证 `V1` 基线约束）与 `ProdCutoverParityIT`（验证旧库切库到 `V1` 基线等价性）保持原有历史验证语义不动。
- 生产升级前提：已有生产库中 `identity_accounts.username` 若存的是合法邮箱，执行 `V8` 可直接无损平移；若存在历史测试或非邮箱账号，需先在维护窗口清理或更正后再应用 `V8`。

### 3.2 邮箱归一化与校验规则

- 在 `IdentityService` 中将 `normalizeUsername` 替换为 `normalizeEmail(String rawEmail)`，同时用于 `initialize(email, password)` 与 `login(email, password, remoteAddress)`：
  1. 拒绝 `null`；执行 `strip().toLowerCase(Locale.ROOT)`。
  2. 总长度须为 `3..254` 个字符，且全部为可打印 ASCII（拒绝空白、ISO 控制字符与非 ASCII 字符）。
  3. 必须精确包含 `1` 个 `@`，拆分为本地部分 `local`（`1..64` 字符）与域名部分 `domain`（`3..253` 字符）。
  4. `local` 规则：匹配 `^[a-z0-9](?:[a-z0-9._%+-]{0,62}[a-z0-9])?$` 且不能包含连续 `..`（支持单字符本地名如 `a@example.test` 及 `+` 别名如 `a+b@example.test`，拒绝首尾 `.`）。
  5. `domain` 规则：按 `.` 分隔至少 2 段标签，不允许首尾 `.` 或连续 `..`；每段长度 `1..63` 且匹配 `^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?$`；末段顶级域名（TLD）匹配 `^[a-z]{2,63}$` 或 punycode `^xn--[a-z0-9-]{1,59}[a-z0-9]$`。
- **错误语义**：
  - `initialize` 或 `login` 传入格式非法邮箱：抛出 `400 invalid_input`（避免无效输入冲击摘要验证与 Redis 限流键）。
  - 格式合法但账号不存在或密码不匹配：`login` 统一抛出 `401 invalid_credentials`（对存在与不存在的邮箱执行同等成本 BCrypt 摘要校验，防账号枚举；公开错误描述更新为「邮箱或密码错误」）。
- **限流与初始化入口**：
  - `LoginThrottle` / `RedissonIdentityThrottle` 参数与 Redis 限流键语义更新为归一化 `email` + `remoteAddress`（保持每分钟 10 次登录限流窗口与 `429 rate_limited` + `Retry-After: 60`）。
  - `backend.initialize-user` Spring 配置属性名保持不变（维持 `BackendConfiguration` 启动脚本与运维命令接口稳定），但其入参语义、`backend/scripts/dev.py init-user <email>` 及帮助提示全部切换为邮箱。

### 3.3 模块边界与头像校验 SPI

- 在 `identity` 模块公开 `ProfileAvatarVerifier` 接口：`void verifyOwnedImage(String ownerId, String assetId)`。
- 在 `asset` 模块提供 `AssetProfileAvatarVerifier` 实现：
  - 未启用 `backend.asset.enabled` 时抛出 `503 dependency_unavailable`。
  - 校验 UUID 合法性、通过 `AssetApi.requireOwned` 核验归属（越权或不存在返 `404 not_found`）、校验 MIME 类型位于安全图片白名单 `image/png`、`image/jpeg`、`image/webp`、`image/gif`、`image/avif`（非白名单返 `400 invalid_input`）。
- 在 `CrossModuleAssetReferenceMapper` 中保护 `identity_accounts.avatar_asset_id` 被引用的私有附件不被临时清理任务误删。

### 3.4 HTTP 契约（OpenAPI 3.1）

所有接口均遵循 `ApiResponse<T>`（`{code, desc, data}`）、`Cache-Control: no-store`、严格 JSON 类型与未知字段拒绝。

1. **登录接口 `POST /api/v1/auth/login`**：
   - 请求体 `LoginRequest`：`{ email: string, password: string }`（`required: [email, password]`；`toString()` 对 `password` 严格脱敏，避免密码进入日志）。
   - 响应 `200 ApiResponse<LoginResult>`：`{ token, tokenType: "Bearer", expiresAt, user }`。
2. **用户信息对象 `User`（`/auth/login`、`/auth/me`、`/auth/device/token`、`PATCH /api/v1/auth/me`）**：
   - `id: string`
   - `email: string`
   - `displayName: string | null`（显式序列化 `null`）
   - `avatarAssetId: string | null`（显式序列化 `null`）
   - `createdAt: string`（ISO 8601 UTC 字符串）
3. **更新个人资料 `PATCH /api/v1/auth/me`**：
   - 请求体 `PatchProfileRequest` 使用 `@JsonAutoDetect(Visibility.NONE)` + `@JsonSetter` 严格区分字段省略与显式 `null` 清空，同时拒绝未知字段（如 `displayNamePresent`）与错误类型；请求体至少包含 `displayName` 或 `avatarAssetId` 之一，否则返 `400 invalid_input`。
   - `displayName`（工作区用户名）：`null` 或去首尾空白为空字符串规范化为 `null`；非空去首尾空白后须为 `1..50` 个 Unicode 码点，拒绝 ISO 控制字符、`U+0000` 与孤立 UTF-16 surrogate。
   - `avatarAssetId`：`null` 清空引用（保留不可变 S3 字节）；非空经 `ProfileAvatarVerifier` 核验归属与安全图片类型。
   - 响应：`200 ApiResponse<User>`，附带 `Cache-Control: no-store` 与 `X-Session-Expires-At`。
4. **修改密码 `POST /api/v1/auth/password`**：
   - 请求体 `ChangePasswordRequest`：`{ currentPassword: string, newPassword: string }`（`toString()` 严格脱敏）。
   - 施加与登录同等级的 `RedissonIdentityThrottle` 限流（超限返 `429 rate_limited` + `Retry-After: 60`）。
   - 校验 `currentPassword`（错误返 `401 invalid_credentials` 且不销毁当前会话）与 `newPassword`（至少 12 个字符、UTF-8 ≤ 72 字节、不能与当前密码相同）。
   - 使用 BCrypt（cost 12）更新摘要，事务级咨询锁 `OwnerLockApi("identity.device")` 串行化，**保留当前请求令牌继续有效**，撤销同一用户的其他全部浏览器会话及已授权设备会话并标记 `identity_device_sessions.revoked_at`。
   - 响应：`200 ApiResponse<null>`（`data` 显式为 `null`），附带 `Cache-Control: no-store` 与 `X-Session-Expires-At`。

---

## 4. 展示名回退与全端同步规则

各端对账号展示名称采用完全一致的派生函数：

```text
effectiveDisplayName(displayName, email):
  1. 若 displayName 去首尾空白后非空，返回该值；
  2. 否则取 email 去首尾空白后首个 '@' 之前的本地部分；
  3. 防御性兜底：若不含 '@' 或前缀为空，返回完整 email。
```

**全端展示位置对照**：
- **使用 `effectiveDisplayName`**：侧栏账户按钮（Web `AccountMenu` / Flutter `WorkspaceSidebarFooter`）、首页问候语（`下午好，{name}`）、移动端顶栏头像与账号面板标题（`WorkspaceMobileTopBar` / `WorkspaceMobileAccountSheet`）、未设头像或加载失败时的首字母圆形回退。
- **使用完整 `email`**：设置「个人资料 → 账号与安全 → 登录邮箱」、登录失败/重认证回填输入框、浏览器扩展 Popup 当前账号提示、CLI 登录身份信息与凭据存储。

---

## 5. Web 客户端设计（`apps/web`）

视觉严格遵循 [Native 设计系统](../../design/design-system.md)。

### 5.1 认证、存储与登录页

- **`SessionUser`（`auth-storage.ts`）**：将 `username` 字段替换为 `email: string`；`readSession` 校验 `typeof record.user?.email === 'string' && record.user.email.length > 0`。升级后旧浏览器本地存储中的历史 `username` 会话将自动被视为无效并引导使用邮箱重新登录，避免脏结构残留。
- **`auth-session.ts` & `account-scope.ts`**：`signIn(email, password)` 调用 `POST /api/v1/auth/login`；`account-scope.ts` 导出 `useAccountEmail`、`useAccountDisplayName`（内含 `@` 前缀回退）。
- **登录页（`login-page.tsx`）**：表单标签改为「邮箱」，输入框使用 `id="login-email"`、`name="email"`、`type="email"`、`autoComplete="email"`、`inputMode="email"`。

### 5.2 「个人资料」设置页

- 导航与路由：`/settings?section=profile` 位于「工作区」分组最上方；导航检索关键词覆盖 `个人资料 头像 用户名 昵称 邮箱 登录邮箱 账号 创建时间 修改密码 密码 安全 退出登录`；`AccountMenu` 顶部保留「个人资料」直达入口。
- **分组一：个人资料**
  - **头像行**：64px `AccountAvatar` 预览 + 「上传头像 / 更换头像」 + 已有头像时的「移除头像」（支持 PNG/JPG/WebP/GIF/AVIF，≤ 6 MiB；直传确认并 `PATCH /api/v1/auth/me` 成功后替换预览）。
  - **用户名行**：输入框 label 为「用户名」（`maxLength={50}`，placeholder 为邮箱 `@` 前缀），说明「显示在侧栏账户区和首页问候语中；留空时默认显示邮箱前缀。」，支持中文 IME 组合输入保护；保存成功提示「用户名已保存。」/「已清除用户名，将默认显示邮箱前缀。」。
- **分组二：账号与安全**
  - **登录邮箱**：只读展示完整 `email`（胶囊等宽标签），说明「仅用于登录认证，不可修改。」。
  - **创建时间**：只读展示（`formatLocalDateTime24`）。
  - **修改密码**：`ProfilePasswordForm` 展开表单（当前密码、新密码、确认新密码；显隐切换、校验与成功清空并提示其他设备需重新登录）。
  - **设备与会话** + **退出登录**：跳转至「设备与会话」分类及触发登出确认。

---

## 6. Flutter 客户端设计（`apps/flutter_client`，macOS & Android）

视觉与交互严格遵循 Native 设计系统，严禁在平台 WebView 上方叠加 `BackdropFilter`。

- **数据层（`data/session.dart`）**：
  - `Account` 将 `username` 字段重命名为 `email`，`fromJson` 解析非空 `email`，`effectiveDisplayName` 优先返回去空白非空的 `displayName`，否则回退 `email` 的 `@` 前缀。
  - `SessionController.signIn(String email, String password)` 提交 `{ 'email': email.trim(), 'password': password }` 至 `/api/v1/auth/login`。
- **登录页（`app/login_screen.dart`）**：
  - 输入标签改为「邮箱」、placeholder 改为「输入邮箱」、配置 `TextInputType.emailAddress` 与 `AutofillHints.email`；重新认证横幅触发登录时回填 `widget.session.account?.email`。
- **个人资料页与壳层**：
  - `ProfileSettingsSection` 对应组别、交互与提示文案与 Web 完全对齐（头像上传/移除、用户名编辑保存/清空、只读登录邮箱、创建时间、修改密码表单、跳转设备与退出登录）。
  - `WorkspaceSidebarFooter`、`WorkspaceFoldableRail`、`WorkspaceMobileTopBar`、`WorkspaceMobileAccountSheet` 与首页问候语全部使用 `account?.effectiveDisplayName` 与 `account?.avatarAssetId`。
  - 设置搜索关键词同步加入 `用户名 邮箱 登录邮箱`。

---

## 7. API 客户端、SDK、CLI 与浏览器扩展

- **OpenAPI 契约同步**：更新 `backend/backend-app/src/main/resources/static/openapi.yaml` 后，运行生成命令同步 `packages/api-client/backend-openapi.yaml` 与 `packages/api-client/src/backend-schema.d.ts`。
- **`@dontsapp/sdk`**：`login` 请求体与响应校验切换为 `email`，`Identity` 类型及会话持久化同步为 `{ id, email, ... }`。
- **浏览器扩展（`apps/browser-extension`）**：
  - `BindingIdentity = Pick<Identity, 'id' | 'email'>`；消息结构校验由 `['id', 'username']` 改为 `['id', 'email']`；Popup 状态栏展示 `status.identity.email`。
  - 旧版本扩展本地缓存会话（含 `username` 而无 `email`）在升级后需自动判定为未登录/失效并引导重新授权。
- **CLI（`apps/cli`）**：跟随 `@dontsapp/sdk` 类型更新 `email` 登录与身份读取；旧版 CLI 凭据需在升级后重新授权。
- **跨端协同发布边界**：服务端与 Web 同步升级后，已安装的原生桌面/移动客户端、CLI 与浏览器扩展需同步升级至对应版本。

---

## 8. 实现同步清单与验证闭环

1. **测试账号约定**：全仓新增及改造的测试账号统一使用 RFC 2606 `.test` 域名合成邮箱（例如 `owner@example.test`、`alice@example.test`、`bob@example.test`、`features@example.test`、`outsider@example.test`、`agent-test@example.test`）。
2. **同步更新范围**：
   - 后端单测与集成测试：`BackendTestSupport`、`IdentityFlowTest`、`ResponseContractTest`、`OpenApiContractTest`、`MigrationBaselineContractTest`、`ProfileAndPasswordIT`、`BackendHttpIT`、`DeviceAuthorizationIT`、`NonAgentSchemaConsolidationIT` 及其他引用登录用户名或 `identity_accounts.username` 的 `*IT` 与测试夹具（保留 `EmailUsernameMigrationIT` 与 `ProdCutoverParityIT` 不改）。
   - 脚本与工具：`backend/scripts/dev.py`、`backend/scripts/test_agent.py`、`backend/scripts/acceptance/agent/behavior/runner.py`、`apps/flutter_client/scripts/test_java_workspace.py` 等验收脚本。
   - Web / SDK / 扩展 / Flutter 单测与 E2E 夹具（含 `apps/web/tests/e2e/` 下相关 mock）。
   - 文档：`backend/docs/contracts.md`、`backend/docs/features/redis.md`、`backend/README.md`、`docs/development.md`、`docs/operations.md`、`docs/user-guide.md`。
3. **验证闭环**：
   - `corepack pnpm --filter @dontsapp/api-client backend:generate --source "$PWD/backend/backend-app/src/main/resources/static/openapi.yaml"`、`corepack pnpm check:api`、`corepack pnpm check:docs`、`uv run scripts/check-doc-examples.py`、`python3 backend/scripts/check_docs.py`。
   - `corepack pnpm verify`（全量 lint、format、弃用、单测、类型、构建、工具链）。
   - `cd backend && ./mvnw verify -B`、`-Pintegration` 关键集成套件及 `python3 scripts/test_rich_content.py --test-class SchemaBaselineAcceptanceIT`。
   - Flutter 3.50.1：`dart format`（改动文件）、`flutter analyze --no-pub`、`flutter test --no-pub test`。
