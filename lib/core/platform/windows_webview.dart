import 'dart:collection';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:path_provider/path_provider.dart';
import 'package:tiebanana/core/diagnostics/app_log.dart';
import 'package:tiebanana/shared/widgets/phone_viewport.dart';
import 'package:tiebanana/shared/widgets/windows_right_click_back.dart';

export 'package:flutter_inappwebview/flutter_inappwebview.dart' show WebUri;

/// 所有 Windows WebView 与 CookieManager 共用同一份可写用户数据目录。
class WindowsWebEnvironment {
  static Future<WebViewEnvironment>? _pending;
  static Future<WebViewEnvironment>? _serviceCenterPending;

  static Future<WebViewEnvironment> get shared => _pending ??= _create();

  static Future<WebViewEnvironment> get serviceCenter =>
      _serviceCenterPending ??= _create(serviceCenter: true);

  static Future<WebViewEnvironment> _create(
      {bool serviceCenter = false}) async {
    try {
      final support = await getApplicationSupportDirectory();
      final profile = serviceCenter ? 'webview2-service-center' : 'webview2';
      final directory = Directory('${support.path}/$profile');
      await directory.create(recursive: true);
      return await WebViewEnvironment.create(
          settings: WebViewEnvironmentSettings(userDataFolder: directory.path));
    } catch (_) {
      if (serviceCenter) {
        _serviceCenterPending = null;
      } else {
        _pending = null;
      }
      rethrow;
    }
  }

  static Future<CookieManager> get cookies async =>
      CookieManager.instance(webViewEnvironment: await shared);
}

/// WebView2 浏览视图。只在 Windows 使用，移动端保留原生 WebView 行为。
class WindowsWebView extends StatefulWidget {
  const WindowsWebView({
    super.key,
    required this.url,
    this.userAgent,
    this.clearCookies = false,
    this.onReady,
    this.onLoading,
    this.onLoaded,
    this.onNavigation,
    this.onTitle,
    this.onOpenInBrowser,
    this.prepareEnvironment,
    this.initialUserScript,
    this.onWebViewCreated,
  });

  final String url;
  final String? userAgent;
  final bool clearCookies;
  final VoidCallback? onReady;
  final ValueChanged<bool>? onLoading;
  final ValueChanged<String>? onLoaded;
  final Future<bool> Function(String)? onNavigation;
  final ValueChanged<String>? onTitle;
  final VoidCallback? onOpenInBrowser;
  final Future<WebViewEnvironment> Function()? prepareEnvironment;
  final UserScript? initialUserScript;
  final ValueChanged<InAppWebViewController>? onWebViewCreated;

  @override
  State<WindowsWebView> createState() => _WindowsWebViewState();
}

class _WindowsWebViewState extends State<WindowsWebView> {
  late Future<WebViewEnvironment> _environment = _prepare();
  InAppWebViewController? _controller;
  String? _loadError;
  bool _runtimeMissing = false;

  Future<void> _syncMousePosition(PointerEvent event) async {
    final id = _controller?.getViewId();
    if (id is! int || event.kind != PointerDeviceKind.mouse) return;
    try {
      await MethodChannel('com.pichillilorenzo/custom_platform_view_$id')
          .invokeMethod<void>('setCursorPos', [
        event.localPosition.dx,
        event.localPosition.dy,
      ]);
    } on MissingPluginException {
      // The view can be disposed during navigation.
    } on PlatformException catch (error, stack) {
      AppLog.shared.error('webview.cursor_sync_failed', error, stack);
    }
  }

  Future<WebViewEnvironment> _prepare() async {
    _runtimeMissing = false;
    var phase = 'environment';
    try {
      final prepareEnvironment = widget.prepareEnvironment;
      final environment = prepareEnvironment == null
          ? await WindowsWebEnvironment.shared
          : await prepareEnvironment();
      if (widget.clearCookies) {
        phase = 'clear_cookies';
        await CookieManager.instance(webViewEnvironment: environment)
            .deleteAllCookies();
      }
      return environment;
    } catch (error, stack) {
      String? version;
      if (phase == 'environment' && error is PlatformException) {
        try {
          version = await WebViewEnvironment.getAvailableVersion();
          _runtimeMissing = version == null;
        } catch (_) {
          // 探测失败时保留原始初始化错误。
        }
      }
      AppLog.shared.error('webview.initialization_failed', error, stack,
          data: {'phase': phase, 'version': version});
      rethrow;
    }
  }

  Widget _failure(String message, {Object? error}) => Center(
        child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(message, textAlign: TextAlign.center),
                const SizedBox(height: 12),
                FilledButton(
                    onPressed: () {
                      if (_loadError != null && _controller != null) {
                        setState(() => _loadError = null);
                        _controller!.reload();
                      } else {
                        final environment = _prepare();
                        setState(() {
                          _environment = environment;
                        });
                      }
                    },
                    child: const Text('重试')),
                if (widget.onOpenInBrowser != null)
                  TextButton(
                    onPressed: widget.onOpenInBrowser,
                    child: const Text('用系统浏览器打开'),
                  ),
                if (error != null)
                  ExpansionTile(
                    title: const Text('错误详情'),
                    children: [
                      SelectableText(
                        error is PlatformException
                            ? error.message ?? error.code
                            : error.toString(),
                      ),
                    ],
                  ),
              ],
            )),
      );

  @override
  Widget build(BuildContext context) => FutureBuilder<WebViewEnvironment>(
        future: _environment,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return _failure(
              _runtimeMissing
                  ? '无法初始化网页组件。未检测到 Microsoft Edge WebView2 Runtime，请安装后重试。'
                  : '无法初始化网页组件。请重试，或查看错误详情。',
              error: snapshot.error,
            );
          }
          return Stack(children: [
            RightClickBackRegion(
              behavior: RightClickBackBehavior.block,
              child: NativeResolutionViewport(
                child: Stack(fit: StackFit.expand, children: [
                  InAppWebView(
                    webViewEnvironment: snapshot.data,
                    initialUrlRequest: widget.onWebViewCreated == null
                        ? URLRequest(url: WebUri(widget.url))
                        : null,
                    initialUserScripts: widget.initialUserScript == null
                        ? null
                        : UnmodifiableListView([widget.initialUserScript!]),
                    initialSettings: InAppWebViewSettings(
                      userAgent: widget.userAgent,
                      javaScriptEnabled: true,
                      useShouldOverrideUrlLoading: true,
                      supportMultipleWindows: true,
                    ),
                    onWebViewCreated: (controller) {
                      _controller = controller;
                      final registerHandlers = widget.onWebViewCreated;
                      if (registerHandlers != null) {
                        registerHandlers(controller);
                        // Register the Dart handler before the first document can
                        // dispatch an action through the WebView bridge.
                        controller.loadUrl(
                          urlRequest: URLRequest(url: WebUri(widget.url)),
                        );
                      }
                      widget.onReady?.call();
                    },
                    onLoadStart: (_, url) {
                      if (mounted) setState(() => _loadError = null);
                      widget.onLoading?.call(true);
                    },
                    onLoadStop: (_, url) {
                      widget.onLoading?.call(false);
                      if (url != null) widget.onLoaded?.call(url.toString());
                    },
                    onTitleChanged: (_, title) {
                      if (title != null && title.trim().isNotEmpty) {
                        widget.onTitle?.call(title);
                      }
                    },
                    shouldOverrideUrlLoading: (_, action) async {
                      final url = action.request.url;
                      if (url == null) return NavigationActionPolicy.CANCEL;
                      if (action.isForMainFrame == false) {
                        return NavigationActionPolicy.ALLOW;
                      }
                      return await widget.onNavigation?.call(url.toString()) ??
                              true
                          ? NavigationActionPolicy.ALLOW
                          : NavigationActionPolicy.CANCEL;
                    },
                    onCreateWindow: (controller, action) async {
                      final url = action.request.url;
                      if (url != null &&
                          (await widget.onNavigation?.call(url.toString()) ??
                              true)) {
                        await controller.loadUrl(
                            urlRequest: URLRequest(url: url));
                      }
                      return false;
                    },
                    onReceivedError: (_, request, error) {
                      if (request.isForMainFrame == true && mounted) {
                        setState(() => _loadError = '网页加载失败，请检查网络后重试');
                        widget.onLoading?.call(false);
                      }
                    },
                  ),
                  // A childless translucent sibling receives input first but
                  // does not stop the plugin receiving the same button event.
                  // Plugin 0.6.0 uses its cached hover position for that event.
                  Positioned.fill(
                      child: Listener(
                    behavior: HitTestBehavior.translucent,
                    onPointerDown: _syncMousePosition,
                    onPointerUp: _syncMousePosition,
                  )),
                ]),
              ),
            ),
            if (_loadError != null)
              Positioned.fill(
                  child: ColoredBox(
                color: Theme.of(context).colorScheme.surface,
                child: _failure(_loadError!),
              )),
          ]);
        },
      );
}
