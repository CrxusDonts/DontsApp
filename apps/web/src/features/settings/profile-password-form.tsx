import { BackendApiError, backendData } from '@dontsapp/api-client';
import { isImeComposing } from '@dontsapp/editor/browser/ime';
import { Button, IconButton } from '@dontsapp/ui/kit/button';
import { Input } from '@dontsapp/ui/kit/input';
import { useQueryClient } from '@tanstack/react-query';
import { Eye, EyeOff, KeyRound } from 'lucide-react';
import { type KeyboardEvent, type SubmitEvent, useId, useRef, useState } from 'react';
import type { useBackendClient } from '../../app/providers';
import { queryKeys } from '../../app/query-keys';
import { getErrorMessage } from '../../ui/error-message';
import { InlineNotice } from '../../ui/inline-notice';
import { SettingsRow } from './settings-layout';

function mapPasswordError(error: unknown): string {
  if (error instanceof BackendApiError) {
    if (error.status === 401 && error.code === 'invalid_credentials') return '当前密码不正确。';
    if (error.status === 429) return '尝试过于频繁，请 1 分钟后再试。';
    return error.desc || error.message || '修改密码失败，请重试。';
  }
  return getErrorMessage(error, '修改密码失败，请重试。');
}

function PasswordField({
  id,
  label,
  value,
  visible,
  autoComplete,
  disabled,
  toggleLabel,
  onChange,
  onToggleVisible,
}: {
  id: string;
  label: string;
  value: string;
  visible: boolean;
  autoComplete: 'current-password' | 'new-password';
  disabled: boolean;
  toggleLabel: string;
  onChange: (value: string) => void;
  onToggleVisible: () => void;
}) {
  return (
    <div className="grid gap-1.5">
      <label htmlFor={id} className="text-[12.5px] font-medium text-da-ink">
        {label}
      </label>
      <div className="relative">
        <Input
          id={id}
          type={visible ? 'text' : 'password'}
          autoComplete={autoComplete}
          className="pr-10"
          value={value}
          disabled={disabled}
          onChange={event => onChange(event.target.value)}
        />
        <IconButton
          type="button"
          size="sm"
          label={visible ? `隐藏${toggleLabel}` : `显示${toggleLabel}`}
          icon={visible ? <EyeOff aria-hidden="true" /> : <Eye aria-hidden="true" />}
          className="absolute top-1/2 right-1 -translate-y-1/2"
          onClick={onToggleVisible}
        />
      </div>
    </div>
  );
}

/** Expandable inline form inside profile settings for changing the login password. */
export function ProfilePasswordForm({
  api,
  disabled,
}: {
  api: ReturnType<typeof useBackendClient>;
  disabled: boolean;
}) {
  const queryClient = useQueryClient();
  const currentPasswordId = useId();
  const newPasswordId = useId();
  const confirmPasswordId = useId();
  const composingRef = useRef(false);

  const [passwordOpen, setPasswordOpen] = useState(false);
  const [currentPassword, setCurrentPassword] = useState('');
  const [newPassword, setNewPassword] = useState('');
  const [confirmPassword, setConfirmPassword] = useState('');
  const [showCurrentPassword, setShowCurrentPassword] = useState(false);
  const [showNewPassword, setShowNewPassword] = useState(false);
  const [showConfirmPassword, setShowConfirmPassword] = useState(false);
  const [passwordSaving, setPasswordSaving] = useState(false);
  const [passwordNotice, setPasswordNotice] = useState<{ tone: 'success' | 'error'; message: string } | null>(null);

  const handleChangePassword = async (event: SubmitEvent<HTMLFormElement>) => {
    event.preventDefault();
    if (disabled || passwordSaving || composingRef.current) return;
    if (!currentPassword) {
      setPasswordNotice({ tone: 'error', message: '请输入当前密码。' });
      return;
    }
    if (newPassword.length < 12) {
      setPasswordNotice({ tone: 'error', message: '新密码至少需要 12 个字符。' });
      return;
    }
    if (new TextEncoder().encode(newPassword).length > 72) {
      setPasswordNotice({ tone: 'error', message: '新密码 UTF-8 编码不能超过 72 字节。' });
      return;
    }
    if (newPassword === currentPassword) {
      setPasswordNotice({ tone: 'error', message: '新密码不能与当前密码相同。' });
      return;
    }
    if (confirmPassword !== newPassword) {
      setPasswordNotice({ tone: 'error', message: '两次输入的新密码不一致。' });
      return;
    }
    setPasswordSaving(true);
    setPasswordNotice(null);
    try {
      backendData(await api.POST('/api/v1/auth/password', { body: { currentPassword, newPassword } }));
      setCurrentPassword('');
      setNewPassword('');
      setConfirmPassword('');
      setShowCurrentPassword(false);
      setShowNewPassword(false);
      setShowConfirmPassword(false);
      setPasswordOpen(false);
      setPasswordNotice({
        tone: 'success',
        message: '密码已修改。当前设备保持登录，其他浏览器和已授权设备需重新登录。',
      });
      void queryClient.invalidateQueries({ queryKey: queryKeys.authDevices });
    } catch (error) {
      setPasswordNotice({ tone: 'error', message: mapPasswordError(error) });
    } finally {
      setPasswordSaving(false);
    }
  };

  const guardCompositionEnter = (event: KeyboardEvent) => {
    if (event.key === 'Enter' && (composingRef.current || isImeComposing(event))) {
      event.preventDefault();
    }
  };

  return (
    <SettingsRow
      label="修改密码"
      description="至少 12 位且 UTF-8 编码不超过 72 字节；修改成功后其他浏览器和已授权设备需要重新登录。"
      control={
        <Button
          type="button"
          variant="secondary"
          size="sm"
          disabled={disabled || passwordSaving}
          aria-expanded={passwordOpen}
          onClick={() => {
            setPasswordOpen(open => !open);
            setPasswordNotice(null);
          }}
        >
          <KeyRound size={14} aria-hidden="true" />
          {passwordOpen ? '收起' : '修改密码'}
        </Button>
      }
    >
      {(passwordNotice || passwordOpen) && (
        <div className="grid gap-3">
          {passwordNotice && <InlineNotice tone={passwordNotice.tone}>{passwordNotice.message}</InlineNotice>}
          {passwordOpen && (
            <form
              className="grid gap-3 rounded-da-tile bg-da-well/40 p-4"
              onCompositionStart={() => {
                composingRef.current = true;
              }}
              onCompositionEnd={() => {
                composingRef.current = false;
              }}
              onKeyDown={guardCompositionEnter}
              onSubmit={event => void handleChangePassword(event)}
            >
              <PasswordField
                id={currentPasswordId}
                label="当前密码"
                value={currentPassword}
                visible={showCurrentPassword}
                autoComplete="current-password"
                disabled={passwordSaving}
                toggleLabel="当前密码"
                onChange={value => {
                  setCurrentPassword(value);
                  if (passwordNotice) setPasswordNotice(null);
                }}
                onToggleVisible={() => setShowCurrentPassword(visible => !visible)}
              />
              <PasswordField
                id={newPasswordId}
                label="新密码"
                value={newPassword}
                visible={showNewPassword}
                autoComplete="new-password"
                disabled={passwordSaving}
                toggleLabel="新密码"
                onChange={value => {
                  setNewPassword(value);
                  if (passwordNotice) setPasswordNotice(null);
                }}
                onToggleVisible={() => setShowNewPassword(visible => !visible)}
              />
              <PasswordField
                id={confirmPasswordId}
                label="确认新密码"
                value={confirmPassword}
                visible={showConfirmPassword}
                autoComplete="new-password"
                disabled={passwordSaving}
                toggleLabel="确认密码"
                onChange={value => {
                  setConfirmPassword(value);
                  if (passwordNotice) setPasswordNotice(null);
                }}
                onToggleVisible={() => setShowConfirmPassword(visible => !visible)}
              />

              <div className="flex flex-wrap items-center justify-end gap-2 pt-1">
                <Button
                  type="button"
                  variant="ghost"
                  size="sm"
                  disabled={passwordSaving}
                  onClick={() => {
                    setPasswordOpen(false);
                    setCurrentPassword('');
                    setNewPassword('');
                    setConfirmPassword('');
                    setPasswordNotice(null);
                  }}
                >
                  取消
                </Button>
                <Button
                  type="submit"
                  variant="secondary"
                  size="sm"
                  busy={passwordSaving}
                  disabled={passwordSaving}
                  aria-label={passwordSaving ? '正在修改密码…' : undefined}
                >
                  确认修改密码
                </Button>
              </div>
            </form>
          )}
        </div>
      )}
    </SettingsRow>
  );
}
