import { Button } from '@dontsapp/ui/kit/button';
import { DisclosureBody } from '@dontsapp/ui/kit/disclosure-body';
import { DA_SPRINGS, usePrefersReducedMotion } from '@dontsapp/ui/kit/motion';
import { ArrowUpRight as ArrowSquareOutIcon, ChevronDown as CaretDownIcon } from 'lucide-react';
import { motion } from 'motion/react';
import { useId, useState } from 'react';
import type { ReferencePage } from './document-references';

type OpenDocument = ((documentId: string, blockId?: string) => void | Promise<void>) | undefined;

function ReferenceCard({ page, onOpenDocument }: { page: ReferencePage; onOpenDocument: OpenDocument }) {
  const [expanded, setExpanded] = useState(false);
  const reduced = usePrefersReducedMotion();
  const id = useId();
  const locationRow = (location: ReferencePage['locations'][number], index: number) => (
    <div
      key={`${location.blockId}:${location.targetBlockId ?? ''}`}
      className="border-l-[1.5px] border-da-hairline pl-3"
    >
      <p className="m-0 line-clamp-2 break-words text-xs leading-6 text-da-ink-2">{location.excerpt}</p>
      <Button
        variant="ghost"
        type="button"
        aria-label={`定位引用 ${index + 1}`}
        onClick={() => onOpenDocument?.(location.documentId, location.blockId)}
        className="min-h-8 px-0 text-xs text-da-accent-fg"
      >
        定位原文
      </Button>
    </div>
  );
  return (
    <li className="min-w-0 rounded-da-ribbon border-b-[0.5px] border-da-hairline py-2 last:border-b-0 hover:bg-da-well/60">
      <Button
        variant="ghost"
        type="button"
        aria-label={page.title}
        onClick={() => onOpenDocument?.(page.documentId)}
        className="h-auto min-h-8 w-full justify-between gap-3 rounded-da-ribbon px-2.5 py-1 text-left text-[13px] font-medium hover:bg-da-well"
      >
        <span className="min-w-0 truncate" title={page.title}>
          {page.title}
        </span>
        <ArrowSquareOutIcon aria-hidden="true" size={15} className="shrink-0 text-da-fg-muted" />
      </Button>
      {page.locations.length > 1 && (
        <Button
          variant="ghost"
          type="button"
          className="min-h-8 gap-2 px-2 text-xs text-da-fg-muted"
          aria-label={`${expanded ? '收起' : '展开'} ${page.locations.length} 处引用`}
          aria-expanded={expanded}
          aria-controls={id}
          onClick={() => setExpanded(value => !value)}
        >
          <span>{page.locations.length} 处引用</span>
          <motion.span
            aria-hidden="true"
            animate={{ rotate: expanded ? 180 : 0 }}
            initial={false}
            transition={reduced ? { duration: 0 } : DA_SPRINGS.snappy}
            className="inline-flex items-center"
          >
            <CaretDownIcon size={12} />
          </motion.span>
        </Button>
      )}
      <div className="px-2">
        {page.locations[0] && locationRow(page.locations[0], 0)}
        {page.locations.length > 1 && (
          <DisclosureBody open={expanded} id={id}>
            <div className="grid gap-2 pt-2">
              {page.locations.slice(1).map((location, index) => locationRow(location, index + 1))}
            </div>
          </DisclosureBody>
        )}
      </div>
    </li>
  );
}

export function ReferenceList({
  pages,
  label,
  onOpenDocument,
}: {
  pages: readonly ReferencePage[];
  label: string;
  onOpenDocument?: OpenDocument;
}) {
  return (
    <div>
      <p className="my-2 text-xs text-da-fg-muted">
        {label === '引用' ? '本页引用了' : '这些页面引用了本页'} {pages.length} 个页面
      </p>
      <ul aria-label={label} className="m-0 list-none p-0">
        {pages.map(page => (
          <ReferenceCard key={page.documentId} page={page} onOpenDocument={onOpenDocument} />
        ))}
      </ul>
    </div>
  );
}
