import 'dart:async';

import 'package:flutter/material.dart';

/// Revalidates a visible view when the user returns to it or interacts with it.
/// Multiple interactions while a request is running are combined into one retry.
class ActiveViewRefresh extends StatefulWidget {
  const ActiveViewRefresh({
    super.key,
    required this.onRefresh,
    required this.child,
    this.enabled = true,
    this.onInteraction = true,
    this.interval = const Duration(seconds: 15),
  });

  final Future<void> Function() onRefresh;
  final Widget child;
  final bool enabled;
  final bool onInteraction;
  final Duration? interval;

  @override
  State<ActiveViewRefresh> createState() => _ActiveViewRefreshState();
}

class _ActiveViewRefreshState extends State<ActiveViewRefresh>
    with WidgetsBindingObserver {
  Timer? _poll;
  Timer? _scheduled;
  Timer? _cooldown;
  bool _refreshing = false;
  bool _queued = false;
  ModalRoute<dynamic>? _route;
  bool? _routeCurrent;

  bool get _isActive =>
      mounted &&
      widget.enabled &&
      _route?.isCurrent != false &&
      (WidgetsBinding.instance.lifecycleState == null ||
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _startPolling();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final current = ModalRoute.isCurrentOf(context) ?? true;
    _route = ModalRoute.of(context);
    final returning = _routeCurrent == false && current;
    _routeCurrent = current;
    if (returning) _requestRefresh(immediate: true);
  }

  @override
  void didUpdateWidget(covariant ActiveViewRefresh oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.interval != oldWidget.interval ||
        widget.enabled != oldWidget.enabled) {
      _startPolling();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _startPolling();
      _requestRefresh(immediate: true);
    } else {
      _poll?.cancel();
      _scheduled?.cancel();
      _scheduled = null;
      _queued = false;
    }
  }

  void _startPolling() {
    _poll?.cancel();
    final interval = widget.interval;
    if (widget.enabled && interval != null) {
      _poll = Timer.periodic(interval, (_) => _requestRefresh());
    }
  }

  void _requestRefresh({bool immediate = false}) {
    if (!_isActive) return;
    if (_refreshing || (!immediate && _cooldown?.isActive == true)) {
      _queued = true;
      return;
    }
    if (_scheduled?.isActive == true) return;
    // Run after the click's navigation or dialog action has been processed.
    _scheduled = Timer(Duration.zero, _refresh);
  }

  Future<void> _refresh() async {
    _scheduled = null;
    if (!_isActive || _refreshing) return;
    _refreshing = true;
    _queued = false;
    _cooldown?.cancel();
    _cooldown = Timer(const Duration(seconds: 2), () {
      if (_queued) _requestRefresh();
    });
    try {
      await widget.onRefresh();
    } catch (_) {
      // Keep the current view usable and retry on the next interaction.
    } finally {
      _refreshing = false;
      if (_queued) _requestRefresh();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _poll?.cancel();
    _scheduled?.cancel();
    _cooldown?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Listener(
    behavior: HitTestBehavior.translucent,
    onPointerUp: widget.enabled && widget.onInteraction
        ? (_) => _requestRefresh()
        : null,
    child: widget.child,
  );
}
