import type { DragEvent, DragEventHandler } from 'react';
import { useDropzone } from 'react-dropzone';

// Internal page drags and native text editing must bypass Dropzone's preventDefault.
function filesOnly(handler: DragEventHandler<HTMLElement> | undefined) {
  return (event: DragEvent<HTMLElement>) => {
    const transfer = event.dataTransfer;
    if (
      transfer.types?.includes('Files') ||
      transfer.types?.includes('application/x-moz-file') ||
      Array.from(transfer.items ?? []).some(item => item.kind === 'file')
    )
      handler?.(event);
  };
}

type Options = {
  disabled: boolean;
  images?: boolean;
  maxBytes: number;
  receive: (files: File[], errors: string[]) => void;
};

/** A composer has its own submit, paste and keyboard semantics. Never traverse a dropped folder. */
export function useAttachmentDrop({ disabled, images, maxBytes, receive }: Options) {
  const zone = useDropzone({
    disabled,
    noClick: true,
    noKeyboard: true,
    noPaste: true,
    preventDropOnDocument: false,
    multiple: true,
    minSize: 1,
    maxSize: maxBytes,
    ...(images && { accept: { 'image/*': [] } }),
    getFilesFromEvent: async event => {
      if (Array.isArray(event)) return [];
      if ('dataTransfer' in event && event.dataTransfer) {
        return event.type === 'dragenter'
          ? Array.from(event.dataTransfer.items ?? [])
          : Array.from(event.dataTransfer.files);
      }
      const input = event.target;
      if (!(input instanceof HTMLInputElement)) return [];
      const files = Array.from(input.files ?? []);
      input.value = '';
      return files;
    },
    onDrop: (files, rejected) => {
      const errors = rejected.map(({ file, errors }) => {
        const reason = errors[0]?.code;
        if (reason === 'file-invalid-type') return '「' + file.name + '」暂仅支持图片附件。';
        if (reason === 'file-too-large')
          return (
            '「' +
            file.name +
            '」超过 ' +
            (maxBytes / 1048576).toLocaleString('zh-CN', { maximumSignificantDigits: 3 }) +
            ' MiB 上限。'
          );
        return '「' + file.name + '」为空文件或文件夹，无法上传。';
      });
      zone.clearFiles();
      receive(files, errors);
    },
    onError: () => receive([], ['无法读取附件，请重新选择文件。']),
  });
  const { ref, onDragEnter, onDragOver, onDragLeave, onDrop } = zone.getRootProps();
  return {
    root: {
      ref,
      onDragEnter: filesOnly(onDragEnter),
      onDragOver: filesOnly(onDragOver),
      onDragLeave,
      onDrop: filesOnly(onDrop),
    },
    input: zone.getInputProps({ style: { display: 'none' } }),
    fileInput: zone.inputRef,
    dragging: zone.isDragActive,
  };
}
