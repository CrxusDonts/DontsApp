import type { EditorBlock } from './content-schema';
import { parseAssetBlockAttributes } from './tiptap/asset-block';
import { parseDiagramAttributes } from './tiptap/diagram';

export interface ImageAttributesPatch {
  assetId: string;
  filename: string;
  mimeType: string;
  size: number;
}

export interface DiagramAttributesPatch {
  sourceAssetId: string;
  previewAssetId: string;
}

/** 只校验并构造图片资源属性补丁，保留块 ID 和展示方式。 */
export function buildImageAttributes(
  node: EditorBlock,
  asset: { id: string; filename: string; mimeType: string; size: number },
): ImageAttributesPatch {
  if (node.type !== 'assetImage') throw new Error('Image replacement requires an assetImage block.');
  const current = parseAssetBlockAttributes(node.attrs);
  if (!/^image\/[a-z0-9][a-z0-9.+-]*$/i.test(asset.mimeType))
    throw new Error('Image replacement requires an image asset.');
  const attributes: ImageAttributesPatch = {
    assetId: asset.id,
    filename: asset.filename,
    mimeType: asset.mimeType,
    size: asset.size,
  };
  parseAssetBlockAttributes({ ...current, ...attributes });
  return attributes;
}

/** 只校验并构造图表资源属性补丁，保留已有图表标题。 */
export function buildDiagramAttributes(
  node: EditorBlock,
  source: { id: string; mimeType: string },
  preview: { id: string; mimeType: string },
): DiagramAttributesPatch {
  if (node.type !== 'diagram') throw new Error('Diagram replacement requires a diagram block.');
  const current = parseDiagramAttributes(node.attrs);
  if (source.mimeType !== 'text/plain' || preview.mimeType !== 'image/png') {
    throw new Error('Diagram replacement requires a text source and PNG preview.');
  }
  const attributes: DiagramAttributesPatch = {
    sourceAssetId: source.id,
    previewAssetId: preview.id,
  };
  parseDiagramAttributes({ ...current, ...attributes });
  return attributes;
}
