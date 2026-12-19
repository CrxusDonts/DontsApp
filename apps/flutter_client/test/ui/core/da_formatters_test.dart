import 'package:dontsapp_client/ui/core/da_formatters.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'daNonEmptyString trims non-blank strings and returns null otherwise',
    () {
      expect(daNonEmptyString('  hello  '), 'hello');
      expect(daNonEmptyString('   '), isNull);
      expect(daNonEmptyString(null), isNull);
      expect(daNonEmptyString(42), isNull);
    },
  );

  test(
    'daFormatIsoDate and daFormatTimeHm zero-pad calendar and clock parts',
    () {
      final dt = DateTime(2026, 3, 5, 8, 7);
      expect(daFormatIsoDate(dt), '2026-03-05');
      expect(daFormatTimeHm(dt), '08:07');
      expect(daFormatShortDateTime24(dt), '2026/3/5 08:07');
    },
  );

  test(
    'daTruncateChars preserves grapheme clusters and collapses whitespace',
    () {
      expect(
        daTruncateChars('  你好   世界测试  ', 4, collapseWhitespace: true),
        '你好 世…',
      );
      expect(daTruncateChars('short', 10), 'short');
    },
  );

  test(
    'daFormatRawJson pretty-prints valid JSON and preserves invalid input',
    () {
      expect(daFormatRawJson('{"a":1}'), '{\n  "a": 1\n}');
      expect(daFormatRawJson('plain text'), 'plain text');
    },
  );

  test('token and duration formatters keep exact contract', () {
    expect(daFormatCompactTokens(420), '420');
    expect(daFormatCompactTokens(12400), '12.4k');
    expect(daFormatCompactTokens(128000), '128k');
    expect(daFormatCompactTokens(1000000), '1M');
    expect(daFormatContextWindowTokens(128000), '128k');
    expect(daFormatContextWindowTokens(1000000), '1M');
    expect(daFormatCompactDuration(0), '');
    expect(daFormatCompactDuration(605000), '10m 5s');
    expect(daFormatChineseDuration(125000), '2 分 5 秒');
    expect(daFormatStepDuration(42), '42ms');
    expect(daFormatStepDuration(1250), '1.3s');
  });

  test(
    'daParseSafeExternalUri validates http/https and optional mailto links',
    () {
      expect(
        daParseSafeExternalUri('  https://example.com/a?x=1  ')?.toString(),
        'https://example.com/a?x=1',
      );
      expect(
        daParseSafeExternalUri('http://localhost:8080/path')?.host,
        'localhost',
      );
      expect(daParseSafeExternalUri(Uri.https('example.com', '/ok')), isNotNull);

      expect(daParseSafeExternalUri(null), isNull);
      expect(daParseSafeExternalUri('   '), isNull);
      expect(daParseSafeExternalUri(123), isNull);
      expect(daParseSafeExternalUri('javascript:alert(1)'), isNull);
      expect(daParseSafeExternalUri('file:///etc/passwd'), isNull);
      expect(daParseSafeExternalUri('https://'), isNull);
      expect(daParseSafeExternalUri('https://user:pass@example.com'), isNull);
      expect(daParseSafeExternalUri('https://user@example.com'), isNull);

      expect(daParseSafeExternalUri('mailto:writer@example.com'), isNull);
      expect(
        daParseSafeExternalUri('mailto:writer@example.com', allowMailto: true)
            ?.path,
        'writer@example.com',
      );
      expect(
        daParseSafeExternalUri(
          'mailto://evil.com/writer@example.com',
          allowMailto: true,
        ),
        isNull,
      );
      expect(
        daParseSafeExternalUri('mailto:no-at-sign', allowMailto: true),
        isNull,
      );
    },
  );
}
