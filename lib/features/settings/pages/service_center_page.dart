import 'package:flutter/material.dart';
import 'package:tiebanana/app/navigation/app_page_route.dart';
import 'package:tiebanana/app/navigation/link_router.dart';
import 'package:tiebanana/core/config/constants.dart';
import 'package:tiebanana/core/platform/platform_capabilities.dart';
import 'package:tiebanana/features/account/data/account_store.dart';
import 'package:tiebanana/features/browser/pages/in_app_browser_page.dart';
import 'package:tiebanana/features/settings/data/service_center_session.dart';

// 官方贴吧 Android 客户端使用的 HTTPS 帮助中心，也支持普通浏览器访问。
const _tiebaHelpCenter =
    'https://ufosdk.baidu.com/ufosdk/helpCenter/qtbMBmwrIBtM25TGeonQxQ%3D%3D';
const _recycleBin = 'https://tieba.baidu.com/mo/q/pmc?nohead=1';

class ServiceCenterPage extends StatelessWidget {
  const ServiceCenterPage({super.key});

  Widget _windowsPage(String url, String title, {List<Widget>? actions}) {
    final uri = Uri.parse(url);
    return ValueListenableBuilder<int>(
      valueListenable: AccountStore.changes,
      builder: (context, revision, _) => InAppBrowserPage(
        key: ValueKey(revision),
        initialUrl: url,
        title: title,
        actions: actions,
        onNavigation: AppUtil.handleWebViewNavigation,
        onOpenInBrowser: () => AppUtil.openInSystemBrowser(context, uri),
        prepareWindowsEnvironment: ServiceCenterSession.prepare,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (isWindows) {
      return _windowsPage(_tiebaHelpCenter, '服务中心', actions: [
        // 官方帮助页的回收站入口依赖 Android 宿主跳转。桌面提供 HTTPS 直达入口。
        TextButton(
          onPressed: () => Navigator.of(context).push(appPageRoute<void>(
            builder: (_) => _windowsPage(_recycleBin, '删帖回收站'),
          )),
          child: const Text('删帖回收站'),
        ),
      ]);
    }
    return InAppBrowserPage(
      initialUrl: SERVICE_CENTER,
      title: '服务中心',
      onNavigation: AppUtil.handleWebViewNavigation,
    );
  }
}
