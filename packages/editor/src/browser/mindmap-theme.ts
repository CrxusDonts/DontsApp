import type { Theme } from 'mind-elixir';
import type { MindMapThemeTokens } from './mindmap-svg-export';

export type { MindMapThemeTokens };

const WORKSPACE_FALLBACK_LIGHT: MindMapThemeTokens = {
  bg: '#fbfbfa',
  surface: '#fbfbfa',
  rootBg: '#fbfbfa',
  rootBorder: '#c8c8c3',
  border: '#dcdcd8',
  line: '#b4b4b9',
  ink: '#111113',
  inkMuted: '#6e6e73',
  accent: '#b4791f',
  accentSoft: 'rgb(242 201 122 / 0.22)',
  fontFamily: '-apple-system, "SF Pro Text", "PingFang SC", system-ui, sans-serif',
};

const WORKSPACE_FALLBACK_DARK: MindMapThemeTokens = {
  bg: '#20252d',
  surface: '#2a323e',
  rootBg: '#2a323e',
  rootBorder: '#566476',
  border: '#424c58',
  line: '#a4b3c3',
  ink: '#eef1f4',
  inkMuted: '#bdc6d1',
  accent: '#e9b45c',
  accentSoft: 'rgb(233 180 92 / 0.18)',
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

/** Resolves concrete workspace Native theme tokens from the computed style of [element]. */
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
      surface: readCssVar(style, '--da-glass-solid', fallback.surface),
      rootBg: readCssVar(style, '--da-reading-surface-solid', fallback.rootBg),
      rootBorder: readCssVar(style, '--da-line-strong', fallback.rootBorder),
      border: readCssVar(style, '--da-hairline', fallback.border),
      line: readCssVar(style, '--da-ink-3', fallback.line),
      ink: readCssVar(style, '--da-ink', fallback.ink),
      inkMuted: readCssVar(style, '--da-ink-2', fallback.inkMuted),
      accent: readCssVar(style, '--da-amber', fallback.accent),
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
