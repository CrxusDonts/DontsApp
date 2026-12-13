import remarkParse from 'remark-parse';
import { unified } from 'unified';

export const INTERACTIVE_ANSWER_LANGUAGE = 'dontsapp-interactive';
const parser = unified().use(remarkParse);
const control = /[\p{Cc}\p{Zl}\p{Zp}]/u;
const tones = ['done', 'next', 'idle', 'redo'] as const;

type Tone = (typeof tones)[number];
type Stage = { text: string; tone: Tone };
type Choice = { label: string; summary: string; reason: string };
type Path = { label: string; states: Stage[] };
type Bar = { label: string; value: number };

export type InteractiveAnswer = { title: string; prompt: string } & (
  | { kind: 'steps'; steps: string[]; options: (Choice & { paths: Path[] })[] }
  | { kind: 'bars'; unit: string; options: (Choice & { bars: Bar[] })[] }
);

function object(value: unknown): value is Record<string, unknown> {
  return typeof value === 'object' && value !== null && !Array.isArray(value);
}

function fields(value: Record<string, unknown>, ...allowed: string[]) {
  const keys = Object.keys(value);
  return keys.length === allowed.length && keys.every(key => allowed.includes(key));
}

function line(value: unknown, limit: number): value is string {
  return typeof value === 'string' && !!value.trim() && Array.from(value).length <= limit && !control.test(value);
}

function list<T>(value: unknown, min: number, max: number, valid: (item: unknown) => item is T): value is T[] {
  return Array.isArray(value) && value.length >= min && value.length <= max && value.every(valid);
}

function isChoice(item: unknown): item is Choice & Record<string, unknown> {
  return object(item) && line(item.label, 24) && line(item.summary, 100) && line(item.reason, 240);
}

function isStage(item: unknown): item is Stage {
  return object(item) && fields(item, 'text', 'tone') && line(item.text, 16) && tones.some(tone => tone === item.tone);
}

function isBar(item: unknown): item is Bar {
  return (
    object(item) &&
    fields(item, 'label', 'value') &&
    line(item.label, 24) &&
    typeof item.value === 'number' &&
    Number.isFinite(item.value) &&
    item.value >= 0
  );
}

function sameLabels(rows: readonly (readonly { label: string }[])[]) {
  const reference = rows[0] ?? [];
  return rows.every(
    items => items.length === reference.length && items.every((item, index) => item.label === reference[index]?.label),
  );
}

function distinctLabels(choices: readonly { label: string }[]) {
  return new Set(choices.map(choice => choice.label)).size === choices.length;
}

function hasDifferentOutcomes(outcomes: readonly unknown[]) {
  return new Set(outcomes.map(outcome => JSON.stringify(outcome))).size > 1;
}

export function parseInteractiveAnswer(source: string): InteractiveAnswer | undefined {
  if (new TextEncoder().encode(source).length > 32_768) return undefined;
  let value: unknown;
  try {
    value = JSON.parse(source, (_key, item: unknown) =>
      typeof item === 'string' && !control.test(item) ? item.trim() : item,
    );
  } catch {
    return undefined;
  }
  if (
    !object(value) ||
    value.version !== 1 ||
    !line(value.title, 60) ||
    !line(value.prompt, 80) ||
    !list(value.options, 2, 6, isChoice) ||
    !distinctLabels(value.options)
  )
    return undefined;

  const { title, prompt, options, steps, unit } = value;
  if (
    list(steps, 2, 5, (step): step is string => line(step, 16)) &&
    new Set(steps).size === steps.length &&
    fields(value, 'version', 'title', 'prompt', 'options', 'steps')
  ) {
    const isPath = (path: unknown): path is Path =>
      object(path) &&
      fields(path, 'label', 'states') &&
      line(path.label, 24) &&
      list(path.states, steps.length, steps.length, isStage);
    const usesPaths = (choice: Choice & Record<string, unknown>): choice is Choice & { paths: Path[] } =>
      fields(choice, 'label', 'summary', 'reason', 'paths') &&
      list(choice.paths, 1, 3, isPath) &&
      distinctLabels(choice.paths);
    if (
      options.every(usesPaths) &&
      sameLabels(options.map(option => option.paths)) &&
      hasDifferentOutcomes(
        options.map(option => option.paths.map(path => path.states.map(({ tone, text }) => [tone, text]))),
      )
    ) {
      return { kind: 'steps', title, prompt, steps, options };
    }
    return undefined;
  }
  if (line(unit, 12) && fields(value, 'version', 'title', 'prompt', 'options', 'unit')) {
    const usesBars = (choice: Choice & Record<string, unknown>): choice is Choice & { bars: Bar[] } =>
      fields(choice, 'label', 'summary', 'reason', 'bars') &&
      list(choice.bars, 1, 6, isBar) &&
      distinctLabels(choice.bars);
    if (
      options.every(usesBars) &&
      sameLabels(options.map(option => option.bars)) &&
      hasDifferentOutcomes(options.map(option => option.bars.map(bar => bar.value)))
    ) {
      return { kind: 'bars', title, prompt, unit, options };
    }
  }
  return undefined;
}

export function extractInteractiveAnswer(source: string, complete: boolean) {
  if (!/dontsapp-inter/i.test(source)) return { markdown: source };
  const { children } = parser.parse(source);
  let cursor = 0;
  let markdown = '';
  let revision: InteractiveAnswer | undefined;
  for (const node of children) {
    if (node.type !== 'code' || !node.lang) continue;
    const language = node.lang.toLowerCase();
    const start = node.position?.start.offset;
    const end = node.position?.end.offset;
    if (start === undefined || end === undefined) continue;
    const reserved = language === INTERACTIVE_ANSWER_LANGUAGE;
    const partial =
      end === source.length &&
      language.startsWith('dontsapp-inter') &&
      INTERACTIVE_ANSWER_LANGUAGE.startsWith(language);
    if (!reserved && !partial) continue;
    markdown += source.slice(cursor, start);
    cursor = end;
    if (reserved && complete && node === children.at(-1) && !node.meta) {
      const block = source.slice(start, end);
      if (block.startsWith('```') && /\r?\n {0,3}```[ \t]*$/.test(block)) {
        revision = parseInteractiveAnswer(node.value);
      }
    }
  }
  return cursor
    ? { markdown: (markdown + source.slice(cursor)).trimEnd(), interactive: revision }
    : { markdown: source };
}

export function interactiveFollowUpText(title: string, label: string, summary: string) {
  return `请基于「${title}」的「${label}」情景继续分析。当前结果是：${summary}`;
}

export function visualFollowUpPrompt(request: string, answer: string) {
  const limit = 16_000;
  // Custom presentation code is not part of the quoted prose.
  const blocks = parser
    .parse(answer)
    .children.filter(node => node.type === 'code' && node.lang?.startsWith('dontsapp-'));
  let text = answer;
  for (const block of blocks.reverse()) {
    const start = block.position?.start.offset;
    const end = block.position?.end.offset;
    if (start !== undefined && end !== undefined) text = text.slice(0, start) + text.slice(end);
  }
  text = text.trim();
  if (!text) return request;
  const excerpt =
    text.length <= limit
      ? text
      : text
          .slice(0, limit)
          .replace(/[\uD800-\uDBFF]$/, '')
          .trimEnd() + '\n（仅引用所选回答的开头）';
  return `${request}\n\n所选回答\n${excerpt}`;
}
