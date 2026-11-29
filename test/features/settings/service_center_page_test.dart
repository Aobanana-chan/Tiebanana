import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tiebanana/app/navigation/route_names.dart';
import 'package:tiebanana/core/config/constants.dart';
import 'package:tiebanana/features/browser/pages/in_app_browser_page.dart';
import 'package:tiebanana/features/settings/pages/service_center_page.dart';

String _portal(String path) => Uri(
      scheme: 'tiebaapp',
      host: 'router',
      path: '/portal',
      queryParameters: {
        'params': jsonEncode({
          'page': 'h5/openWebView',
          'pageParams': {'url': 'https://tieba.baidu.com$path'},
        }),
      },
    ).toString();

void main() {
  testWidgets('Android、iOS 和 Windows 都使用新版 HTTPS 服务中心', (tester) async {
    for (final platform in [
      TargetPlatform.android,
      TargetPlatform.iOS,
      TargetPlatform.windows,
    ]) {
      debugDefaultTargetPlatformOverride = platform;
      try {
        await tester.pumpWidget(Builder(builder: (context) {
          final entry = const ServiceCenterPage().build(context);
          final page = entry is ValueListenableBuilder<int>
              ? entry.builder(context, 0, null) as InAppBrowserPage
              : entry as InAppBrowserPage;
          expect(page.initialUrl, SERVICE_CENTER);
          expect(Uri.parse(page.initialUrl).origin, 'https://ufosdk.baidu.com');
          expect(Uri.parse(page.initialUrl).path,
              startsWith('/ufosdk/helpCenter/'));
          expect(page.initialUserScript, isNotNull);
          expect(page.onWebViewCreated, isNotNull);
          return const SizedBox();
        }));
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    }
  });

  testWidgets('Windows 服务中心将举报记录打开为站内页面，其余客户端入口提示', (tester) async {
    // 只测试应用导航，不创建真实 WebView2。
    late InAppBrowserPage page;
    late BuildContext navigationContext;
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    try {
      await tester.pumpWidget(MaterialApp(
        routes: {
          PageRouter.reportRecords: (_) => const Scaffold(body: Text('站内举报记录')),
        },
        home: Scaffold(body: Builder(builder: (context) {
          navigationContext = context;
          final builder = const ServiceCenterPage().build(context)
              as ValueListenableBuilder<int>;
          page = builder.builder(context, 0, null) as InAppBrowserPage;
          return const SizedBox();
        })),
      ));
      expect(
          await page.onNavigation(
              navigationContext,
              _portal(
                '/mo/q/hybrid-main-bawu/recordReport/hybrid',
              )),
          isFalse);
      await tester.pumpAndSettle();
      expect(find.text('站内举报记录'), findsOneWidget);
      Navigator.of(navigationContext).pop();
      await tester.pumpAndSettle();

      for (final (url, name) in [
        (_portal('/mo/q/hybrid-main-bawu/threadRecycleStation'), '删帖回收站'),
        ('com.baidu.tieba://unidispatch/accountsafe', '账号管理'),
        ('http://c.tieba.baidu.com/mo/q/userappeal', '封号申诉'),
      ]) {
        expect(await page.onNavigation(navigationContext, url), isFalse);
        await tester.pumpAndSettle();
        expect(find.text('$name将在未来版本中实现'), findsOneWidget);
        ScaffoldMessenger.of(navigationContext).removeCurrentSnackBar();
        await tester.pumpAndSettle();
      }
      expect(
          await page.onNavigation(navigationContext,
              'https://tieba.baidu.com/n/interact/complainManager'),
          isTrue);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
}
