import { Button, IconButton } from '@dontsapp/ui/kit/button';
import { Star } from 'lucide-react';
import { useDocumentDisplayTitle } from './document-display-title';
import { type NavigationApi, useDocumentNavigation } from './use-document-navigation';

export function FavoritePages({
  onOpenDocument,
  onPrefetchDocument,
  currentDocumentId,
  workspaceId,
}: {
  workspaceId: string;
  onOpenDocument?: ((id: string) => void | Promise<void>) | undefined;
  onPrefetchDocument?: ((id: string) => void) | undefined;
  currentDocumentId?: string | undefined;
}) {
  const displayTitle = useDocumentDisplayTitle();
  const navigation = useDocumentNavigation(workspaceId);
  if (!navigation.error && navigation.favorites.length === 0) return null;
  return (
    <section className="favorite-pages min-h-0 shrink py-0.5 text-da-fg" aria-label="收藏页面">
      <h2 className="m-0 flex h-7 items-center px-2.5 text-[12px] font-semibold text-da-ink-2">星标置顶</h2>
      {navigation.error ? (
        <p className="my-1 text-xs leading-relaxed text-da-fg-muted" role="alert">
          收藏暂时无法加载 ·
          <Button
            variant="ghost"
            size="sm"
            className="ml-2 border-0 bg-transparent text-da-primary underline cursor-pointer"
            type="button"
            onClick={navigation.retry}
          >
            重试
          </Button>
        </p>
      ) : null}
      <ul className="m-0 grid list-none gap-0.5 p-0">
        {navigation.favorites.map(item => {
          const isCurrent = currentDocumentId === item.documentId;
          return (
            <li key={item.documentId}>
              <Button
                variant="ghost"
                size="sm"
                className="relative h-8 w-full justify-start gap-2 rounded-full bg-transparent px-3 text-left text-[13px] font-normal text-da-ink-2 hover:bg-da-hover hover:text-da-ink aria-[current=page]:bg-da-well aria-[current=page]:font-semibold aria-[current=page]:text-da-ink"
                type="button"
                aria-current={isCurrent ? 'page' : undefined}
                onMouseEnter={() => {
                  if (!isCurrent) onPrefetchDocument?.(item.documentId);
                }}
                onPointerDown={() => {
                  if (!isCurrent) onPrefetchDocument?.(item.documentId);
                }}
                onFocus={() => {
                  if (!isCurrent) onPrefetchDocument?.(item.documentId);
                }}
                onClick={() => void onOpenDocument?.(item.documentId)}
                title={displayTitle(item.documentId, item.title, item.previewText ?? '', workspaceId)}
              >
                <Star
                  size={15}
                  className={isCurrent ? 'shrink-0 text-da-amber' : 'shrink-0 text-da-ink-2'}
                  aria-hidden="true"
                />
                <span className="truncate">
                  {displayTitle(item.documentId, item.title, item.previewText ?? '', workspaceId)}
                </span>
              </Button>
            </li>
          );
        })}
      </ul>
    </section>
  );
}
export function FavoriteButton({
  documentId,
  workspaceId,
  disabled = false,
  api,
}: {
  api?: NavigationApi | undefined;
  documentId: string;
  workspaceId: string;
  disabled?: boolean;
}) {
  const navigation = useDocumentNavigation(workspaceId, true, api);
  const favorite = navigation.favorites.some(item => item.documentId === documentId);
  return (
    <div className="favorite-action relative flex shrink-0">
      <IconButton
        variant="glass"
        size="lg"
        className="icon-button size-9 max-md:size-11 p-0 aria-pressed:text-da-amber pointer-coarse:size-11"
        type="button"
        label={favorite ? '取消收藏页面' : '收藏页面'}
        icon={
          <Star
            size={18}
            fill={favorite ? 'currentColor' : 'none'}
            className={
              favorite
                ? 'transition-transform duration-150 ease-(--da-ease-out) motion-safe:scale-110 motion-reduce:transition-none'
                : 'transition-transform duration-150 ease-(--da-ease-out) motion-reduce:transition-none'
            }
            aria-hidden="true"
          />
        }
        aria-pressed={favorite}
        title={favorite ? '取消收藏' : '收藏页面'}
        disabled={disabled || navigation.isLoading || navigation.error !== null || navigation.favoritePending}
        onClick={() => navigation.favorite({ documentId, favorite: !favorite })}
      />
      {navigation.favoriteError && navigation.favoriteErrorDocumentId === documentId ? (
        <span
          className="da-glass-chrome [--da-elevation:var(--da-shadow-overlay)] absolute top-full right-0 z-2 mt-1.5 w-max max-w-60 rounded-da-panel border-da-danger/40 p-3 font-da-ui text-xs text-da-danger motion-safe:animate-[da-overlay-in_var(--da-dur-overlay)_var(--da-ease-out)]"
          role="alert"
        >
          收藏未能更新。
          <Button
            variant="ghost"
            size="sm"
            className="ml-2 border-0 bg-transparent text-da-primary underline cursor-pointer"
            type="button"
            disabled={navigation.favoritePending}
            onClick={navigation.retryFavorite}
          >
            重试
          </Button>
        </span>
      ) : null}
    </div>
  );
}
