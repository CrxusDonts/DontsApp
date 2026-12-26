import { Badge } from '@dontsapp/ui/kit/badge';
import { Button } from '@dontsapp/ui/kit/button';
import { Spinner } from '@dontsapp/ui/kit/spinner';
import { X as XIcon } from 'lucide-react';
import { useMemo, useState } from 'react';
import { getErrorMessage } from '../../../ui/error-message';
import { LoadingPlaceholder } from '../../../ui/loading-placeholder';
import { TagSuggestionInput } from '../../../ui/tag-suggestion-input';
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

export function TagEditor({ documentId, api }: TagEditorProps) {
  const [input, setInput] = useState('');
  const [localError, setLocalError] = useState<string | null>(null);
  const tags = useDocumentTags(documentId, input, api);
  const selectedNames = useMemo(() => new Set(tags.items.map(tag => tag.normalizedName)), [tags.items]);
  const suggestions = tags.suggestions.filter(tag => !selectedNames.has(tag.normalizedName));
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
        setLocalError(null);
        return;
      }
      if (tags.items.length >= maxDocumentTags) {
        setLocalError(`每个文档最多添加 ${maxDocumentTags} 个标签。`);
        return;
      }
      submitNames([...tags.items.map(tag => tag.name), candidate.name]);
      setInput('');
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

      <TagSuggestionInput
        value={input}
        busy={tags.isSaving}
        suggestions={suggestions.map(tag => tag.name)}
        onChange={value => {
          setInput(value);
          setLocalError(null);
        }}
        onCommit={commit}
        onRemoveLast={() => {
          const last = tags.items.at(-1);
          if (last) remove(last.normalizedName);
        }}
      />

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
