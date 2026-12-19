import { readFileSync } from 'node:fs';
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
  'mist',
  'dusk',
  'glass',
  'glass-chrome',
  'glass-fallback',
  'glass-solid',
  'glass-clear',
  'glass-clear-solid',
  'rim-top',
  'rim-bottom',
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
  it('defines every Native and compatible token for light and dark', () => {
    for (const selector of [':root', '[data-theme="dark"]']) {
      const body = block(theme, selector);
      for (const name of allTokens) expect(body, `${selector} --da-${name}`).toContain(`--da-${name}:`);
    }
  });

  it('keeps the dark native editor and workspace on the same reading and code surfaces', () => {
    const host = readFileSync(
      fileURLToPath(new URL('../../../../editor-host/public/editor.css', import.meta.url)),
      'utf8',
    );
    const dark = block(theme, '[data-theme="dark"]');
    const editor = block(host, ':root[data-theme="dark"]');
    for (const name of [
      'reading-surface-solid',
      'ink',
      'ink-2',
      'ink-3',
      'glass-chrome',
      'hairline',
      'well',
      'code-bg',
      'code-fg',
      'code-head',
      'code-muted',
    ]) {
      const token = dark.split(`--da-${name}: `)[1]?.split(';')[0];
      expect(token, name).toBeTruthy();
      expect(editor).toContain(`--da-${name}: ${token};`);
    }
  });

  it('implements the Stringers Native palette, glow contrast guardrail, and radius scale', () => {
    const light = block(theme, ':root');
    expect(light).toContain('--da-canvas: #f6f6f4');
    expect(light).toContain('--da-well: #ecece9');
    expect(light).toContain('--da-hairline: #dcdcd8');
    expect(light).toContain('--da-ink: #111113');
    expect(light).toContain('--da-ink-2: #6e6e73');
    expect(light).toContain('--da-ink-3: #b4b4b9');
    expect(light).toContain('--da-amber: #b4791f');
    expect(light).toContain('--da-glow: #f2c97a');
    expect(light).toContain('--da-on-glow: #111113');
    expect(light).toContain('--da-mist: #dce5eb');
    expect(light).toContain('--da-surface: var(--da-glass-solid)');
    expect(light).toContain('--da-primary: var(--da-ink)');
    expect(light).toContain('--da-accent: var(--da-amber)');
    expect(light).toContain('--da-danger-solid: #c2452d');
    expect(light).toContain('--da-on-danger: #ffffff');
    expect(light).toContain('--da-code-bg: #f3f3f0');
    expect(light).toContain('--da-code-fg: #18181b');
    expect(light).toContain('--da-code-head: #ecece8');
    expect(light).toContain('--da-code-muted: #6e6e73');
    expect(light).toContain('--da-code-keyword: #793fa0');
    expect(light).toContain('--da-code-string: #2b6b46');
    expect(light).toContain('--da-code-number: #9a5d10');
    expect(light).toContain('--da-code-function: #215896');
    expect(light).toContain('--da-code-type: #6b3fa0');
    expect(light).toContain('--da-code-property: #a13426');
    expect(light).toContain('--da-radius-track: 4px');
    expect(light).toContain('--da-radius-ribbon: 8px');
    expect(light).toContain('--da-radius-tile: 24px');
    expect(light).toContain('--da-radius-panel: 26px');
    expect(light).toContain('--da-radius-hero-panel: 28px');
    expect(light).toContain('--da-radius-full: 9999px');
    expect(light).toContain('--da-shadow-glass: 0 10px 30px rgb(17 17 19 / 0.07)');

    const dark = block(theme, '[data-theme="dark"]');
    expect(dark).toContain('--da-canvas: #141a22');
    expect(dark).toContain('--da-well: #394453');
    expect(dark).toContain('--da-hairline: #424c58');
    expect(dark).toContain('--da-ink: #eef1f4');
    expect(dark).toContain('--da-ink-2: #bdc6d1');
    expect(dark).toContain('--da-ink-3: #a4b3c3');
    expect(dark).toContain('--da-amber: #e9b45c');
    expect(dark).toContain('--da-glow: #f3cb84');
    expect(dark).toContain('--da-on-glow: #111113');
    expect(dark).toContain('--da-mist: #34465c');
    expect(dark).toContain('--da-glass-solid: #2a323e');
    expect(dark).toContain('--da-surface: var(--da-glass-solid)');
    expect(dark).toContain('--da-primary: var(--da-ink)');
    expect(dark).toContain('--da-accent: var(--da-amber)');
    expect(dark).toContain('--da-danger-solid: #b83b24');
    expect(dark).toContain('--da-on-danger: #ffffff');
    expect(dark).toContain('--da-code-bg: #171e27');
    expect(dark).toContain('--da-code-fg: #e2eaf4');
    expect(dark).toContain('--da-code-head: #2a333f');
    expect(dark).toContain('--da-code-muted: #bdc6d1');
    expect(dark).toContain('--da-code-keyword: #c8a4ed');
    expect(dark).toContain('--da-code-string: #7cc4a0');
    expect(dark).toContain('--da-code-number: #f3cb84');
    expect(dark).toContain('--da-code-function: #91bcf5');
    expect(dark).toContain('--da-code-type: #d6c5f5');
    expect(dark).toContain('--da-code-property: #f28b82');
    expect(dark).toContain('--da-shadow-glass: 0 8px 24px rgb(5 10 17 / 0.18)');
  });

  it('exports Native utilities and maps every token into the da- Tailwind namespace', () => {
    for (const name of allTokens) expect(theme).toContain(`--color-da-${name}: var(--da-${name})`);
    for (const radius of ['track', 'ribbon', 'tile', 'panel', 'hero-panel', 'full']) {
      expect(theme).toContain(`--radius-da-${radius}: var(--da-radius-${radius})`);
    }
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
