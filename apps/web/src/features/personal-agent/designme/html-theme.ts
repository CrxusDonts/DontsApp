import { useEffect, useState } from 'react';

const FULL_DOCUMENT_PATTERN = /<(?:!doctype|html)\b/i;

const WIDGET_FONT_SANS =
  '-apple-system,"SF Pro Text","SF Pro Display","PingFang SC","Hiragino Sans GB","Noto Sans SC",system-ui,sans-serif';
const WIDGET_FONT_MONO = '"JetBrains Mono",ui-monospace,SFMono-Regular,Menlo,Monaco,Consolas,monospace';

const LIGHT_THEME_VARS = {
  bg: '#f6f6f4',
  surface: '#fbfbfa',
  well: '#ecece9',
  border: '#dcdcd8',
  fg: '#111113',
  muted: '#6e6e73',
  faint: '#b4b4b9',
  accent: '#b4791f',
  accentSoft: 'rgb(242 201 122 / 0.22)',
  accentFg: '#ffffff',
  success: '#3f7d58',
  warning: '#b4791f',
  danger: '#c2452d',
} as const;

const DARK_THEME_VARS = {
  bg: '#141a22',
  surface: '#2a323e',
  well: '#394453',
  border: '#424c58',
  fg: '#eef1f4',
  muted: '#bdc6d1',
  faint: '#a4b3c3',
  accent: '#e9b45c',
  accentSoft: 'rgb(233 180 92 / 0.22)',
  accentFg: '#111113',
  success: '#82cea5',
  warning: '#e9b45c',
  danger: '#ff998a',
} as const;

function buildThemeStyleTag(isDark: boolean): string {
  const palette = isDark ? DARK_THEME_VARS : LIGHT_THEME_VARS;
  const css = [
    `:root{color-scheme:${isDark ? 'dark' : 'light'};`,
    `--da-bg:${palette.bg};`,
    `--da-canvas:${palette.bg};`,
    `--da-surface:${palette.surface};`,
    `--da-reading-surface-solid:${palette.surface};`,
    `--da-well:${palette.well};`,
    `--da-border:${palette.border};`,
    `--da-hairline:${palette.border};`,
    `--da-fg:${palette.fg};`,
    `--da-ink:${palette.fg};`,
    `--da-muted:${palette.muted};`,
    `--da-ink-2:${palette.muted};`,
    `--da-ink-3:${palette.faint};`,
    `--da-accent:${palette.accent};`,
    `--da-amber:${palette.accent};`,
    `--da-accent-soft:${palette.accentSoft};`,
    `--da-accent-fg:${palette.accentFg};`,
    `--da-success:${palette.success};`,
    `--da-warning:${palette.warning};`,
    `--da-danger:${palette.danger};`,
    `--kb-bg:${palette.bg};`,
    `--kb-surface:${palette.surface};`,
    `--kb-fg:${palette.fg};`,
    `--da-font-sans:${WIDGET_FONT_SANS};`,
    `--da-font-mono:${WIDGET_FONT_MONO};}`,
    // WebKit/Blink can supply an opaque white canvas when the iframe color-scheme differs or body is transparent.
    'html{background-color:var(--da-surface);color:var(--da-fg)}',
    'html,body{margin:0;padding:0;color:var(--da-fg);font-family:var(--da-font-sans);font-size:14px;line-height:1.5;box-sizing:border-box}',
    'body{background-color:transparent}',
    '*,*::before,*::after{box-sizing:border-box}',
  ].join('');
  return `<style data-dontsapp-theme>${css}</style>`;
}

export function buildThemedWidgetHtml(rawSource: string, isDark: boolean): string {
  const theme = isDark ? 'dark' : 'light';
  const colorSchemeMeta = `<meta name="color-scheme" content="${theme}">`;
  const styleTag = buildThemeStyleTag(isDark);

  if (!FULL_DOCUMENT_PATTERN.test(rawSource)) {
    return [
      '<!doctype html>',
      `<html data-theme="${theme}">`,
      '<head>',
      '<meta charset="utf-8">',
      '<meta name="viewport" content="width=device-width,initial-scale=1">',
      colorSchemeMeta,
      styleTag,
      '</head>',
      '<body>',
      rawSource,
      '</body>',
      '</html>',
    ].join('\n');
  }

  let html = rawSource.replace(/<html\b([^>]*)>/i, (_match, attrs: string) => {
    if (/\bdata-theme\s*=/i.test(attrs)) {
      const updated = attrs.replace(/\bdata-theme\s*=\s*(?:"[^"]*"|'[^']*'|[^\s>]+)/i, `data-theme="${theme}"`);
      return `<html${updated}>`;
    }
    return `<html${attrs} data-theme="${theme}">`;
  });

  const headInject = `${styleTag}\n${colorSchemeMeta}`;
  if (/<head\b[^>]*>/i.test(html)) {
    html = html.replace(/<head\b[^>]*>/i, match => `${match}\n${headInject}`);
  } else if (/<html\b[^>]*>/i.test(html)) {
    html = html.replace(/<html\b[^>]*>/i, match => `${match}\n<head>${headInject}</head>`);
  } else {
    html = `${headInject}\n${html}`;
  }
  return html;
}

export function readDocumentDarkTheme(): boolean {
  if (typeof document === 'undefined') return false;
  const root = document.documentElement;
  if (root.dataset.theme === 'dark') return true;
  if (root.dataset.theme === 'light') return false;
  if (root.classList.contains('dark')) return true;
  if (typeof window !== 'undefined' && typeof window.matchMedia === 'function') {
    return window.matchMedia('(prefers-color-scheme: dark)').matches;
  }
  return false;
}

export function useDocumentDarkTheme(): boolean {
  const [isDark, setIsDark] = useState(readDocumentDarkTheme);

  useEffect(() => {
    if (typeof document === 'undefined') return;
    const sync = () => setIsDark(readDocumentDarkTheme());
    sync();

    const observer = typeof MutationObserver !== 'undefined' ? new MutationObserver(sync) : null;
    observer?.observe(document.documentElement, {
      attributes: true,
      attributeFilter: ['data-theme', 'class'],
    });

    const mediaQuery =
      typeof window !== 'undefined' && typeof window.matchMedia === 'function'
        ? window.matchMedia('(prefers-color-scheme: dark)')
        : null;
    mediaQuery?.addEventListener?.('change', sync);

    return () => {
      observer?.disconnect();
      mediaQuery?.removeEventListener?.('change', sync);
    };
  }, []);

  return isDark;
}
