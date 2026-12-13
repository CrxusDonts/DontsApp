import { cn } from '@dontsapp/ui/kit/cn';
import { useProtectedImage } from '../assets/asset-content';

const SIZE_CLASSES = {
  sm: 'size-6 text-[11px]',
  md: 'size-10 text-[15px]',
  lg: 'size-16 text-[22px]',
} as const;

function ProtectedAvatarImage({ assetId, initial }: { assetId: string; initial: string }) {
  const image = useProtectedImage(assetId);
  if (!image.url) return <>{initial}</>;
  return (
    <img
      src={image.url}
      alt=""
      aria-hidden="true"
      className="size-full object-cover"
      onError={() => image.onError(image.version)}
    />
  );
}

export function AccountAvatar({
  avatarAssetId,
  name,
  size = 'sm',
  className,
}: {
  avatarAssetId?: string | null | undefined;
  name: string;
  size?: 'sm' | 'md' | 'lg' | undefined;
  className?: string | undefined;
}) {
  const initial = (Array.from(name.trim())[0] ?? 'D').toUpperCase();
  return (
    <span
      aria-hidden="true"
      className={cn(
        'grid shrink-0 place-items-center overflow-hidden rounded-full bg-da-well font-semibold text-da-ink',
        SIZE_CLASSES[size],
        className,
      )}
    >
      {avatarAssetId ? <ProtectedAvatarImage assetId={avatarAssetId} initial={initial} /> : initial}
    </span>
  );
}
