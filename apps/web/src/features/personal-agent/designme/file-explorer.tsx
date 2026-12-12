import { isImeComposing } from '@dontsapp/editor/browser/ime';
import { cn } from '@dontsapp/ui/kit/cn';
import { Input } from '@dontsapp/ui/kit/input';
import { ChevronRight, FileImage, FileSpreadsheet, FileText, Folder, FolderOpen, Search } from 'lucide-react';
import { type KeyboardEvent, type ReactNode, useMemo, useState } from 'react';

export type TreeNode = { name: string; children: TreeNode[] } | { name: string; value: string };

function filterTree(nodes: TreeNode[], query: string): TreeNode[] {
  if (!query) return nodes;
  return nodes.flatMap<TreeNode>(node => {
    if ('value' in node) return node.value.toLocaleLowerCase().includes(query) ? [node] : [];
    const children = node.name.toLocaleLowerCase().includes(query) ? node.children : filterTree(node.children, query);
    return children.length ? [{ ...node, children }] : [];
  });
}

function fileIcon(name: string) {
  if (/\.(png|jpg|jpeg|gif|svg|webp)$/i.test(name)) return FileImage;
  if (/\.(csv|tsv|xlsx?)$/i.test(name)) return FileSpreadsheet;
  return FileText;
}

function moveInTree(event: KeyboardEvent<HTMLUListElement>) {
  if (!(event.target instanceof HTMLButtonElement)) return;
  const row = event.target.closest<HTMLElement>('[role=treeitem]');
  if (!row) return;
  const rows = [...event.currentTarget.querySelectorAll<HTMLElement>('[role=treeitem]')];
  const i = rows.indexOf(row);
  const expanded = row.getAttribute('aria-expanded');
  let next: HTMLElement | null | undefined;
  switch (event.key) {
    case 'ArrowDown':
      next = rows[i + 1];
      break;
    case 'ArrowUp':
      next = rows[i - 1];
      break;
    case 'Home':
      next = rows[0];
      break;
    case 'End':
      next = rows.at(-1);
      break;
    case 'ArrowLeft':
      if (expanded === 'true') event.target.click();
      else next = row.parentElement?.closest('[role=treeitem]');
      break;
    case 'ArrowRight':
      if (expanded === 'false') event.target.click();
      else if (expanded === 'true') next = rows[i + 1];
      break;
    default:
      return;
  }
  event.preventDefault();
  next?.querySelector('button')?.focus();
}

export function FileExplorer({
  tree,
  selected,
  onSelect,
  className,
}: {
  tree: TreeNode[];
  selected?: string;
  onSelect: (path: string) => void;
  className?: string;
}) {
  const [text, setText] = useState('');
  const query = text.trim().toLocaleLowerCase();
  const visible = useMemo(() => filterTree(tree, query), [tree, query]);
  const [collapsed, setCollapsed] = useState(new Set<string>());
  const [hiddenMatches, setHiddenMatches] = useState(new Set<string>());
  const hidden = query ? hiddenMatches : collapsed;

  function search(value: string) {
    setText(value);
    setHiddenMatches(new Set());
  }

  function toggle(path: string) {
    const next = new Set(hidden);
    if (!next.delete(path)) next.add(path);
    if (query) setHiddenMatches(next);
    else setCollapsed(next);
  }

  function branch(nodes: TreeNode[], base: string, depth: number): ReactNode {
    return nodes.map(node => {
      const path = base ? base + '/' + node.name : node.name;
      const folder = 'children' in node;
      const expanded = folder && !hidden.has(path);
      const active = !folder && selected === node.value;
      const Icon = folder ? (expanded ? FolderOpen : Folder) : fileIcon(node.name);
      return (
        <li
          key={folder ? path : node.value}
          role="treeitem"
          aria-expanded={folder ? expanded : undefined}
          aria-selected={active}
        >
          <button
            type="button"
            title={folder ? path : node.value}
            className={cn(
              'flex min-h-8 w-full cursor-pointer items-center gap-1.5 rounded-kb-ribbon pe-2 text-left text-[13px] outline-none hover:bg-kb-hover focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-kb-ring pointer-coarse:min-h-11',
              active ? 'bg-kb-accent-soft font-medium text-kb-accent-fg' : 'text-kb-ink',
            )}
            style={{ paddingInlineStart: 4 + Math.min(depth, 5) * 12 }}
            onClick={() => (folder ? toggle(path) : onSelect(node.value))}
          >
            {folder && (
              <ChevronRight
                aria-hidden
                className={cn(
                  'size-3 shrink-0 text-kb-fg-muted motion-safe:transition-transform',
                  expanded && 'rotate-90',
                )}
              />
            )}
            <Icon
              aria-hidden
              className={cn('size-4 shrink-0', !active && 'text-kb-fg-muted', !folder && 'ms-[18px]')}
            />
            <span className="truncate">{node.name}</span>
          </button>
          {folder && expanded && (
            <ul role="group" className="m-0 list-none p-0">
              {branch(node.children, path, depth + 1)}
            </ul>
          )}
        </li>
      );
    });
  }

  return (
    <div data-slot="file-explorer" className={cn('min-w-0', className)}>
      <div className="relative mb-2">
        <Search
          aria-hidden
          className="pointer-events-none absolute top-1/2 left-2.5 size-3.5 -translate-y-1/2 text-kb-fg-muted"
        />
        <Input
          type="search"
          aria-label="筛选文件"
          placeholder="筛选文件"
          value={text}
          spellCheck={false}
          className="h-8 rounded-kb-ribbon border-0 bg-kb-well pl-8 text-xs"
          onChange={event => search(event.target.value)}
          onKeyDown={event => {
            if (event.key === 'Escape' && (text || isImeComposing(event))) {
              event.stopPropagation();
              if (!isImeComposing(event)) {
                event.preventDefault();
                search('');
              }
            }
          }}
        />
      </div>
      {visible.length ? (
        <ul role="tree" aria-label="文件" className="m-0 list-none p-0" onKeyDown={moveInTree}>
          {branch(visible, '', 0)}
        </ul>
      ) : (
        <div role="status" className="grid justify-items-center gap-2 py-5 text-xs text-kb-fg-muted">
          没有匹配的文件
          <button type="button" className="dm-chip cursor-pointer px-3 py-1.5" onClick={() => search('')}>
            清除筛选
          </button>
        </div>
      )}
    </div>
  );
}
