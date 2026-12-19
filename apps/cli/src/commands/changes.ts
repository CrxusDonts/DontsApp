import { loadPrepared, makePrepared, prepareMedia, verifyBinding } from '../content.js';
import { validatePlan } from '../edit-schema.js';
import { CliError } from '../errors.js';
import { writeJsonAtomic } from '../files.js';
import type { CommandContext } from './context.js';

export async function runChangesCommand(ctx: CommandContext): Promise<number | undefined> {
  const { client, origin, parsed, id, revision, input, result, setRecovery } = ctx;
  const { key, text, required, optionalTrimmed } = parsed;

  switch (key) {
    case 'changes.prepare':
    case 'media.prepare': {
      let plan;
      if (key === 'media.prepare') {
        required('out');
        const assetId = optionalTrimmed('asset-id');
        plan = await prepareMedia(client, id, required('block-id'), {
          ...(assetId ? { assetId } : {}),
          ...(text('source-asset-id') ? { sourceAssetId: required('source-asset-id') } : {}),
          ...(text('preview-asset-id') ? { previewAssetId: required('preview-asset-id') } : {}),
        });
      } else {
        const raw = await input<unknown>(required('file'));
        if (Array.isArray(raw)) {
          plan = validatePlan({
            operationId: text('operation-id') ?? crypto.randomUUID(),
            ...revision(),
            ...(text('title') !== undefined ? { title: text('title') } : {}),
            operations: raw,
          });
        } else {
          plan = validatePlan(raw);
          if (text('base-revision') !== undefined && revision().baseRevision !== plan.baseRevision)
            throw new CliError('usage', '--base-revision与计划不一致。');
          if (text('operation-id') !== undefined && required('operation-id') !== plan.operationId)
            throw new CliError('usage', '--operation-id与计划不一致。');
          if (text('title') !== undefined && required('title') !== plan.title)
            throw new CliError('usage', '--title与计划不一致。');
        }
      }
      const user = await client.auth.me();
      const preview = await client.edits.preview(id, plan);
      const prepared = makePrepared(origin, user.id, id, plan, preview);
      if (text('out')) {
        const file = required('out');
        await writeJsonAtomic(file, prepared);
        return result({
          documentId: id,
          baseRevision: plan.baseRevision,
          operationId: plan.operationId,
          digest: prepared.digest,
          preview: prepared.preview,
          file,
        });
      }
      return result(prepared);
    }
    case 'changes.preview':
    case 'changes.commit': {
      const prepared = loadPrepared(await input<unknown>(required('file')));
      await verifyBinding(client, origin, prepared);
      if (key === 'changes.preview') {
        const preview = await client.edits.preview(prepared.documentId, prepared.plan);
        if (preview.digest !== prepared.digest || preview.resultHash !== prepared.preview.resultHash)
          throw new CliError('conflict', '预览已变化；请重新读取并 prepare，不能自动重基。', {
            nextAction: '重新读取最新文章并运行 changes prepare 生成新计划。',
          });
        return result(preview);
      }
      setRecovery({
        operationId: prepared.plan.operationId,
        replayable: true,
        nextAction:
          '保留原 prepared 文件，使用 changes commit --file <同一原文件> 重试，不要修改计划或更换 operationId。',
      });
      const cancellation = new AbortController();
      const cancel = () => cancellation.abort();
      process.once('SIGINT', cancel);
      try {
        return result(await client.edits.commit(prepared.documentId, prepared, { signal: cancellation.signal }));
      } finally {
        process.removeListener('SIGINT', cancel);
      }
    }
    default:
      return undefined;
  }
}
