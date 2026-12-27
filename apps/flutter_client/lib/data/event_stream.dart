import 'dart:convert';

/// Incremental UTF-8 and SSE framing shared by conversational events and
/// single model invocations. A partial event at EOF cannot complete a reply.
Stream<String> eventData(
  Stream<List<int>> bytes, {
  required int maxLength,
}) async* {
  final lines = <String>[];
  var length = 0;
  var heartbeat = false;
  await for (final line
      in bytes.transform(utf8.decoder).transform(const LineSplitter())) {
    if (line.isEmpty) {
      if (!heartbeat && lines.isNotEmpty) {
        final payload = lines.join('\n');
        if (payload.isNotEmpty) yield payload;
      }
      lines.clear();
      heartbeat = false;
      length = 0;
      continue;
    }
    length += line.length;
    if (length > maxLength) throw const FormatException('事件超出长度上限');
    if (line.startsWith('event:')) {
      heartbeat = line.substring(6).trim() == 'heartbeat';
    } else if (line.startsWith('data:')) {
      lines.add(line.substring(line.startsWith('data: ') ? 6 : 5));
    }
  }
}
