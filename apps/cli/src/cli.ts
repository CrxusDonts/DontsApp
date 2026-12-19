import { homedir } from 'node:os';
import { join } from 'node:path';
import { createClient, type SessionRecord, type SessionStore } from '@dontsapp/sdk';
import { openBrowser } from './browser.js';
import { parseCliArguments } from './cli-arguments.js';
import { type CommandRecovery, resolveCliFailure } from './cli-failure.js';
import { runCaptureCommand } from './commands/captures.js';
import { runChangesCommand } from './commands/changes.js';
import type { CommandContext, ProfilePaths } from './commands/context.js';
import { runDocsAndWorkspaceCommand } from './commands/docs.js';
import { runExchangeAndAssetCommand } from './commands/exchange.js';
import { editSchema } from './edit-schema.js';
import { CliError, normalizeBaseUrl } from './errors.js';
import { parseLocalJson, readJsonFile, writeAtomic, writeJsonAtomic } from './files.js';
import { readTextInput } from './input.js';
import { isValidProfileName } from './paths.js';
import { SESSION_LOCK_OPTIONS, withFileLock } from './session-store.js';
import { bundledSkills, installSkills } from './skills.js';
import { updateCli } from './update.js';

export const CLI_VERSION = '0.8.3';

interface Config {
  protocol: 'java-opaque-v1';
  currentProfile: string;
  profiles: Record<string, { baseUrl: string }>;
}
interface Dependencies {
  fetch?: typeof globalThis.fetch;
  stdout?: (text: string) => void;
  stderr?: (text: string) => void;
}

export function profilePaths(configDir: string | undefined, profile: string): ProfilePaths {
  if (!isValidProfileName(profile)) throw new CliError('usage', '无效profile名称。');
  const root = join(
    configDir ?? join(process.env.XDG_CONFIG_HOME?.trim() || join(homedir(), '.config'), 'dontsapp'),
    'java-v1',
  );
  return {
    config: join(root, 'config.json'),
    session: join(root, 'profiles', profile, 'session.json'),
    uploads: join(root, 'profiles', profile, 'pending-uploads'),
  };
}

function fileStore(file: string): SessionStore {
  return {
    read: () => readJsonFile<SessionRecord>(file),
    write: value => writeJsonAtomic(file, value),
    clear: () => writeAtomic(file, ''),
    withExclusiveLock: action => withFileLock(file, SESSION_LOCK_OPTIONS, action),
  };
}

export async function main(argv: string[], deps: Dependencies = {}): Promise<number> {
  let uploadRecovery: { assetId: string; nextAction: string } | undefined;
  let recovery: CommandRecovery | undefined;
  const stdout =
    deps.stdout ??
    (text => {
      process.stdout.write(text);
    });
  const stderr =
    deps.stderr ??
    (text => {
      process.stderr.write(text);
    });
  try {
    const parsed = parseCliArguments(argv, CLI_VERSION);
    if (parsed.kind === 'output') {
      stdout(parsed.output);
      return 0;
    }
    const { key, args, values, text, required, optionalTrimmed, integer } = parsed;
    const id = args[0]!;
    const result = (data: unknown) => {
      stdout(`${JSON.stringify({ schemaVersion: 1, protocol: 'java-opaque-v1', ok: true, data }, null, 2)}\n`);
      return 0;
    };
    if (key === 'update') {
      const interactive = process.stdout.isTTY && process.stderr.isTTY && !process.env.CI && !text('format');
      const checkOnly = values.check === true;
      if (interactive) stderr(checkOnly ? '正在检查 CLI 稳定版…\n' : '正在检查版本，有新版时将下载并校验安装包…\n');
      const update = await updateCli(CLI_VERSION, checkOnly, deps.fetch);
      if (interactive) {
        const message =
          update.status === 'updated'
            ? `已升级到 DontsApp CLI ${update.currentVersion}。`
            : update.status === 'available' && 'nextAction' in update
              ? `发现新版 ${update.latestVersion}。${update.nextAction}`
              : update.status === 'ahead'
                ? `当前版本 ${update.currentVersion} 高于已发布的稳定版。`
                : `已是最新稳定版 ${update.currentVersion}。`;
        stderr(message + '\n');
      }
      return result(update);
    }
    if (key === 'skills.install') return result(await installSkills(optionalTrimmed('agent'), optionalTrimmed('dir')));
    if (key === 'skills.list' || key === 'skills.show') {
      const skills = await bundledSkills();
      if (key === 'skills.list')
        return result(skills.map(({ name, description, path }) => ({ name, description, path })));
      const skill = skills.find(item => item.name === id);
      if (!skill)
        throw new CliError('not_found', '未知 Skill。', { nextAction: '用 dontsapp skills list 查看随包目录。' });
      return result({ name: skill.name, content: skill.content });
    }
    if (key === 'schema.edits') return result(editSchema(optionalTrimmed('operation')));

    const defaultPaths = profilePaths(text('config-dir'), 'default');
    const saved = await readJsonFile<Config>(defaultPaths.config);
    const config: Config =
      saved?.protocol === 'java-opaque-v1'
        ? saved
        : { protocol: 'java-opaque-v1', currentProfile: 'default', profiles: {} };
    const profile = text('profile') ?? config.currentProfile;
    const paths = profilePaths(text('config-dir'), profile);

    if (key === 'config.use') {
      if (!isValidProfileName(id)) throw new CliError('usage', '无效profile名称。');
      const origin = normalizeBaseUrl(required('server'));
      await withFileLock(paths.config, SESSION_LOCK_OPTIONS, async () => {
        const latest = (await readJsonFile<Config>(paths.config)) ?? config;
        latest.currentProfile = id;
        latest.profiles[id] = { baseUrl: origin };
        await writeJsonAtomic(paths.config, latest);
      });
      return result({ profile: id, server: origin });
    }
    if (key === 'config.list') return result(config);

    const configuredOrigin = text('server') ?? config.profiles[profile]?.baseUrl;
    const origin = configuredOrigin ? normalizeBaseUrl(configuredOrigin) : undefined;
    const persistence = fileStore(paths.session);
    if (key === 'auth.status' && !origin) return result({ state: 'logged_out', protocol: 'java-opaque-v1' });
    if (!origin) throw new CliError('usage', '请先使用 config use <profile> --server <origin> 配置服务地址。');

    const client = createClient({
      baseUrl: origin,
      sessionStore: persistence,
      ...(deps.fetch ? { fetch: deps.fetch } : {}),
      timeoutMs: integer('timeout', 30) * 1000,
    });

    if (key.startsWith('captures.')) {
      const data = await runCaptureCommand(client.captures, parsed, next => {
        recovery = next;
      });
      return result(data);
    }

    if (key === 'auth.status') {
      const user = await client.auth.storedIdentity();
      return result({ state: user ? 'active' : 'logged_out', user, server: origin });
    }
    if (key === 'auth.logout') {
      await client.auth.logout();
      return result(null);
    }
    if (key === 'auth.login') {
      const grant = await client.auth.device.start(text('name') ?? 'DontsApp CLI');
      stderr(`请在浏览器确认设备请求：${grant.verificationUriComplete}\n确认码：${grant.userCode}（10分钟内有效）\n`);
      if (!values['no-browser']) await openBrowser(grant.verificationUriComplete);
      const signal = new AbortController();
      const cancel = () => signal.abort();
      process.once('SIGINT', cancel);
      try {
        const user = await client.auth.device.awaitApproval(grant, { signal: signal.signal });
        await withFileLock(paths.config, SESSION_LOCK_OPTIONS, async () => {
          const latest = (await readJsonFile<Config>(paths.config)) ?? config;
          latest.profiles[profile] = { baseUrl: normalizeBaseUrl(origin) };
          latest.currentProfile = profile;
          await writeJsonAtomic(paths.config, latest);
        });
        return result({ user, server: origin });
      } finally {
        process.off('SIGINT', cancel);
      }
    }

    const ctx: CommandContext = {
      client,
      origin,
      profile,
      paths,
      parsed,
      id,
      revision: () => ({ baseRevision: integer('base-revision') }),
      input: async <T>(file: string) => parseLocalJson<T>(await readTextInput(file, 'file')),
      result,
      setRecovery: next => {
        recovery = next;
      },
      setUploadRecovery: next => {
        uploadRecovery = next;
      },
    };

    for (const handler of [runChangesCommand, runDocsAndWorkspaceCommand, runExchangeAndAssetCommand]) {
      const code = await handler(ctx);
      if (code !== undefined) return code;
    }

    throw new CliError('internal', `未知命令：${key}`);
  } catch (error) {
    const failure = resolveCliFailure(error, uploadRecovery, recovery);
    stderr(`${JSON.stringify({ schemaVersion: 1, protocol: 'java-opaque-v1', ok: false, error: failure.payload })}\n`);
    return failure.exitCode;
  }
}
