import { Button } from '@dontsapp/ui/kit/button';
import { cn } from '@dontsapp/ui/kit/cn';
import { Tabs, TabsContent, TabsList, TabsTrigger } from '@dontsapp/ui/kit/tabs';
import { TooltipProvider } from '@dontsapp/ui/kit/tooltip';
import { CheckCircle2, ExternalLink } from 'lucide-react';
import type { RefObject } from 'react';
import { InlineNotice } from '../../ui/inline-notice';
import { LoadingPlaceholder } from '../../ui/loading-placeholder';
import {
  BlogDepartureDialog,
  BlogSettingsActionBar,
  BlogSettingsHeader,
  BlogSiteStepper,
} from './blog-settings-chrome';
import { BlogSettingsPosts } from './blog-settings-posts';
import { BlogSiteFields } from './blog-site-fields';
import { BlogSitePreviewCard } from './blog-site-preview-card';
import { BlogTagManager } from './blog-tag-manager';
import { PreviewFrame } from './preview-frame';
import { ShareManager } from './share-manager';
import { type BlogManagementTab, useBlogSettingsController } from './use-blog-settings-controller';

export function BlogSettings({
  initialTab,
  viewKey,
  scrollRef,
  onScrollInterrupt,
  onScrollContainer,
}: {
  initialTab?: BlogManagementTab;
  viewKey?: string;
  scrollRef?: RefObject<HTMLDivElement | null>;
  onScrollInterrupt?: () => void;
  onScrollContainer?: (scrollTop: number) => void;
} = {}) {
  const {
    api,
    assets,
    state,
    tab,
    setTab,
    step,
    moveTo,
    resultUrl,
    resultButton,
    stepHeading,
    nameInput,
    copiedUrl,
    copyBlogUrl,
    notice,
    setNotice,
    noticeTone,
    setNoticeTone,
    busy,
    busyLabel,
    tagBusy,
    setTagBusy,
    draft,
    revision,
    origin,
    about,
    setAbout,
    loading,
    loaded,
    previewReady,
    setPreviewReady,
    preview,
    dirty,
    unknown,
    postChanges,
    recordPostChanges,
    departureOpen,
    departureSaving,
    setDepartureSaving,
    finishDeparture,
    flow,
    withdrawal,
    publicBlogUrl,
    statusLabel,
    run,
    save,
    change,
    next,
    prepare,
    confirm,
    withdraw,
    reload,
  } = useBlogSettingsController({ initialTab, viewKey });

  return (
    <TooltipProvider>
      <div className="flex h-full min-h-0 w-full min-w-0 flex-1 flex-col @container" data-blog-settings>
        <div
          ref={scrollRef}
          onWheel={onScrollInterrupt}
          onTouchStart={onScrollInterrupt}
          onScroll={onScrollContainer ? event => onScrollContainer(event.currentTarget.scrollTop) : undefined}
          className="min-h-0 flex-1 overflow-y-auto bg-transparent"
          data-blog-settings-scroll
        >
          <div className="mx-auto w-full max-w-[980px] min-w-0 px-6 pt-6 pb-8 max-sm:px-4 max-sm:pt-4 max-sm:pb-8">
            <BlogDepartureDialog
              open={departureOpen}
              saving={departureSaving}
              onKeepEditing={() => finishDeparture(true)}
              onDiscardAndLeave={() => finishDeparture(false)}
              onSaveAndLeave={() => {
                setDepartureSaving(true);
                void save()
                  .then(() => finishDeparture(false))
                  .catch(() => {
                    setNoticeTone('error');
                    setNotice('保存草稿失败，请重试。');
                    finishDeparture(true);
                  })
                  .finally(() => setDepartureSaving(false));
              }}
            />
            <BlogSettingsHeader
              loaded={loaded}
              loading={loading}
              dirty={dirty}
              revision={revision}
              draft={draft}
              origin={origin}
              publicBlogUrl={publicBlogUrl}
              copiedUrl={copiedUrl}
              statusLabel={statusLabel}
              onCopyUrl={() => void copyBlogUrl()}
              readOverview={api.overview}
              overviewRevision={postChanges.revision}
            />
            <Tabs value={tab} onValueChange={value => setTab(value as BlogManagementTab)}>
              <TabsList variant="underline" aria-label="博客管理" className="mb-4 w-full justify-start">
                {(
                  [
                    ['site', '站点资料'],
                    ['posts', '文章管理'],
                    ['tags', '标签管理'],
                    ['shares', '分享链接'],
                  ] as const
                ).map(([value, label]) => (
                  <TabsTrigger key={value} value={value} disabled={busy || unknown || tagBusy}>
                    {label}
                  </TabsTrigger>
                ))}
              </TabsList>

              <TabsContent value="site" forceMount hidden={tab !== 'site'} aria-label="站点资料管理">
                {loaded && step !== 'complete' && (
                  <BlogSiteStepper
                    step={step}
                    busy={busy}
                    unknown={unknown}
                    loaded={loaded}
                    hasPreview={Boolean(preview)}
                    onMoveTo={moveTo}
                  />
                )}
                {loading && !loaded ? (
                  <LoadingPlaceholder list label="正在读取博客设置…" />
                ) : !loaded && step !== 'complete' && !unknown && !flow.pending ? (
                  <InlineNotice
                    tone="error"
                    className="mt-4 items-center"
                    action={
                      <Button onClick={reload} disabled={busy || unknown}>
                        重新读取
                      </Button>
                    }
                  >
                    {notice || '无法读取博客配置，请重试。'}
                  </InlineNotice>
                ) : null}
                {step === 'complete' ? (
                  <section
                    className="da-glass-panel my-4 grid justify-items-start gap-3 rounded-da-panel p-7"
                    aria-label="站点发布结果"
                  >
                    <span className="inline-flex size-10 items-center justify-center rounded-full bg-da-accent-soft text-da-accent-fg">
                      <CheckCircle2 size={22} aria-hidden="true" />
                    </span>
                    <h3 className="m-0 font-da-ui text-[22px] font-bold tracking-[-0.015em] text-da-ink">
                      站点公开版本已确认
                    </h3>
                    <p className="m-0 text-sm text-da-ink-2">公开页面已更新，新的站点资料与简介已向读者生效。</p>
                    {resultUrl && (
                      <Button asChild variant="primary" className="mt-1">
                        <a href={resultUrl} target="_blank" rel="noopener noreferrer">
                          查看博客页面
                          <ExternalLink size={14} aria-hidden="true" />
                        </a>
                      </Button>
                    )}
                  </section>
                ) : loaded ? (
                  <div
                    className={cn(
                      step === 'basic' || step === 'about'
                        ? 'grid grid-cols-1 items-start gap-5 @3xl:grid-cols-[minmax(0,1fr)_308px]'
                        : 'block',
                      loading && 'opacity-60 transition-opacity',
                    )}
                  >
                    <BlogSiteFields
                      draft={draft}
                      about={about}
                      step={step}
                      disabled={busy || unknown}
                      busy={busy}
                      siteKeyFixed={revision > 0}
                      nameRef={nameInput}
                      headingRef={stepHeading}
                      onChange={change}
                      onAboutChange={value => {
                        setAbout(value);
                        change({
                          ...draft,
                          about: {
                            type: 'doc',
                            content: value.split('\n').map(text => ({
                              type: 'paragraph',
                              attrs: { blockId: crypto.randomUUID() },
                              content: text ? [{ type: 'text', text }] : [],
                            })),
                          },
                        });
                      }}
                      onUpload={file =>
                        void run(async () => {
                          const result = await assets.upload(file);
                          change({ ...state.current.draft, avatarAssetId: result.id });
                        }, '正在上传头像…')
                      }
                    />
                    {(step === 'basic' || step === 'about') && (
                      <BlogSitePreviewCard draft={draft} origin={origin} about={about} />
                    )}
                  </div>
                ) : null}
                {step === 'preview' && preview && origin && (
                  <section className="grid gap-4 py-2" aria-label="站点发布预览">
                    <div>
                      <h3
                        ref={stepHeading}
                        tabIndex={-1}
                        className="m-0 font-da-ui text-[18px] font-semibold text-da-ink outline-none"
                      >
                        预览发布
                      </h3>
                      <p className="mt-1 mb-0 text-sm leading-relaxed text-da-ink-2">
                        核对实际页面。预览加载完成后，确认才会更新公开站点。
                      </p>
                    </div>
                    {preview.warnings.map((warning, index) => (
                      <InlineNotice key={`${preview.id}-${index}`}>{warning.message}</InlineNotice>
                    ))}
                    <div className="da-reading-sheet overflow-hidden rounded-da-hero-panel [&_iframe]:block [&_iframe]:rounded-none [&_iframe]:border-0">
                      <div className="flex items-center gap-2 border-0 border-b-[0.5px] border-solid border-da-hairline bg-da-well/50 px-4 py-2">
                        <span className="flex shrink-0 items-center gap-1" aria-hidden="true">
                          <span className="size-2 rounded-full bg-da-ink-3/40" />
                          <span className="size-2 rounded-full bg-da-ink-3/40" />
                          <span className="size-2 rounded-full bg-da-ink-3/40" />
                        </span>
                        <span className="truncate font-da-mono text-[11.5px] text-da-ink-2">
                          {publicBlogUrl ?? `${origin}/blog/${draft.siteKey}`}
                        </span>
                      </div>
                      <PreviewFrame key={preview.id} origin={origin} preview={preview} onReady={setPreviewReady} />
                    </div>
                  </section>
                )}
              </TabsContent>

              <TabsContent value="posts" forceMount hidden={tab !== 'posts'} aria-label="文章管理">
                <BlogSettingsPosts
                  enabled={tab === 'posts'}
                  siteKey={draft.siteKey}
                  receipts={postChanges.receipts}
                  origin={origin}
                  busy={busy || tagBusy}
                  unknown={unknown}
                  onWithdraw={withdraw}
                />
              </TabsContent>

              <TabsContent value="tags" forceMount hidden={tab !== 'tags'} aria-label="标签管理">
                <BlogTagManager
                  enabled={tab === 'tags'}
                  onPostsChange={recordPostChanges}
                  blocked={busy || unknown}
                  onBusyChange={setTagBusy}
                />
              </TabsContent>

              <TabsContent value="shares" forceMount hidden={tab !== 'shares'} aria-label="分享链接">
                <ShareManager enabled={tab === 'shares'} />
              </TabsContent>
            </Tabs>
          </div>
        </div>

        {(tab !== 'site' || loaded || step === 'complete' || unknown || flow.pending) && (
          <BlogSettingsActionBar
            tab={tab}
            step={step}
            notice={notice}
            noticeTone={noticeTone}
            unknown={unknown}
            hasPendingFlow={Boolean(flow.pending)}
            pendingWithdrawal={withdrawal.current?.post ?? null}
            busy={busy}
            busyLabel={busyLabel}
            dirty={dirty}
            loaded={loaded}
            revision={revision}
            draftName={draft.name}
            previewReady={previewReady}
            resultButton={resultButton}
            onRetryWithdraw={withdraw}
            onMoveTo={moveTo}
            onSaveDraft={() =>
              void run(async () => {
                await save();
                setNoticeTone('success');
                setNotice('草稿已保存，博客尚未更新。');
              }, '正在保存草稿…')
            }
            onReload={reload}
            onNext={next}
            onPrepare={prepare}
            onConfirm={confirm}
          />
        )}
      </div>
    </TooltipProvider>
  );
}
