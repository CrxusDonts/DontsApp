import { DA_SPRING_CSS, prefersReducedMotion } from '@dontsapp/ui/kit/motion';

export function installPreloadRecovery(deps: { requestReload: () => Promise<void> }): () => void {
  let notice: HTMLElement | undefined;
  const onError = () => {
    if (notice) return;
    notice = document.createElement('div');
    notice.id = 'desktop-resource-update';
    notice.className =
      'desktop-status da-glass-chrome da-tabular [--da-elevation:var(--da-shadow-overlay)] fixed right-6 bottom-[calc(94px+max(env(safe-area-inset-bottom,0px),var(--mobile-safe-bottom,0px)))] md:bottom-[104px] z-1000 flex max-w-[min(440px,calc(100vw-32px))] items-center gap-3 rounded-full py-2 pr-2.5 pl-4 font-da-ui text-[13px] text-da-ink';
    notice.setAttribute('role', 'status');
    const text = document.createElement('span');
    text.textContent = '界面资源已更新，重新加载后继续。';
    const button = document.createElement('button');
    button.type = 'button';
    button.className =
      'min-h-8 shrink-0 cursor-pointer rounded-full border-[0.5px] border-da-rim-flat bg-da-action px-3.5 py-1 text-[12.5px] font-semibold text-da-on-action transition-[background-color,transform,opacity] duration-(--da-spring-tactile-dur) ease-(--da-spring-tactile) hover:bg-da-action-hover active:scale-[0.97] active:opacity-70 disabled:opacity-50 pointer-coarse:min-h-11';
    button.textContent = '保存并重新加载';
    button.onclick = () => {
      if (button.disabled) return;
      button.disabled = true;
      void deps
        .requestReload()
        .catch(() => {
          text.textContent = '暂时无法安全重新加载，请稍后重试。';
        })
        .finally(() => {
          button.disabled = false;
        });
    };
    notice.append(text, button);
    document.body.append(notice);
    if (!prefersReducedMotion()) {
      notice.animate?.(
        [
          { opacity: 0, transform: 'translateY(4px) scale(0.985)' },
          { opacity: 1, transform: 'none' },
        ],
        {
          duration: DA_SPRING_CSS.snappy.duration,
          easing: DA_SPRING_CSS.snappy.easing,
        },
      );
    }
  };
  window.addEventListener('vite:preloadError', onError);
  return () => {
    window.removeEventListener('vite:preloadError', onError);
    notice?.remove();
  };
}
