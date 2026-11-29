import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:tiebanana/app/navigation/link_router.dart';
import 'package:tiebanana/app/navigation/route_names.dart';
import 'package:tiebanana/core/config/constants.dart';
import 'package:tiebanana/core/platform/browser_url.dart';
import 'package:tiebanana/core/platform/platform_capabilities.dart';
import 'package:tiebanana/features/account/data/account_store.dart';
import 'package:tiebanana/features/browser/pages/in_app_browser_page.dart';
import 'package:tiebanana/features/settings/data/service_center_session.dart';

const _tiebaHelpCenter =
    'https://ufosdk.baidu.com/ufosdk/helpCenter/qtbMBmwrIBtM25TGeonQxQ%3D%3D';
const _actionHandler = 'tiebananaSelfService';

final _selfServiceScript = UserScript(
  injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START,
  source: '''
(() => {
  if (window.top !== window || location.origin !== 'https://ufosdk.baidu.com' ||
      decodeURIComponent(location.pathname) !==
        '/ufosdk/helpCenter/qtbMBmwrIBtM25TGeonQxQ==') return;
  const actions = new Map([
    ['举报记录', 'reports'], ['删贴回收站', 'recycle'], ['删帖回收站', 'recycle'],
    ['账号管理', 'account'], ['封号申诉', 'appeal'],
  ]);
  let pending;
  const dispatch = () => {
    const bridge = window.flutter_inappwebview;
    if (!pending || typeof bridge?.callHandler !== 'function') return;
    const action = pending;
    pending = undefined;
    bridge.callHandler('$_actionHandler', action);
  };
  window.addEventListener('flutterInAppWebViewPlatformReady', dispatch);
  document.addEventListener('click', (event) => {
    const label = event.target.closest?.('.service-item')
      ?.querySelector('.service-name')?.textContent.trim();
    const action = actions.get(label);
    if (!action) return;
    event.preventDefault();
    event.stopImmediatePropagation();
    pending = action;
    dispatch();
  }, true);
})();
''',
);

class ServiceCenterPage extends StatelessWidget {
  const ServiceCenterPage({super.key});

  static void _handleAction(BuildContext context, String action) {
    if (!context.mounted || ModalRoute.of(context)?.isCurrent == false) return;
    if (action == 'reports') {
      Navigator.of(context).pushNamed(PageRouter.reportRecords);
      return;
    }
    final name = switch (action) {
      'recycle' => '删帖回收站',
      'account' => '账号管理',
      'appeal' => '封号申诉',
      'native' => '此功能',
      _ => null,
    };
    if (name == null) return;
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text('$name将在未来版本中实现')));
  }

  static Future<bool> _onNavigation(BuildContext context, String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null) return false;
    String? action;
    var destination = uri;
    if (uri.isScheme('tiebaapp') &&
        uri.host == 'router' &&
        uri.path == '/portal') {
      try {
        final params = jsonDecode(uri.queryParameters['params'] ?? '');
        if (params is Map && params['page'] == 'h5/openWebView') {
          final pageParams = params['pageParams'];
          final target = pageParams is Map ? pageParams['url'] : null;
          if (target is String) destination = Uri.tryParse(target) ?? uri;
        }
      } on FormatException {
        // 无法识别的客户端入口交给下方的提示处理。
      }
    }
    if (destination.isScheme('http') || destination.isScheme('https')) {
      action = switch ((destination.host, destination.path)) {
        ('tieba.baidu.com', '/mo/q/hybrid-main-bawu/recordReport/hybrid') ||
        ('help.baidu.com', '/tousu/wise/myjubao') =>
          'reports',
        ('tieba.baidu.com', '/mo/q/hybrid-main-bawu/threadRecycleStation') ||
        ('tieba.baidu.com', '/mo/q/pmc') =>
          'recycle',
        ('c.tieba.baidu.com', '/mo/q/userappeal') => 'appeal',
        _ => null,
      };
    }
    if (!isWindows && action != 'reports') {
      return AppUtil.handleWebViewNavigation(context, url);
    }
    if (action == null &&
        (uri.isScheme('tiebaapp') || uri.isScheme('com.baidu.tieba')) &&
        BrowserUrl.tiebaDeepLink(uri) == null) {
      action = uri.isScheme('com.baidu.tieba') &&
              uri.host == 'unidispatch' &&
              uri.path == '/accountsafe'
          ? 'account'
          : 'native';
    }
    if (action == null) return AppUtil.handleWebViewNavigation(context, url);
    _handleAction(context, action);
    return false;
  }

  @override
  Widget build(BuildContext context) {
    if (!isWindows) {
      return const InAppBrowserPage(
        initialUrl: SERVICE_CENTER,
        title: '服务中心',
        onNavigation: _onNavigation,
      );
    }
    final uri = Uri.parse(_tiebaHelpCenter);
    return ValueListenableBuilder<int>(
      valueListenable: AccountStore.changes,
      builder: (context, revision, _) => InAppBrowserPage(
        key: ValueKey(revision),
        initialUrl: _tiebaHelpCenter,
        title: '服务中心',
        onNavigation: _onNavigation,
        onOpenInBrowser: () => AppUtil.openInSystemBrowser(context, uri),
        prepareWindowsEnvironment: ServiceCenterSession.prepare,
        windowsInitialUserScript: _selfServiceScript,
        onWindowsWebViewCreated: (controller) {
          controller.addJavaScriptHandler(
              handlerName: _actionHandler,
              callback: (args) async {
                if (args.length != 1 || args.single is! String) return;
                final current = await controller.getUrl();
                if (context.mounted &&
                    current != null &&
                    current.isScheme('https') &&
                    current.origin == uri.origin &&
                    current.path == uri.path) {
                  _handleAction(context, args.single as String);
                }
              });
        },
      ),
    );
  }
}
