import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'app/dontskb_app.dart';
import 'data/session.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  LicenseRegistry.addLicense(() async* {
    const notices = {
      'DesignMe': 'DesignMe-MIT.txt',
      'JetBrains Mono': 'JetBrainsMono-OFL.txt',
      'Third-party notices': 'third-party-notices.txt',
    };
    for (final entry in notices.entries) {
      final notice = await rootBundle.loadString('licenses/${entry.value}');
      yield LicenseEntryWithLineBreaks([entry.key], notice);
    }
  });
  const endpoint = String.fromEnvironment(
    'DONTSKB_API_ORIGIN',
    defaultValue: 'https://kb.ddonts.com',
  );
  final session = SessionController(
    origin: Uri.parse(endpoint),
    store: const KeychainSessionStore(),
  );
  runApp(DontsKbApp(session: session));
  unawaited(session.restore());
}
