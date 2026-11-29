import 'dart:collection';

import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart' as inapp;
import 'package:tiebanana/shared/theme/tiebanana_tokens.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:tiebanana/core/platform/platform_capabilities.dart';
import 'package:tiebanana/core/platform/windows_webview.dart';

/// WebView 导航拦截回调。
///
/// 返回 true 表示交给 WebView 继续导航，false 表示已经由外部处理。
typedef WebViewNavigationHandler = Future<bool> Function(
    BuildContext context, String url);

/// 应用内置浏览器页。
///
/// 只负责展示 WebView 和标题；站内跳转、外部 APP scheme 等策略由
/// [onNavigation] 注入，避免页面与链接路由互相依赖。
class InAppBrowserPage extends StatefulWidget {
  const InAppBrowserPage({
    super.key,
    required this.initialUrl,
    required this.onNavigation,
    this.title,
    this.onOpenInBrowser,
    this.prepareWindowsEnvironment,
    this.initialUserScript,
    this.onWebViewCreated,
  });

  final String initialUrl;
  final WebViewNavigationHandler onNavigation;
  final String? title;
  final VoidCallback? onOpenInBrowser;
  final Future<inapp.WebViewEnvironment> Function()? prepareWindowsEnvironment;
  final inapp.UserScript? initialUserScript;
  final ValueChanged<inapp.InAppWebViewController>? onWebViewCreated;

  @override
  State<InAppBrowserPage> createState() => _InAppBrowserPageState();
}

class _InAppBrowserPageState extends State<InAppBrowserPage> {
  late final WebViewController _controller;
  String? _title;
  bool _handlingNavigation = false;

  @override
  void initState() {
    super.initState();
    _title = widget.title;
    if (isWindows || widget.initialUserScript != null) return;
    _controller = WebViewController()
      ..setBackgroundColor(Colors.white)
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(NavigationDelegate(
        onNavigationRequest: _onNavigationRequest,
        onPageFinished: _updateTitle,
      ))
      ..loadRequest(Uri.parse(widget.initialUrl));
  }

  Future<void> _updateTitle(String url) async {
    String? title;
    try {
      title = await _controller.getTitle();
    } catch (_) {
      return;
    }
    _setTitle(title);
  }

  void _setTitle(String? title) {
    final text = title?.trim() ?? '';
    if (!mounted || text.isEmpty || text == _title) {
      return;
    }
    setState(() => _title = text);
  }

  /// Use the native document-start script facility on mobile when the page
  /// needs to forward its own controls to the app.
  Widget _scriptedMobileBrowser(inapp.UserScript script) => inapp.InAppWebView(
        initialUserScripts: UnmodifiableListView([script]),
        initialSettings: inapp.InAppWebViewSettings(
          useShouldOverrideUrlLoading: true,
          supportMultipleWindows: true,
        ),
        onWebViewCreated: (controller) async {
          widget.onWebViewCreated?.call(controller);
          await controller.loadUrl(
            urlRequest: inapp.URLRequest(url: inapp.WebUri(widget.initialUrl)),
          );
        },
        onTitleChanged: (_, title) => _setTitle(title),
        shouldOverrideUrlLoading: (_, action) async {
          if (action.isForMainFrame == false) {
            return inapp.NavigationActionPolicy.ALLOW;
          }
          final url = action.request.url;
          return url != null &&
                  mounted &&
                  await widget.onNavigation(context, url.toString())
              ? inapp.NavigationActionPolicy.ALLOW
              : inapp.NavigationActionPolicy.CANCEL;
        },
        onCreateWindow: (controller, action) async {
          final url = action.request.url;
          if (url != null &&
              mounted &&
              await widget.onNavigation(context, url.toString()) &&
              mounted) {
            await controller.loadUrl(urlRequest: inapp.URLRequest(url: url));
          }
          return false;
        },
      );

  Future<NavigationDecision> _onNavigationRequest(
      NavigationRequest request) async {
    if (_handlingNavigation) {
      return NavigationDecision.prevent;
    }
    _handlingNavigation = true;
    try {
      final bool navigate = await widget.onNavigation(context, request.url);
      return navigate
          ? NavigationDecision.navigate
          : NavigationDecision.prevent;
    } finally {
      _handlingNavigation = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final TiebananaTokens tokens = TiebananaTokens.of(context);
    final Uri? uri = Uri.tryParse(widget.initialUrl);
    final String fallbackTitle =
        uri != null && uri.host.isNotEmpty ? uri.host : '浏览器';
    final script = widget.initialUserScript;
    final browser = isWindows
        ? WindowsWebView(
            url: widget.initialUrl,
            onNavigation: (url) => widget.onNavigation(context, url),
            onOpenInBrowser: widget.onOpenInBrowser,
            prepareEnvironment: widget.prepareWindowsEnvironment,
            initialUserScript: script,
            onWebViewCreated: widget.onWebViewCreated,
            onTitle: (title) {
              if (mounted) setState(() => _title = title);
            },
          )
        : script != null
            ? _scriptedMobileBrowser(script)
            : WebViewWidget(controller: _controller);
    return Scaffold(
      backgroundColor: tokens.surface,
      appBar: AppBar(
        title: Text(
          _title ?? fallbackTitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
      body: browser,
    );
  }
}
