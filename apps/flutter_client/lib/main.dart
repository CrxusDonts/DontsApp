import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'app/donts_app.dart';
import 'data/session.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  LicenseRegistry.addLicense(() async* {
    const notices = {
      'DesignMe': 'DesignMe-MIT.txt',
      'JetBrains Mono': 'JetBrainsMono-OFL.txt',
      'Lucide': 'Lucide.txt',
      'Third-party notices': 'third-party-notices.txt',
    };
    for (final entry in notices.entries) {
      final notice = await rootBundle.loadString('licenses/${entry.value}');
      yield LicenseEntryWithLineBreaks([entry.key], notice);
    }
  });
  const endpoint = String.fromEnvironment(
    'DONTSAPP_API_ORIGIN',
    defaultValue: 'https://app.ddonts.com',
  );
  final session = SessionController(
    origin: Uri.parse(endpoint),
    store: const KeychainSessionStore(),
  );
  runApp(DontsApp(session: session));
  unawaited(session.restore());
}
