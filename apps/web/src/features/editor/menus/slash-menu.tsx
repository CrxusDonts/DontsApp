import { type SlashItem, type SlashItemId, slashItemCategoryLabels } from '@dontsapp/editor';
import type { EditorAiIntent } from '@dontsapp/editor/browser/editor-ai-intents';
import { DA_SPRINGS, usePrefersReducedMotion } from '@dontsapp/ui/kit/motion';
import type { VirtualElement } from '@floating-ui/dom';
import {
  BarChart3,
  ChevronsUpDown,
  Code,
  Columns2,
  Columns3,
  FileCode,
  Gauge,
  GitCommitHorizontal,
  Heading1,
  Heading2,
  Heading3,
  Image,
  List,
  ListOrdered,
  ListTodo,
  MessageSquareExclamationPoint,
  Minus,
  Network,
  PanelTop,
  Paperclip,
  PenTool,
  Pilcrow,
  Quote,
  Search,
  Sparkles,
  Table,
  Workflow,
} from 'lucide-react';
import { motion } from 'motion/react';
import { type ComponentType, Fragment } from 'react';
import { useCommandMenuPosition } from './use-command-menu-position';

interface SlashMenuProps {
  items: SlashItem[];
  selectedIndex: number;
  anchor: VirtualElement;
  onSelect: (item: SlashItem, trigger?: HTMLElement) => void;
  aiIntents?: readonly EditorAiIntent[] | undefined;
  onSelectAiIntent?: ((intent: EditorAiIntent, trigger?: HTMLElement) => void) | undefined;
  query?: string;
}

const icons: Record<SlashItemId, ComponentType<{ 'aria-hidden': true; size: number }>> = {
  'ask-ai': Sparkles,
  html: FileCode,
  diagram: PenTool,
  'columns-2': Columns2,
  'columns-3': Columns3,
  details: ChevronsUpDown,
  table: Table,
  paragraph: Pilcrow,
  'heading-1': Heading1,
  'heading-2': Heading2,
  'heading-3': Heading3,
  'bullet-list': List,
  'ordered-list': ListOrdered,
  'task-list': ListTodo,
  quote: Quote,
  callout: MessageSquareExclamationPoint,
  'code-block': Code,
  mermaid: Workflow,
  'rich-chart': BarChart3,
  'rich-metrics': Gauge,
  'rich-timeline': GitCommitHorizontal,
  'rich-tabs': PanelTop,
  'rich-mindmap': Network,
  divider: Minus,
  image: Image,
  attachment: Paperclip,
};

export const commandMenuClass =
  'absolute z-40 box-border w-80 max-w-[calc(100vw-1rem)] max-h-[min(24rem,60vh)] overflow-y-auto rounded-da-panel da-glass-chrome [--da-elevation:var(--da-shadow-overlay)] p-2 font-da-ui text-da-ink transition-none';
export const commandItemClass =
  'group grid w-full cursor-pointer grid-cols-[auto_minmax(0,1fr)_auto] items-center gap-2.5 rounded-da-ribbon border-0 bg-transparent px-2.5 py-1.5 text-left text-da-ink transition-colors duration-(--da-dur-fast) hover:bg-da-hover aria-selected:bg-da-well aria-selected:text-da-ink pointer-coarse:min-h-11';
export const commandQueryClass =
  'editor-command-query sticky top-0 z-10 -mx-2 -mt-2 mb-1 flex items-center gap-2 border-b-[0.5px] border-da-hairline bg-da-glass-solid/90 px-4 py-2.5 text-[13px] text-da-ink-2 backdrop-blur-md [&>span]:min-w-0 [&>span]:flex-1 [&>span]:break-words [&>kbd]:rounded-da-ribbon [&>kbd]:border-0 [&>kbd]:bg-da-well [&>kbd]:px-1.5 [&>kbd]:py-0.5 [&>kbd]:font-da-mono [&>kbd]:text-[10px]';
export const commandHintsClass =
  'mt-1 flex justify-between border-t-[0.5px] border-da-hairline px-2.5 pt-2 pb-1 text-[11px] text-da-ink-2';

export function SlashMenu({
  items,
  selectedIndex,
  anchor,
  onSelect,
  aiIntents,
  onSelectAiIntent,
  query = '',
}: SlashMenuProps) {
  const ref = useCommandMenuPosition(anchor, selectedIndex);
  const reduced = usePrefersReducedMotion();
  return (
    <div
      id="slash-menu"
      ref={ref}
      className={commandMenuClass}
      role="listbox"
      aria-label="插入块"
      aria-activedescendant={items[selectedIndex] === undefined ? undefined : `slash-item-${items[selectedIndex].id}`}
      style={{ visibility: 'hidden' }}
    >
      <motion.div
        data-slot="slash-menu-surface"
        initial={reduced ? false : { opacity: 0, scale: 0.97 }}
        animate={{ opacity: 1, scale: 1 }}
        transition={reduced ? { duration: 0 } : DA_SPRINGS.snappy}
      >
        <div className={commandQueryClass} aria-hidden="true">
          <Search size={15} />
          <span>{query ? `/${query}` : '搜索内容块…'}</span>
          <kbd>Esc</kbd>
        </div>
        {items.length === 0 ? (
          <div className="p-4 text-center text-[13px] text-da-fg-muted" role="status">
            没有找到匹配的内容块
          </div>
        ) : (
          items.map((item, index) => {
            const Icon = icons[item.id];
            return (
              <Fragment key={item.id}>
                {items[index - 1]?.category === item.category ? null : (
                  <div className="px-2 pt-1.5 pb-0.5 text-[11px] font-medium text-da-fg-muted">
                    {slashItemCategoryLabels[item.category]}
                  </div>
                )}
                <button
                  className={commandItemClass}
                  id={`slash-item-${item.id}`}
                  type="button"
                  role="option"
                  aria-selected={index === selectedIndex}
                  onPointerDown={event => event.preventDefault()}
                  onClick={event => onSelect(item, event.currentTarget)}
                >
                  <span className="flex w-6 shrink-0 items-center justify-center text-da-ink-2 transition-colors duration-(--da-dur-fast) group-aria-selected:text-da-amber">
                    <Icon aria-hidden size={17} />
                  </span>
                  <span className="min-w-0">
                    <span className="block truncate text-[13px] leading-snug font-medium">{item.label}</span>
                    <span className="block truncate text-[11.5px] leading-tight text-da-fg-muted">
                      {item.description}
                    </span>
                  </span>
                  {item.shortcut ? (
                    <span
                      aria-hidden="true"
                      className="shrink-0 pl-1 font-mono text-[11px] text-da-fg-faint group-aria-selected:text-da-ink/80"
                    >
                      {item.shortcut}
                    </span>
                  ) : null}
                </button>
                {item.id === 'ask-ai' && aiIntents && aiIntents.length > 0 && onSelectAiIntent ? (
                  <div
                    role="group"
                    aria-label="快捷 AI 意图"
                    className="mt-0.5 mb-1 flex flex-wrap gap-1 px-2 pt-0.5 pb-1"
                  >
                    {aiIntents.map(intent => (
                      <button
                        key={intent.id}
                        type="button"
                        onPointerDown={event => event.preventDefault()}
                        onClick={event => onSelectAiIntent(intent, event.currentTarget)}
                        className="inline-flex h-7 cursor-pointer items-center rounded-full border-0 bg-da-well px-2.5 text-[11.5px] font-medium text-da-ink-2 transition-colors duration-(--da-dur-fast) hover:bg-da-accent-soft hover:text-da-accent-fg"
                      >
                        {intent.label}
                      </button>
                    ))}
                  </div>
                ) : null}
              </Fragment>
            );
          })
        )}
        <div className={commandHintsClass} aria-hidden="true">
          <span>↑ ↓ 选择</span>
          <span>↵ 插入</span>
        </div>
      </motion.div>
    </div>
  );
}
