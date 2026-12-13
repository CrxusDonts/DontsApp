import 'package:flutter/widgets.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import 'da_empty_state.dart';
import 'da_skeleton.dart';

/// Runs one read for this view. Dismissing or replacing the view discards its
/// result. Use a new key when changing the requested item in place.
class DaAsyncView<T extends Object> extends StatefulWidget {
  const DaAsyncView({
    super.key,
    required this.load,
    required this.loadingLabel,
    required this.errorLabel,
    required this.builder,
    this.pendingFrame,
  });

  final Future<T> Function() load;
  final String loadingLabel;
  final String errorLabel;
  final Widget Function(BuildContext, T) builder;
  final Widget Function(BuildContext, Widget)? pendingFrame;

  @override
  State<DaAsyncView<T>> createState() => _DaAsyncViewState<T>();
}

class _DaAsyncViewState<T extends Object> extends State<DaAsyncView<T>> {
  late Future<T> _request = Future.sync(widget.load);

  @override
  Widget build(BuildContext context) => FutureBuilder<T>(
    future: _request,
    builder: (context, snapshot) {
      if (snapshot.connectionState == ConnectionState.done &&
          !snapshot.hasError) {
        return widget.builder(context, snapshot.requireData);
      }
      final body = snapshot.connectionState == ConnectionState.done
          ? SingleChildScrollView(
              child: DaEmptyState(
                title: widget.errorLabel,
                description: '${snapshot.error}',
                action: ShadButton.outline(
                  onPressed: () => setState(() {
                    _request = Future.sync(widget.load);
                  }),
                  child: const Text('重试'),
                ),
              ),
            )
          : SingleChildScrollView(
              child: DaDetailLoading(label: widget.loadingLabel),
            );
      return widget.pendingFrame?.call(context, body) ?? body;
    },
  );
}
