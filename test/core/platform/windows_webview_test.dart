// ignore_for_file: depend_on_referenced_packages

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview_platform_interface/flutter_inappwebview_platform_interface.dart';
import 'package:flutter_inappwebview_windows/flutter_inappwebview_windows.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:tiebanana/core/platform/windows_webview.dart';

class _TestPathProvider extends PathProviderPlatform {
  var attempts = 0;
  final retry = Completer<void>();

  @override
  Future<String> getApplicationSupportPath() async {
    if (++attempts > 1) await retry.future;
    throw PlatformException(code: '0', message: 'WebView2 test error');
  }
}

void main() {
  const channel =
      MethodChannel('com.pichillilorenzo/flutter_webview_environment');

  testWidgets('已安装 WebView2 时保留错误详情，可重试或打开系统浏览器', (tester) async {
    final originalPathProvider = PathProviderPlatform.instance;
    final originalWebView = InAppWebViewPlatform.instance;
    final messenger = tester.binding.defaultBinaryMessenger;
    addTearDown(() {
      messenger.setMockMethodCallHandler(channel, null);
      PathProviderPlatform.instance = originalPathProvider;
      // PlatformInterface 不允许把实例设置回 null。
      if (originalWebView != null) {
        InAppWebViewPlatform.instance = originalWebView;
      }
    });

    final pathProvider = _TestPathProvider();
    PathProviderPlatform.instance = pathProvider;
    WindowsInAppWebViewPlatform.registerWith();
    var opened = false;
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'getAvailableVersion');
      return '158.0.4370.45';
    });

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: WindowsWebView(
          url: 'https://example.com',
          onOpenInBrowser: () => opened = true,
        ),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.textContaining('请安装'), findsNothing);
    await tester.tap(find.text('错误详情'));
    await tester.pumpAndSettle();
    expect(find.text('WebView2 test error'), findsOneWidget);
    await tester.tap(find.text('用系统浏览器打开'));
    expect(opened, isTrue);

    await tester.tap(find.text('重试'));
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('错误详情'), findsNothing);
    expect(pathProvider.attempts, 2);
    pathProvider.retry.complete();
    await tester.pumpAndSettle();
    expect(find.text('重试'), findsOneWidget);
  });
}
