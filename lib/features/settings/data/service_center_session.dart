import 'package:cookie_jar/cookie_jar.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:tiebanana/app/global.dart';
import 'package:tiebanana/core/platform/windows_webview.dart'
    show WindowsWebEnvironment;
import 'package:tiebanana/features/account/data/account_store.dart';

/// 为服务中心单独准备 WebView2 会话，凭证始终限定在 HTTPS 目标主机。
abstract final class ServiceCenterSession {
  static const _loginCookies = {'BDUSS', 'BDUSS_BFESS'};
  static const _helpHost = 'ufosdk.baidu.com';
  static const _tiebaHost = 'tieba.baidu.com';

  static Future<WebViewEnvironment>? _preparing;
  static int? _preparingRevision;

  static Future<WebViewEnvironment> prepare() async {
    final revision = AccountStore.changes.value;
    final pending = _preparing;
    if (pending != null) {
      if (_preparingRevision == revision) return pending;
      // 先让旧会话完成清理，避免与新账号的 Cookie 写入交错。
      try {
        await pending;
      } catch (_) {}
      return prepare();
    }
    _preparingRevision = revision;
    return _preparing = _prepare(revision);
  }

  static Future<WebViewEnvironment> _prepare(int revision) async {
    try {
      final uid = AccountStore.currentUid;
      void checkAccount() {
        if (AccountStore.currentUid != uid ||
            AccountStore.changes.value != revision) {
          throw StateError('账号已切换，请重试');
        }
      }

      final environment = await WindowsWebEnvironment.serviceCenter;
      final manager = CookieManager.instance(webViewEnvironment: environment);
      if (!await manager.deleteAllCookies()) {
        throw StateError('无法清理服务中心的旧会话');
      }
      checkAccount();
      if (uid == null ||
          !Global.tiebaAPI.isLogin ||
          Global.documentsPath == null) {
        return environment;
      }

      final jar =
          PersistCookieJar(storage: FileStorage(Global.cookieStoragePath));
      try {
        for (final (host, names) in [
          (_helpHost, _loginCookies),
          (_tiebaHost, {..._loginCookies, 'STOKEN'}),
        ]) {
          final uri = Uri.https(host, '/');
          final url = WebUri.uri(uri);
          final written = <String, String>{};
          for (final cookie in await jar.loadForRequest(uri)) {
            if (!names.contains(cookie.name) ||
                cookie.value.isEmpty ||
                written.containsKey(cookie.name)) {
              continue;
            }
            checkAccount();
            if (!await manager.setCookie(
              url: url,
              name: cookie.name,
              value: cookie.value,
              path: cookie.path ?? '/',
              expiresDate: cookie.expires?.millisecondsSinceEpoch,
              isSecure: true,
              isHttpOnly: true,
              sameSite: cookie.name == 'BDUSS_BFESS'
                  ? HTTPCookieSameSitePolicy.NONE
                  : null,
            )) {
              throw StateError('无法同步服务中心登录状态');
            }
            written[cookie.name] = cookie.value;
          }
          if (written.isNotEmpty) {
            final stored = await manager.getCookies(url: url);
            for (final entry in written.entries) {
              if (!stored.any((cookie) =>
                  cookie.name == entry.key &&
                  cookie.value == entry.value &&
                  cookie.isSecure == true &&
                  cookie.isHttpOnly == true)) {
                throw StateError('无法验证服务中心登录状态');
              }
            }
          }
        }
        checkAccount();
      } catch (_) {
        await manager.deleteAllCookies();
        rethrow;
      }
      return environment;
    } finally {
      _preparing = null;
    }
  }
}
