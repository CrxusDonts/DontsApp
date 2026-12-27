import { readdirSync, readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { cn } from '@dontsapp/ui/kit/cn';
import { DA_SPRINGS } from '@dontsapp/ui/kit/motion';

const theme = readFileSync(
  fileURLToPath(new URL('../../../../../packages/ui/src/kit/theme.css', import.meta.url)),
  'utf8',
);
const transitions = readFileSync(
  fileURLToPath(new URL('../../../../../packages/ui/src/kit/transitions.css', import.meta.url)),
  'utf8',
);

function sampleSpringRK4(
  { mass, stiffness, damping }: { mass: number; stiffness: number; damping: number },
  durationSec: number,
  samples = 17,
) {
  const step = 0.0005;
  const accel = (x: number, v: number) => (-stiffness * (x - 1) - damping * v) / mass;
  const atTime = (targetT: number) => {
    let t = 0;
    let x = 0;
    let v = 0;
    while (t < targetT) {
      const h = Math.min(step, targetT - t);
      const k1x = v;
      const k1v = accel(x, v);
      const k2x = v + 0.5 * h * k1v;
      const k2v = accel(x + 0.5 * h * k1x, v + 0.5 * h * k1v);
      const k3x = v + 0.5 * h * k2v;
      const k3v = accel(x + 0.5 * h * k2x, v + 0.5 * h * k2v);
      const k4x = v + h * k3v;
      const k4v = accel(x + h * k3x, v + h * k3v);
      x += (h / 6) * (k1x + 2 * k2x + 2 * k3x + k4x);
      v += (h / 6) * (k1v + 2 * k2v + 2 * k3v + k4v);
      t += h;
    }
    return x;
  };
  return Array.from({ length: samples }, (_, i) => (i === samples - 1 ? 1 : atTime((durationSec * i) / (samples - 1))));
}

const nativeTokens = [
  'canvas',
  'well',
  'hairline',
  'ink',
  'ink-2',
  'ink-3',
  'amber',
  'glow',
  'glow-hover',
  'on-glow',
  'action',
  'action-hover',
  'on-action',
  'glass',
  'glass-chrome',
  'glass-fallback',
  'glass-solid',
  'glass-clear',
  'glass-clear-solid',
  'rim-top',
  'rim-flat',
  'reading-surface',
  'reading-surface-solid',
  'danger-solid',
  'on-danger',
  'on-solid',
  'field-bg',
  'field-border',
];

const legacyTokens = [
  'surface',
  'subtle',
  'fg',
  'fg-muted',
  'fg-faint',
  'primary',
  'on-primary',
  'accent',
  'accent-soft',
  'accent-fg',
  'line',
  'control',
  'ring',
  'overlay',
  'danger',
  'danger-tint',
  'warning',
  'warning-tint',
  'success',
  'success-tint',
  'line-strong',
  'float-bg',
  'float-fg',
  'code-bg',
  'code-fg',
  'code-head',
  'code-muted',
];

const allTokens = [...nativeTokens, ...legacyTokens];

function block(css: string, selector: string) {
  const start = css.indexOf(`${selector} {`);
  expect(start).toBeGreaterThanOrEqual(0);
  return css.slice(start, css.indexOf('}', start));
}

describe('kit theme', () => {
  it('defines every Soft and compatible token for light and dark', () => {
    for (const selector of [':root', '[data-theme="dark"]']) {
      const body = block(theme, selector);
      for (const name of allTokens) expect(body, `${selector} --da-${name}`).toContain(`--da-${name}:`);
    }
  });

  it.each(['light', 'dark'])('keeps %s surfaces, syntax, actions and feedback aligned across hosts', appearance => {
    const host = readFileSync(
      fileURLToPath(new URL('../../../../editor-host/public/editor.css', import.meta.url)),
      'utf8',
    );
    const palette = readFileSync(
      fileURLToPath(new URL('../../../../flutter_client/lib/ui/core/da_soft_palette.dart', import.meta.url)),
      'utf8',
    );
    const light = appearance === 'light';
    const css = block(theme, light ? ':root' : '[data-theme="dark"]');
    const editor = block(host, ':root[data-theme="' + appearance + '"]');
    const dart = palette.split(light ? 'const _softLight =' : 'const _softDark =')[1]!.split('shadowGlass:')[0]!;
    const colors = [...dart.matchAll(/(\w+): Color\(0x([0-9A-F]{2})([0-9A-F]{6})\)/g)];
    expect(colors.length).toBeGreaterThan(35);
    for (const [, field, alpha, hex] of colors) {
      const name =
        field === 'readingSurface'
          ? 'reading-surface-solid'
          : field!.replace(/[A-Z0-9]/g, letter => '-' + letter.toLowerCase());
      const value = '#' + (hex! + (alpha === 'FF' ? '' : alpha)).toLowerCase();
      expect(css, name).toContain('--da-' + name + ': ' + value + ';');
      if (editor.includes('--da-' + name + ':')) {
        expect(editor, name).toContain('--da-' + name + ': ' + value + ';');
      }
    }
    expect(css).toContain('--da-canvas: ' + (light ? '#fafafa' : '#0c0c0c'));
    expect(css).toContain('--da-accent: ' + (light ? '#116ff8' : '#2f80ff'));
    expect(css).toContain('--da-on-action: #ffffff');
    expect(css).toContain('--da-primary: var(--da-ink)');
    expect(editor).toContain('--da-paper: ' + (light ? '#ffffff' : '#131313'));
  });

  it('matches the initial native window and WebView backgrounds before the first frame', () => {
    function native(path: string) {
      return readFileSync(new URL('../../../../flutter_client/' + path, import.meta.url), 'utf8');
    }
    const window = native('macos/Runner/MainFlutterWindow.swift');
    const android = 'android/app/src/main/';
    const editor = native(android + 'kotlin/com/ddonts/dontsapp/mobile/EditorHost.kt');
    expect(window).toContain('gray(dark ? 0x0C : 0xFA)');
    expect(window).toContain('gray(dark ? 0x13 : 0xFF)');
    expect(editor).toContain('if (dark) Color.rgb(0x13, 0x13, 0x13) else Color.WHITE');
    for (const [suffix, canvas] of [
      ['', '#FAFAFA'],
      ['-night', '#0C0C0C'],
    ] as const) {
      const xml = native(android + 'res/values' + suffix + '/styles.xml');
      expect(xml).toContain('<color name="da_paper">' + canvas + '</color>');
      expect(xml).toContain('<item name="android:windowBackground">@color/da_paper</item>');
    }
  });

  it('resolves editor and mind map colors without the outer Web app stylesheet', () => {
    const host = new URL('../../../../editor-host/', import.meta.url);
    const styles = readdirSync(new URL('public/', host))
      .filter(name => name.endsWith('.css'))
      .map(name => readFileSync(new URL('public/' + name, host), 'utf8'));
    styles.push(readFileSync(new URL('src/mindmap-chrome-css.ts', host), 'utf8'));
    const css = styles.join('\n');
    const defined = new Set([...css.matchAll(/(--da-[\w-]+)\s*:/g)].map(match => match[1]));
    const used = new Set([...css.matchAll(/var\((--da-[\w-]+)\)/g)].map(match => match[1]));
    expect(used.size).toBeGreaterThan(25);
    expect([...used].filter(name => !defined.has(name))).toEqual([]);
  });

  it('uses one Soft radius scale and opaque surfaces without backdrop filtering', () => {
    const light = block(theme, ':root');
    const scale = { track: 4, ribbon: 8, segment: 9, control: 10, tile: 12, panel: 16, 'hero-panel': 20, full: 9999 };
    for (const [name, radius] of Object.entries(scale)) {
      expect(light).toContain('--da-radius-' + name + ': ' + radius + 'px;');
      expect(theme).toContain('--radius-da-' + name + ': var(--da-radius-' + name + ')');
    }
    expect(theme).not.toMatch(/backdrop-filter:\s*blur|radial-gradient/);
    expect(theme).toContain('--da-shadow-glass: 0 1px 2px');
  });

  it('exports Soft utilities and maps every token into the da- Tailwind namespace', () => {
    for (const name of allTokens) expect(theme).toContain(`--color-da-${name}: var(--da-${name})`);
    for (const shadow of ['glass', 'segment', 'overlay']) {
      expect(theme).toContain(`--shadow-da-${shadow}: var(--da-shadow-${shadow})`);
    }
    for (const utility of [
      'da-atmosphere-quiet',
      'da-atmosphere-scenic',
      'da-glass-panel',
      'da-glass-clear',
      'da-glass-chrome',
      'da-reading-sheet',
      'da-glass-circle',
      'da-figure',
      'da-tabular',
    ]) {
      expect(theme).toContain(`@utility ${utility}`);
    }
    expect(theme).toContain('--text-xs: 0.8125rem;');
    expect(theme).toContain('--text-xs--line-height: 1.5;');
  });

  it('merges conflicting Tailwind classes including new da- radii and shadows', () => {
    expect(cn('px-2 text-da-fg', false && 'hidden', 'px-4')).toBe('text-da-fg px-4');
    expect(cn('bg-da-canvas rounded-da-ribbon', 'bg-da-glass rounded-da-hero-panel')).toBe(
      'bg-da-glass rounded-da-hero-panel',
    );
    expect(cn('rounded-da-tile shadow-da-glass', 'rounded-da-hero-panel shadow-da-overlay')).toBe(
      'rounded-da-hero-panel shadow-da-overlay',
    );
    expect(cn('bg-da-glow text-da-on-glow', 'bg-da-glass text-da-amber')).toBe('bg-da-glass text-da-amber');
  });

  it('defines RK4 spring linear() curves and micro-timing tokens matching DA_SPRINGS', () => {
    const root = block(theme, ':root');
    expect(root).toContain('--da-dur-fast: 110ms;');
    expect(root).toContain('--da-dur-overlay: 140ms;');
    expect(root).toContain('--da-dur-skeleton: 1900ms;');
    expect(root).toContain('--da-dur-ambient: 2000ms;');

    for (const key of ['tactile', 'snappy', 'fluid', 'bouncy'] as const) {
      const durMatch = root.match(new RegExp(`--da-spring-${key}-dur:\\s*(\\d+)ms;`));
      const linearMatch = root.match(new RegExp(`--da-spring-${key}:\\s*linear\\(([^)]+)\\);`));
      expect(durMatch, `${key} dur`).toBeTruthy();
      expect(linearMatch, `${key} linear`).toBeTruthy();
      const durSec = Number(durMatch![1]) / 1000;
      const cssPoints = linearMatch![1]!.split(',').map(v => Number(v.trim()));
      const expectedPoints = sampleSpringRK4(DA_SPRINGS[key], durSec, cssPoints.length);
      for (let i = 0; i < cssPoints.length; i++) {
        expect(Math.abs(cssPoints[i]! - expectedPoints[i]!), `${key}[${i}]`).toBeLessThan(0.02);
      }
    }

    for (const legacyVar of ['--da-dur-tab', '--da-dur-panel', '--da-dur-shared', '--da-ease-out']) {
      expect(theme).not.toContain(legacyVar);
    }

    expect(transitions).not.toContain('[data-shared-surface]');
    for (const legacyClass of [
      'da-overlay-in',
      'da-overlay-out',
      'da-check-pop',
      'da-content-enter',
      'da-panel-enter',
      'da-surface-exit',
    ]) {
      expect(transitions).not.toContain(legacyClass);
    }
  });
});
