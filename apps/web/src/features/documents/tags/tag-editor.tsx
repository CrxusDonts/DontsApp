import { isImeComposing } from '@dontsapp/editor/browser/ime';
import { Badge } from '@dontsapp/ui/kit/badge';
import { Button } from '@dontsapp/ui/kit/button';
import { Input } from '@dontsapp/ui/kit/input';
import { DA_DURATIONS, DA_SPRINGS, usePrefersReducedMotion } from '@dontsapp/ui/kit/motion';
import { Spinner } from '@dontsapp/ui/kit/spinner';
import { X as XIcon } from 'lucide-react';
import { AnimatePresence, motion, useIsPresent } from 'motion/react';
import { type KeyboardEvent, type ReactNode, useEffect, useId, useMemo, useState } from 'react';
import { getErrorMessage } from '../../../ui/error-message';
import { LoadingPlaceholder } from '../../../ui/loading-placeholder';
import { type DocumentTag, type DocumentTagsApi, maxTagNameCodePoints, useDocumentTags } from './use-document-tags';

interface TagEditorProps {
  documentId: string;
  api?: DocumentTagsApi | undefined;
}

const maxDocumentTags = 20;

function tagFromInput(rawName: string): DocumentTag | null {
  const name = rawName.trim();
  if (name.length === 0) {
    return null;
  }
  if ([...name].length > maxTagNameCodePoints) {
    throw new Error(`标签不能超过 ${maxTagNameCodePoints} 个字符。`);
  }
  return {
    name,
    normalizedName: name.toLowerCase(),
  };
}

function TagSuggestionsListbox({ id, children }: { id: string; children: ReactNode }) {
  const isPresent = useIsPresent();
  const reduced = usePrefersReducedMotion();
  return (
    <motion.div
      id={id}
      role="listbox"
      aria-label="标签建议"
      aria-hidden={!isPresent || undefined}
      inert={!isPresent}
      initial={reduced ? false : { opacity: 0, y: 4, scale: 0.985 }}
      animate={{ opacity: 1, y: 0, scale: 1 }}
      exit={
        reduced
          ? { opacity: 0, transition: { duration: 0 } }
          : { opacity: 0, transition: { duration: DA_DURATIONS.fast } }
      }
      transition={reduced ? { duration: 0 } : DA_SPRINGS.snappy}
      className="tag-suggestions da-glass-chrome [--da-elevation:var(--da-shadow-overlay)] absolute top-full right-0 left-0 z-20 mt-1.5 grid max-h-60 min-w-0 gap-0.5 overflow-y-auto rounded-da-panel p-1.5 font-da-ui text-da-ink"
    >
      {children}
    </motion.div>
  );
}

export function TagEditor({ documentId, api }: TagEditorProps) {
  const [input, setInput] = useState('');
  const [suggestionsOpen, setSuggestionsOpen] = useState(false);
  const [activeIndex, setActiveIndex] = useState(-1);
  const [isComposing, setIsComposing] = useState(false);
  const [localError, setLocalError] = useState<string | null>(null);
  const listboxId = `${useId().replaceAll(':', '')}-tag-suggestions`;
  const tags = useDocumentTags(documentId, input, api);
  const selectedNames = useMemo(() => new Set(tags.items.map(tag => tag.normalizedName)), [tags.items]);
  const suggestions = tags.suggestions.filter(tag => !selectedNames.has(tag.normalizedName));
  const suggestionKey = suggestions.map(tag => tag.normalizedName).join('\u0000');
  const listboxOpen = suggestionsOpen && suggestions.length > 0;

  useEffect(() => {
    setActiveIndex(-1);
  }, [input, suggestionKey, suggestions.length]);

  const submitNames = (names: readonly string[]) => {
    setLocalError(null);
    void tags.replaceTags(names).catch(() => {
      // The mutation exposes a local error and restores its query snapshot.
    });
  };

  const commit = (rawName: string) => {
    if (tags.isSaving) {
      return;
    }
    try {
      const candidate = tagFromInput(rawName);
      if (candidate === null) {
        return;
      }
      if (selectedNames.has(candidate.normalizedName)) {
        setInput('');
        setSuggestionsOpen(false);
        setLocalError(null);
        return;
      }
      if (tags.items.length >= maxDocumentTags) {
        setLocalError(`每个文档最多添加 ${maxDocumentTags} 个标签。`);
        return;
      }
      submitNames([...tags.items.map(tag => tag.name), candidate.name]);
      setInput('');
      setSuggestionsOpen(false);
    } catch (error) {
      setLocalError(getErrorMessage(error, '标签无效。'));
    }
  };

  const remove = (normalizedName: string) => {
    if (tags.isSaving) {
      return;
    }
    submitNames(tags.items.filter(tag => tag.normalizedName !== normalizedName).map(tag => tag.name));
  };

  const onKeyDown = (event: KeyboardEvent<HTMLInputElement>) => {
    if (isComposing || isImeComposing(event)) {
      return;
    }
    if (event.key === 'ArrowDown' || event.key === 'ArrowUp') {
      if (suggestions.length === 0) {
        return;
      }
      event.preventDefault();
      setSuggestionsOpen(true);
      setActiveIndex(current => {
        if (current < 0) {
          return event.key === 'ArrowDown' ? 0 : suggestions.length - 1;
        }
        return event.key === 'ArrowDown'
          ? (current + 1) % suggestions.length
          : (current - 1 + suggestions.length) % suggestions.length;
      });
      return;
    }
    if (event.key === 'Escape') {
      event.preventDefault();
      setSuggestionsOpen(false);
      setActiveIndex(-1);
      return;
    }
    if (event.key === 'Enter') {
      event.preventDefault();
      const selected = listboxOpen && activeIndex >= 0 ? suggestions[activeIndex] : undefined;
      commit(selected?.name ?? input);
      return;
    }
    if (event.key === ',') {
      event.preventDefault();
      commit(input);
      return;
    }
    if (event.key === 'Backspace' && input.length === 0 && tags.items.length > 0) {
      event.preventDefault();
      const lastTag = tags.items.at(-1);
      if (lastTag !== undefined) {
        remove(lastTag.normalizedName);
      }
    }
  };

  if (tags.isPending) {
    return <LoadingPlaceholder compact label="正在加载标签…" />;
  }
  if (tags.error !== null) {
    return (
      <div
        className="tag-editor-error my-3 rounded-da-tile border-[0.5px] border-da-danger/25 bg-da-danger-tint p-4 text-sm leading-6 text-da-danger [&>p]:mt-0 [&>p]:mb-3"
        role="alert"
      >
        <p>无法加载标签。</p>
        <Button type="button" onClick={tags.retry}>
          重试
        </Button>
      </div>
    );
  }

  const activeOptionId = listboxOpen && activeIndex >= 0 ? `${listboxId}-option-${activeIndex}` : undefined;

  return (
    <section className="tag-editor min-w-0 py-3" aria-label="文档标签">
      <div className="tag-editor-field-label mb-3 text-sm font-medium text-da-fg">标签</div>
      {tags.items.length === 0 ? (
        <p className="tag-editor-empty mt-0 mb-4 text-xs leading-6 text-da-fg-muted">暂无标签</p>
      ) : (
        <div className="tag-chip-list mb-5 flex min-w-0 flex-wrap gap-2" aria-label="已添加标签">
          {tags.items.map(tag => (
            <Badge
              tone="primary"
              className="min-w-0 max-w-full gap-1 py-0.5 pr-0.5 pl-2.5 text-xs"
              key={tag.normalizedName}
            >
              <span className="tag-chip-label min-w-0 break-words leading-6">{tag.name}</span>
              <Button
                variant="ghost"
                className="size-6 rounded-full p-1 text-da-accent-fg hover:bg-da-surface/80 pointer-coarse:size-11"
                type="button"
                aria-label={`移除标签：${tag.name}`}
                onClick={() => remove(tag.normalizedName)}
                disabled={tags.isSaving}
              >
                <XIcon aria-hidden="true" size={12} />
              </Button>
            </Badge>
          ))}
        </div>
      )}

      <div className="tag-combobox relative grid min-w-0 gap-2 [&>label]:text-xs [&>label]:font-medium [&>label]:text-da-fg-muted">
        <label htmlFor={`${listboxId}-input`}>添加标签</label>
        <Input
          id={`${listboxId}-input`}
          type="text"
          role="combobox"
          aria-label="添加标签"
          placeholder="输入标签名，按回车添加…"
          aria-autocomplete="list"
          aria-expanded={listboxOpen}
          aria-controls={listboxOpen ? listboxId : undefined}
          aria-activedescendant={activeOptionId}
          aria-busy={tags.isSaving}
          value={input}
          onChange={event => {
            setInput(event.currentTarget.value);
            setSuggestionsOpen(true);
            setActiveIndex(-1);
            setLocalError(null);
          }}
          onFocus={() => setSuggestionsOpen(true)}
          onClick={() => setSuggestionsOpen(true)}
          onBlur={() => {
            setSuggestionsOpen(false);
            setActiveIndex(-1);
          }}
          onKeyDown={onKeyDown}
          onCompositionStart={() => setIsComposing(true)}
          onCompositionEnd={() => setIsComposing(false)}
          autoComplete="off"
        />
        <AnimatePresence>
          {!listboxOpen ? null : (
            <TagSuggestionsListbox id={listboxId}>
              {suggestions.map((suggestion, index) => (
                <Button
                  variant="ghost"
                  className="min-h-9 min-w-0 justify-start rounded-da-ribbon px-2.5 py-2 text-left text-xs font-normal break-words aria-selected:bg-da-well aria-selected:font-medium aria-selected:text-da-amber"
                  key={suggestion.normalizedName}
                  id={`${listboxId}-option-${index}`}
                  type="button"
                  role="option"
                  tabIndex={-1}
                  aria-selected={index === activeIndex}
                  onPointerDown={event => event.preventDefault()}
                  onPointerMove={() => setActiveIndex(index)}
                  onClick={() => commit(suggestion.name)}
                >
                  {suggestion.name}
                </Button>
              ))}
            </TagSuggestionsListbox>
          )}
        </AnimatePresence>
      </div>

      {tags.suggestionsPending ? (
        <span className="tag-suggestion-status mt-3 block text-xs leading-6 text-da-fg-muted" role="status">
          <Spinner className="me-1.5 align-middle" />
          正在查找标签…
        </span>
      ) : null}
      {tags.suggestionError === null ? null : (
        <p className="tag-suggestion-error mt-3 mb-0 text-xs leading-6 text-da-fg-muted">无法加载标签建议。</p>
      )}
      {tags.isSaving ? (
        <span className="tag-editor-saving mt-3 block text-xs leading-6 text-da-fg-muted" role="status">
          <Spinner className="me-1.5 align-middle" />
          正在保存标签…
        </span>
      ) : null}
      {localError === null && tags.saveError === null ? null : (
        <p className="tag-editor-save-error mt-3 mb-0 text-xs leading-6 text-da-danger" role="alert">
          {localError ?? '无法保存标签，已恢复原有标签。'}
        </p>
      )}
    </section>
  );
}
