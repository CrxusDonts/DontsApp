import 'dart:convert';

Map<String, dynamic> interactiveFlowFixture() {
  Map<String, dynamic> path(String label, String tone, String text) => {
    'label': label,
    'states': [
      {'tone': tone, 'text': text},
      {'tone': 'next', 'text': '下一步'},
    ],
  };
  return {
    'version': 1,
    'title': '任务中断，从哪一步继续？',
    'prompt': '提取要点后，模拟一次中断',
    'steps': ['提取要点', '核对出处'],
    'options': [
      {
        'label': '浏览器断线',
        'summary': '两种方式都继续核对出处',
        'reason': '后台进程仍在运行。',
        'paths': [path('只存进程内存', 'done', '已提取'), path('每步保存进度', 'done', '已提取')],
      },
      {
        'label': '服务重启',
        'summary': '只存进程内存需要重做',
        'reason': '内存中的结果随进程退出而丢失。',
        'paths': [
          path('只存进程内存', 'redo', '重新提取'),
          path('每步保存进度', 'done', '读回要点'),
        ],
      },
    ],
  };
}

const interactiveProseFixture = '浏览器断开连接时，独立运行的任务可以继续。';

String interactiveAnswerFixture() =>
    '$interactiveProseFixture\n\n```dontsapp-interactive\n${jsonEncode(interactiveFlowFixture())}\n```';
