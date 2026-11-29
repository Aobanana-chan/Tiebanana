import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tieba_contract/testing.dart';
import 'package:tiebanana/app/bootstrap.dart';
import 'package:tiebanana/app/global.dart';
import 'package:tiebanana/core/config/default_config.dart';
import 'package:tiebanana/core/diagnostics/app_log.dart';
import 'package:tiebanana/features/account/state/user_state.dart';
import 'package:tiebanana/features/diagnostics/pages/diagnostics_page.dart';
import 'package:tiebanana/features/diagnostics/widgets/diagnostics_dock.dart';
import 'package:tiebanana/features/forum/state/forum_state.dart';
import 'package:tiebanana/features/settings/state/app_settings.dart';
import 'package:tiebanana/shared/theme/tiebanana_seed.dart';
import 'package:tiebanana/shared/theme/tiebanana_theme.dart';
import 'package:tiebanana/shared/widgets/desktop_shell.dart';

DiagnosticLogOverview _sampleOverview({bool recordingEnabled = true}) {
  final List<DiagnosticLogEntry> entries = <DiagnosticLogEntry>[
    DiagnosticLogEntry(
      shardName: 'log-2.jsonl',
      time: DateTime.utc(2026, 11, 29, 6, 32, 8),
      sessionId: 'sid-1234567890',
      level: 'error',
      event: 'parser.unknown_content',
      data: const <String, Object?>{
        'parser': 'post_content',
        'rawType': 48,
        'tid': '9281746102',
      },
      snapshot: const <String, Object?>{
        'structure': <String, Object?>{
          'type': 48,
          'text': '<redacted:length=24>',
        },
        'stringsRedacted': true,
      },
      rawJson: const <String, Object?>{
        'schema': 2,
        'event': 'parser.unknown_content',
        'data': <String, Object?>{'parser': 'post_content', 'rawType': 48},
      },
    ),
    DiagnosticLogEntry(
      shardName: 'log-1.jsonl',
      time: DateTime.utc(2026, 11, 29, 5, 10, 0),
      sessionId: 'sid-1234567890',
      level: 'error',
      event: 'uncaught.flutter',
      data: const <String, Object?>{
        'errorType': 'RangeError',
        'route': 'threadPage',
      },
      stack: const <String>[
        '#0      _ThreadFloorState._jump (package:tiebanana/thread_page.dart:412:19)',
      ],
      rawJson: const <String, Object?>{
        'schema': 2,
        'event': 'uncaught.flutter',
        'data': <String, Object?>{'errorType': 'RangeError'},
      },
    ),
    DiagnosticLogEntry(
      shardName: 'log-1.jsonl',
      time: DateTime.utc(2026, 11, 28, 12, 0, 0),
      sessionId: 'sid-1234567890',
      level: 'warning',
      event: 'log.dropped',
      data: const <String, Object?>{'dropped': 3},
      rawJson: const <String, Object?>{
        'schema': 2,
        'level': 'warning',
        'event': 'log.dropped',
        'data': <String, Object?>{'dropped': 3},
      },
    ),
  ];
  return DiagnosticLogOverview(
    available: true,
    recordingEnabled: recordingEnabled,
    totalBytes: 18432,
    shards: const <DiagnosticLogShard>[
      DiagnosticLogShard(name: 'log-2.jsonl', bytes: 12288, entryCount: 1),
      DiagnosticLogShard(name: 'log-1.jsonl', bytes: 6144, entryCount: 2),
    ],
    entries: entries,
  );
}

Widget _wrapDesktopApp(Widget child) {
  return MultiProvider(
    providers: <ChangeNotifierProvider<dynamic>>[
      ChangeNotifierProvider<APPSettingProvider>(
        create: (_) => APPSettingProvider(),
      ),
      ChangeNotifierProvider<User>(create: (_) => User()),
      ChangeNotifierProvider<ForumState>(create: (_) => ForumState()),
    ],
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: TiebananaTheme.light(seedOf('blue'), 16),
      home: child,
    ),
  );
}

void _setWindow(WidgetTester tester, Size size) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
}

void main() {
  testWidgets('诊断页不依赖 Global，显示导出和清空确认', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: DiagnosticsPage()));
    await tester.pumpAndSettle();
    expect(find.text('导出诊断包'), findsOneWidget);
    expect(find.text('分享诊断包'), findsOneWidget);
    await tester.tap(find.text('清空日志'));
    await tester.pumpAndSettle();
    expect(find.text('清空本地日志？'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(find.text('清空本地日志？'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('导出与分享独立，取消导出不触发分享', (tester) async {
    var exports = 0;
    var shares = 0;
    await tester.pumpWidget(MaterialApp(
        home: DiagnosticsPage(
      onExport: () async {
        exports++;
        return null;
      },
      onShare: (origin) async {
        shares++;
        expect(origin.width, greaterThan(0));
      },
    )));
    await tester.pumpAndSettle();
    await tester.tap(find.text('导出诊断包'));
    await tester.pumpAndSettle();
    expect(exports, 1);
    expect(shares, 0);
    expect(find.text('已取消导出'), findsOneWidget);
    await tester.ensureVisible(find.text('分享诊断包'));
    await tester.tap(find.text('分享诊断包'));
    await tester.pumpAndSettle();
    expect(exports, 1);
    expect(shares, 1);
  });

  testWidgets('启动失败能打开诊断页并展示报错摘要', (tester) async {
    final boot = BootState(rethrowInitializationErrors: false);
    await tester.pumpWidget(BootstrapApp(boot: boot, app: const SizedBox()));
    await boot.initialize(() async => throw StateError('test'));
    await tester.pump();
    await tester.tap(find.text('导出诊断日志'));
    await tester.pumpAndSettle();
    expect(find.byType(DiagnosticsPage), findsOneWidget);
    expect(find.text('启动应急模式'), findsOneWidget);
    expect(find.textContaining('Bad state: test'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    boot.dispose();
  });

  group('宽屏与响应式布局', () {
    setUp(() async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      Global.profile = await SharedPreferences.getInstance();
      Global.setting = APPSetting.fromJson(defaultAPPSetting);
      Global.tiebaAPI = DemoTiebaApi(latency: Duration.zero);
    });

    testWidgets('1280 宽屏：接入 DesktopShellFrame、展示清单与日志检视筛选', (tester) async {
      _setWindow(tester, const Size(1280, 800));
      final List<String> copied = <String>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (MethodCall call) async {
          if (call.method == 'Clipboard.setData') {
            copied.add(
                (call.arguments as Map<dynamic, dynamic>)['text'] as String);
          }
          return null;
        },
      );
      addTearDown(() => tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null));

      await tester.pumpWidget(_wrapDesktopApp(DiagnosticsPage(
        onInspect: () async => _sampleOverview(),
        environment: const <String, Object?>{
          'platform': 'windows',
          'version': '1.1.1',
          'build': '7',
        },
        sessionId: '9f3a18c2-4e11-4b97-9a4e-6f12d83a71c5',
      )));
      await tester.pumpAndSettle();

      expect(find.byType(DesktopShellFrame), findsOneWidget);
      expect(find.byType(DiagnosticsDock), findsOneWidget);
      expect(find.text('日志存储'), findsOneWidget);
      expect(find.text('设备与环境'), findsOneWidget);
      expect(find.text('隐私保护'), findsOneWidget);
      expect(find.text('会话 ID'), findsNothing);
      expect(find.text('日志规范'), findsNothing);
      expect(find.text('ZIP 内容'), findsNothing);
      expect(find.text('脱敏日志检视器'), findsOneWidget);
      expect(find.text('显示 3 / 3 条'), findsOneWidget);

      // 默认折叠，点击首条日志展开查看完整错误 JSON，且只有一个「复制」按钮。
      expect(find.text('完整错误 JSON'), findsNothing);
      await tester.tap(find.text('parser.unknown_content'));
      await tester.pumpAndSettle();
      expect(find.text('完整错误 JSON'), findsOneWidget);
      expect(find.textContaining('stringsRedacted'), findsOneWidget);
      // 左侧「复制」按钮 + 展开详情里的「复制」按钮各 1 个。
      expect(find.text('复制'), findsNWidgets(2));
      expect(find.text('复制事件摘要'), findsNothing);
      expect(find.text('复制脱敏 JSON'), findsNothing);
      await tester.ensureVisible(find.text('复制').last);
      await tester.tap(find.text('复制').last);
      await tester.pumpAndSettle();
      expect(copied.last, contains('"event": "parser.unknown_content"'));
      expect(copied.last, contains('"parser": "post_content"'));
      expect(copied.last, contains('"stringsRedacted": true'));

      // 分类筛选：点「未捕获」。
      await tester.tap(find.text('未捕获'));
      await tester.pumpAndSettle();
      expect(find.text('显示 1 / 3 条'), findsOneWidget);
      expect(find.text('uncaught.flutter'), findsOneWidget);

      // 展开「uncaught.flutter」查看完整 JSON（含堆栈）并验证复制内容包含堆栈。
      await tester.tap(find.text('uncaught.flutter'));
      await tester.pumpAndSettle();
      expect(find.textContaining('thread_page.dart:412:19'), findsOneWidget);
      await tester.ensureVisible(find.text('复制').last);
      await tester.tap(find.text('复制').last);
      await tester.pumpAndSettle();
      expect(copied.last, contains('"stack"'));
      expect(copied.last, contains('thread_page.dart:412:19'));

      // 切回全部，用关键词搜索过滤。
      await tester.tap(find.text('全部'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'log.dropped');
      await tester.pumpAndSettle();
      expect(find.text('显示 1 / 3 条'), findsOneWidget);

      // 复制设备与环境信息。
      await tester.tap(find.text('复制').first);
      await tester.pumpAndSettle();
      expect(copied.last, contains('Tiebanana 1.1.1+7'));
      expect(copied.last, contains('platform=windows'));
      expect(tester.takeException(), isNull);
    });

    testWidgets('820 半屏与 400 窄屏：无溢出且完成单栏切换', (tester) async {
      _setWindow(tester, const Size(820, 700));
      await tester.pumpWidget(_wrapDesktopApp(DiagnosticsPage(
        onInspect: () async => _sampleOverview(recordingEnabled: false),
        environment: const <String, Object?>{'platform': 'windows'},
        sessionId: 'sid-medium',
      )));
      await tester.pumpAndSettle();
      expect(find.byType(DesktopShellFrame), findsOneWidget);
      expect(find.text('Debug 模式未记录'), findsOneWidget);
      expect(tester.takeException(), isNull);

      _setWindow(tester, const Size(400, 800));
      await tester.pumpWidget(_wrapDesktopApp(DiagnosticsPage(
        key: const ValueKey<String>('mobile-empty'),
        onInspect: () async => const DiagnosticLogOverview(
          available: true,
          recordingEnabled: true,
          totalBytes: 0,
          shards: <DiagnosticLogShard>[],
          entries: <DiagnosticLogEntry>[],
        ),
        environment: const <String, Object?>{'platform': 'android'},
        sessionId: 'sid-mobile',
      )));
      await tester.pumpAndSettle();
      expect(find.byType(DesktopShellFrame), findsNothing);
      expect(find.text('暂无本地异常记录'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('360 手机窄屏含多分片长文件名时，检视器标题不竖排挤压且筛选无溢出', (tester) async {
      _setWindow(tester, const Size(360, 800));
      const String longShardA = 'log-1732697564123456-0.jsonl';
      const String longShardB = 'log-1732697564123457-1.jsonl';
      final DiagnosticLogOverview mobileOverview = DiagnosticLogOverview(
        available: true,
        recordingEnabled: true,
        totalBytes: 49152,
        shards: const <DiagnosticLogShard>[
          DiagnosticLogShard(name: longShardA, bytes: 24576, entryCount: 2),
          DiagnosticLogShard(name: longShardB, bytes: 24576, entryCount: 1),
        ],
        entries: <DiagnosticLogEntry>[
          DiagnosticLogEntry(
            shardName: longShardA,
            time: DateTime.utc(2026, 11, 27, 8, 52, 44),
            sessionId: 'sid-mobile-long',
            level: 'error',
            event: 'chat.login_failed',
            data: const <String, Object?>{
              'durationMs': 13,
              'network': 'direct',
              'phase': 'ws_connect',
              'errorType': 'SocketException',
            },
            rawJson: const <String, Object?>{
              'schema': 2,
              'event': 'chat.login_failed',
            },
          ),
          DiagnosticLogEntry(
            shardName: longShardB,
            time: DateTime.utc(2026, 11, 27, 8, 28, 5),
            sessionId: 'sid-mobile-long',
            level: 'error',
            event: 'parser.unknown_content',
            data: const <String, Object?>{'rawType': 48},
            rawJson: const <String, Object?>{
              'schema': 2,
              'event': 'parser.unknown_content',
            },
          ),
        ],
      );

      await tester.pumpWidget(_wrapDesktopApp(DiagnosticsPage(
        key: const ValueKey<String>('mobile-long-shards'),
        onInspect: () async => mobileOverview,
        environment: const <String, Object?>{'platform': 'android'},
        sessionId: 'sid-mobile-long',
      )));
      await tester.pumpAndSettle();

      final Rect titleRect = tester.getRect(find.text('脱敏日志检视器'));
      final Rect countRect = tester.getRect(find.text('显示 2 / 2 条'));
      final Rect dropdownRect = tester.getRect(find.text('全部文件 (2)'));

      // 标题与计数必须保持单行横向排布，不能被右侧分片下拉框挤压成单字竖排。
      expect(titleRect.height, lessThan(28));
      expect(titleRect.width, greaterThan(80));
      expect(countRect.height, lessThan(24));
      expect(countRect.width, greaterThan(60));
      // 窄屏下分片下拉框换行到标题下方，位于标题和计数下面。
      expect(dropdownRect.top, greaterThan(titleRect.bottom));

      // 选择长文件名分片后依然无溢出。
      await tester.ensureVisible(find.text('全部文件 (2)'));
      await tester.tap(find.text('全部文件 (2)'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('$longShardA (24.0 KB)').last);
      await tester.pumpAndSettle();
      expect(find.text('显示 1 / 2 条'), findsOneWidget);

      // 展开日志详情，完整错误 JSON 头部长分片名不溢出。
      await tester.ensureVisible(find.text('chat.login_failed'));
      await tester.tap(find.text('chat.login_failed'));
      await tester.pumpAndSettle();
      expect(find.text('完整错误 JSON'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('清空日志确认后刷新为空态', (tester) async {
      _setWindow(tester, const Size(1280, 800));
      var cleared = false;
      await tester.pumpWidget(_wrapDesktopApp(DiagnosticsPage(
        onInspect: () async => cleared
            ? const DiagnosticLogOverview(
                available: true,
                recordingEnabled: true,
                totalBytes: 0,
                shards: <DiagnosticLogShard>[],
                entries: <DiagnosticLogEntry>[],
              )
            : _sampleOverview(),
        onClear: () async {
          cleared = true;
        },
        environment: const <String, Object?>{'platform': 'windows'},
        sessionId: 'sid-clear',
      )));
      await tester.pumpAndSettle();
      expect(find.text('显示 3 / 3 条'), findsOneWidget);

      await tester.tap(find.text('清空日志'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('清空'));
      await tester.pumpAndSettle();

      expect(cleared, isTrue);
      expect(find.text('已清空本地诊断日志'), findsOneWidget);
      expect(find.text('暂无本地异常记录'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('大量错误条目按每页 30 条增量渲染，避免进入卡顿', (tester) async {
      _setWindow(tester, const Size(1280, 800));
      final List<DiagnosticLogEntry> many = List<DiagnosticLogEntry>.generate(
        45,
        (int i) => DiagnosticLogEntry(
          shardName: 'log-1.jsonl',
          time: DateTime.utc(2026, 11, 29, 6, 0, 0)
              .subtract(Duration(minutes: i)),
          sessionId: 'sid-many',
          level: 'error',
          event: 'test.item_$i',
          data: <String, Object?>{'requestId': '$i'},
          rawJson: <String, Object?>{'event': 'test.item_$i'},
        ),
      );
      await tester.pumpWidget(_wrapDesktopApp(DiagnosticsPage(
        onInspect: () async => DiagnosticLogOverview(
          available: true,
          recordingEnabled: true,
          totalBytes: 40960,
          shards: const <DiagnosticLogShard>[
            DiagnosticLogShard(
                name: 'log-1.jsonl', bytes: 40960, entryCount: 120),
          ],
          entries: many,
          totalEntryCount: 120,
          errorCount: 120,
          warningCount: 0,
        ),
        environment: const <String, Object?>{'platform': 'windows'},
        sessionId: 'sid-many',
      )));
      await tester.pumpAndSettle();

      expect(find.text('test.item_0'), findsOneWidget);
      expect(find.text('test.item_29'), findsOneWidget);
      expect(find.text('test.item_30'), findsNothing);
      expect(find.text('已显示 30 / 120 条'), findsOneWidget);

      await tester.ensureVisible(find.text('加载更多 (+15)'));
      await tester.tap(find.text('加载更多 (+15)'));
      await tester.pumpAndSettle();
      expect(find.text('test.item_44'), findsOneWidget);
      expect(find.text('加载更多 (+15)'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });
}
