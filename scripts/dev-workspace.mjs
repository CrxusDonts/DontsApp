import { runBackendPython } from './lib/run-backend-python.mjs';

// This entry never loads the old .env or starts the retired Nest server.
runBackendPython({
  scriptRelativePath: 'scripts/workspace.py',
  args: process.argv.slice(2),
  detached: true,
  missingMessage: 'Java后端未找到。请设置DONTS_BACKEND_ROOT指向后端checkout，并按其开发指南初始化。',
  errorMessage: '无法启动Java工作区，请检查Python3与后端开发环境。',
});
