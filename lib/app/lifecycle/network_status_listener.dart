import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'package:tiebanana/app/lifecycle/app_lifecycle_hook.dart';
import 'package:tiebanana/app/global.dart';

///监听网络状态变化
class ListenNetStatus extends APPStateCallback with WidgetsBindingObserver {
  final _connectivity = Connectivity();
  Set<ConnectivityResult>? _last;
  int _event = 0;

  @override
  void afterInit() {
    WidgetsBinding.instance.addObserver(this);
    // This lifecycle hook lives for the lifetime of the app.
    _connectivity.onConnectivityChanged.listen((results) {
      _event++;
      _update(results);
    }, onError: (Object _) {});
    unawaited(_refresh());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_refresh());
  }

  Future<void> _refresh() async {
    final event = _event;
    try {
      final results = await _connectivity.checkConnectivity();
      if (event == _event) _update(results);
    } on Exception {
      // A transient platform error should not break image loading.
    }
  }

  void _update(List<ConnectivityResult> results) {
    final current = results.toSet();
    if (setEquals(_last, current)) return;
    _last = current;
    if (current.any((result) => result != ConnectivityResult.none)) {
      Global.imageNetworkChanges.value++;
    }
  }

  @override
  void onRoute(RouteSettings settings) {}

  @override
  void onHomeFormPageCreate(BuildContext context) {}
}
