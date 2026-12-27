import { Button, IconButton } from '@dontsapp/ui/kit/button';
import { cn } from '@dontsapp/ui/kit/cn';
import { DisclosureBody } from '@dontsapp/ui/kit/disclosure-body';
import {
  DropdownMenu,
  DropdownMenuContent,
  DropdownMenuItem,
  DropdownMenuSeparator,
  DropdownMenuTrigger,
} from '@dontsapp/ui/kit/dropdown-menu';
import { DA_SPRINGS, usePrefersReducedMotion } from '@dontsapp/ui/kit/motion';
import { Tooltip } from '@dontsapp/ui/kit/tooltip';
import {
  AlertCircle,
  Archive,
  ChevronDown,
  CircleCheck,
  Ellipsis,
  Folder,
  FolderPlus,
  Layers,
  type LucideIcon,
  Pencil,
  Plus,
  RefreshCw,
  RotateCcw,
  Rss,
  Settings2,
  Trash2,
} from 'lucide-react';
import { LayoutGroup, motion } from 'motion/react';
import { type ReactNode, useId, useState } from 'react';
import type { SubscriptionGroup, SubscriptionOverview, SubscriptionSource } from './subscription-api';
import type { SubscriptionScope } from './subscription-location';

export const allSources = { view: 'unread' } as const;
const COLLAPSED_KEY = 'dontsapp:subscription-collapsed-groups';

function readCollapsedGroups(): ReadonlySet<string> {
  try {
    const raw = globalThis.localStorage?.getItem(COLLAPSED_KEY);
    if (!raw) return new Set();
    const parsed = JSON.parse(raw);
    return Array.isArray(parsed)
      ? new Set(parsed.filter((item): item is string => typeof item === 'string'))
      : new Set();
  } catch {
    return new Set();
  }
}

function saveCollapsedGroups(next: ReadonlySet<string>) {
  try {
    globalThis.localStorage?.setItem(COLLAPSED_KEY, JSON.stringify([...next]));
  } catch {
    /* Optional local persistence. */
  }
}

export function subscriptionScopeTitle(overview: SubscriptionOverview | undefined, scope: SubscriptionScope): string {
  const source = overview?.sources.find(item => item.id === scope.sourceId);
  const group = overview?.groups.find(item => item.id === scope.groupId);
  return source?.title ?? group?.name ?? (scope.archived ? '已退订' : '全部来源');
}

export function unreadInScope(overview: SubscriptionOverview | undefined, scope: SubscriptionScope) {
  return overview?.sources
    .filter(
      source =>
        source.active === !scope.archived &&
        (!scope.sourceId || source.id === scope.sourceId) &&
        (!scope.groupId || source.groupId === scope.groupId),
    )
    .reduce((total, source) => total + source.unreadCount, 0);
}

export interface SidebarQuickActions {
  onManage?: (() => void) | undefined;
  onCreateGroup?: (() => void) | undefined;
  onRenameGroup?: ((group: SubscriptionGroup) => void) | undefined;
  onDeleteGroup?: ((group: SubscriptionGroup) => void) | undefined;
  onAddToGroup?: ((groupId: string) => void) | undefined;
  onMarkScopeRead?: ((scope: SubscriptionScope) => void) | undefined;
  onRefreshSource?: ((sourceId: string) => void) | undefined;
  onRenameSource?: ((source: SubscriptionSource) => void) | undefined;
  onToggleSourceActive?: ((source: SubscriptionSource) => void) | undefined;
  onDeleteSource?: ((source: SubscriptionSource) => void) | undefined;
}

function ScopeButton({
  label,
  count,
  selected,
  reduced,
  icon: Icon,
  nested,
  status,
  onClick,
}: {
  label: string;
  count?: number | undefined;
  selected: boolean;
  reduced: boolean;
  icon: LucideIcon;
  nested?: boolean;
  status?: ReactNode;
  onClick: () => void;
}) {
  return (
    <Button
      size="md"
      variant="ghost"
      aria-pressed={selected}
      className={cn(
        'relative w-full min-w-0 justify-start gap-2 rounded-da-ribbon px-3 text-da-ink-2',
        'pointer-coarse:min-h-11',
        selected && 'bg-transparent font-semibold text-da-ink hover:bg-transparent',
        nested && 'pl-7',
      )}
      onClick={onClick}
    >
      {selected ? (
        <motion.span
          aria-hidden="true"
          data-slot="subscription-scope-pill"
          layoutId="subscription-scope-pill"
          transition={reduced ? { duration: 0 } : DA_SPRINGS.snappy}
          className="pointer-events-none absolute inset-0 z-0 rounded-da-ribbon bg-da-accent-soft"
        />
      ) : null}
      <Icon size={15} aria-hidden="true" className={cn('relative z-1 shrink-0', selected && 'text-da-accent-fg')} />
      <span className="relative z-1 min-w-0 truncate">{label}</span>
      {(status || (count !== undefined && count > 0)) && (
        <span className="relative z-1 ml-auto flex shrink-0 items-center gap-1.5">
          {status}
          {count !== undefined && count > 0 && (
            <span aria-label={`${count} 篇未读`} className="da-tabular text-xs text-da-ink-2">
              {count}
            </span>
          )}
        </span>
      )}
    </Button>
  );
}

export function SubscriptionSources({
  overview,
  scope,
  onSelect,
  onAdd,
  actions,
}: {
  overview: SubscriptionOverview | undefined;
  scope: SubscriptionScope;
  onSelect: (scope: SubscriptionScope) => void;
  onAdd?: (() => void) | undefined;
  actions?: SidebarQuickActions | undefined;
}) {
  const [collapsed, setCollapsed] = useState<ReadonlySet<string>>(readCollapsedGroups);
  const reduced = usePrefersReducedMotion();
  const groupId = useId();
  const active = overview?.sources.filter(source => source.active) ?? [];
  const ungrouped = active.filter(source => !source.groupId);
  const archived = overview?.sources.filter(source => !source.active) ?? [];

  const sourceStatus = (source: SubscriptionSource) => {
    if (!source.active) return undefined;
    if (source.refreshing) {
      return (
        <Tooltip content="正在检查更新">
          <span className="inline-flex text-da-ink-2" aria-label="正在检查更新">
            <RefreshCw size={13} className="motion-safe:animate-spin" aria-hidden="true" />
          </span>
        </Tooltip>
      );
    }
    if (source.lastError) {
      return (
        <Tooltip content={source.lastError}>
          <span className="inline-flex text-da-danger" aria-label={`更新失败：${source.lastError}`}>
            <AlertCircle size={13} aria-hidden="true" />
          </span>
        </Tooltip>
      );
    }
    return undefined;
  };

  const hasSourceMenu = Boolean(
    actions?.onRefreshSource ||
      actions?.onRenameSource ||
      actions?.onToggleSourceActive ||
      actions?.onDeleteSource ||
      actions?.onMarkScopeRead,
  );

  const sourceButton = (source: SubscriptionSource, nested = false) => (
    <div key={source.id} className="group/row flex min-w-0 items-center">
      <div className="min-w-0 flex-1">
        <ScopeButton
          label={source.title}
          count={source.active ? source.unreadCount : undefined}
          selected={scope.sourceId === source.id}
          reduced={reduced}
          nested={nested}
          icon={Rss}
          status={sourceStatus(source)}
          onClick={() =>
            onSelect({
              view: scope.view,
              sourceId: source.id,
              ...(source.active ? {} : { archived: true }),
            })
          }
        />
      </div>
      {hasSourceMenu && (
        <DropdownMenu>
          <DropdownMenuTrigger asChild>
            <IconButton
              size="sm"
              label={`操作 ${source.title}`}
              className="opacity-0 transition-opacity group-hover/row:opacity-100 focus-visible:opacity-100 aria-expanded:opacity-100"
              icon={<Ellipsis size={13} aria-hidden="true" />}
            />
          </DropdownMenuTrigger>
          <DropdownMenuContent align="end">
            {source.active && actions?.onRefreshSource && (
              <DropdownMenuItem onSelect={() => actions.onRefreshSource?.(source.id)}>
                <RefreshCw aria-hidden="true" />
                检查更新
              </DropdownMenuItem>
            )}
            {source.active && source.unreadCount > 0 && actions?.onMarkScopeRead && (
              <DropdownMenuItem onSelect={() => actions.onMarkScopeRead?.({ view: 'unread', sourceId: source.id })}>
                <CircleCheck aria-hidden="true" />
                全部标为已读
              </DropdownMenuItem>
            )}
            {actions?.onRenameSource && (
              <DropdownMenuItem onSelect={() => actions.onRenameSource?.(source)}>
                <Pencil aria-hidden="true" />
                重命名
              </DropdownMenuItem>
            )}
            {actions?.onToggleSourceActive && (
              <DropdownMenuItem onSelect={() => actions.onToggleSourceActive?.(source)}>
                {source.active ? <Archive aria-hidden="true" /> : <RotateCcw aria-hidden="true" />}
                {source.active ? '取消订阅' : '重新订阅'}
              </DropdownMenuItem>
            )}
            {!source.active && actions?.onDeleteSource && (
              <>
                <DropdownMenuSeparator />
                <DropdownMenuItem onSelect={() => actions.onDeleteSource?.(source)}>
                  <Trash2 aria-hidden="true" />
                  彻底删除
                </DropdownMenuItem>
              </>
            )}
          </DropdownMenuContent>
        </DropdownMenu>
      )}
    </div>
  );

  return (
    <LayoutGroup id={groupId}>
      <nav aria-label="订阅源" className="grid min-w-0 shrink-0 gap-0.5">
        {(onAdd || actions?.onManage || actions?.onCreateGroup) && (
          <div className="flex items-center justify-between gap-1 px-3 pb-0.5">
            <span className="text-xs font-medium text-da-ink-2">订阅源</span>
            <div className="flex items-center gap-0.5">
              {actions?.onCreateGroup && (
                <Tooltip content="新建分组">
                  <IconButton
                    size="sm"
                    label="新建分组"
                    icon={<FolderPlus size={14} aria-hidden="true" />}
                    onClick={actions.onCreateGroup}
                  />
                </Tooltip>
              )}
              {actions?.onManage && (
                <Tooltip content="管理与导入">
                  <IconButton
                    size="sm"
                    label="管理与导入"
                    icon={<Settings2 size={14} aria-hidden="true" />}
                    onClick={actions.onManage}
                  />
                </Tooltip>
              )}
              {onAdd && (
                <Tooltip content="添加订阅">
                  <IconButton label="添加订阅" icon={<Plus size={16} aria-hidden="true" />} onClick={onAdd} />
                </Tooltip>
              )}
            </div>
          </div>
        )}
        <ScopeButton
          label="全部来源"
          count={unreadInScope(overview, allSources)}
          selected={!scope.sourceId && !scope.groupId && !scope.archived}
          reduced={reduced}
          icon={Layers}
          onClick={() => onSelect({ view: scope.view })}
        />
        {overview?.groups.map(group => {
          const expanded = !collapsed.has(group.id);
          const children = active.filter(source => source.groupId === group.id);
          const groupUnread = unreadInScope(overview, { ...allSources, groupId: group.id });
          return (
            <div key={group.id}>
              <div className="group/row flex min-w-0 items-center">
                <div className="min-w-0 flex-1">
                  <ScopeButton
                    label={group.name}
                    count={groupUnread}
                    selected={scope.groupId === group.id && !scope.archived}
                    reduced={reduced}
                    icon={Folder}
                    onClick={() => onSelect({ view: scope.view, groupId: group.id })}
                  />
                </div>
                {(actions?.onAddToGroup || actions?.onRenameGroup || actions?.onDeleteGroup) && (
                  <DropdownMenu>
                    <DropdownMenuTrigger asChild>
                      <IconButton
                        size="sm"
                        label={`操作分组 ${group.name}`}
                        className="opacity-0 transition-opacity group-hover/row:opacity-100 focus-visible:opacity-100 aria-expanded:opacity-100"
                        icon={<Ellipsis size={13} aria-hidden="true" />}
                      />
                    </DropdownMenuTrigger>
                    <DropdownMenuContent align="end">
                      {actions?.onAddToGroup && (
                        <DropdownMenuItem onSelect={() => actions.onAddToGroup?.(group.id)}>
                          <Plus aria-hidden="true" />
                          添加订阅到此分组
                        </DropdownMenuItem>
                      )}
                      {groupUnread !== undefined && groupUnread > 0 && actions?.onMarkScopeRead && (
                        <DropdownMenuItem
                          onSelect={() => actions.onMarkScopeRead?.({ view: 'unread', groupId: group.id })}
                        >
                          <CircleCheck aria-hidden="true" />
                          全部标为已读
                        </DropdownMenuItem>
                      )}
                      {actions?.onRenameGroup && (
                        <DropdownMenuItem onSelect={() => actions.onRenameGroup?.(group)}>
                          <Pencil aria-hidden="true" />
                          重命名分组
                        </DropdownMenuItem>
                      )}
                      {actions?.onDeleteGroup && (
                        <>
                          <DropdownMenuSeparator />
                          <DropdownMenuItem onSelect={() => actions.onDeleteGroup?.(group)}>
                            <Trash2 aria-hidden="true" />
                            删除分组
                          </DropdownMenuItem>
                        </>
                      )}
                    </DropdownMenuContent>
                  </DropdownMenu>
                )}
                {children.length > 0 && (
                  <IconButton
                    label={`${expanded ? '收起' : '展开'}${group.name}`}
                    aria-expanded={expanded}
                    icon={
                      <motion.span
                        aria-hidden="true"
                        animate={{ rotate: expanded ? 0 : -90 }}
                        initial={false}
                        transition={reduced ? { duration: 0 } : DA_SPRINGS.snappy}
                        className="inline-flex items-center justify-center"
                      >
                        <ChevronDown size={14} aria-hidden="true" />
                      </motion.span>
                    }
                    onClick={() =>
                      setCollapsed(previous => {
                        const next = new Set(previous);
                        if (expanded) next.add(group.id);
                        else next.delete(group.id);
                        saveCollapsedGroups(next);
                        return next;
                      })
                    }
                  />
                )}
              </div>
              {children.length > 0 && (
                <DisclosureBody open={expanded}>
                  <div className="grid gap-0.5">{children.map(source => sourceButton(source, true))}</div>
                </DisclosureBody>
              )}
            </div>
          );
        })}
        {ungrouped.length > 0 && overview?.groups.length ? (
          <div className="px-3 pt-2 pb-1 text-xs text-da-ink-2">未分组</div>
        ) : null}
        {ungrouped.map(source => sourceButton(source))}
        {archived.length > 0 && (
          <>
            <ScopeButton
              label="已退订"
              selected={Boolean(scope.archived && !scope.sourceId)}
              reduced={reduced}
              icon={Archive}
              onClick={() => onSelect({ view: scope.view, archived: true })}
            />
            <DisclosureBody open={Boolean(scope.archived)}>
              <div className="grid gap-0.5">{archived.map(source => sourceButton(source, true))}</div>
            </DisclosureBody>
          </>
        )}
      </nav>
    </LayoutGroup>
  );
}
