import { describe, expect, it } from 'vitest';
import { type EditorBlock, parseEditorDocument } from '../../src/content-schema';
import { buildDiagramAttributes, buildImageAttributes } from '../../src/media-operations';

const oldId = '00000000-0000-4000-8000-000000000001';
const newId = '00000000-0000-4000-8000-000000000002';
const thirdId = '00000000-0000-4000-8000-000000000003';
const image: EditorBlock = {
  type: 'assetImage',
  attrs: {
    blockId: 'image',
    assetId: oldId,
    filename: 'old.png',
    mimeType: 'image/png',
    size: 10,
    alt: '说明',
    widthPercent: 60,
    alignment: 'right',
  },
};
describe('semantic media replacement', () => {
  it('changes file metadata while preserving image identity and presentation', () => {
    const original = structuredClone(image);
    const attributes = buildImageAttributes(image, {
      id: newId,
      filename: 'new.jpg',
      mimeType: 'image/jpeg',
      size: 20,
    });
    expect(attributes).toEqual({ assetId: newId, filename: 'new.jpg', mimeType: 'image/jpeg', size: 20 });
    const parsed = parseEditorDocument({
      type: 'doc',
      content: [{ ...image, attrs: { ...image.attrs, ...attributes } }],
    });
    expect(parsed.content?.[0]?.attrs).toMatchObject({
      blockId: 'image',
      alt: '说明',
      widthPercent: 60,
      alignment: 'right',
      assetId: newId,
    });
    expect(image).toEqual(original);
  });
  it('rejects nonimages and invalid metadata', () => {
    const asset = { id: newId, filename: 'new.png', mimeType: 'image/png', size: 20 };
    expect(() => buildImageAttributes({ ...image, type: 'attachment' }, asset)).toThrow();
    expect(() => buildImageAttributes(image, { ...asset, mimeType: 'text/plain' })).toThrow();
    expect(() => buildImageAttributes(image, { ...asset, size: -1 })).toThrow();
  });
  it('replaces diagram resources as one operation preserving title', () => {
    const diagram = {
      type: 'diagram',
      attrs: { blockId: 'd', title: '标题', sourceAssetId: null, previewAssetId: null },
    };
    const attributes = buildDiagramAttributes(
      diagram,
      { id: newId, mimeType: 'text/plain' },
      { id: thirdId, mimeType: 'image/png' },
    );
    expect(attributes).toEqual({ sourceAssetId: newId, previewAssetId: thirdId });
    expect(diagram.attrs.title).toBe('标题');
    expect(() =>
      buildDiagramAttributes(diagram, { id: newId, mimeType: 'text/plain' }, { id: newId, mimeType: 'image/png' }),
    ).toThrow();
    expect(() =>
      buildDiagramAttributes(
        { ...diagram, attrs: { ...diagram.attrs, sourceAssetId: oldId } },
        { id: newId, mimeType: 'text/plain' },
        { id: thirdId, mimeType: 'image/png' },
      ),
    ).toThrow();
    expect(() =>
      buildDiagramAttributes(diagram, { id: newId, mimeType: 'image/png' }, { id: thirdId, mimeType: 'image/png' }),
    ).toThrow();
  });
});
