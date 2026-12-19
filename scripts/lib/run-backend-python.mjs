import { spawn } from 'node:child_process';
import { existsSync } from 'node:fs';
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

export function resolveBackendRoot() {
  const client = resolve(dirname(fileURLToPath(import.meta.url)), '../..');
  const backend = process.env.DONTS_BACKEND_ROOT ? resolve(process.env.DONTS_BACKEND_ROOT) : resolve(client, 'backend');
  return { client, backend };
}

export function runBackendPython({ scriptRelativePath, args, cwd, detached = false, missingMessage, errorMessage }) {
  const { client, backend } = resolveBackendRoot();
  const script = resolve(backend, scriptRelativePath);
  if (!existsSync(script)) throw new Error(missingMessage);

  const child = spawn('python3', [script, '--client-root', client, ...args], {
    ...(cwd ? { cwd: backend } : {}),
    stdio: 'inherit',
    ...(detached ? { detached: true } : {}),
  });
  for (const signal of ['SIGINT', 'SIGTERM']) process.on(signal, () => child.kill(signal));
  child.once('error', () => {
    console.error(errorMessage);
    process.exitCode = 1;
  });
  child.once('exit', (code, signal) => {
    process.exitCode = code ?? (signal === 'SIGINT' ? 130 : 1);
  });
}
