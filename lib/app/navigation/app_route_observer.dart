import 'package:flutter/widgets.dart';

/// 全局路由观察者，页面返回时通知订阅者刷新，并记录最近返回的页面名。
final PageRouteObserver appRouteObserver = PageRouteObserver();

class PageRouteObserver extends RouteObserver<ModalRoute<void>> {
  String? lastPoppedPageName;
  Route<dynamic>? currentRoute;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    currentRoute = route;
    super.didPush(route, previousRoute);
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    currentRoute = previousRoute;
    if (route is! PageRoute<dynamic>) return;
    lastPoppedPageName = route.settings.name;
    super.didPop(route, previousRoute);
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    if (identical(currentRoute, oldRoute) || currentRoute == null) {
      currentRoute = newRoute;
    }
    super.didReplace(newRoute: newRoute, oldRoute: oldRoute);
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (identical(currentRoute, route)) {
      currentRoute = previousRoute;
    }
    super.didRemove(route, previousRoute);
  }
}
