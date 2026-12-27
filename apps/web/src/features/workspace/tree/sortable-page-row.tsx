import { useSortable } from '@dnd-kit/sortable';
import { CSS } from '@dnd-kit/utilities';
import { DA_DURATIONS, DA_SPRINGS, usePrefersReducedMotion } from '@dontsapp/ui/kit/motion';
import type { ItemInstance } from '@headless-tree/core';
import { ChevronRight, Ellipsis, Folder, FolderOpen, GripVertical } from 'lucide-react';
import { type MotionStyle, motion, useIsPresent } from 'motion/react';
import { useRef } from 'react';
import type { DocumentTreeItem } from '../../documents/document-contract';
import { isUnnamedDocument } from '../../navigation/document-display-title';
import { PageNameButton } from '../navigation/page-name-button';
import type { DocumentTreeNode } from './document-tree';
import { pageLabel } from './optimistic-tree';

export function SortablePageRow({
  item,
  path,
  treeItem,
  dropTarget,
  hasChildren,
  collapsed,
  currentDocumentId,
  onOpenDocument,
  onPrefetchDocument,
  onToggle,
  onOpenMenu,
}: {
  item: DocumentTreeNode;
  path: string;
  treeItem: ItemInstance<DocumentTreeItem>;
  dropTarget?: 'inside' | 'before' | undefined;
  hasChildren: boolean;
  collapsed: boolean;
  currentDocumentId?: string | undefined;
  onOpenDocument?: ((documentId: string) => void | Promise<void>) | undefined;
  onPrefetchDocument?: ((documentId: string) => void) | undefined;
  onToggle: () => void;
  onOpenMenu: (item: DocumentTreeNode, anchor: HTMLElement, x: number, y: number) => void;
}) {
  const { attributes, listeners, setNodeRef, setActivatorNodeRef, transform, transition, isDragging } = useSortable({
    id: item.id,
  });
  const isPresent = useIsPresent();
  const reduced = usePrefersReducedMotion();
  const treePropsRef = useRef<Record<string, unknown> | null>(null);
  if (isPresent || treePropsRef.current === null) {
    treePropsRef.current = treeItem.getProps() as Record<string, unknown>;
  }
  const title = pageLabel(item);
  // Horizontal intent changes hierarchy, not scroll width: translating the row
  // sideways lets auto-scroll add a second horizontal delta near the edge.
  return (
    <motion.li
      {...treePropsRef.current}
      ref={element => {
        setNodeRef(element);
        setActivatorNodeRef(element);
        if (isPresent || element === null) treeItem.registerElement(element);
      }}
      layout={reduced || isDragging ? false : 'position'}
      initial={reduced ? false : { opacity: 0, y: -4 }}
      animate={{ opacity: 1, y: 0 }}
      exit={
        reduced
          ? { opacity: 0, transition: { duration: 0 } }
          : { opacity: 0, height: 0, transition: { duration: DA_DURATIONS.fast, ease: 'easeOut' } }
      }
      transition={reduced ? { duration: 0 } : { layout: DA_SPRINGS.fluid, opacity: { duration: DA_DURATIONS.fast } }}
      aria-selected={item.id === currentDocumentId}
      aria-hidden={!isPresent || undefined}
      inert={!isPresent}
      aria-describedby={attributes['aria-describedby']}
      data-dragging={isDragging}
      onPointerDown={event => listeners?.onPointerDown?.(event)}
      onDragStartCapture={event => {
        const payload = JSON.stringify({ id: item.id, title });
        event.dataTransfer?.setData('application/x-dontsapp-document', payload);
        event.dataTransfer?.setData('text/plain', title);
        if (event.dataTransfer) event.dataTransfer.effectAllowed = 'copyMove';
      }}
      onClick={() => treeItem.setFocused()}
      onFocus={() => treeItem.setFocused()}
      onContextMenu={event => {
        event.preventDefault();
        event.stopPropagation();
        onOpenMenu(item, event.currentTarget, event.clientX, event.clientY);
      }}
      onKeyDown={event => {
        if (event.target !== event.currentTarget || event.nativeEvent.isComposing) return;
        listeners?.onKeyDown?.(event);
        if (event.defaultPrevented) return;
        if (event.key === 'ContextMenu' || (event.shiftKey && event.key === 'F10')) {
          event.preventDefault();
          const bounds = event.currentTarget.getBoundingClientRect();
          onOpenMenu(item, event.currentTarget, bounds.left + 24, bounds.top + bounds.height);
          return;
        }
        if (event.key === 'Enter') {
          event.preventDefault();
          treeItem.primaryAction();
        }
      }}
      data-page-id={item.id}
      data-folder={hasChildren}
      data-drop-target={dropTarget}
      className={`sortable-page-row group relative my-px min-w-0 rounded-da-ribbon! border-0! bg-transparent! text-da-ink-2! hover:bg-da-hover! hover:text-da-ink! aria-selected:bg-da-well! aria-selected:font-semibold aria-selected:text-da-ink! transition-colors duration-(--da-dur-fast) focus-visible:outline-2 focus-visible:outline-da-accent focus-visible:outline-offset-[-2px] [&.is-dragging]:relative [&.is-dragging]:z-4 [&.is-dragging]:opacity-70 data-[drop-target=inside]:bg-da-well!${isUnnamedDocument(item.title) ? ' [&_.page-link]:italic' : ''}${isDragging ? ' is-dragging' : ''}${item.id === currentDocumentId ? ' is-current' : ''}${!isPresent ? ' overflow-hidden' : ''}`}
      style={
        {
          transform: CSS.Transform.toString(transform === null ? null : { ...transform, x: 0 }),
          transition,
          '--page-depth': item.depth,
        } as MotionStyle
      }
    >
      {dropTarget && (
        <span
          aria-hidden="true"
          className={`pointer-events-none absolute inset-x-0 h-0.5 bg-da-accent-fg ${dropTarget === 'before' ? 'top-0' : 'bottom-0'}`}
        />
      )}
      <div className="sortable-page-row-content flex min-h-8 w-full min-w-0 items-center pointer-coarse:min-h-11">
        <div
          className="flex min-w-0 flex-1 items-center overflow-hidden"
          style={{ paddingInlineStart: Math.min(item.depth, 4) * 14 + Math.max(0, item.depth - 4) * 4 }}
        >
          {hasChildren ? (
            <button
              type="button"
              className="page-collapse-button inline-grid h-8 w-[18px] shrink-0 cursor-pointer place-items-center rounded-da-ribbon border-0 bg-transparent p-0 text-da-fg-muted hover:bg-da-hover hover:text-da-fg focus-visible:ring-[3px] focus-visible:ring-da-ring pointer-coarse:min-h-11 pointer-coarse:min-w-6"
              aria-label={`${collapsed ? '展开' : '折叠'}页面：${title}`}
              aria-expanded={!collapsed}
              onClick={onToggle}
            >
              <motion.span
                aria-hidden="true"
                animate={{ rotate: collapsed ? 0 : 90 }}
                initial={false}
                transition={reduced ? { duration: 0 } : DA_SPRINGS.snappy}
                className="inline-flex items-center justify-center"
              >
                <ChevronRight size={12} />
              </motion.span>
            </button>
          ) : (
            <span className="w-[18px] shrink-0 pointer-coarse:min-w-6" aria-hidden="true" />
          )}
          {hasChildren ? (
            collapsed ? (
              <Folder
                className={
                  item.id === currentDocumentId ? 'mr-1 shrink-0 text-da-accent-fg' : 'mr-1 shrink-0 text-da-ink-2'
                }
                aria-hidden="true"
                size={15}
              />
            ) : (
              <FolderOpen
                className={
                  item.id === currentDocumentId ? 'mr-1 shrink-0 text-da-accent-fg' : 'mr-1 shrink-0 text-da-ink-2'
                }
                aria-hidden="true"
                size={15}
              />
            )
          ) : null}
          <PageNameButton
            title={title}
            path={path}
            showIcon={!hasChildren}
            depth={item.depth}
            current={item.id === currentDocumentId}
            onPrefetch={
              onPrefetchDocument && item.id !== currentDocumentId ? () => onPrefetchDocument(item.id) : undefined
            }
            onOpen={() => {
              void onOpenDocument?.(item.id);
            }}
          />
        </div>
        <span className="page-row-actions ml-auto flex shrink-0 items-center self-stretch pr-2 pointer-coarse:pr-0">
          <span
            draggable
            aria-hidden="true"
            title="拖拽到 Agent 输入框引用此页面"
            className="page-drag-reference inline-grid h-8 w-4 shrink-0 cursor-grab place-items-center rounded-da-ribbon text-da-fg-faint opacity-0 transition-opacity duration-(--da-dur-fast) group-hover:opacity-75 hover:opacity-100 hover:bg-da-hover active:cursor-grabbing"
          >
            <GripVertical size={12} aria-hidden="true" />
          </span>
          <button
            type="button"
            className="page-more-actions inline-grid h-8 w-6 shrink-0 cursor-pointer place-items-center rounded-da-ribbon border-0 bg-transparent p-0 text-da-fg-muted opacity-0 transition-opacity duration-(--da-dur-fast) group-hover:opacity-100 group-focus-within:opacity-100 group-aria-selected:opacity-100 hover:bg-da-hover hover:text-da-fg focus-visible:ring-[3px] focus-visible:ring-da-ring [@media(hover:none)]:opacity-100 pointer-coarse:size-11 pointer-coarse:opacity-100"
            aria-label={`页面操作：${title}`}
            aria-haspopup="menu"
            onClick={event => {
              event.stopPropagation();
              const bounds = event.currentTarget.getBoundingClientRect();
              onOpenMenu(item, event.currentTarget, bounds.right, bounds.bottom);
            }}
          >
            <Ellipsis aria-hidden="true" size={17} />
          </button>
        </span>
      </div>
    </motion.li>
  );
}
