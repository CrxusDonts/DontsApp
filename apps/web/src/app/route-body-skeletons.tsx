import { cn } from '@dontsapp/ui/kit/cn';
import { Skeleton } from '@dontsapp/ui/kit/skeleton';
import { LoadingPlaceholder } from '../ui/loading-placeholder';

export function HomeBodySkeleton() {
  return (
    <div className="mx-auto box-border grid w-full max-w-[1024px] gap-6 px-5 pt-5 pb-14 sm:px-6">
      <div className="space-y-2.5">
        <Skeleton className="h-4 w-28 rounded-full bg-da-well" />
        <Skeleton className="h-16 w-36 rounded-da-tile bg-da-well" />
        <Skeleton className="h-5 w-52 rounded-full bg-da-well" />
      </div>
      <div className="da-glass-clear rounded-da-hero-panel p-6">
        <Skeleton className="h-24 w-full rounded-da-tile bg-da-well/80" />
      </div>
      <div className="grid grid-cols-2 gap-3 sm:grid-cols-4">
        {[0, 1, 2, 3].map(tile => (
          <div
            key={tile}
            className="da-glass-panel flex h-[76px] flex-col items-center justify-center gap-2 rounded-da-tile"
          >
            <Skeleton className="size-5 rounded-full bg-da-well" />
            <Skeleton className="h-3 w-12 rounded-full bg-da-well" />
          </div>
        ))}
      </div>
      <div className="da-glass-panel rounded-da-panel py-1">
        {[0, 1, 2].map(row => (
          <div
            key={row}
            className="relative flex min-h-[62px] items-center gap-3 px-[18px] py-2.5 after:pointer-events-none after:absolute after:right-0 after:bottom-0 after:left-[60px] after:h-[0.5px] after:bg-da-hairline after:content-[''] last:after:hidden"
          >
            <Skeleton className="size-5 shrink-0 rounded-full bg-da-well" />
            <div className="min-w-0 flex-1 space-y-2">
              <Skeleton className={cn('h-3.5 rounded-full', row % 2 === 0 ? 'w-3/5' : 'w-2/5')} />
              <Skeleton className="h-2.5 w-1/4 rounded-full bg-da-well" />
            </div>
            <Skeleton className="h-3 w-12 shrink-0 rounded-full bg-da-well" />
          </div>
        ))}
      </div>
    </div>
  );
}

export function DocumentBodySkeleton() {
  return (
    <div className="da-reading-sheet mx-auto my-2 box-border w-[calc(100%-16px)] max-w-[780px] rounded-da-hero-panel px-6 py-7 sm:my-3 sm:w-[calc(100%-32px)] md:px-12 md:py-10">
      <Skeleton className="mb-8 h-9 w-3/5 rounded-da-ribbon" />
      <div className="space-y-4">
        <Skeleton className="h-3.5 w-11/12 rounded-full" />
        <Skeleton className="h-3.5 w-4/5 rounded-full" />
        <Skeleton className="h-3.5 w-3/4 rounded-full bg-da-well" />
      </div>
      <Skeleton className="mt-10 mb-4 h-5 w-1/3 rounded-da-ribbon" />
      <div className="space-y-4">
        <Skeleton className="h-3.5 w-full rounded-full" />
        <Skeleton className="h-3.5 w-5/6 rounded-full" />
        <Skeleton className="h-3.5 w-2/3 rounded-full bg-da-well" />
      </div>
      <Skeleton className="mt-10 mb-4 h-5 w-2/5 rounded-da-ribbon" />
      <div className="space-y-4">
        <Skeleton className="h-3.5 w-10/12 rounded-full" />
        <Skeleton className="h-3.5 w-1/2 rounded-full bg-da-well" />
      </div>
    </div>
  );
}

export function CaptureCardsSkeleton({ count = 4 }: { count?: number }) {
  return (
    <div className="flex flex-col gap-3">
      <Skeleton className="mt-1 h-3 w-12 rounded-full bg-da-well" />
      {Array.from({ length: count }, (_, index) => (
        <div key={index} className="da-glass-panel flex items-start gap-3 rounded-da-panel p-4">
          <div className="min-w-0 flex-1 space-y-2.5">
            <Skeleton className={cn('h-4 rounded-full', index % 2 === 0 ? 'w-3/5' : 'w-2/5')} />
            <Skeleton className="h-3 w-11/12 rounded-full bg-da-well" />
            <Skeleton className="h-3 w-4/6 rounded-full bg-da-well" />
            <div className="flex items-center gap-2 pt-1">
              <Skeleton className="h-4 w-14 rounded-full bg-da-well" />
              <Skeleton className="h-3 w-12 rounded-full bg-da-well" />
            </div>
          </div>
          {index % 2 === 0 && <Skeleton className="size-[84px] shrink-0 rounded-da-ribbon bg-da-well" />}
        </div>
      ))}
    </div>
  );
}

export function CapturesBodySkeleton() {
  return (
    <div className="flex min-h-0 flex-1 flex-col">
      <div className="flex flex-col gap-3 px-[18px] py-3">
        <Skeleton className="h-12 w-full rounded-da-panel bg-da-well" />
        <div className="flex items-center justify-end">
          <Skeleton className="h-8 w-full max-w-[280px] rounded-full bg-da-well" />
        </div>
      </div>
      <div className="px-[18px] py-3">
        <CaptureCardsSkeleton count={4} />
      </div>
    </div>
  );
}

export function AgentHeroBodySkeleton() {
  return (
    <div className="mx-auto my-auto flex w-full max-w-[700px] flex-col items-center px-4 pb-8 pt-4 sm:px-6 sm:pb-[8vh]">
      <Skeleton className="mb-3.5 size-10 rounded-full" />
      <Skeleton className="h-8 w-52 rounded-full" />
      <Skeleton className="mt-2.5 h-3.5 w-72 max-w-full rounded-full bg-da-well" />
      <Skeleton className="mt-6 h-[116px] w-full rounded-da-hero-panel bg-da-well/80" />
      <div className="mt-4 grid w-full grid-cols-1 gap-3 sm:grid-cols-3">
        {[0, 1, 2].map(card => (
          <div key={card} className="da-glass-panel rounded-da-tile p-4">
            <Skeleton className="mb-2.5 size-7 rounded-full" />
            <Skeleton className="h-3.5 w-20 rounded-full" />
            <Skeleton className="mt-2 h-2.5 w-full rounded-full bg-da-well" />
          </div>
        ))}
      </div>
    </div>
  );
}

export function AgentConversationBodySkeleton() {
  return (
    <div className="mx-auto flex min-h-0 w-full max-w-[740px] flex-1 flex-col px-4 py-5">
      <div className="space-y-6">
        <div className="ml-auto w-3/5 max-w-[360px]">
          <Skeleton className="h-10 w-full rounded-da-tile bg-da-well" />
        </div>
        <div className="space-y-3 pt-2">
          <Skeleton className="h-3 w-24 rounded-full bg-da-well" />
          <Skeleton className="h-3.5 w-11/12 rounded-full" />
          <Skeleton className="h-3.5 w-5/6 rounded-full" />
          <Skeleton className="h-3.5 w-3/5 rounded-full bg-da-well" />
        </div>
      </div>
      <Skeleton className="mt-auto h-[104px] w-full shrink-0 rounded-da-hero-panel bg-da-well/80" />
    </div>
  );
}

export function BlogBodySkeleton() {
  return (
    <div className="mx-auto w-full max-w-[760px] px-8 py-6 max-sm:px-4">
      <div className="mb-6 flex gap-2 border-b-[0.5px] border-da-hairline pb-3">
        <Skeleton className="h-8 w-20 rounded-full" />
        <Skeleton className="h-8 w-20 rounded-full bg-da-well" />
        <Skeleton className="h-8 w-16 rounded-full bg-da-well" />
      </div>
      <div className="space-y-4">
        {[0, 1, 2].map(card => (
          <div key={card} className="da-glass-panel space-y-3 rounded-da-panel p-5">
            <Skeleton className="h-4 w-32 rounded-full" />
            <Skeleton className="h-9 w-full rounded-full bg-da-well" />
            <Skeleton className="h-3 w-2/3 rounded-full bg-da-well" />
          </div>
        ))}
      </div>
    </div>
  );
}

export function SettingsBodySkeleton() {
  return (
    <div className="flex min-h-0 flex-1 max-[840px]:flex-col">
      <div className="w-[190px] shrink-0 space-y-1.5 p-3 max-[840px]:flex max-[840px]:w-full max-[840px]:gap-2 max-[840px]:space-y-0 max-[840px]:overflow-hidden">
        {[72, 88, 64, 96, 80, 72].map((width, index) => (
          <div
            key={index}
            className={cn('flex h-9 shrink-0 items-center rounded-da-control px-3', index === 0 && 'bg-da-well')}
          >
            <Skeleton className="h-3 rounded-full" style={{ width }} />
          </div>
        ))}
      </div>
      <div className="min-w-0 flex-1 px-8 py-5.5 max-[840px]:px-5">
        <div className="max-w-[640px] space-y-6">
          <div className="space-y-2">
            <Skeleton className="h-7 w-28 rounded-full" />
            <Skeleton className="h-3.5 w-64 rounded-full bg-da-well" />
          </div>
          {[0, 1].map(group => (
            <div key={group} className="da-glass-panel rounded-da-panel py-1">
              {[0, 1].map(row => (
                <div
                  key={row}
                  className="relative flex items-center justify-between gap-4 px-5 py-3.5 after:pointer-events-none after:absolute after:right-0 after:bottom-0 after:left-5 after:h-[0.5px] after:bg-da-hairline after:content-[''] last:after:hidden"
                >
                  <div className="w-2/3 space-y-2">
                    <Skeleton className="h-3.5 w-1/2 rounded-full" />
                    <Skeleton className="h-2.5 w-4/5 rounded-full bg-da-well" />
                  </div>
                  <Skeleton className="h-7 w-14 shrink-0 rounded-full bg-da-well" />
                </div>
              ))}
            </div>
          ))}
        </div>
      </div>
    </div>
  );
}

export function AllDocsBodySkeleton() {
  return (
    <div className="mx-auto box-border w-full max-w-[1040px] px-6 pt-8 pb-12">
      <div className="flex flex-wrap items-start justify-between gap-4">
        <div>
          <Skeleton className="h-9 w-32 rounded-full" />
          <Skeleton className="mt-2.5 h-3.5 w-24 rounded-full bg-da-well" />
        </div>
        <Skeleton className="h-10 w-28 rounded-full" />
      </div>
      <div className="mt-6 flex flex-wrap items-center gap-2.5">
        <Skeleton className="h-9 min-w-[200px] flex-1 rounded-full bg-da-well" />
        <Skeleton className="h-8 w-36 rounded-full bg-da-well" />
        <Skeleton className="h-8 w-16 rounded-full bg-da-well" />
      </div>
      <div className="da-glass-panel mt-6 rounded-da-panel py-1">
        {[0, 1, 2, 3].map(row => (
          <div
            key={row}
            className="relative flex h-[60px] items-center gap-3 px-[18px] after:pointer-events-none after:absolute after:right-0 after:bottom-0 after:left-[60px] after:h-[0.5px] after:bg-da-hairline after:content-[''] last:after:hidden"
          >
            <Skeleton className="size-5 shrink-0 rounded-full bg-da-well" />
            <div className="min-w-0 flex-1 space-y-2">
              <Skeleton className={cn('h-3.5 rounded-full', row % 2 === 0 ? 'w-2/5' : 'w-1/3')} />
              <Skeleton className="h-2.5 w-1/4 rounded-full bg-da-well" />
            </div>
            <Skeleton className="h-3 w-14 shrink-0 rounded-full bg-da-well" />
          </div>
        ))}
      </div>
    </div>
  );
}

export function SubscriptionsBodySkeleton() {
  return (
    <div className="grid box-border min-h-0 min-w-0 flex-1 grid-cols-1 gap-3 overflow-hidden p-3 max-md:p-2 md:grid-cols-[minmax(17rem,min(30%,26rem))_minmax(0,1fr)]">
      <div className="da-glass-panel flex min-h-0 flex-col gap-3 rounded-da-panel p-3.5">
        <div className="flex items-center justify-between gap-2">
          <Skeleton className="h-6 w-28 rounded-full" />
          <Skeleton className="size-9 rounded-full bg-da-well" />
        </div>
        <Skeleton className="h-8 w-full rounded-full bg-da-well" />
        <LoadingPlaceholder list label="正在打开订阅列表…" />
      </div>
      <div className="da-reading-sheet hidden min-h-0 rounded-da-panel p-8 md:block">
        <LoadingPlaceholder article label="正在打开文章…" />
      </div>
    </div>
  );
}
