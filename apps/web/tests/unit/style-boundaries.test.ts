import { readdirSync, readFileSync } from 'node:fs';
import { join, resolve } from 'node:path';
import postcss from 'postcss';
import { describe, expect, it } from 'vitest';

const source = resolve(import.meta.dirname, '../../src');
function cssFiles(directory: string): string[] {
  return readdirSync(directory, { withFileTypes: true }).flatMap(entry =>
    entry.isDirectory()
      ? cssFiles(join(directory, entry.name))
      : entry.name.endsWith('.css')
        ? [join(directory, entry.name)]
        : [],
  );
}

const themePath = 'features/personal-agent/designme/theme.css';
const themeFile = join(source, themePath);
const sharedStyleFiles = cssFiles(source).filter(file => file !== themeFile);

describe('Web 样式归属', () => {
  it('只保留全局、正文与设计系统入口，防止过渡覆盖重新进入组件', () => {
    expect(
      cssFiles(source)
        .map(file => file.slice(source.length + 1))
        .sort(),
    ).toEqual([
      'features/editor/editor-content.css',
      'features/editor/editor-media.css',
      'features/editor/editor-prosemirror.css',
      'features/editor/editor-typography.css',
      themePath,
      'styles/base.css',
      'styles/tailwind.css',
    ]);
  });

  it('全局与正文样式保持在原有的 1500 行预算内', () => {
    const lines = sharedStyleFiles.reduce(
      (count, file) => count + readFileSync(file, 'utf8').trimEnd().split('\n').length,
      0,
    );
    expect(lines).toBeLessThan(1500);
  });

  it('颜色由 da token 提供，内容自带的颜色属性只作为历史数据选择器', () => {
    const declarations = sharedStyleFiles
      .map(file =>
        readFileSync(file, 'utf8')
          .replace(/\/\*[\s\S]*?\*\//g, '')
          .replace(/[^{}]+\{/g, '{'),
      )
      .join('\n');
    expect(declarations).not.toMatch(/#[\da-f]{3,8}\b|\b(?:rgb|hsl)a?\(|:\s*(?:white|black)\b/i);
    expect(declarations).not.toMatch(/var\(--(?:surface-|text-|accent|border-|status-|shadow-|space-|motion-|font-)/);
  });

  it('DesignMe 主题只在 Agent 根节点和其子元素生效', () => {
    const root = postcss.parse(readFileSync(themeFile, 'utf8'), { from: themeFile });
    const fontFiles = new Map([['"Agent JetBrains Mono"', ['jetbrains-mono', '100 800']]]);
    const scopes = new Set([
      '.designme-agent',
      '.designme-agent :where(button)',
      '.designme-agent :where(*, *::before, *::after)',
    ]);
    const faces = root.nodes.filter(node => node.type === 'atrule' && node.name === 'font-face');
    expect(faces).toHaveLength(fontFiles.size);
    root.walkAtRules(rule => {
      expect(rule.parent).toBe(root);
      if (rule.name === 'font-face') {
        expect(rule.params).toBe('');
        const family = rule.nodes?.[0];
        const name = family?.type === 'decl' ? family.value : '';
        expect(fontFiles.has(name)).toBe(true);
        const [file, weights] = fontFiles.get(name)!;
        fontFiles.delete(name);
        expect(rule.nodes?.map(node => node.toString())).toEqual([
          `font-family: ${name}`,
          `src: url("./fonts/${file}-latin.woff2") format("woff2")`,
          `font-weight: ${weights}`,
          'font-style: normal',
          'font-display: swap',
        ]);
        return;
      }
      expect(`@${rule.name} ${rule.params}`).toMatch(/^@(?:theme inline|layer base|(?:keyframes|utility) dm-[a-z-]+)$/);
    });
    root.walkRules(rule => {
      const parent = rule.parent;
      if (parent?.type === 'atrule' && parent.name === 'keyframes') {
        expect(rule.selector).toMatch(/^\d+(?:\.\d+)?%$/);
      } else if (parent?.type === 'atrule' && parent.name === 'utility') {
        expect(rule.selector).toBe('&::before');
      } else {
        expect(parent === root || (parent?.type === 'atrule' && parent.name === 'layer')).toBe(true);
        for (const selector of rule.selectors) expect(scopes).toContain(selector);
      }
    });
    root.walkDecls(decl => {
      // Agent controls inherit the workspace palette, including dark and reduced transparency modes.
      expect(decl.prop).not.toMatch(/^--da-/);
      expect(decl.value).not.toMatch(/#[0-9a-f]{3,8}\b|rgba?\(/i);
      const parent = decl.parent;
      if (parent?.type === 'atrule' && parent.name === 'font-face') return;
      if (parent?.type === 'atrule' && parent.name === 'theme') {
        // Tailwind consumes these aliases at build time. Palette values belong to the scoped selectors.
        expect(decl.prop).toMatch(/^--(?:color-|spacing-|shadow-)/);
        if (decl.prop.startsWith('--color-')) {
          const role = decl.prop.slice('--color-'.length);
          expect(decl.value).toBe(`var(--${role})`);
        }
      } else {
        expect(parent?.type === 'rule' || (parent?.type === 'atrule' && parent.name === 'utility')).toBe(true);
      }
    });
  });
});
