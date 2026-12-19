import { readFile, writeFile } from 'node:fs/promises';
import { dirname, extname, resolve } from 'node:path';
import { uploadAsset } from '../asset-upload.js';
import { ensureOutputDir } from '../files.js';
import type { CommandContext } from './context.js';

const KNOWN_ASSET_TYPES: Record<string, string> = {
  '.png': 'image/png',
  '.jpg': 'image/jpeg',
  '.jpeg': 'image/jpeg',
  '.gif': 'image/gif',
  '.webp': 'image/webp',
  '.avif': 'image/avif',
  '.pdf': 'application/pdf',
  '.txt': 'text/plain',
  '.drawio': 'text/plain',
  '.html': 'text/html',
  '.htm': 'text/html',
  '.md': 'text/markdown',
  '.json': 'application/json',
  '.zip': 'application/zip',
};

export async function runExchangeAndAssetCommand(ctx: CommandContext): Promise<number | undefined> {
  const { client, origin, profile, paths, parsed, id, result, setRecovery, setUploadRecovery } = ctx;
  const { key, values, text, required, ids } = parsed;

  switch (key) {
    case 'exchange.preview':
    case 'exchange.confirm': {
      const file = required('file');
      const out = text('out') !== undefined ? required('out') : undefined;
      const files = [
        {
          filename: file.split(/[\\/]/).pop()!,
          mimeType: file.endsWith('.zip') ? 'application/zip' : 'text/markdown',
          bytes: new Uint8Array(await readFile(file)),
        },
      ];
      let data;
      if (key === 'exchange.preview') {
        data = await client.exchange.preview(files);
      } else {
        const digest = required('digest');
        const operationId = required('operation-id');
        setRecovery({
          operationId,
          replayable: true,
          nextAction: `用 exchange operation ${operationId} 查询状态。重试 exchange confirm 时保留原文件、--digest ${digest} 和 --operation-id ${operationId}。`,
        });
        data = await client.exchange.confirm(files, digest, operationId);
      }
      if (out !== undefined) {
        await ensureOutputDir(dirname(out));
        await writeFile(out, `${JSON.stringify(data, null, 2)}\n`, { flag: 'wx', mode: 0o600 });
      }
      return result(data);
    }
    case 'exchange.operation':
      return result(await client.exchange.operation(id));
    case 'exchange.export': {
      const file = required('out');
      const bytes = await client.exchange.export({
        documentIds: ids('document-id'),
        includeDescendants: values['include-descendants'] === true,
      });
      await ensureOutputDir(dirname(file));
      await writeFile(file, bytes, { flag: 'wx', mode: 0o600 });
      return result({ file, size: bytes.length });
    }
    case 'assets.get':
      return result(await client.assets.metadata(id));
    case 'assets.upload': {
      const inspected = {
        filename: id.split(/[\\/]/).pop()!,
        mimeType: text('mime-type') ?? KNOWN_ASSET_TYPES[extname(id).toLowerCase()] ?? 'application/octet-stream',
        bytes: new Uint8Array(await readFile(id)),
      };
      return result(
        await uploadAsset(client, inspected, {
          origin,
          path: id,
          directory: paths.uploads,
          ...(text('resume-asset-id') ? { resumeAssetId: required('resume-asset-id') } : {}),
          onCheckpoint: assetId => {
            const command = [
              'dontsapp',
              '--config-dir',
              resolve(dirname(dirname(paths.config))),
              '--profile',
              profile,
              '--server',
              origin,
              'assets',
              'upload',
              resolve(id),
              '--mime-type',
              inspected.mimeType,
              '--resume-asset-id',
              assetId,
            ]
              .map(value => `'${value.replaceAll("'", "'\\''")}'`)
              .join(' ');
            setUploadRecovery({ assetId, nextAction: `保留本机文件，用同一账号恢复附件：${command}` });
          },
        }),
      );
    }
    case 'assets.download': {
      const file = required('out');
      const bytes = await client.assets.download(id);
      await ensureOutputDir(dirname(file));
      await writeFile(file, bytes, { mode: 0o600, flag: 'wx' });
      return result({ id, file, size: bytes.length });
    }
    default:
      return undefined;
  }
}
