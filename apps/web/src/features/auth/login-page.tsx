import { isImeComposing } from '@dontsapp/editor/browser/ime';
import { AtmosphereBackdrop } from '@dontsapp/ui/kit/atmosphere';
import { Button } from '@dontsapp/ui/kit/button';
import { Input } from '@dontsapp/ui/kit/input';
import { DA_SPRINGS, usePrefersReducedMotion } from '@dontsapp/ui/kit/motion';
import { BookOpenText as BookOpenTextIcon, Eye as EyeIcon, EyeOff as EyeSlashIcon } from 'lucide-react';
import { motion } from 'motion/react';
import { type SubmitEvent, useEffect, useRef, useState } from 'react';

import { getPlatform } from '../../platform/runtime';
import { loginPageAuth } from './auth-client';

export type LoginPageAuth = {
  signIn(email: string, password: string): Promise<{ error: string | null }>;
};

function isSiteAbsolutePath(value: string): boolean {
  return value.startsWith('/') && !value.startsWith('//') && !/[\\\u0000-\u001F\u007F]/.test(value);
}

function safeRedirectPath(redirectTo: string | undefined): string {
  if (redirectTo === undefined || !isSiteAbsolutePath(redirectTo)) {
    return '/';
  }

  try {
    const url = new URL(redirectTo, window.location.origin);
    if (url.origin !== window.location.origin) {
      return '/';
    }
    const destination = `${url.pathname}${url.search}${url.hash}`;
    return isSiteAbsolutePath(destination) ? destination : '/';
  } catch {
    return '/';
  }
}

export function LoginPage({
  auth = loginPageAuth,
  redirectTo,
  onAuthenticated,
}: {
  auth?: LoginPageAuth;
  redirectTo?: string;
  onAuthenticated?: (redirectTo: string) => void;
}) {
  const composing = useRef(false);
  const passwordInput = useRef<HTMLInputElement>(null);
  const [isSubmitting, setIsSubmitting] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [passwordVisible, setPasswordVisible] = useState(false);
  const reduced = usePrefersReducedMotion();

  useEffect(() => {
    if (error !== null && !isSubmitting) {
      passwordInput.current?.focus();
    }
  }, [error, isSubmitting]);

  async function handleSubmit(event: SubmitEvent<HTMLFormElement>): Promise<void> {
    event.preventDefault();
    if (composing.current || isSubmitting) return;
    const form = new FormData(event.currentTarget);
    const email = String(form.get('email') ?? '');
    const password = String(form.get('password') ?? '');

    setError(null);
    setIsSubmitting(true);
    try {
      const result = await auth.signIn(email, password);
      if (result.error !== null) {
        setError(result.error);
        return;
      }

      const destination = safeRedirectPath(redirectTo);
      if (onAuthenticated === undefined) {
        window.location.assign(destination);
      } else {
        onAuthenticated(destination);
      }
    } catch {
      setError('无法登录，请检查网络连接后重试。');
    } finally {
      setIsSubmitting(false);
    }
  }

  return (
    <main className="relative isolate grid min-h-dvh place-items-center bg-transparent px-4 py-10 font-da-ui text-da-ink">
      <AtmosphereBackdrop variant="scenic" fixed={false} />
      <motion.section
        initial={reduced ? false : { opacity: 0, y: 8 }}
        animate={{ opacity: 1, y: 0 }}
        transition={reduced ? { duration: 0 } : DA_SPRINGS.fluid}
        className="da-soft-panel w-full min-w-0 max-w-[384px] rounded-da-hero-panel p-8 max-sm:p-6"
        aria-labelledby="login-title"
      >
        <div className="mb-7 flex items-center gap-2.5">
          <span
            aria-hidden="true"
            className="inline-flex size-10 shrink-0 items-center justify-center rounded-da-tile bg-da-accent-soft text-da-accent-fg"
          >
            <BookOpenTextIcon size={22} aria-hidden="true" />
          </span>
          <div className="min-w-0 break-words">
            <p className="login-wordmark m-0 font-da-ui text-[18px] font-semibold tracking-[-0.015em] text-da-ink">
              DontsApp
            </p>
            <p className="m-0 mt-0.5 text-xs text-da-ink-2">你的个人工作区</p>
          </div>
        </div>
        {getPlatform().kind !== 'web' ? (
          <p className="login-server mb-5 break-all rounded-da-ribbon bg-da-well px-3 py-2 font-da-mono text-xs text-da-ink-2">
            连接 {getPlatform().apiOrigin}
          </p>
        ) : null}
        <h1
          id="login-title"
          className="m-0 text-[25px] leading-tight font-semibold tracking-[-0.02em] text-da-ink sm:text-[28px]"
        >
          欢迎回来
        </h1>
        <p className="login-intro mt-1.5 mb-6 text-[14px] leading-6 text-da-ink-2">继续阅读、写作，整理你的想法。</p>
        <form
          className="grid gap-5"
          onCompositionStart={() => {
            composing.current = true;
          }}
          onCompositionEnd={() => {
            composing.current = false;
          }}
          onKeyDown={event => {
            if (event.key === 'Enter' && (composing.current || isImeComposing(event))) event.preventDefault();
          }}
          onSubmit={event => void handleSubmit(event)}
        >
          <div className="login-field grid gap-2">
            <label className="text-[13px] font-medium text-da-ink" htmlFor="login-email">
              邮箱
            </label>
            <Input
              id="login-email"
              name="email"
              type="email"
              inputMode="email"
              autoComplete="email"
              autoFocus
              required
              disabled={isSubmitting}
            />
          </div>
          <div className="login-field grid gap-2">
            <label className="text-[13px] font-medium text-da-ink" htmlFor="login-password">
              密码
            </label>
            <div className="relative">
              <Input
                ref={passwordInput}
                id="login-password"
                name="password"
                type={passwordVisible ? 'text' : 'password'}
                className="pr-12"
                autoComplete="current-password"
                aria-describedby={error === null ? undefined : 'login-error'}
                aria-invalid={error === null ? undefined : true}
                required
                disabled={isSubmitting}
              />
              <Button
                type="button"
                variant="ghost"
                className="absolute inset-y-0 right-0 h-full w-11 rounded-da-control px-0 text-da-ink-2 hover:text-da-ink"
                aria-label={passwordVisible ? '隐藏密码' : '显示密码'}
                aria-pressed={passwordVisible}
                disabled={isSubmitting}
                onClick={() => setPasswordVisible(visible => !visible)}
              >
                {passwordVisible ? (
                  <EyeSlashIcon size={18} aria-hidden="true" />
                ) : (
                  <EyeIcon size={18} aria-hidden="true" />
                )}
              </Button>
            </div>
          </div>
          <Button
            className="w-full"
            size="xl"
            variant="primary"
            type="submit"
            busy={isSubmitting}
            aria-label={isSubmitting ? '正在登录…' : undefined}
          >
            登录
          </Button>
          <p
            id="login-error"
            className="login-error m-0 min-h-5 text-sm leading-6 text-da-danger"
            role={error === null ? undefined : 'alert'}
            aria-live="polite"
          >
            {error}
          </p>
        </form>
      </motion.section>
    </main>
  );
}
