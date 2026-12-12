import { realpath } from 'node:fs/promises';
import { basename, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';

declare const DONTSAPP_STANDALONE: boolean;

export async function cliInstallation() {
  if (typeof DONTSAPP_STANDALONE === 'undefined') {
    return { kind: 'source' as const, bundle: fileURLToPath(new URL('../', import.meta.url)), store: undefined };
  }
  const bundle = dirname(await realpath(process.execPath));
  const releases = dirname(bundle);
  const store = dirname(releases);
  if (basename(releases) === 'releases' && basename(store) === '.dontsapp-cli') {
    return { kind: 'managed' as const, bundle, store };
  }
  return { kind: 'portable' as const, bundle, store: undefined };
}
