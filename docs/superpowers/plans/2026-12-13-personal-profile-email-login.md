# 个人资料设置与全栈登录邮箱改造实施计划

> **设计规格**：[2026-12-13 个人资料、登录邮箱与用户名设计规格](../specs/2026-12-13-personal-profile-settings-design.md)
> **架构选型**：头像方案 A（复用私有 S3 + `ProfileAvatarVerifier` SPI）+ 登录邮箱/用户名方案 1（`email` + `displayName` 字段，界面统一为「登录邮箱」与「用户名」）。

## 实施阶段

1. **数据库与后端身份契约**
   - 修订尚未提交发布的 `V8__identity_account_profile.sql`：将 `identity_accounts.username` 重命名为 `email`（扩长至 `254`）、重命名唯一约束 `identity_accounts_username_key` -> `identity_accounts_email_key`，保留 `display_name`、`avatar_asset_id` 与部分索引（严格遵守 `V3` 无外键/CHECK/触发器/函数/视图规则）。
   - 更新 `ErrorCode.INVALID_CREDENTIALS` 描述为 `"邮箱或密码错误"`。
   - 全面替换 Identity 模块中的 `username` 为 `email`，并在 `IdentityService` 实现标准邮箱归一化与严格校验（ASCII、`3..254`、单 `@`、本地部分 `1..64` 无连续 `..`、域名 >=2 段且有效 TLD/punycode；格式非法返回 `400 invalid_input`）。
   - 同步 `openapi.yaml` 中 `LoginRequest`、`User`、`PatchProfileRequest` 与 `401` 错误示例。
2. **后端测试与契约守卫**
   - 更新 `IdentityFlowTest`、`DeviceAuthorizationFlowTest`、`MigrationBaselineContractTest`、`ResponseContractTest`、`OpenApiContractTest`、`ProxyRemoteIpRateLimitTest`、`BackendTestSupport`、`ProfileAndPasswordIT` 及全仓使用 `login(...)` / `identity.initialize(...)` / `INSERT INTO identity_accounts` 的集成测试，统一使用 RFC 2606 `.test` 合成邮箱。
   - 保持 `EmailUsernameMigrationIT` 与 `ProdCutoverParityIT` 等历史 V1 验证测试不变。
3. **API Client、SDK、CLI 与浏览器扩展**
   - 从服务端 `openapi.yaml` 重新生成 `@dontsapp/api-client` 类型与副本。
   - 更新 `@dontsapp/sdk` 的 `validLogin` 校验与测试、`apps/cli` 测试、`apps/browser-extension` 的 `BindingIdentity` / `session-store` / `auth` / `popup` 逻辑与测试（旧版 `username` 本地会话升级后自动失效引导重连）。
4. **Web 客户端**
   - 更新 `auth-storage`、`auth-session`、`account-scope`（`emailLocalPart` 与 `resolveAccountDisplayName` 邮箱前缀回退）、`login-page`（`type="email"`、`name="email"`、「邮箱」）、`profile-settings`（「用户名」+「登录邮箱」）、`settings-categories`、`settings-navigation`、`shared-shell`、`workspace-home` 及相关单测 / E2E 夹具。
5. **Flutter 客户端（macOS & Android）**
   - 更新 `Account`（`email`、`emailLocalPart`、`effectiveDisplayName`）与 `SessionController.signIn`、`LoginScreen`、`ProfileSettingsSection`、`SettingsNavigation`、`DontsAppCommands` 及全部单测与集成测试夹具。
6. **维护脚本与文档**
   - 同步 `backend/scripts/dev.py`、测试脚本以及 `backend/docs/contracts.md`、`backend/docs/development.md`、`backend/docs/operations.md`、`backend/README.md`、`docs/development.md`、`docs/operations.md`、`docs/user-guide.md`、`apps/web/README.md`。
7. **全量验证与本地 `main` 提交**
   - 验证 `corepack pnpm verify`、`check:api`、`check:docs`、`uv run scripts/check-doc-examples.py`、`backend/scripts/check_docs.py`、后端脚本单测、后端 `./mvnw verify -Pintegration`、`SchemaBaselineAcceptanceIT`、Flutter 3.50.1 `dart format` / `flutter analyze` / `flutter test`。
   - 精确暂存并提交本次个人资料与登录邮箱改造至 `main`，保留工作树中无关的既有未提交 Flutter 变更。
