import 'dart:async';

import 'package:flutter/widgets.dart';

import 'package:ridlers/core/services/sessionService.dart';

/// Forwards mobile/web app visibility changes to the session timeout service.
class SessionLifecycleListener extends StatefulWidget {
  const SessionLifecycleListener({
    super.key,
    required this.sessionService,
    required this.child,
  });

  final SessionService sessionService;
  final Widget child;

  @override
  State<SessionLifecycleListener> createState() =>
      _SessionLifecycleListenerState();
}

class _SessionLifecycleListenerState extends State<SessionLifecycleListener>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      unawaited(widget.sessionService.onBackgrounded());
    } else if (state == AppLifecycleState.resumed) {
      unawaited(widget.sessionService.onForegrounded());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Marks route changes as user activity without installing a gesture listener.
class SessionActivityNavigatorObserver extends NavigatorObserver {
  SessionActivityNavigatorObserver(this.sessionService);

  final SessionService sessionService;

  void _recordActivity() {
    unawaited(sessionService.recordNavigationActivity());
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didPush(route, previousRoute);
    _recordActivity();
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didPop(route, previousRoute);
    _recordActivity();
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    super.didReplace(newRoute: newRoute, oldRoute: oldRoute);
    _recordActivity();
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didRemove(route, previousRoute);
    _recordActivity();
  }
}
