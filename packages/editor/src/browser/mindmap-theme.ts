import type { Theme } from 'mind-elixir';
import type { MindMapThemeTokens } from './mindmap-svg-export';

export type { MindMapThemeTokens };

const WORKSPACE_FALLBACK_LIGHT: MindMapThemeTokens = {
  bg: '#ffffff',
  surface: '#ffffff',
  rootBg: '#ffffff',
  rootBorder: '#dcdcdc',
  border: '#e8e8e8',
  line: '#6a6a6a',
  ink: '#121212',
  inkMuted: '#525252',
  accent: '#155fc4',
  accentSoft: '#eaf2ff',
  fontFamily: '-apple-system, "SF Pro Text", "PingFang SC", system-ui, sans-serif',
};

const WORKSPACE_FALLBACK_DARK: MindMapThemeTokens = {
  bg: '#181818',
  surface: '#181818',
  rootBg: '#181818',
  rootBorder: '#404040',
  border: '#303030',
  line: '#909090',
  ink: '#ededed',
  inkMuted: '#a3a3a3',
  accent: '#80b4ff',
  accentSoft: '#172942',
  fontFamily: '-apple-system, "SF Pro Text", "PingFang SC", system-ui, sans-serif',
};

function readCssVar(style: CSSStyleDeclaration, name: string, fallback: string): string {
  const value = style.getPropertyValue(name).trim();
  return value || fallback;
}

export function detectDarkAppearance(element?: Element | null): boolean {
  const doc = element?.ownerDocument ?? (typeof document !== 'undefined' ? document : null);
  const explicit = doc?.documentElement.getAttribute('data-theme');
  if (explicit === 'dark') return true;
  if (explicit === 'light') return false;
  if (typeof window !== 'undefined' && typeof window.matchMedia === 'function') {
    return window.matchMedia('(prefers-color-scheme: dark)').matches;
  }
  return false;
}

/** Resolves concrete workspace Soft theme tokens from the computed style of [element]. */
export function resolveWorkspaceMindMapTheme(element?: Element | null): {
  tokens: MindMapThemeTokens;
  isDark: boolean;
} {
  const isDark = detectDarkAppearance(element);
  const fallback = isDark ? WORKSPACE_FALLBACK_DARK : WORKSPACE_FALLBACK_LIGHT;
  if (!element || typeof window === 'undefined' || typeof window.getComputedStyle !== 'function') {
    return { tokens: fallback, isDark };
  }
  const style = window.getComputedStyle(element);
  return {
    isDark,
    tokens: {
      bg: readCssVar(style, '--da-reading-surface-solid', fallback.bg),
      surface: readCssVar(style, '--da-surface', fallback.surface),
      rootBg: readCssVar(style, '--da-reading-surface-solid', fallback.rootBg),
      rootBorder: readCssVar(style, '--da-line-strong', fallback.rootBorder),
      border: readCssVar(style, '--da-hairline', fallback.border),
      line: readCssVar(style, '--da-ink-3', fallback.line),
      ink: readCssVar(style, '--da-ink', fallback.ink),
      inkMuted: readCssVar(style, '--da-ink-2', fallback.inkMuted),
      accent: readCssVar(style, '--da-accent-fg', fallback.accent),
      accentSoft: readCssVar(style, '--da-accent-soft', fallback.accentSoft),
      fontFamily: readCssVar(style, '--da-font-ui', fallback.fontFamily),
    },
  };
}

export function applyMindMapThemeVariables(element: HTMLElement, tokens: MindMapThemeTokens): void {
  element.style.setProperty('--da-mm-bg', tokens.bg);
  element.style.setProperty('--da-mm-surface', tokens.surface);
  element.style.setProperty('--da-mm-root-bg', tokens.rootBg);
  element.style.setProperty('--da-mm-root-border', tokens.rootBorder);
  element.style.setProperty('--da-mm-border', tokens.border);
  element.style.setProperty('--da-mm-line', tokens.line);
  element.style.setProperty('--da-mm-ink', tokens.ink);
  element.style.setProperty('--da-mm-ink-muted', tokens.inkMuted);
  element.style.setProperty('--da-mm-accent', tokens.accent);
  element.style.setProperty('--da-mm-accent-soft', tokens.accentSoft);
  element.style.setProperty('--da-mm-font', tokens.fontFamily);
}

export function buildMindElixirTheme(tokens: MindMapThemeTokens, isDark = false): Theme {
  return {
    name: isDark ? 'DontsAppDark' : 'DontsAppLight',
    type: isDark ? 'dark' : 'light',
    palette: [tokens.line],
    cssVar: {
      '--node-gap-x': '20px',
      '--node-gap-y': '8px',
      '--main-gap-x': '32px',
      '--main-gap-y': '14px',
      '--main-color': tokens.ink,
      '--main-bgcolor': tokens.surface,
      '--main-bgcolor-transparent': tokens.surface,
      '--main-border': `0.75px solid ${tokens.border}`,
      '--color': tokens.ink,
      '--bgcolor': 'transparent',
      '--selected': tokens.accent,
      '--accent-color': tokens.accent,
      '--root-color': tokens.ink,
      '--root-bgcolor': tokens.rootBg,
      '--root-border-color': tokens.rootBorder,
      '--root-radius': '8px',
      '--main-radius': '8px',
      '--topic-padding': '5px 12px',
      '--panel-color': tokens.ink,
      '--panel-bgcolor': tokens.surface,
      '--panel-border-color': tokens.border,
      '--map-padding': '24px',
    },
  };
}
