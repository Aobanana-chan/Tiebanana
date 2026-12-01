import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tieba_contract/testing.dart';
import 'package:tieba_contract/tieba_contract.dart';
import 'package:tiebanana/app/global.dart';
import 'package:tiebanana/core/config/default_config.dart';
import 'package:tiebanana/features/account/data/account_store.dart';
import 'package:tiebanana/features/moderation/pages/report_page.dart';
import 'package:tiebanana/features/moderation/pages/report_records_page.dart';
import 'package:tiebanana/features/moderation/widgets/report_progress_view.dart';
import 'package:tiebanana/shared/theme/tiebanana_seed.dart';
import 'package:tiebanana/shared/theme/tiebanana_theme.dart';

class _ConfigurableReportApi extends DemoTiebaApi {
  _ConfigurableReportApi() : super(latency: Duration.zero);

  bool failAcceptedPage2 = false;
  bool failDetailForFirst = false;
  bool returnUnconfirmedSession = false;
  bool returnEmptyConfirmed = false;
  Completer<TiebaReportRecordPage>? pendingRecordsCompleter;

  final List<(TiebaReportRecordTab tab, int pn, int rn)> listCalls =
      <(TiebaReportRecordTab, int, int)>[];
  final List<String> detailCalls = <String>[];

  @override
  Future<TiebaReportRecordPage> getReportRecords({
    required TiebaReportRecordTab tab,
    int pn = 1,
    int rn = 20,
  }) async {
    listCalls.add((tab, pn, rn));
    if (pendingRecordsCompleter != null) {
      return pendingRecordsCompleter!.future;
    }
    if (returnUnconfirmedSession) {
      return const TiebaReportRecordPage(
        records: <TiebaReportRecord>[],
        total: 0,
        userId: '0',
      );
    }
    if (returnEmptyConfirmed) {
      return const TiebaReportRecordPage(
        records: <TiebaReportRecord>[],
        total: 0,
        userId: '18429031',
      );
    }
    if (failAcceptedPage2 &&
        tab == TiebaReportRecordTab.accepted &&
        pn == 2) {
      throw StateError('网络超时');
    }
    return super.getReportRecords(tab: tab, pn: pn, rn: rn);
  }

  @override
  Future<TiebaReportProgress> getReportProgress(String complaintId) async {
    detailCalls.add(complaintId);
    if (failDetailForFirst && complaintId == '9028174651928374651') {
      throw StateError('210009 系统错误');
    }
    return super.getReportProgress(complaintId);
  }
}

Future<void> _pumpPage(
  WidgetTester tester,
  _ConfigurableReportApi api, {
  Size size = const Size(1280, 820),
  bool dark = false,
  bool settle = true,
}) async {
  Global.tiebaAPI = api;
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  await tester.pumpWidget(
    MaterialApp(
      theme: dark
          ? TiebananaTheme.dark(tiebananaSeeds.values.first, 14)
          : TiebananaTheme.light(tiebananaSeeds.values.first, 14),
      home: ReportRecordsPage(key: ValueKey<_ConfigurableReportApi>(api)),
    ),
  );
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
    await tester.pump();
  }
}

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{'uid': '18429031'});
    Global.profile = await SharedPreferences.getInstance();
    Global.setting = APPSetting.fromJson(defaultAPPSetting);
    AccountStore.changes.value;
  });

  testWidgets(
      'widescreen 1280x820 renders master-detail, independent tabs and pn=20 pagination',
      (WidgetTester tester) async {
    final _ConfigurableReportApi api = _ConfigurableReportApi();
    await _pumpPage(tester, api, size: const Size(1280, 820));

    expect(tester.takeException(), isNull);
    expect(find.text('举报记录'), findsWidgets);
    expect(find.text('已受理'), findsWidgets);
    expect(find.text('受理中'), findsOneWidget);
    expect(find.text('已加载 20 / 共 23 条'), findsOneWidget);
    expect(find.text('第 1 页'), findsOneWidget);
    expect(find.text('举报已处理完成'), findsOneWidget);
    expect(find.text('9028174651928374651'), findsOneWidget);
    expect(find.text('处理说明与常见问题'), findsOneWidget);
    // FAQ 默认折叠，点击后展开
    expect(find.text('为什么结果页不展示对方的具体处罚天数？'), findsOneWidget);
    expect(find.textContaining('基于社区规则策略'), findsNothing);
    await tester.tap(find.text('为什么结果页不展示对方的具体处罚天数？'));
    await tester.pumpAndSettle();
    expect(find.textContaining('基于社区规则策略'), findsOneWidget);
    // 无有效图片地址时不渲染查看大图
    expect(find.text('查看大图'), findsNothing);

    // 切换到「受理中」独立页签
    await tester.tap(find.text('受理中'));
    await tester.pumpAndSettle();
    expect(find.text('已加载 2 / 共 2 条'), findsOneWidget);
    expect(find.text('举报已受理，正在核实中'), findsOneWidget);

    // 切回「已受理」保留了已加载的 20 条，并点击加载第 2 页
    await tester.tap(find.text('已受理').first);
    await tester.pumpAndSettle();
    expect(find.text('已加载 20 / 共 23 条'), findsOneWidget);

    await tester.ensureVisible(find.text('加载更多（还有 3 条）'));
    await tester.tap(find.text('加载更多（还有 3 条）'));
    await tester.pumpAndSettle();
    expect(find.text('已加载 23 / 共 23 条'), findsOneWidget);
    expect(find.text('第 2 页'), findsOneWidget);
    expect(find.text('已显示全部 23 条记录'), findsOneWidget);
    expect(
      api.listCalls.where((e) => e.$1 == TiebaReportRecordTab.accepted).length,
      2,
    );
  });

  testWidgets('page-2 failure preserves page-1 items and pn, then retries',
      (WidgetTester tester) async {
    final _ConfigurableReportApi api = _ConfigurableReportApi()
      ..failAcceptedPage2 = true;
    await _pumpPage(tester, api, size: const Size(1280, 820));

    await tester.ensureVisible(find.text('加载更多（还有 3 条）'));
    await tester.tap(find.text('加载更多（还有 3 条）'));
    await tester.pumpAndSettle();

    expect(find.text('已加载 20 / 共 23 条'), findsOneWidget);
    expect(find.text('第 1 页'), findsOneWidget);
    expect(find.textContaining('加载下一页失败'), findsOneWidget);

    api.failAcceptedPage2 = false;
    await tester.tap(find.text('重试'));
    await tester.pumpAndSettle();

    expect(find.text('已加载 23 / 共 23 条'), findsOneWidget);
    expect(find.text('第 2 页'), findsOneWidget);
  });

  testWidgets('distinguishes user_id=0 unconfirmed session from true empty',
      (WidgetTester tester) async {
    final _ConfigurableReportApi unconfirmedApi = _ConfigurableReportApi()
      ..returnUnconfirmedSession = true;
    await _pumpPage(tester, unconfirmedApi, size: const Size(1280, 820));

    expect(find.text('登录会话未确认，暂无法读取举报记录'), findsOneWidget);
    expect(find.text('暂无已受理的举报记录'), findsNothing);

    final _ConfigurableReportApi emptyApi = _ConfigurableReportApi()
      ..returnEmptyConfirmed = true;
    await _pumpPage(tester, emptyApi, size: const Size(1280, 820));

    expect(find.text('暂无已受理的举报记录'), findsOneWidget);
    expect(find.text('登录会话未确认，暂无法读取举报记录'), findsNothing);
  });

  testWidgets('detail error is isolated to right pane and keeps list intact',
      (WidgetTester tester) async {
    final _ConfigurableReportApi api = _ConfigurableReportApi()
      ..failDetailForFirst = true;
    await _pumpPage(tester, api, size: const Size(1280, 820));

    expect(find.text('进度详情加载失败'), findsOneWidget);
    expect(find.text('重试加载详情'), findsOneWidget);
    // 左侧列表仍然存在
    expect(find.text('某号商小助手'), findsOneWidget);

    // 点击第三条（用户举报）可以正常加载详情，且按规则不展示帖子摘录
    await tester.tap(find.text('低价代充V_9981'));
    await tester.pumpAndSettle();
    expect(find.text('举报已处理完成'), findsOneWidget);
    expect(find.text('被举报内容摘录'), findsNothing);
    expect(find.textContaining('仅为主题贴与回复贴展示内容片段'), findsOneWidget);
  });

  testWidgets('medium 820px and compact 390px support single-column detail flow',
      (WidgetTester tester) async {
    final _ConfigurableReportApi api = _ConfigurableReportApi();
    await _pumpPage(tester, api, size: const Size(820, 720));

    expect(find.text('举报已处理完成'), findsNothing);
    await tester.tap(find.text('某号商小助手'));
    await tester.pumpAndSettle();
    expect(find.text('返回举报记录'), findsOneWidget);
    expect(find.text('举报已处理完成'), findsOneWidget);

    await tester.tap(find.text('返回举报记录'));
    await tester.pumpAndSettle();
    expect(find.text('返回举报记录'), findsNothing);

    // 窄屏 390px 压栈进入独立 ReportProgressPage
    await _pumpPage(tester, api, size: const Size(390, 844), dark: true);
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('某号商小助手'));
    await tester.pumpAndSettle();
    expect(find.byType(ReportProgressPage), findsOneWidget);
    expect(find.text('举报进度'), findsOneWidget);
  });

  testWidgets('account switch clears old caches and ignores stale responses',
      (WidgetTester tester) async {
    final Completer<TiebaReportRecordPage> staleCompleter =
        Completer<TiebaReportRecordPage>();
    final _ConfigurableReportApi api = _ConfigurableReportApi()
      ..pendingRecordsCompleter = staleCompleter;
    await _pumpPage(tester, api, size: const Size(1280, 820), settle: false);

    // 切换账号后，新请求走正常返回；随后再完成旧请求，旧响应应被丢弃
    final _ConfigurableReportApi nextApi = _ConfigurableReportApi()
      ..returnEmptyConfirmed = true;
    Global.tiebaAPI = nextApi;
    AccountStore.changes.value++;
    await tester.pumpAndSettle();

    staleCompleter.complete(
      const TiebaReportRecordPage(
        records: <TiebaReportRecord>[
          TiebaReportRecord(
            complaintId: 'stale_id',
            objectType: TiebaReportObjectType.thread,
            complaintedUserName: '旧账号数据',
          ),
        ],
        total: 1,
        userId: '18429031',
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('旧账号数据'), findsNothing);
    expect(find.text('暂无已受理的举报记录'), findsOneWidget);
  });

  testWidgets('ReportPage exposes record entry in app bar and result screen',
      (WidgetTester tester) async {
    final _ConfigurableReportApi api = _ConfigurableReportApi();
    Global.tiebaAPI = api;
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        theme: TiebananaTheme.light(tiebananaSeeds.values.first, 14),
        home: const ReportPage(
          target: TiebaReportTarget(
            kind: TiebaReportKind.user,
            userId: '456',
            name: '用户',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('举报记录'), findsOneWidget);
    await tester.tap(find.text('广告或垃圾信息'));
    await tester.pump();
    await tester.tap(find.text('提交举报'));
    await tester.pumpAndSettle();

    expect(find.text('举报已提交'), findsOneWidget);
    expect(find.text('查看举报记录'), findsOneWidget);
  });

  testWidgets(
      'compact 390px TabBar uses pill indicator without half-screen splash/overlay',
      (WidgetTester tester) async {
    final _ConfigurableReportApi api = _ConfigurableReportApi();
    await _pumpPage(tester, api, size: const Size(390, 844));

    final TabBar bar = tester.widget<TabBar>(find.byType(TabBar));
    expect(bar.splashFactory, NoSplash.splashFactory);
    expect(bar.overlayColor?.resolve(<WidgetState>{WidgetState.pressed}),
        Colors.transparent);
    expect(bar.indicatorSize, TabBarIndicatorSize.label);
    expect(bar.indicatorAnimation, isNull);
    expect(bar.labelStyle?.fontWeight, bar.unselectedLabelStyle?.fontWeight);
    expect(find.descendant(of: find.byType(TabBar), matching: find.text('已受理')),
        findsOneWidget);
    expect(find.descendant(of: find.byType(TabBar), matching: find.text('受理中')),
        findsOneWidget);
    expect(find.text('已加载 20 / 共 23 条'), findsOneWidget);

    // 点击切换到「受理中」后，页签文案不追加数量导致宽度跳变，数量在列表摘要行展示
    await tester.tap(find.descendant(
        of: find.byType(TabBar), matching: find.text('受理中')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.descendant(of: find.byType(TabBar), matching: find.text('受理中')),
        findsOneWidget);
    expect(find.text('已加载 2 / 共 2 条'), findsOneWidget);
    expect(
      api.listCalls.where((e) => e.$1 == TiebaReportRecordTab.processing).length,
      1,
    );
  });

  testWidgets('compact 390px supports horizontal swipe between tabs',
      (WidgetTester tester) async {
    final _ConfigurableReportApi api = _ConfigurableReportApi();
    await _pumpPage(tester, api, size: const Size(390, 844));

    expect(find.byType(TabBarView), findsOneWidget);
    expect(find.text('已加载 20 / 共 23 条'), findsOneWidget);
    expect(
      api.listCalls.where((e) => e.$1 == TiebaReportRecordTab.processing).length,
      0,
    );

    // 向左滑动切换到「受理中」页签
    await tester.fling(
      find.byType(TabBarView),
      const Offset(-300, 0),
      1000,
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('已加载 2 / 共 2 条'), findsOneWidget);
    expect(
      api.listCalls.where((e) => e.$1 == TiebaReportRecordTab.processing).length,
      1,
    );

    // 向右滑动切回「已受理」页签，保留已加载数据且不重复请求
    await tester.fling(
      find.byType(TabBarView),
      const Offset(300, 0),
      1000,
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('已加载 20 / 共 23 条'), findsOneWidget);
    expect(
      api.listCalls.where((e) => e.$1 == TiebaReportRecordTab.accepted).length,
      1,
    );
  });
}
