import { runBackendPython } from './lib/run-backend-python.mjs';

const kind = process.argv[2];
if (!['client', 'agent'].includes(kind)) throw new Error('Choose client or agent acceptance.');

runBackendPython({
  scriptRelativePath: `scripts/${kind === 'agent' ? 'test_agent.py' : 'test_client.py'}`,
  args: process.argv.slice(3),
  cwd: true,
  missingMessage: 'Java backend checkout is required; set DONTS_BACKEND_ROOT.',
  errorMessage: 'Java acceptance could not start.',
});
