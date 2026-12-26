import type { BackendComponents } from '@dontsapp/api-client';
import {
  type ClipboardEvent,
  type DragEvent,
  type RefObject,
  useCallback,
  useEffect,
  useMemo,
  useRef,
  useState,
} from 'react';
import { useAttachmentDrop } from '../../../ui/use-attachment-drop';
import type { AssetApi } from '../../assets/asset-api';
import { AssetUploadController, type AssetUploadSnapshot } from '../../assets/asset-upload-controller';
import type { AgentDraft } from './agent-draft-storage';
import type { Attachment } from './attachment-picker';
import type { ComposerInputAsset } from './file-upload-bar';

export const DONTSAPP_DOCUMENT_DRAG_MIME = 'application/x-dontsapp-document';

function parseDraggedDocument(data: DataTransfer | null | undefined): Attachment | null {
  if (!data) return null;
  const raw = data.getData?.(DONTSAPP_DOCUMENT_DRAG_MIME);
  if (!raw) return null;
  try {
    const parsed: unknown = JSON.parse(raw);
    if (
      typeof parsed === 'object' &&
      parsed !== null &&
      'id' in parsed &&
      typeof parsed.id === 'string' &&
      parsed.id.trim().length > 0
    ) {
      const title =
        'title' in parsed && typeof parsed.title === 'string' && parsed.title.trim().length > 0
          ? parsed.title.trim()
          : '未命名页面';
      return { id: parsed.id.trim(), title };
    }
  } catch {
    /* Ignore malformed drag payload. */
  }
  return null;
}

function dataTransferTypes(data: DataTransfer | null | undefined): string[] {
  return Array.from(data?.types ?? []);
}

type ExecutionInputs = BackendComponents['schemas']['AgentExecutionInputs'];

function mergeExecutionInputs(
  current: ExecutionInputs | undefined,
  patch: Partial<ExecutionInputs>,
): ExecutionInputs | undefined {
  const next: ExecutionInputs = { ...current, ...patch };
  if (!next.inputAssetIds?.length) delete next.inputAssetIds;
  return Object.keys(next).length ? next : undefined;
}

function extractClipboardFiles(data: DataTransfer | null | undefined): File[] {
  if (!data) return [];
  if (data.files?.length) return Array.from(data.files);
  const fromItems: File[] = [];
  for (const item of Array.from(data.items ?? [])) {
    if (item.kind === 'file') {
      const file = item.getAsFile();
      if (file) fromItems.push(file);
    }
  }
  return fromItems;
}

export function useComposerAttachments({
  assetApi,
  draftRef,
  persist,
  focusInput,
  contexts,
  full,
  frozenInput,
  blocked,
  maxInputAssets,
  maxFileBytes,
}: {
  assetApi: AssetApi | undefined;
  draftRef: RefObject<AgentDraft>;
  persist: (update: (draft: AgentDraft) => AgentDraft) => boolean;
  focusInput: () => void;
  contexts: Attachment[];
  full: boolean;
  frozenInput: boolean;
  blocked: boolean;
  maxInputAssets: number;
  maxFileBytes: number;
}) {
  const [attachmentError, setAttachmentError] = useState<string | null>(null);
  const [documentDrag, setDocumentDrag] = useState(false);
  const dragDepth = useRef(0);

  const uploadController = useMemo(() => (assetApi ? new AssetUploadController(assetApi) : null), [assetApi]);
  const [pendingUploads, setPendingUploads] = useState<readonly AssetUploadSnapshot[]>([]);
  useEffect(() => {
    if (!uploadController) {
      setPendingUploads([]);
      return;
    }
    setPendingUploads(uploadController.all());
    const unsubscribe = uploadController.subscribe(() => setPendingUploads(uploadController.all()));
    return () => {
      unsubscribe();
      uploadController.dispose();
    };
  }, [uploadController]);
  const resetAttachments = useCallback(() => {
    setAttachmentError(null);
    dragDepth.current = 0;
    setDocumentDrag(false);
    for (const pendingUpload of uploadController?.all() ?? []) {
      uploadController?.remove(pendingUpload.id);
    }
  }, [uploadController]);
  function removeUploadedFile(id: string) {
    if (frozenInput) return;
    persist(prev => {
      const nextAssets = (prev.inputAssets ?? []).filter(item => item.id !== id);
      const nextIds = nextAssets.map(item => item.id);
      return {
        ...prev,
        inputAssets: nextAssets,
        options: {
          ...prev.options,
          executionInputs: mergeExecutionInputs(prev.options?.executionInputs, {
            inputAssetIds: nextIds,
          }),
        },
      };
    });
  }
  function startFileUploads(fileList: File[], errors: string[] = []) {
    if (!uploadController || blocked || draftRef.current.operationId || draftRef.current.options?.workflow) return;

    setAttachmentError(null);
    const existingCount = (draftRef.current.inputAssets ?? []).length + uploadController.all().length;
    let remaining = maxInputAssets - existingCount;

    for (const file of fileList) {
      if (remaining <= 0) {
        errors.push(`「${file.name}」单次任务最多附加 ${maxInputAssets} 个本地文件。`);
        continue;
      }
      if (file.size <= 0) {
        errors.push(`「${file.name}」为空文件，无法上传。`);
        continue;
      }
      if (file.size > maxFileBytes) {
        const limitMb = (maxFileBytes / 1048576).toLocaleString('zh-CN', { maximumSignificantDigits: 3 });
        errors.push(`「${file.name}」超过 ${limitMb} MiB 上限。`);
        continue;
      }
      remaining--;
      const kind = file.type.startsWith('image/') ? 'image' : 'attachment';
      uploadController.start(file, kind, (_uploadId, asset) => {
        persist(latest => {
          if (latest.operationId) return latest;
          const currentAssets = latest.inputAssets ?? [];
          if (currentAssets.some(item => item.id === asset.id)) return latest;
          const nextAssets: ComposerInputAsset[] = [
            ...currentAssets,
            {
              id: asset.id,
              fileName: asset.filename,
              contentType: asset.mimeType,
              size: asset.size,
              sha256: asset.sha256,
            },
          ];
          return {
            ...latest,
            inputAssets: nextAssets,
            options: {
              ...latest.options,
              executionInputs: mergeExecutionInputs(latest.options?.executionInputs, {
                inputAssetIds: nextAssets.map(item => item.id),
              }),
            },
          };
        });
      });
    }
    if (errors.length) setAttachmentError(errors.join(' '));
  }
  const zone = useAttachmentDrop({
    disabled: blocked || !uploadController,
    maxBytes: maxFileBytes,
    receive: startFileUploads,
  });
  const dragMode: 'file' | 'document' | null = documentDrag ? 'document' : zone.dragging ? 'file' : null;
  function isPage(event: DragEvent<HTMLFormElement>) {
    return dataTransferTypes(event.dataTransfer).includes(DONTSAPP_DOCUMENT_DRAG_MIME);
  }
  function handleDragEnter(event: DragEvent<HTMLFormElement>) {
    if (!isPage(event)) return zone.root.onDragEnter?.(event);
    if (blocked) return;
    event.preventDefault();
    dragDepth.current++;
    setDocumentDrag(true);
  }
  function handleDragOver(event: DragEvent<HTMLFormElement>) {
    if (!isPage(event)) return zone.root.onDragOver?.(event);
    if (blocked) return;
    event.preventDefault();
    event.dataTransfer.dropEffect = 'copy';
  }
  function handleDragLeave(event: DragEvent<HTMLFormElement>) {
    if (!dragDepth.current) return zone.root.onDragLeave?.(event);
    if (--dragDepth.current === 0) setDocumentDrag(false);
  }
  function handlePaste(event: ClipboardEvent<HTMLTextAreaElement>) {
    const files = extractClipboardFiles(event.clipboardData);
    if (!files.length) return;
    if (!uploadController || blocked) return;
    event.preventDefault();
    startFileUploads(files);
  }
  function handleDrop(event: DragEvent<HTMLFormElement>) {
    dragDepth.current = 0;
    setDocumentDrag(false);
    if (blocked) return;
    const draggedDoc = parseDraggedDocument(event.dataTransfer);
    if (draggedDoc) {
      event.preventDefault();
      setAttachmentError(null);
      if (contexts.some(item => item.id === draggedDoc.id)) {
        focusInput();
        return;
      }
      if (full) {
        setAttachmentError('最多挂载 5 个页面或收集卡片。');
        return;
      }
      persist(prev => {
        const prevContexts = prev.options?.contexts ?? [];
        const prevCaptures = prev.options?.captures ?? [];
        if (prevContexts.some(item => item.id === draggedDoc.id) || prevContexts.length + prevCaptures.length >= 5) {
          return prev;
        }
        return {
          ...prev,
          options: {
            ...prev.options,
            contexts: [...prevContexts, draggedDoc],
          },
        };
      });
      focusInput();
      return;
    }
    if (!isPage(event)) zone.root.onDrop?.(event);
  }
  return {
    attachmentError,
    setAttachmentError,
    dragMode,
    zone,
    pendingUploads,
    canUpload: uploadController !== null,
    resetAttachments,
    removeUploadedFile,
    retryPendingUpload: (id: string) => uploadController?.retry(id),
    removePendingUpload: (id: string) => uploadController?.remove(id),
    handleDragEnter,
    handleDragOver,
    handleDragLeave,
    handlePaste,
    handleDrop,
  };
}
