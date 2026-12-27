import { Button, IconButton } from '@dontsapp/ui/kit/button';
import { FileName } from '@dontsapp/ui/kit/file-name';
import { DA_SPRINGS, usePrefersReducedMotion } from '@dontsapp/ui/kit/motion';
import { Spinner } from '@dontsapp/ui/kit/spinner';
import { AlertCircle, File, FileSpreadsheet, FileText, Image as ImageIcon, RotateCw, Upload, X } from 'lucide-react';
import { motion } from 'motion/react';
import { formatAssetSize } from '../../../ui/format-bytes';
import type { AssetUploadSnapshot } from '../../assets/asset-upload-controller';

export interface ComposerInputAsset {
  id: string;
  fileName: string;
  contentType: string;
  size: number;
  sha256: string;
}

function fileIcon(fileName: string, contentType?: string) {
  const lower = fileName.toLowerCase();
  const mime = (contentType ?? '').toLowerCase();
  if (mime.startsWith('image/') || /\.(png|jpe?g|gif|webp|avif|svg)$/.test(lower)) return ImageIcon;
  if (/\.(csv|tsv|xlsx?|ods)$/.test(lower) || mime.includes('spreadsheet') || mime === 'text/csv')
    return FileSpreadsheet;
  if (/\.(pdf|docx?|md|txt|json|html?|py|js|ts|ya?ml)$/.test(lower) || mime.startsWith('text/')) return FileText;
  return File;
}

export function ComposerDropOverlay({
  visible,
  mode = 'file',
}: {
  visible: boolean;
  mode?: 'file' | 'document' | undefined;
}) {
  const reduced = usePrefersReducedMotion();
  if (!visible) return null;
  const isDocument = mode === 'document';
  return (
    <motion.div
      aria-live="polite"
      data-composer-drop-overlay
      data-drop-mode={mode}
      initial={reduced ? false : { opacity: 0, scale: 0.985 }}
      animate={{ opacity: 1, scale: 1 }}
      transition={reduced ? { duration: 0 } : DA_SPRINGS.snappy}
      className="dm-panel pointer-events-none absolute inset-0 z-20 flex flex-col items-center justify-center gap-1 rounded-da-hero-panel border-2 border-dashed border-da-accent-fg/55 px-4 text-center"
    >
      {isDocument ? (
        <FileText aria-hidden className="size-5 text-da-accent-fg" />
      ) : (
        <Upload aria-hidden className="size-5 text-da-accent-fg" />
      )}
      <p className="m-0 text-xs font-semibold text-da-ink">
        {isDocument ? '松开以挂载页面为上下文' : '松开上传文件到本次任务'}
      </p>
      <p className="m-0 text-[11px] text-da-ink-2">
        {isDocument
          ? '页面内容将作为本次对话的参考上下文'
          : '支持 CSV / Excel / PDF / 图片 / 文本与代码（单文件最大 6 MB）'}
      </p>
    </motion.div>
  );
}

export function ComposerFileChips({
  uploaded,
  pending,
  disabled,
  onRemoveUploaded,
  onRetryPending,
  onRemovePending,
}: {
  uploaded: ComposerInputAsset[];
  pending: readonly AssetUploadSnapshot[];
  disabled: boolean;
  onRemoveUploaded: (id: string) => void;
  onRetryPending: (id: string) => void;
  onRemovePending: (id: string) => void;
}) {
  if (uploaded.length === 0 && pending.length === 0) return null;
  return (
    <>
      {uploaded.map(item => {
        const Icon = fileIcon(item.fileName, item.contentType);
        return (
          <span
            key={`file:${item.id}`}
            data-uploaded-file-chip={item.id}
            className="inline-flex min-h-7 max-w-full items-center gap-1.5 rounded-da-ribbon bg-da-well pl-2.5 pr-1 text-xs text-da-ink"
          >
            <Icon aria-hidden className="size-3.5 shrink-0 text-da-ink-2" />
            <FileName name={item.fileName} className="max-w-40" />
            <span className="da-tabular shrink-0 text-[11px] text-da-ink-3">{formatAssetSize(item.size)}</span>
            <IconButton
              title="移除文件"
              variant="ghost"
              size="sm"
              className="size-5 text-da-ink-2 hover:text-da-ink [&_svg]:size-3"
              label={`移除文件 ${item.fileName}`}
              icon={<X aria-hidden />}
              disabled={disabled}
              onClick={() => onRemoveUploaded(item.id)}
            />
          </span>
        );
      })}
      {pending.map(upload => (
        <span
          key={`pending:${upload.id}`}
          role="status"
          data-upload-status={upload.status}
          className={`inline-flex min-h-7 max-w-full items-center gap-1.5 rounded-da-ribbon pl-2.5 pr-1 text-xs ${
            upload.status === 'failed' ? 'bg-da-danger-tint text-da-danger' : 'bg-da-well text-da-ink-2'
          }`}
        >
          {upload.status === 'uploading' ? <Spinner /> : <AlertCircle aria-hidden className="size-3.5 shrink-0" />}
          <FileName name={upload.file.name} className="max-w-36" />
          <span className="min-w-0 max-w-32 truncate text-[11px]" title={upload.error ?? undefined}>
            {upload.status === 'uploading' ? '上传中…' : upload.error || '上传失败'}
          </span>
          {upload.status === 'failed' && (
            <Button
              type="button"
              size="sm"
              variant="ghost"
              className="h-5 px-1.5 text-[11px]"
              aria-label={`重试上传 ${upload.file.name}`}
              onClick={() => onRetryPending(upload.id)}
            >
              <RotateCw aria-hidden className="size-3" />
              重试
            </Button>
          )}
          <IconButton
            title="取消上传"
            variant="ghost"
            size="sm"
            className="size-5 text-da-ink-2 hover:text-da-ink [&_svg]:size-3"
            label={`取消上传 ${upload.file.name}`}
            icon={<X aria-hidden />}
            onClick={() => onRemovePending(upload.id)}
          />
        </span>
      ))}
    </>
  );
}
