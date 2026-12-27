import { cn } from './cn';

/** Keep the extension readable when nearby attachments share a long prefix. */
export function FileName({
  name,
  className,
  title = name,
}: {
  name: string;
  className?: string;
  title?: string | null;
}) {
  const dot = name.lastIndexOf('.');
  if (dot <= name.lastIndexOf('/') + 1 || dot === name.length - 1 || name.length - dot > 11) {
    return (
      <span className={cn('min-w-0 truncate', className)} title={title ?? undefined}>
        {name}
      </span>
    );
  }
  return (
    <span
      className={cn('inline-flex min-w-0 max-w-full overflow-hidden whitespace-nowrap', className)}
      title={title ?? undefined}
    >
      <span className="min-w-0 truncate">{name.slice(0, dot)}</span>
      <span data-file-extension="" className="shrink-0">
        {name.slice(dot)}
      </span>
    </span>
  );
}
