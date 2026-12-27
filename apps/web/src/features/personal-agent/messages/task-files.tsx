import type { BackendComponents } from '@dontsapp/api-client';
import { cn } from '@dontsapp/ui/kit/cn';
import { DisclosureBody } from '@dontsapp/ui/kit/disclosure-body';
import { ChevronRight, FilePenLine, FolderOpen } from 'lucide-react';
import { useId, useState } from 'react';
import { outputDelivery } from '../runtime/workspace-outputs';
import { detectPreviewKind, type PreviewKind } from '../workspace/previewers/file-loader';
import type { ChatOutputDelivery } from '../workspace/workspace-state';
import {
  matchesWorkspaceOutput,
  selectWorkspaceOutput,
  type WorkspaceOutputSelection,
} from '../workspace/workspace-types';
import { artifactIconForKind } from './inline-work-ref-chip';

type Output = BackendComponents['schemas']['AgentWorkspaceOutput'];
type Delivery = BackendComponents['schemas']['AgentDeliveryItem'];
type FileEntry = {
  selection: WorkspaceOutputSelection;
  fileName: string;
  path: string;
  previewKind: PreviewKind;
  type: string;
  output?: Output;
  delivery: Delivery | undefined;
};

function describeArtifactType(fileName: string, kind: PreviewKind): string {
  const clean = fileName.split('/').pop() ?? fileName;
  const dot = clean.lastIndexOf('.');
  const ext = dot > 0 ? clean.slice(dot + 1).toLowerCase() : '';
  if (kind === 'svg') return 'SVG 矢量图';
  if (kind === 'html') return 'HTML 交互页';
  if (kind === 'markdown') return 'Markdown 文档';
  if (kind === 'csv') return ext === 'tsv' ? 'TSV 表格' : 'CSV 表格';
  if (kind === 'image') {
    if (ext === 'png') return 'PNG 图片';
    if (ext === 'jpg' || ext === 'jpeg') return 'JPG 图片';
    if (ext === 'webp') return 'WebP 图片';
    if (ext === 'gif') return 'GIF 动图';
    return '图片产物';
  }
  if (kind === 'code') {
    if (ext === 'py') return 'Python 脚本';
    if (ext === 'ts' || ext === 'tsx') return 'TypeScript 代码';
    if (ext === 'js' || ext === 'jsx') return 'JavaScript 代码';
    if (ext === 'json') return 'JSON 数据';
    if (ext === 'yaml' || ext === 'yml') return 'YAML 配置';
    if (ext === 'sql') return 'SQL 脚本';
    if (ext === 'mmd' || ext === 'mermaid') return 'Mermaid 图表';
    if (ext === 'txt' || ext === 'log') return '文本文件';
    return '代码文件';
  }
  return ext ? `${ext.toUpperCase()} 文件` : '文件';
}

function entryKey(entry: FileEntry): string {
  return JSON.stringify([entry.selection.taskId, entry.selection.id, entry.selection.version, entry.selection.sha256]);
}

function isSelectedEntry(
  activeOutput: WorkspaceOutputSelection | null | undefined,
  taskId: string,
  entry: FileEntry,
): boolean {
  if (!activeOutput) return false;
  if (entry.output) return matchesWorkspaceOutput(activeOutput, taskId, entry.output);
  return (
    activeOutput.taskId === entry.selection.taskId &&
    activeOutput.id === entry.selection.id &&
    (activeOutput.version === 0 || entry.selection.version === 0 || activeOutput.version === entry.selection.version) &&
    (!activeOutput.sha256 || !entry.selection.sha256 || activeOutput.sha256 === entry.selection.sha256)
  );
}

function deliveryRank(delivery: Delivery | undefined): number {
  if (delivery?.required && delivery.status === 'delivered') return 0;
  if (delivery?.status === 'delivered') return 1;
  if (delivery?.status === 'draft') return 3;
  return 2;
}

export function TaskFiles({
  taskId,
  outputs,
  secondaryOutputs = [],
  deliveries,
  hasPrimaryObject,
  openOutput,
  modifyOutput,
  openWorkspaceFiles,
  openWorkspaceFile,
  activeOutput,
}: {
  taskId: string;
  outputs: Output[];
  secondaryOutputs?: Output[] | undefined;
  deliveries: ChatOutputDelivery[];
  hasPrimaryObject: boolean;
  openOutput?: ((selection: WorkspaceOutputSelection) => void) | undefined;
  modifyOutput?: ((output: Output) => void) | undefined;
  openWorkspaceFiles?: (() => void) | undefined;
  openWorkspaceFile?: ((filePath: string) => void) | undefined;
  activeOutput?: WorkspaceOutputSelection | null | undefined;
}) {
  const [showDeliveries, setShowDeliveries] = useState(false);
  const [secondaryOpen, setSecondaryOpen] = useState(false);
  const primaryListId = useId();
  const secondaryListId = useId();

  const primaryEntries: FileEntry[] = outputs.map(output => {
    const previewKind = detectPreviewKind(output.fileName, output.contentType);
    return {
      output,
      selection: selectWorkspaceOutput(taskId, output),
      fileName: output.fileName,
      path: output.relativePath,
      previewKind,
      type: describeArtifactType(output.fileName, previewKind),
      delivery: outputDelivery(taskId, output, deliveries),
    };
  });

  for (const delivery of deliveries) {
    const ref = delivery.ref;
    const selection: WorkspaceOutputSelection = {
      kind: 'output',
      taskId: ref.sourceTaskId,
      id: ref.outputId,
      version: ref.version,
      sha256: ref.sha256,
    };
    const present = primaryEntries.find(file =>
      file.output
        ? matchesWorkspaceOutput(selection, taskId, file.output)
        : file.selection.taskId === selection.taskId &&
          file.selection.id === selection.id &&
          file.selection.version === selection.version &&
          (!selection.sha256 || file.selection.sha256 === selection.sha256),
    );
    if (present) {
      if (deliveryRank(delivery) < deliveryRank(present.delivery)) present.delivery = delivery;
      continue;
    }
    const path = ref.relativePath || delivery.label;
    const fileName = path.split('/').at(-1) || delivery.label;
    const previewKind = detectPreviewKind(fileName);
    primaryEntries.push({
      selection,
      fileName,
      path,
      previewKind,
      type: describeArtifactType(fileName, previewKind),
      delivery,
    });
  }

  primaryEntries.sort((a, b) => deliveryRank(a.delivery) - deliveryRank(b.delivery));

  if (!primaryEntries.length && !secondaryOutputs.length) return null;

  // A path can have several deliveries. Keep its revision and digest all the way to the preview.
  const grouped = hasPrimaryObject && primaryEntries.length > 1;
  const paths = new Set<string>();
  const repeated = new Set<string>();
  const types = new Map<string, number>();
  for (const entry of primaryEntries) {
    if (paths.has(entry.path)) repeated.add(entry.path);
    paths.add(entry.path);
    const kind = entry.type.split(' ')[0]!;
    types.set(kind, (types.get(kind) ?? 0) + 1);
  }
  const fileSummary = [...types].map(([kind, count]) => count + ' ' + kind).join(' · ');

  function renderPrimaryCard(entry: FileEntry) {
    const selected = isSelectedEntry(activeOutput, taskId, entry);
    const isDraft = entry.delivery?.status === 'draft';
    const Icon = artifactIconForKind(entry.previewKind);
    const version =
      repeated.has(entry.path) || (grouped && entry.selection.version > 1) ? 'v' + entry.selection.version : null;
    const editable = grouped ? entry.output : undefined;
    const accessibleMeta = [version, entry.type, isDraft && '草稿', selected && '预览中'].filter(Boolean).join(' · ');
    const cardBody = (
      <>
        <span
          aria-hidden
          className={cn(
            'grid size-8 shrink-0 place-items-center rounded-[9px] transition-colors',
            selected
              ? 'bg-da-accent-soft/80 text-da-accent-fg'
              : 'bg-da-well/85 text-da-ink-2 group-hover/artifact:bg-da-well',
          )}
        >
          <Icon className="size-4" />
        </span>
        <span className="grid min-w-0 flex-1 grid-cols-1 gap-0.5 text-left">
          <span className="flex min-w-0 items-center gap-1.5">
            <span className="min-w-0 truncate text-sm font-medium text-da-ink">{entry.fileName}</span>
            {version && <span className="shrink-0 font-mono text-xs text-da-ink-2">{version}</span>}
            {isDraft && (
              <span className="shrink-0 rounded-da-ribbon bg-da-warning-tint px-1.5 py-0.5 text-[10px] font-medium leading-none text-da-warning">
                草稿
              </span>
            )}
          </span>
          <span className="min-w-0 truncate text-xs text-da-ink-2">{entry.type}</span>
        </span>
        {selected ? (
          <span className="shrink-0 text-[11px] font-medium text-da-accent-fg">预览中</span>
        ) : (
          openOutput && (
            <ChevronRight
              aria-hidden
              className="size-4 shrink-0 text-da-ink-3 opacity-55 transition-[color,opacity] group-hover/artifact:text-da-ink-2 group-hover/artifact:opacity-100"
            />
          )
        )}
      </>
    );

    const cardClass = cn(
      'group/artifact flex w-full min-w-0 items-center gap-3 px-3.5 py-2.5 text-da-ink transition-colors',
      selected && 'bg-da-well/65',
    );

    return (
      <div
        key={entryKey(entry)}
        className={cn(
          'dm-panel flex min-w-0 items-center overflow-hidden transition-colors',
          selected && 'ring-1 ring-da-accent-fg/35',
        )}
      >
        {openOutput ? (
          <button
            type="button"
            title={entry.path}
            aria-label={`打开产物 ${entry.fileName}${accessibleMeta ? ` · ${accessibleMeta}` : ''}`}
            data-slot="artifact-entry-card"
            aria-pressed={selected}
            className={cn(
              cardClass,
              'cursor-pointer hover:bg-da-well/55 active:bg-da-well/75 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-ring',
            )}
            onClick={() => openOutput(entry.selection)}
          >
            {cardBody}
          </button>
        ) : (
          <div className={cardClass} data-slot="artifact-entry-card">
            {cardBody}
          </div>
        )}
        {editable && modifyOutput && (
          <button
            type="button"
            aria-label={`修改这版 ${entry.fileName} ${version ?? ''}`.trim()}
            title="基于此版继续修改"
            className="mr-2 grid size-8 shrink-0 cursor-pointer place-items-center rounded-da-ribbon text-da-ink-2 hover:bg-da-well focus-visible:ring-2 focus-visible:ring-da-ring"
            onClick={() => modifyOutput(editable)}
          >
            <FilePenLine aria-hidden className="size-4" />
          </button>
        )}
      </div>
    );
  }

  return (
    <section
      aria-label="任务产物"
      className={cn('@container/files grid w-full min-w-0 grid-cols-1', hasPrimaryObject && 'max-w-[580px]')}
    >
      {grouped && (
        <button
          type="button"
          data-slot="delivered-files-trigger"
          aria-label={`工作区文件 (${primaryEntries.length})`}
          aria-expanded={showDeliveries}
          aria-controls={primaryListId}
          onClick={() => setShowDeliveries(value => !value)}
          className="group/files flex min-w-0 pointer-coarse:min-h-11 cursor-pointer items-center gap-2 rounded-da-ribbon px-1.5 py-1.5 text-xs text-da-ink-2 hover:bg-da-hover focus-visible:ring-2 focus-visible:ring-da-ring"
        >
          <FolderOpen aria-hidden className="size-4 shrink-0" />
          <span className="shrink-0">工作区文件 ({primaryEntries.length})</span>
          <span className="min-w-0 truncate" title={fileSummary}>
            {fileSummary}
          </span>
          <ChevronRight
            aria-hidden
            className="ml-auto size-3.5 shrink-0 motion-safe:transition-transform motion-safe:duration-(--da-spring-snappy-dur) motion-safe:ease-(--da-spring-snappy) group-aria-expanded/files:rotate-90"
          />
        </button>
      )}
      {primaryEntries.length > 0 && (
        <DisclosureBody open={!grouped || showDeliveries} id={primaryListId}>
          <div
            className={cn(
              'grid min-w-0 grid-cols-1 gap-2',
              primaryEntries.length > 1 && '@min-[500px]/files:grid-cols-2',
              grouped && 'pt-2',
            )}
          >
            {primaryEntries.map(renderPrimaryCard)}
          </div>
        </DisclosureBody>
      )}
      {secondaryOutputs.length > 0 && (
        <div className={cn('min-w-0', primaryEntries.length > 0 && 'pt-2')}>
          <button
            type="button"
            data-slot="workspace-files-trigger"
            aria-expanded={openWorkspaceFiles ? undefined : secondaryOpen}
            aria-controls={openWorkspaceFiles ? undefined : secondaryListId}
            onClick={openWorkspaceFiles ?? (() => setSecondaryOpen(prev => !prev))}
            className="inline-flex w-fit max-w-full pointer-coarse:min-h-11 cursor-pointer items-center gap-1.5 rounded-md px-1 py-0.5 text-xs text-da-ink-2 transition-colors hover:text-da-ink focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-da-ring"
          >
            <FolderOpen aria-hidden className="size-3.5 shrink-0 text-da-ink-3" />
            <span>
              {grouped ? '其他工作区文件' : '工作区文件'} ({secondaryOutputs.length})
            </span>
            <ChevronRight
              aria-hidden
              className={cn(
                'size-3 shrink-0 text-da-ink-3 motion-safe:transition-transform motion-safe:duration-(--da-spring-snappy-dur) motion-safe:ease-(--da-spring-snappy)',
                secondaryOpen && 'rotate-90',
              )}
            />
          </button>
          {!openWorkspaceFiles && (
            <DisclosureBody open={secondaryOpen} id={secondaryListId}>
              <ul
                aria-label="工作区文件"
                className="m-0 list-none space-y-0.5 border-s border-da-hairline ps-2.5 pt-1.5"
              >
                {secondaryOutputs.map(entry => {
                  const Icon = artifactIconForKind(detectPreviewKind(entry.fileName, entry.contentType));
                  const onSelect = openWorkspaceFile
                    ? () => openWorkspaceFile(entry.relativePath)
                    : openOutput
                      ? () => openOutput(selectWorkspaceOutput(taskId, entry))
                      : undefined;
                  return (
                    <li key={entry.id} className="min-w-0">
                      {onSelect ? (
                        <button
                          type="button"
                          title={entry.relativePath}
                          onClick={onSelect}
                          className="inline-flex max-w-full pointer-coarse:min-h-11 cursor-pointer items-center gap-1.5 rounded px-1 py-0.5 text-xs text-da-ink-2 transition-colors hover:bg-da-well/60 hover:text-da-ink focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-da-ring"
                        >
                          <Icon aria-hidden className="size-3.5 shrink-0 text-da-ink-3" />
                          <span className="min-w-0 truncate">{entry.fileName}</span>
                        </button>
                      ) : (
                        <span
                          title={entry.relativePath}
                          className="inline-flex max-w-full items-center gap-1.5 px-1 py-0.5 text-xs text-da-ink-2"
                        >
                          <Icon aria-hidden className="size-3.5 shrink-0 text-da-ink-3" />
                          <span className="min-w-0 truncate">{entry.fileName}</span>
                        </span>
                      )}
                    </li>
                  );
                })}
              </ul>
            </DisclosureBody>
          )}
        </div>
      )}
    </section>
  );
}
