import { Button, IconButton } from '@dontsapp/ui/kit/button';
import { cn } from '@dontsapp/ui/kit/cn';
import { Archive, ChevronDown, Folder, Layers, type LucideIcon, Plus, Rss } from 'lucide-react';
import { useState } from 'react';
import type { SubscriptionOverview, SubscriptionSource } from './subscription-api';
import type { SubscriptionScope } from './subscription-location';

export const allSources = { view: 'unread' } as const;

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

function ScopeButton({
  label,
  count,
  selected,
  icon: Icon,
  nested,
  onClick,
}: {
  label: string;
  count?: number | undefined;
  selected: boolean;
  icon: LucideIcon;
  nested?: boolean;
  onClick: () => void;
}) {
  return (
    <Button
      size="md"
      variant="ghost"
      aria-pressed={selected}
      className={cn(
        'w-full min-w-0 justify-start gap-2 rounded-full px-3 text-da-ink-2',
        'pointer-coarse:min-h-11',
        selected && 'bg-da-well font-semibold text-da-ink',
        nested && 'pl-7',
      )}
      onClick={onClick}
    >
      <Icon size={15} aria-hidden="true" className={cn('shrink-0', selected && 'text-da-amber')} />
      <span className="min-w-0 truncate">{label}</span>
      {!!count && (
        <span aria-label={`${count} 篇未读`} className="da-tabular ml-auto text-xs text-da-ink-2">
          {count}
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
}: {
  overview: SubscriptionOverview | undefined;
  scope: SubscriptionScope;
  onSelect: (scope: SubscriptionScope) => void;
  onAdd?: (() => void) | undefined;
}) {
  const [collapsed, setCollapsed] = useState<ReadonlySet<string>>(() => new Set());
  const active = overview?.sources.filter(source => source.active) ?? [];
  const ungrouped = active.filter(source => !source.groupId);
  const archived = overview?.sources.filter(source => !source.active) ?? [];
  const sourceButton = (source: SubscriptionSource, nested = false) => (
    <ScopeButton
      key={source.id}
      label={source.title}
      count={source.unreadCount}
      selected={scope.sourceId === source.id}
      nested={nested}
      icon={Rss}
      onClick={() =>
        onSelect({
          view: scope.view,
          sourceId: source.id,
          ...(source.active ? {} : { archived: true }),
        })
      }
    />
  );
  return (
    <nav aria-label="订阅源" className="grid min-w-0 shrink-0 gap-0.5">
      {onAdd && (
        <div className="flex items-center justify-between px-3">
          <span className="text-xs font-medium text-da-ink-2">订阅源</span>
          <IconButton label="添加订阅" title="添加订阅" icon={<Plus size={16} aria-hidden="true" />} onClick={onAdd} />
        </div>
      )}
      <ScopeButton
        label="全部来源"
        count={unreadInScope(overview, allSources)}
        selected={!scope.sourceId && !scope.groupId && !scope.archived}
        icon={Layers}
        onClick={() => onSelect({ view: scope.view })}
      />
      {overview?.groups.map(group => {
        const expanded = !collapsed.has(group.id);
        const children = active.filter(source => source.groupId === group.id);
        return (
          <div key={group.id}>
            <div className="flex min-w-0 items-center">
              <div className="min-w-0 flex-1">
                <ScopeButton
                  label={group.name}
                  count={unreadInScope(overview, { ...allSources, groupId: group.id })}
                  selected={scope.groupId === group.id && !scope.archived}
                  icon={Folder}
                  onClick={() => onSelect({ view: scope.view, groupId: group.id })}
                />
              </div>
              {children.length > 0 && (
                <IconButton
                  label={`${expanded ? '收起' : '展开'}${group.name}`}
                  aria-expanded={expanded}
                  icon={<ChevronDown className={expanded ? '' : '-rotate-90'} size={14} aria-hidden="true" />}
                  onClick={() =>
                    setCollapsed(previous => {
                      const next = new Set(previous);
                      if (expanded) next.add(group.id);
                      else next.delete(group.id);
                      return next;
                    })
                  }
                />
              )}
            </div>
            {expanded && children.map(source => sourceButton(source, true))}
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
            icon={Archive}
            onClick={() => onSelect({ view: scope.view, archived: true })}
          />
          {scope.archived && archived.map(source => sourceButton(source, true))}
        </>
      )}
    </nav>
  );
}
