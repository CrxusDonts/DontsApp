import type { Page } from '@playwright/test';

/** Mirror the event sent by EditorHost.performHistory through the native Edit menu. */
export function systemHistory(page: Page, command: 'undo' | 'redo') {
  return page.evaluate(
    detail =>
      !document.activeElement!.dispatchEvent(
        new CustomEvent('dontsapp-history', { detail, bubbles: true, cancelable: true }),
      ),
    command,
  );
}
