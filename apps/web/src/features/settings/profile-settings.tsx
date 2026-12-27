import { BackendApiError, type BackendComponents, backendData } from '@dontsapp/api-client';
import { isImeComposing } from '@dontsapp/editor/browser/ime';
import { Button } from '@dontsapp/ui/kit/button';
import { Input } from '@dontsapp/ui/kit/input';
import { useQueryClient } from '@tanstack/react-query';
import { ChevronRight, CircleUser, LogOut, Shield, Trash2, Upload } from 'lucide-react';
import { type KeyboardEvent, type SubmitEvent, useEffect, useId, useMemo, useRef, useState } from 'react';
import { useAuthSession } from '../../app/auth-providers';
import { useBackendClient } from '../../app/providers';
import { getErrorMessage } from '../../ui/error-message';
import { formatLocalDateTime24 } from '../../ui/format-utils';
import { InlineNotice } from '../../ui/inline-notice';
import { LoadingPlaceholder } from '../../ui/loading-placeholder';
import { type AssetApi, createAssetApi } from '../assets/asset-api';
import { AccountAvatar } from '../auth/account-avatar';
import { emailLocalPart, resolveAccountDisplayName } from '../auth/account-scope';
import { useLogout } from '../auth/session-boundary';
import { useAccountProfile } from '../auth/use-account-profile';
import { ProfilePasswordForm } from './profile-password-form';
import { SettingsGroup, SettingsRow } from './settings-layout';

type UserProfile = BackendComponents['schemas']['User'];

const MAX_AVATAR_BYTES = 6 * 1024 * 1024;
const ALLOWED_AVATAR_TYPES = new Set(['image/png', 'image/jpeg', 'image/webp', 'image/gif', 'image/avif']);
const EXTENSION_MIME_TYPES: Record<string, string> = {
  '.png': 'image/png',
  '.jpg': 'image/jpeg',
  '.jpeg': 'image/jpeg',
  '.webp': 'image/webp',
  '.gif': 'image/gif',
  '.avif': 'image/avif',
};

function resolveAvatarFile(file: File): File | null {
  const normalizedType = file.type.trim().toLowerCase();
  if (ALLOWED_AVATAR_TYPES.has(normalizedType)) return file;
  if (normalizedType !== '' && normalizedType !== 'application/octet-stream') return null;
  const dot = file.name.lastIndexOf('.');
  const ext = dot >= 0 ? file.name.slice(dot).toLowerCase() : '';
  const inferred = EXTENSION_MIME_TYPES[ext];
  if (!inferred) return null;
  return new File([file], file.name, { type: inferred, lastModified: file.lastModified });
}

function hasControlOrLoneSurrogate(value: string): boolean {
  for (let index = 0; index < value.length; index++) {
    const code = value.charCodeAt(index);
    if (code <= 0x1f || code === 0x7f) return true;
    if (code >= 0xd800 && code <= 0xdbff) {
      const next = index + 1 < value.length ? value.charCodeAt(index + 1) : 0;
      if (next < 0xdc00 || next > 0xdfff) return true;
      index++;
    } else if (code >= 0xdc00 && code <= 0xdfff) {
      return true;
    }
  }
  return false;
}

function mapAvatarError(error: unknown): string {
  if (error instanceof BackendApiError) {
    if (error.status === 503) return '附件服务未启用或暂不可用，当前无法上传头像。';
    if (error.status === 404) return '头像资源不存在或不可访问，请重新上传。';
    return error.desc || error.message;
  }
  return getErrorMessage(error, '更新头像失败，请重试。');
}

export function ProfileSettings({
  onOpenDevices,
  apiClient,
  assetApi,
}: {
  onOpenDevices?: (() => void) | undefined;
  apiClient?: ReturnType<typeof useBackendClient> | undefined;
  assetApi?: AssetApi | undefined;
} = {}) {
  const defaultClient = useBackendClient();
  const authSession = useAuthSession();
  const api = apiClient ?? defaultClient;
  const assets = useMemo(() => assetApi ?? createAssetApi(api), [api, assetApi]);
  const queryClient = useQueryClient();
  const profileQuery = useAccountProfile();
  const logout = useLogout();
  const profile = profileQuery.data;

  const nicknameInputId = useId();
  const avatarInputRef = useRef<HTMLInputElement>(null);
  const lastProfileRef = useRef<{ id: string; displayName: string } | null>(null);
  const composingRef = useRef(false);

  const [nicknameDraft, setNicknameDraft] = useState('');
  const [nicknameSaving, setNicknameSaving] = useState(false);
  const [avatarBusy, setAvatarBusy] = useState(false);
  const [profileNotice, setProfileNotice] = useState<{ tone: 'success' | 'error'; message: string } | null>(null);

  useEffect(() => {
    if (!profile) return;
    const serverName = profile.displayName ?? '';
    const previous = lastProfileRef.current;
    if (!previous || previous.id !== profile.id || previous.displayName !== serverName) {
      setNicknameDraft(serverName);
      lastProfileRef.current = { id: profile.id, displayName: serverName };
    }
  }, [profile]);

  const effectiveName = resolveAccountDisplayName(profile?.displayName, profile?.email) || 'D';
  const emailPrefix = emailLocalPart(profile?.email);
  const serverNickname = profile?.displayName ?? '';
  const nicknameDirty = nicknameDraft.trim() !== serverNickname;

  const applyUpdatedProfile = (updated: UserProfile) => {
    lastProfileRef.current = { id: updated.id, displayName: updated.displayName ?? '' };
    setNicknameDraft(updated.displayName ?? '');
    queryClient.setQueryData(['auth', 'me'], updated);
    void authSession
      .updateUser({
        id: updated.id,
        email: updated.email,
        displayName: updated.displayName,
        avatarAssetId: updated.avatarAssetId,
        createdAt: updated.createdAt,
      })
      .catch(() => {});
  };

  const handleAvatarSelected = async (rawFile: File) => {
    if (!profile || avatarBusy) return;
    const file = resolveAvatarFile(rawFile);
    if (!file) {
      setProfileNotice({ tone: 'error', message: '请选择 PNG、JPG、WebP、GIF 或 AVIF 格式的图片。' });
      return;
    }
    if (file.size <= 0 || file.size > MAX_AVATAR_BYTES) {
      setProfileNotice({ tone: 'error', message: '请选择不超过 6 MiB 的非空图片。' });
      return;
    }
    setAvatarBusy(true);
    setProfileNotice(null);
    try {
      const uploaded = await assets.upload(file);
      const updated = backendData(await api.PATCH('/api/v1/auth/me', { body: { avatarAssetId: uploaded.id } }));
      applyUpdatedProfile(updated);
      setProfileNotice({ tone: 'success', message: '头像已更新。' });
    } catch (error) {
      setProfileNotice({ tone: 'error', message: mapAvatarError(error) });
    } finally {
      setAvatarBusy(false);
    }
  };

  const handleRemoveAvatar = async () => {
    if (!profile || !profile.avatarAssetId || avatarBusy) return;
    setAvatarBusy(true);
    setProfileNotice(null);
    try {
      const updated = backendData(await api.PATCH('/api/v1/auth/me', { body: { avatarAssetId: null } }));
      applyUpdatedProfile(updated);
      setProfileNotice({ tone: 'success', message: '头像已移除。' });
    } catch (error) {
      setProfileNotice({ tone: 'error', message: mapAvatarError(error) });
    } finally {
      setAvatarBusy(false);
    }
  };

  const handleSaveNickname = async (event: SubmitEvent<HTMLFormElement>) => {
    event.preventDefault();
    if (!profile || nicknameSaving || composingRef.current) return;
    const trimmed = nicknameDraft.trim();
    if (Array.from(trimmed).length > 50) {
      setProfileNotice({ tone: 'error', message: '用户名长度不能超过 50 个字符。' });
      return;
    }
    if (hasControlOrLoneSurrogate(trimmed)) {
      setProfileNotice({ tone: 'error', message: '用户名包含不支持的字符。' });
      return;
    }
    setNicknameSaving(true);
    setProfileNotice(null);
    try {
      const updated = backendData(await api.PATCH('/api/v1/auth/me', { body: { displayName: trimmed || null } }));
      applyUpdatedProfile(updated);
      setProfileNotice({ tone: 'success', message: trimmed ? '用户名已保存。' : '已清除用户名，将默认显示邮箱前缀。' });
    } catch (error) {
      setProfileNotice({
        tone: 'error',
        message: getErrorMessage(error, '保存用户名失败，请重试。'),
      });
    } finally {
      setNicknameSaving(false);
    }
  };

  const guardCompositionEnter = (event: KeyboardEvent) => {
    if (event.key === 'Enter' && (composingRef.current || isImeComposing(event))) {
      event.preventDefault();
    }
  };

  return (
    <div className="grid gap-1">
      {profileQuery.isPending && (
        <div className="mb-4 px-1">
          <LoadingPlaceholder list compact label="正在读取个人资料…" />
        </div>
      )}
      {profileQuery.isError && (
        <InlineNotice
          tone="error"
          className="mb-4"
          action={
            <Button type="button" variant="ghost" size="sm" onClick={() => void profileQuery.refetch()}>
              重试
            </Button>
          }
        >
          {profileQuery.error instanceof Error ? profileQuery.error.message : '无法读取个人资料，请重试。'}
        </InlineNotice>
      )}
      {profileNotice && (
        <InlineNotice tone={profileNotice.tone} className="mb-4">
          {profileNotice.message}
        </InlineNotice>
      )}

      <SettingsGroup title="个人资料" icon={<CircleUser size={15} />}>
        <SettingsRow
          label="头像"
          description="支持 PNG、JPG、WebP、GIF、AVIF，单张不超过 6 MiB。与公开博客站长头像独立。"
        >
          <div className="flex flex-wrap items-center gap-4">
            <AccountAvatar avatarAssetId={profile?.avatarAssetId ?? null} name={effectiveName} size="lg" />
            <div className="flex flex-wrap items-center gap-2">
              <input
                ref={avatarInputRef}
                type="file"
                hidden
                accept="image/png,image/jpeg,image/webp,image/gif,image/avif"
                onChange={event => {
                  const file = event.currentTarget.files?.[0];
                  event.currentTarget.value = '';
                  if (file) void handleAvatarSelected(file);
                }}
              />
              <Button
                type="button"
                variant="secondary"
                size="sm"
                busy={avatarBusy}
                disabled={!profile || avatarBusy}
                aria-label={avatarBusy ? '正在处理头像…' : undefined}
                onClick={() => avatarInputRef.current?.click()}
              >
                <Upload size={14} aria-hidden="true" />
                {profile?.avatarAssetId ? '更换头像' : '上传头像'}
              </Button>
              {profile?.avatarAssetId && (
                <Button
                  type="button"
                  variant="ghost"
                  size="sm"
                  disabled={avatarBusy}
                  onClick={() => void handleRemoveAvatar()}
                >
                  <Trash2 size={14} aria-hidden="true" />
                  移除头像
                </Button>
              )}
            </div>
          </div>
        </SettingsRow>

        <SettingsRow
          htmlFor={nicknameInputId}
          label="用户名"
          description="显示在侧栏账户区和首页问候语中；留空时默认显示邮箱前缀。"
        >
          <form
            className="flex flex-wrap items-center gap-2.5"
            onCompositionStart={() => {
              composingRef.current = true;
            }}
            onCompositionEnd={() => {
              composingRef.current = false;
            }}
            onKeyDown={guardCompositionEnter}
            onSubmit={event => void handleSaveNickname(event)}
          >
            <div className="min-w-[200px] flex-1">
              <Input
                id={nicknameInputId}
                value={nicknameDraft}
                maxLength={50}
                placeholder={emailPrefix || '输入用户名'}
                disabled={!profile || nicknameSaving}
                onChange={event => {
                  setNicknameDraft(event.target.value);
                  if (profileNotice) setProfileNotice(null);
                }}
              />
            </div>
            <Button
              type="submit"
              variant="primary"
              size="sm"
              busy={nicknameSaving}
              disabled={!profile || nicknameSaving || !nicknameDirty}
              aria-label={nicknameSaving ? '正在保存用户名…' : undefined}
            >
              保存
            </Button>
          </form>
        </SettingsRow>
      </SettingsGroup>

      <SettingsGroup title="账号与安全" icon={<Shield size={15} />}>
        <SettingsRow
          label="登录邮箱"
          description="仅用于登录认证，不可修改。"
          control={
            <span className="inline-flex min-h-7 items-center rounded-da-ribbon bg-da-well px-3 font-da-mono text-[12.5px] text-da-ink-2">
              {profile?.email ?? '—'}
            </span>
          }
        />

        <SettingsRow
          label="创建时间"
          control={
            <span className="da-tabular text-[13px] text-da-ink-2">
              {profile?.createdAt ? formatLocalDateTime24(profile.createdAt) : '—'}
            </span>
          }
        />

        <ProfilePasswordForm api={api} disabled={!profile} />

        {onOpenDevices && (
          <SettingsRow
            label="设备与会话"
            description="查看并撤销已授权的 CLI 与浏览器扩展会话。"
            control={
              <Button type="button" variant="ghost" size="sm" onClick={onOpenDevices}>
                查看设备
                <ChevronRight size={14} aria-hidden="true" />
              </Button>
            }
          />
        )}

        {logout !== null && (
          <SettingsRow
            label="退出登录"
            description="仅退出当前浏览器会话，不影响其他已登录设备。"
            control={
              <Button
                type="button"
                variant="danger"
                size="sm"
                busy={logout.busy}
                disabled={logout.busy}
                aria-label={logout.busy ? '正在退出…' : undefined}
                onClick={() => void logout.logout()}
              >
                <LogOut size={14} aria-hidden="true" />
                {logout.busy ? '正在退出…' : '退出登录'}
              </Button>
            }
          />
        )}
      </SettingsGroup>
    </div>
  );
}
