const completed = [
  { text: '已完成', tone: 'done' },
  { text: '已完成', tone: 'done' },
  { text: '下一步', tone: 'next' },
  { text: '待执行', tone: 'idle' },
];

export const recoveryDemo = {
  version: 1,
  title: '任务中断，从哪一步继续？',
  prompt: '提取要点后，模拟一次中断',
  steps: ['读取资料', '提取要点', '核对出处', '写成笔记'],
  options: [
    {
      label: '浏览器断线',
      summary: '两种方案都能继续。',
      reason: '任务在后台独立运行。断线只影响查看进度，重连后就能看到后续结果。',
      paths: [
        { label: '只存进程内存', states: completed },
        { label: '每步保存进度', states: completed },
      ],
    },
    {
      label: '服务重启',
      summary: '重启后，内存里的进度会丢失。',
      reason: '如果每步都存盘，就能读回之前提取的要点，从核对出处继续。',
      paths: [
        {
          label: '只存进程内存',
          states: [
            { text: '需重做', tone: 'redo' },
            { text: '需重做', tone: 'redo' },
            { text: '待执行', tone: 'idle' },
            { text: '待执行', tone: 'idle' },
          ],
        },
        { label: '每步保存进度', states: completed },
      ],
    },
  ],
};

export const refreshDemo = {
  version: 1,
  title: '刷新间隔如何改变请求数？',
  prompt: '改变刷新间隔',
  unit: '次/小时',
  options: [
    {
      label: '每 15 分钟',
      summary: '每小时发送 400 次。',
      reason: '假设有 100 个订阅，每个每小时刷新 4 次。',
      bars: [{ label: '请求次数', value: 400 }],
    },
    {
      label: '每 30 分钟',
      summary: '每小时发送 200 次。',
      reason: '同样的 100 个订阅，每个每小时刷新 2 次。',
      bars: [{ label: '请求次数', value: 200 }],
    },
  ],
};

export function interactiveAnswer(text: string, demo: unknown) {
  return [text, '', '```dontsapp-interactive', JSON.stringify(demo), '```'].join('\n');
}
