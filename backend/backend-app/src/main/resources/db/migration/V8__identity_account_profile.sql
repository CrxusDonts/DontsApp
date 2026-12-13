-- 将登录标识列统一重命名为 email 并扩长至 254，补充可空的工作区用户名与私有头像引用，并补齐跨模块引用保护索引。
-- 严禁新增外键、CHECK 约束、触发器、函数或视图。

ALTER TABLE public.identity_accounts
    RENAME COLUMN username TO email;

ALTER TABLE public.identity_accounts
    ALTER COLUMN email TYPE character varying(254);

ALTER TABLE public.identity_accounts
    RENAME CONSTRAINT identity_accounts_username_key TO identity_accounts_email_key;

ALTER TABLE public.identity_accounts
    ADD COLUMN display_name character varying(64),
    ADD COLUMN avatar_asset_id character varying(36);

CREATE INDEX IF NOT EXISTS idx_identity_accounts_avatar_asset_id
    ON public.identity_accounts (avatar_asset_id, id)
    WHERE avatar_asset_id IS NOT NULL;
