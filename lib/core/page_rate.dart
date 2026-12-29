import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'dlog.dart';

/// The map holds 60 Hz; pages over it leave the rate to the phone.
class PageRate extends NavigatorObserver {
  PageRate._();
  static final PageRate I = PageRate._();
  static const _ch = MethodChannel('navigo/nav');

  int _pages = 0;
  bool _free = false;

  bool _isPage(Route<dynamic>? r) => r is PageRoute && !r.isFirst;

  void _apply() {
    final free = _pages > 0;
    if (free == _free) return;
    _free = free;
    DLog.w('rate', free ? 'page: auto' : 'map: 60');
    _ch.invokeMethod<void>('rate', free).catchError((_) {});
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (_isPage(route)) _pages++;
    _apply();
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (_isPage(route) && _pages > 0) _pages--;
    _apply();
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (_isPage(route) && _pages > 0) _pages--;
    _apply();
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    if (_isPage(oldRoute) && _pages > 0) _pages--;
    if (_isPage(newRoute)) _pages++;
    _apply();
  }
}
