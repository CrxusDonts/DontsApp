// Shares Flutter Material primitives with workspace screens.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../../data/api_client.dart';
import '../../ui/core/ui_core.dart';

enum AgentSettingsLayout { dialog, inlineTabs, inlineSingle }

/// A settings section owns its requests, errors and any pending writes while tabs change.
abstract class AgentSettingsSection extends ChangeNotifier {
  AgentSettingsSection(this._api);

  final ApiClient Function() _api;
  ApiClient get api => _api();
  bool loading = false;
  String? error;
  bool _disposed = false;
  bool get active => !_disposed;

  Future<void> read();

  List<Widget> content(BuildContext context, AgentSettingsLayout layout);

  void update(VoidCallback change) {
    if (!active) return;
    change();
    notifyListeners();
  }

  Future<void> load() async {
    if (!active) return;
    update(() {
      loading = true;
      error = null;
    });
    try {
      await read();
    } catch (failure) {
      if (active) error = '$failure';
    } finally {
      update(() => loading = false);
    }
  }

  Future<bool> action(Future<Object?> Function() send) async {
    if (!active || loading) return false;
    update(() {
      loading = true;
      error = null;
    });
    try {
      await send();
      await load();
      return true;
    } catch (failure) {
      update(() {
        error = '$failure';
        loading = false;
      });
      return false;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

Widget agentSettingsHeading(
  BuildContext context,
  AgentSettingsLayout layout,
  String title,
  String description, {
  List<Widget> actions = const <Widget>[],
}) {
  final kb = context.kb;
  final controls = Wrap(
    alignment: WrapAlignment.end,
    crossAxisAlignment: WrapCrossAlignment.center,
    spacing: 4,
    runSpacing: 4,
    children: actions,
  );
  if (layout == AgentSettingsLayout.inlineSingle) {
    if (actions.isEmpty) return const SizedBox.shrink();
    return Padding(padding: const EdgeInsets.only(bottom: 12), child: controls);
  }
  final caption = Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (layout == AgentSettingsLayout.dialog) ...[
        Text(
          title,
          style: kb.uiTextStyle(fontSize: 17, fontWeight: FontWeight.w500),
        ),
        const SizedBox(height: 4),
      ],
      Text(
        description,
        style: kb.uiTextStyle(fontSize: 12.5, height: 1.5, color: kb.ink2),
      ),
    ],
  );
  return Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: actions.isEmpty
        ? caption
        : LayoutBuilder(
            builder: (_, size) => size.maxWidth < 420
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [caption, const SizedBox(height: 8), controls],
                  )
                : Row(
                    children: [
                      Expanded(child: caption),
                      const SizedBox(width: 12),
                      controls,
                    ],
                  ),
          ),
  );
}
