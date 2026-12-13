import { readFileSync } from 'node:fs';
import { describe, expect, it } from 'vitest';
import {
  extractInteractiveAnswer,
  parseInteractiveAnswer,
  visualFollowUpPrompt,
} from '../../../../../src/features/personal-agent/messages/interactive-answer';
import { interactiveAnswer, recoveryDemo, refreshDemo } from '../../../../e2e/support/interactive-answer-fixture';

describe('native interactive answer protocol', () => {
  it('renders both canonical answers produced by the Java tool from the built-in skill', () => {
    const examples = JSON.parse(
      readFileSync(new URL('../../../../../../../contracts/agent/interactive-answers.json', import.meta.url), 'utf8'),
    ) as unknown[];
    expect(examples.map(example => parseInteractiveAnswer(JSON.stringify(example))?.kind)).toEqual(['steps', 'bars']);
  });

  it('recognizes both supported layouts only in a complete reserved fence', () => {
    const input = interactiveAnswer('可单独阅读的结论。', recoveryDemo);
    expect(extractInteractiveAnswer(input, true)).toMatchObject({
      markdown: '可单独阅读的结论。',
      interactive: { kind: 'steps', title: recoveryDemo.title },
    });
    expect(extractInteractiveAnswer(input, false)).toEqual({ markdown: '可单独阅读的结论。' });
    expect(parseInteractiveAnswer(JSON.stringify(refreshDemo))).toMatchObject({
      kind: 'bars',
      unit: '次/小时',
    });
  });

  it('keeps draft schemas, malformed payloads, and incomplete fences out of the visible prose', () => {
    for (const fence of [
      '\n\n```dontsapp-interacti',
      '\n\n```dontsapp-interactive\n{"title":"未输出完毕"',
      '\n\n```dontsapp-interactive\n{"version":99,"title":"协议版本未知"}\n```',
      '\n\n```dontsapp-interactive\n' + JSON.stringify(recoveryDemo),
    ]) {
      expect(extractInteractiveAnswer('可阅读的结论。' + fence, true)).toEqual({ markdown: '可阅读的结论。' });
    }
  });

  it('keeps ordinary HTML, legacy formats and nested code examples as ordinary Markdown', () => {
    const fenced = interactiveAnswer('示范语法', recoveryDemo);
    for (const markdown of [
      fenced.replace('dontsapp-interactive', 'html'),
      fenced.replace('dontsapp-interactive', 'dontskb-interactive'),
      '````markdown\n' + fenced + '\n````',
    ]) {
      expect(extractInteractiveAnswer(markdown, true)).toEqual({ markdown });
    }
  });

  it('validates the comparative outcomes and the shape of both layouts', () => {
    const steps = structuredClone(recoveryDemo);
    steps.options[1]!.paths.reverse();
    expect(parseInteractiveAnswer(JSON.stringify(steps))).toBeUndefined();
    steps.options[1]!.paths.reverse();
    steps.options[1]!.paths[0]!.states.pop();
    expect(parseInteractiveAnswer(JSON.stringify(steps))).toBeUndefined();
    const bars = structuredClone(refreshDemo);
    bars.options[1]!.bars[0]!.value = 400;
    expect(parseInteractiveAnswer(JSON.stringify(bars))).toBeUndefined();
    bars.options[1]!.bars[0]!.value = -0.1;
    expect(parseInteractiveAnswer(JSON.stringify(bars))).toBeUndefined();
    expect(parseInteractiveAnswer(JSON.stringify({ ...refreshDemo, unknown: true }))).toBeUndefined();
    expect(parseInteractiveAnswer(JSON.stringify({ ...refreshDemo, title: '含\u0000非法字符' }))).toBeUndefined();
    expect(parseInteractiveAnswer(JSON.stringify({ ...refreshDemo, title: '  精简标题  ' }))).toMatchObject({
      title: '精简标题',
    });
  });

  it('quotes the visible answer without presentation code and marks a truncated excerpt', () => {
    const text = '早期结论。\n\n```dontsapp-widget\n<script>privateRender()</script>\n```';
    expect(visualFollowUpPrompt('请示范。', text)).toBe('请示范。\n\n所选回答\n早期结论。');
    expect(visualFollowUpPrompt('请示范。', '文字'.repeat(10_000))).toMatch(/仅引用所选回答的开头/);
  });
});
