import { Badge } from '@dontsapp/ui/kit/badge';
import { CircleUser, ExternalLink } from 'lucide-react';
import type { BlogSiteDraft } from './blog-api';
import { BlogAvatar } from './blog-site-fields';

export function BlogSitePreviewCard({
  draft,
  origin,
  about,
}: {
  draft: BlogSiteDraft;
  origin: string | null;
  about: string;
}) {
  const sitePath = `/blog/${draft.siteKey.trim() || 'your-site'}`;
  const validLinks = draft.links.filter(item => item.label.trim() || item.url.trim());
  const aboutPreview = about
    .split('\n')
    .map(line => line.trim())
    .filter(Boolean)
    .slice(0, 2)
    .join(' ');
  const hostDisplay = origin ? origin.replace(/^https?:\/\//, '') : 'your-domain';

  return (
    <aside aria-label="首页资料示意" className="da-reading-sheet sticky top-5 overflow-hidden rounded-da-hero-panel">
      <div className="flex items-center gap-2 border-0 border-b-[0.5px] border-solid border-da-hairline bg-da-well/50 px-4 py-2.5">
        <span className="flex shrink-0 items-center gap-1" aria-hidden="true">
          <span className="size-2 rounded-full bg-da-ink-3/40" />
          <span className="size-2 rounded-full bg-da-ink-3/40" />
          <span className="size-2 rounded-full bg-da-ink-3/40" />
        </span>
        <span className="min-w-0 flex-1 truncate rounded-da-ribbon border-0 bg-da-canvas/85 px-2.5 py-0.5 font-da-mono text-[11px] text-da-ink-2">
          {hostDisplay}
          {sitePath}
        </span>
      </div>
      <div className="grid gap-3.5 p-4.5">
        <div className="flex items-start gap-3">
          <div className="flex size-12 shrink-0 items-center justify-center overflow-hidden rounded-full border-0 bg-da-well text-da-ink-3">
            {draft.avatarAssetId ? (
              <BlogAvatar assetId={draft.avatarAssetId} iconSize={24} />
            ) : (
              <CircleUser size={24} aria-hidden="true" />
            )}
          </div>
          <div className="min-w-0 flex-1">
            <div className="flex flex-wrap items-center gap-1.5">
              <p className="m-0 break-words font-da-ui text-[16px] font-semibold text-da-ink">
                {draft.name.trim() || '我的博客'}
              </p>
              {draft.role.trim() && <Badge tone="neutral">{draft.role.trim()}</Badge>}
            </div>
            <p className="mt-1 mb-0 break-words text-[12.5px] leading-relaxed text-da-ink-2">
              {draft.tagline.trim() || '在这里写下一句话站点介绍'}
            </p>
          </div>
        </div>
        {(draft.introduction.trim() || aboutPreview) && (
          <div className="rounded-da-tile border-0 bg-da-well/50 p-3.5">
            {draft.introduction.trim() && (
              <p className="m-0 break-words text-[12px] leading-relaxed text-da-ink">{draft.introduction.trim()}</p>
            )}
            {aboutPreview && (
              <p className="mt-2 mb-0 line-clamp-2 break-words border-0 border-t-[0.5px] border-solid border-da-hairline pt-2 text-[11.5px] leading-relaxed text-da-ink-2">
                {aboutPreview}
              </p>
            )}
          </div>
        )}
        {validLinks.length > 0 && (
          <div className="flex flex-wrap gap-1.5">
            {validLinks.slice(0, 6).map((item, index) => (
              <span
                key={`${item.label}-${index}`}
                className="inline-flex items-center gap-1 rounded-da-ribbon border-0 bg-da-well px-2.5 py-0.5 text-[11px] text-da-ink-2"
              >
                <ExternalLink size={10} aria-hidden="true" />
                <span>{item.label.trim() || item.url.trim()}</span>
              </span>
            ))}
          </div>
        )}
      </div>
      <div className="border-0 border-t-[0.5px] border-solid border-da-hairline bg-da-well/35 px-4 py-2.5 text-[11px] text-da-ink-3">
        首页资料示意 · 公开效果以第 3 步预览为准
      </div>
    </aside>
  );
}
