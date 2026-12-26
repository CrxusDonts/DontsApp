part of 'agent_thread_view.dart';

typedef AgentHistoryWindow = ({
  int prepended,
  Widget? header,
  VoidCallback? load,
});

Widget _agentThreadStream({
  required AgentHistoryWindow? history,
  required ScrollController controller,
  required ScrollPhysics physics,
  required EdgeInsets padding,
  required SliverChildBuilderDelegate childrenDelegate,
}) {
  const key = ValueKey('agent-message-stream');
  if (history == null) {
    return ListView.custom(
      key: key,
      controller: controller,
      physics: physics,
      padding: padding,
      childrenDelegate: childrenDelegate,
    );
  }

  // List items have variable heights, so a difference of estimated scroll
  // extents cannot preserve a reading position. Earlier pages grow upward
  // from the same sliver origin while streamed replies grow downward.
  const center = ValueKey('agent-recent-messages');
  final split = history.prepended;
  final builder = childrenDelegate.builder;
  int? index(Key key, {required bool earlier}) {
    final absolute = childrenDelegate.findChildIndexCallback?.call(key);
    if (absolute == null || (absolute < split) != earlier) return null;
    return earlier ? split - 1 - absolute : absolute - split;
  }

  return NotificationListener<ScrollNotification>(
    onNotification: (event) {
      if (history.load != null &&
          event.depth == 0 &&
          event.metrics.extentBefore <= 220 &&
          ((event is ScrollUpdateNotification &&
                  (event.scrollDelta ?? 0) < 0) ||
              (event is OverscrollNotification && event.overscroll < 0))) {
        WidgetsBinding.instance.addPostFrameCallback(
          (_) => history.load?.call(),
        );
      }
      return false;
    },
    child: CustomScrollView(
      key: key,
      controller: controller,
      physics: physics,
      center: center,
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.only(top: padding.top),
            child: history.header,
          ),
        ),
        SliverPadding(
          padding: EdgeInsets.symmetric(horizontal: padding.left),
          sliver: SliverList(
            delegate: SliverChildBuilderDelegate(
              (context, i) => builder(context, split - 1 - i),
              childCount: split,
              findChildIndexCallback: (key) => index(key, earlier: true),
            ),
          ),
        ),
        SliverPadding(
          key: center,
          padding: padding.copyWith(top: 0),
          sliver: SliverList(
            delegate: SliverChildBuilderDelegate(
              (context, i) => builder(context, split + i),
              childCount: childrenDelegate.childCount! - split,
              findChildIndexCallback: (key) => index(key, earlier: false),
            ),
          ),
        ),
      ],
    ),
  );
}

class _FollowLatestPhysics extends ScrollPhysics {
  const _FollowLatestPhysics({required this.shouldFollow, super.parent});

  final bool Function() shouldFollow;

  @override
  _FollowLatestPhysics applyTo(ScrollPhysics? ancestor) => _FollowLatestPhysics(
    shouldFollow: shouldFollow,
    parent: buildParent(ancestor),
  );

  @override
  double adjustPositionForNewDimensions({
    required ScrollMetrics oldPosition,
    required ScrollMetrics newPosition,
    required bool isScrolling,
    required double velocity,
  }) {
    if (shouldFollow() &&
        !isScrolling &&
        newPosition.maxScrollExtent.isFinite) {
      return newPosition.maxScrollExtent;
    }
    return super.adjustPositionForNewDimensions(
      oldPosition: oldPosition,
      newPosition: newPosition,
      isScrolling: isScrolling,
      velocity: velocity,
    );
  }
}
