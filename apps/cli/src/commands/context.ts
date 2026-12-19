import type { Client } from '@dontsapp/sdk';
import type { parseCliArguments } from '../cli-arguments.js';
import type { CommandRecovery } from '../cli-failure.js';

export type ParsedCommand = Extract<ReturnType<typeof parseCliArguments>, { kind: 'command' }>;

export interface ProfilePaths {
  config: string;
  session: string;
  uploads: string;
}

export interface CommandContext {
  client: Client;
  origin: string;
  profile: string;
  paths: ProfilePaths;
  parsed: ParsedCommand;
  id: string;
  revision: () => { baseRevision: number };
  input: <T>(file: string) => Promise<T>;
  result: (data: unknown) => number;
  setRecovery: (recovery: CommandRecovery) => void;
  setUploadRecovery: (recovery: { assetId: string; nextAction: string }) => void;
}
