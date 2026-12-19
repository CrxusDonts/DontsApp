import { writeFile } from 'node:fs/promises';
import { dirname } from 'node:path';
import type { ApiSchemas } from '@dontsapp/sdk';
import { CliError } from '../errors.js';
import { ensureOutputDir } from '../files.js';
import { readTextInput } from '../input.js';
import type { CommandContext } from './context.js';

export async function runDocsAndWorkspaceCommand(ctx: CommandContext): Promise<number | undefined> {
  const { client, parsed, id, revision, input, result, setRecovery } = ctx;
  const { key, args, values, text, required, optionalText, optionalTrimmed, integer, nullable, ids } = parsed;

  switch (key) {
    case 'docs.list':
      return result(await client.documents.list());
    case 'docs.tree':
      return result(await client.documents.tree());
    case 'docs.get':
      return result(await client.documents.get(id));
    case 'docs.read': {
      const view = text('view');
      if (view !== undefined && !['text', 'markdown', 'outline'].includes(view))
        throw new CliError('usage', '--view需要text、markdown或outline。');
      const limit = integer('limit', 12000, 256);
      if (limit > 64000) throw new CliError('usage', '--limit最多64000。');
      return result(
        await client.content.read(id, {
          ...(view !== undefined ? { view: view as 'text' | 'markdown' | 'outline' } : {}),
          ...(text('limit') !== undefined ? { limit } : {}),
          ...(text('block-id') ? { blockId: required('block-id') } : {}),
          ...(text('cursor') ? { cursor: required('cursor') } : {}),
        }),
      );
    }
    case 'blocks.get':
      return result(await client.content.block(id, required('block-id')));
    case 'docs.create': {
      if (text('file') !== undefined && text('markdown-file') !== undefined)
        throw new CliError('usage', '--file与--markdown-file不能同时提供。');
      const content =
        text('file') !== undefined
          ? await input<ApiSchemas['DocumentContent']>(required('file'))
          : (
              await client.documents.previewMarkdown(
                text('markdown-file') !== undefined
                  ? await readTextInput(required('markdown-file'), 'markdown-file')
                  : '',
              )
            ).content;
      const operationId = optionalText('operation-id') ?? crypto.randomUUID();
      const frozenContent = text('file') !== undefined;
      setRecovery({
        operationId,
        replayable: frozenContent,
        nextAction: frozenContent
          ? `保留同一份原生正文和参数，使用 --operation-id ${operationId} 重试 docs create。`
          : '按标题和目标父级查找并读取新文章，核对内容。重新转换 Markdown 会分配新的块 ID，结果未明时请保留原操作号。',
      });
      return result(
        await client.documents.create({
          title: text('title') ?? '',
          content,
          operationId,
          ...(text('parent-id') !== undefined ? { parentId: nullable('parent-id')! } : {}),
          ...(text('position') !== undefined ? { position: integer('position', undefined, 0) } : {}),
        }),
      );
    }
    case 'docs.save':
      return result(
        await client.documents.save(id, {
          ...revision(),
          ...(text('title') === undefined ? {} : { title: text('title')! }),
          content: await input<ApiSchemas['DocumentContent']>(required('file')),
        }),
      );
    case 'docs.move':
      return result(
        await client.documents.move(id, {
          parentId: nullable('parent-id') ?? null,
          position: integer('position', undefined, 0),
        }),
      );
    case 'docs.trash':
      return result(await client.documents.trash(id, revision()));
    case 'docs.restore':
      return result(await client.documents.restore(id, revision()));
    case 'docs.versions':
      return result(await client.documents.versions(id, integer('limit', 50), text('cursor')));
    case 'docs.version':
    case 'docs.restore-version': {
      const version = args[1]!;
      if (!/^\d+$/.test(version) || !Number.isSafeInteger(Number(version)) || Number(version) < 1)
        throw new CliError('usage', '版本需为正整数。');
      return result(
        key === 'docs.version'
          ? await client.documents.version(id, Number(version))
          : await client.documents.restoreVersion(id, Number(version), revision().baseRevision),
      );
    }
    case 'docs.checkpoint':
      return result(
        await client.documents.checkpoint(id, {
          ...revision(),
          ...(text('summary') !== undefined ? { summary: required('summary') } : {}),
        }),
      );
    case 'docs.attachments':
      return result(await client.documents.attachments(id));
    case 'docs.attach':
    case 'docs.detach': {
      const assetId = required('asset-id');
      return result(
        key === 'docs.attach' ? await client.documents.attach(id, assetId) : await client.documents.detach(id, assetId),
      );
    }
    case 'docs.backlinks':
      return result(await client.documents.backlinks(id));
    case 'docs.outbound-links':
      return result(await client.documents.outboundLinks(id));
    case 'docs.tags':
      return result(await client.documents.tags(id));
    case 'docs.set-tags': {
      const tags = ids('tag-id');
      if (tags.length > 0 === (values.clear === true) || tags.some(tag => !tag.trim())) {
        throw new CliError('usage', '提供一个或多个 --tag-id，或用 --clear 明确清空全部标签。');
      }
      return result(await client.documents.setTags(id, tags));
    }
    case 'docs.preview-markdown':
      return result(await client.documents.previewMarkdown(await readTextInput(required('file'), 'file')));
    case 'docs.export': {
      const data = await client.documents.markdown(id);
      const file = required('out');
      await ensureOutputDir(dirname(file));
      await writeFile(file, data.markdown, { mode: 0o600, flag: 'wx' });
      return result({ ...data, markdown: undefined, file });
    }
    case 'tags.list':
      return result(await client.tags.list());
    case 'tags.create':
      return result(await client.tags.create(required('name')));
    case 'tags.rename':
      return result(await client.tags.rename(id, required('name')));
    case 'tags.delete':
      return result(await client.tags.delete(id));
    case 'search': {
      if (!id.trim()) throw new CliError('usage', '缺少搜索关键词。');
      const scope = optionalText('scope');
      if (scope !== undefined && !['documents', 'captures', 'all'].includes(scope))
        throw new CliError('usage', '--scope需documents、captures或all。');
      const searchTag = optionalTrimmed('tag');
      const rootDocumentId = optionalTrimmed('root');
      const cursor = optionalText('cursor');
      return result(
        await client.search({
          q: id,
          ...(scope !== undefined ? { scope: scope as 'documents' | 'captures' | 'all' } : {}),
          ...(searchTag !== undefined ? { tag: searchTag } : {}),
          ...(rootDocumentId !== undefined ? { rootDocumentId } : {}),
          ...(cursor !== undefined ? { cursor } : {}),
          limit: integer('limit', 20),
        }),
      );
    }
    case 'navigation.get':
      return result(await client.navigation.get());
    case 'navigation.favorite': {
      const favorite = required('favorite');
      if (!['true', 'false'].includes(favorite)) throw new CliError('usage', '--favorite需true或false。');
      return result(await client.navigation.favorite(id, favorite === 'true'));
    }
    case 'navigation.visit':
      return result(await client.navigation.visit(id));
    case 'settings.get':
      return result(await client.settings.get());
    case 'settings.patch': {
      const theme = parsed.preference('theme');
      const documentFont = parsed.preference('document-font');
      const documentWidth = parsed.preference('document-width');
      const body = {
        ...(theme && { theme }),
        ...(documentFont && { documentFont }),
        ...(documentWidth && { documentWidth }),
      };
      if (!Object.keys(body).length)
        throw new CliError('usage', '至少指定 --theme、--document-font 或 --document-width。');
      return result(await client.settings.patch(body));
    }
    default:
      return undefined;
  }
}
