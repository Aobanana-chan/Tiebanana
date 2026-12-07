import 'dart:async';
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tieba_contract/tieba_contract.dart';
import 'package:tieba_contract/testing.dart';
import 'package:tiebanana/app/navigation/app_page_route.dart';
import 'package:tiebanana/core/config/default_config.dart';
import 'package:tiebanana/app/global.dart';
import 'package:tiebanana/features/history/data/dao_api.dart';
import 'package:tiebanana/features/thread/state/reply_events.dart';
import 'package:tiebanana/features/thread/data/thread_cache.dart';
import 'package:tiebanana/features/settings/state/app_settings.dart';
import 'package:tiebanana/features/thread/pages/thread_page.dart';
import 'package:tiebanana/shared/theme/tiebanana_seed.dart';
import 'package:tiebanana/shared/theme/tiebanana_theme.dart';
import 'package:tiebanana/features/thread/widgets/thread_floor_card.dart';

TiebaThreadPagePost _post(int floor) => TiebaThreadPagePost(
      id: '$floor',
      title: '',
      floor: '$floor',
      lbsInfo: '',
      subPostList: [],
      subPostNumber: '0',
      agreeNum: '${100 - floor}',
      content: [TiebaTextContent(text: '楼层内容 $floor\n用于分页阅读测试')],
      createTime: '1700000000',
      isFirstFloor: floor == 1,
      isInnerFloor: false,
      portrait: '',
      uid: '7',
      nameShow: '测试用户',
      username: 'test',
    );

TiebaThreadPage _page(int pn, {bool more = false, int? start, int? end}) =>
    TiebaThreadPage(
      posts: [
        for (int i = start ?? (pn - 1) * 5 + 2; i <= (end ?? pn * 5 + 1); i++)
          _post(i),
      ],
      page: TiebaPageInfo(currentPage: pn, hasMore: more, hasPrev: pn > 1),
      thread: TiebaThreadData(agreeType: '0'),
      userListSet: {
        '7': TiebaAuthor(
            icons: [],
            levelID: null,
            nameShow: '测试用户',
            portrait: '',
            uid: '7',
            username: 'test'),
      },
      videoInfo: null,
      isStored: false,
      tid: '123',
      title: '分页测试',
      fid: '1',
      forumName: '测试',
      avatar: '',
    );

class _Dao extends DAOAPI {
  @override
  void storeViewHistory(String tid, String title, String forumName) {}
}

class _Api extends DemoTiebaApi {
  _Api() : super(latency: Duration.zero);
  final List<int> calls = [];
  final List<String?> pidCalls = [];
  final List<bool> modes = [];
  Completer<TiebaThreadPage>? pending;
  final storeUpdates = <(String, String)>[];

  @override
  Future<void> threadAddStore(String tid, String pid, {int status = 1}) async {
    storeUpdates.add((tid, pid));
  }

  @override
  Future<TiebaThreadPage> getThreadPage(String kz,
      {String? pid, int pn = 1, int rn = 30, bool onlyLz = false}) {
    calls.add(pn);
    pidCalls.add(pid);
    modes.add(onlyLz);
    pending = Completer<TiebaThreadPage>();
    return pending!.future;
  }
}

Future<GlobalKey<ThreadPageMainState>> _mount(
    WidgetTester tester, TiebaThreadPage page,
    {String? pid, bool withPreviousRoute = false}) async {
  await tester.binding.setSurfaceSize(const Size(390, 600));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final key = GlobalKey<ThreadPageMainState>();
  final navigator = GlobalKey<NavigatorState>();
  final detail = Scaffold(
    body: ThreadPageMain(
      key: key,
      kz: '123',
      page: page,
      pid: pid,
      pn: page.page.currentPage,
      initPost: page.posts,
    ),
  );
  await tester.pumpWidget(ChangeNotifierProvider(
    create: (_) => APPSettingProvider(),
    child: MaterialApp(
      navigatorKey: navigator,
      theme: TiebananaTheme.light(seedOf('blue'), 16),
      home: withPreviousRoute ? const Scaffold(body: Text('上一页')) : detail,
    ),
  ));
  if (withPreviousRoute) {
    navigator.currentState!.push(appPageRoute<void>(builder: (_) => detail));
    await tester.pumpAndSettle();
  }
  return key;
}

Future<void> _swipeBack(WidgetTester tester, {double x = 4}) async {
  await tester.dragFrom(Offset(x, 300), const Offset(265, 0));
  await tester.pumpAndSettle();
}

/// 滚到列表底部后继续上拉并松手，触发一次底部动作。
Future<void> _pullUpAtBottom(WidgetTester tester) async {
  final scrollable = find.byType(CustomScrollView);
  final position =
      tester.state<ScrollableState>(find.byType(Scrollable).first).position;
  position.jumpTo(position.maxScrollExtent);
  await tester.pump();
  final gesture = await tester.startGesture(tester.getCenter(scrollable));
  await gesture.moveBy(const Offset(0, -40));
  await gesture.moveBy(const Offset(0, -140));
  await tester.pump();
  await gesture.up();
  // 松手后的回弹需要多帧才会静止并派发 ScrollEnd。
  for (int i = 0; i < 20; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  late _Api api;
  late DAOAPI oldDao;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    Global.profile = await SharedPreferences.getInstance();
    Global.setting = APPSetting.fromJson(defaultAPPSetting);
    Global.threadCache = ThreadCache();
    api = _Api();
    Global.tiebaAPI = api;
    oldDao = Global.daoapi;
    Global.daoapi = _Dao();
  });
  tearDown(() {
    Global.daoapi = oldDao;
    Global.tiebaAPI = DemoTiebaApi();
  });

  final iOS = TargetPlatformVariant({TargetPlatform.iOS});

  testWidgets('iOS 未收藏和离线收藏帖允许原生左缘侧滑返回', variant: iOS, (tester) async {
    for (final stored in [false, true]) {
      final key = await _mount(tester, _page(1)..isStored = stored,
          withPreviousRoute: true);
      if (stored) {
        key.currentState!.session.fail('离线');
        await tester.pumpAndSettle();
      }
      final route = ModalRoute.of(key.currentContext!)!;
      expect(route.popGestureEnabled, isTrue);
      await _swipeBack(tester);
      expect(find.text('上一页'), findsOneWidget);
      expect(api.storeUpdates, isEmpty);
    }
  });

  testWidgets('iOS 收藏帖左缘侧滑保留确认、取消与更新楼层', variant: iOS, (tester) async {
    final key = await _mount(tester, _page(1), withPreviousRoute: true);
    key.currentState!.isStored = true;
    await tester.pumpAndSettle();

    await _swipeBack(tester, x: 60);
    expect(find.byType(AlertDialog), findsNothing);
    await _swipeBack(tester);
    expect(find.byType(AlertDialog), findsOneWidget);
    await tester.tapAt(const Offset(4, 300));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.byType(ThreadPageMain), findsOneWidget);
    expect(api.storeUpdates, isEmpty);

    await _swipeBack(tester);
    final currentPid = key.currentState!.pid;
    expect(currentPid, isNotEmpty);
    await tester.tap(find.text('是'));
    await tester.pumpAndSettle();
    expect(api.storeUpdates, [('123', currentPid)]);
    expect(find.text('上一页'), findsOneWidget);
  });

  testWidgets('回帖成功重新读取末页并补入新增的一页，取消或其他帖子不刷新', (tester) async {
    final key = await _mount(tester, _page(1));
    replyEvents.sent('other');
    expect(api.calls, isEmpty);
    replyEvents.sent('123');
    expect(api.calls, [1]);
    api.pending!.complete(_page(1, more: true));
    await tester.pump();
    expect(api.calls, [1, 2]);
    api.pending!.complete(_page(2));
    await tester.pump();
    expect(key.currentState!.info.postList.map((p) => p.id), contains('11'));
    expect(key.currentState!.info.hasMore, isFalse);
    await tester.pumpWidget(const SizedBox());
    replyEvents.sent('123');
    expect(api.calls, [1, 2]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('楼中楼回复重新读取父楼所在页，不清除其他已读页', (tester) async {
    final key = await _mount(tester, _page(1, more: true));
    key.currentState!.nextPage();
    api.pending!.complete(_page(2));
    await tester.pump();
    replyEvents.sent('123', pid: '3');
    expect(api.calls, [2, 1]);
    api.pending!.complete(_page(1, more: true));
    await tester.pump();
    expect(key.currentState!.info.postPage.keys, [1, 2]);
    expect(key.currentState!.info.hasMore, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('翻页请求中收到回帖成功通知也会补发刷新', (tester) async {
    final key = await _mount(tester, _page(1, more: true));
    key.currentState!.nextPage();
    replyEvents.sent('123', pid: '3');
    expect(api.calls, [2]);
    api.pending!.complete(_page(2));
    await tester.pump();
    expect(api.calls, [2, 1]);
    api.pending!.complete(_page(1, more: true));
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('最后一页仍可向前加载，且上下边界互不覆盖', (tester) async {
    final key = await _mount(tester, _page(3));
    key.currentState!.prevPage();
    await tester.pump();
    expect(api.calls, [2]);
    expect(find.text('正在加载前面的楼层…'), findsOneWidget);
    api.pending!.complete(_page(2, more: true));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(key.currentState!.info.hasMore, isFalse);
    expect(key.currentState!.info.hasPrev, isTrue);
    key.currentState!.nextPage();
    expect(api.calls, [2]);
    key.currentState!.prevPage();
    expect(api.calls, [2, 1]);
    api.pending!.complete(_page(1, more: true));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(key.currentState!.info.hasPrev, isFalse);
    expect(key.currentState!.info.hasMore, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('带 pid 打开时滚动到合并缓存后才出现的目标楼层', (tester) async {
    final key = await _mount(tester, _page(1), pid: '27');
    key.currentState!.applyFreshPage(_page(5, start: 22, end: 29));
    await tester.pumpAndSettle();
    final target = find.byWidgetPredicate(
        (w) => w is ThreadFloorComment && w.postMain.id == '27');
    final viewport = tester.getRect(find.byType(CustomScrollView));
    expect(tester.getTopLeft(target).dy,
        inExclusiveRange(viewport.top, viewport.bottom));
    expect(api.calls, isEmpty);
  });

  testWidgets('收藏定位先补全当前页，避免遗漏目标之前的同页楼层', (tester) async {
    final key = await _mount(tester, _page(2, start: 9), pid: '9');
    await tester.pumpAndSettle();
    final anchor = find.byWidgetPredicate(
        (w) => w is ThreadFloorComment && w.postMain.id == '9');
    final before = tester.getTopLeft(anchor).dy;
    key.currentState!.prevPage();
    expect(api.calls, [2]);
    api.pending!.complete(_page(2));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(key.currentState!.info.postList.map((p) => p.id),
        ['7', '8', '9', '10', '11']);
    expect(tester.getTopLeft(anchor).dy, closeTo(before, 1));
    key.currentState!.prevPage();
    expect(api.calls, [2, 1]);
    api.pending!.complete(_page(1, more: true));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.takeException(), isNull);
  });

  testWidgets('向后翻页不覆盖前端边界，只看楼主缓存与普通模式独立', (tester) async {
    final key = await _mount(tester, _page(1, more: true));
    key.currentState!.nextPage();
    api.pending!.complete(_page(2));
    await tester.pump();
    expect(key.currentState!.info.hasPrev, isFalse);
    expect(key.currentState!.info.hasMore, isFalse);

    key.currentState!.onlyLz();
    await tester.pump();
    expect(api.modes, [false, true]);
    // 请求中再次切换不会让响应写入错误模式。
    key.currentState!.onlyLz();
    expect(key.currentState!.lz, isTrue);
    api.pending!.complete(_page(1, more: true));
    await tester.pump();
    key.currentState!.nextPage();
    api.pending!.complete(_page(2));
    await tester.pump();
    expect(key.currentState!.info.hasPrev, isFalse);
    key.currentState!.onlyLz();
    await tester.pump();
    expect(key.currentState!.info.bottomPn, 2);
    expect(key.currentState!.info.hasMore, isFalse);
    expect(api.calls, [2, 1, 2]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('下一页立即显示加载态、阻止重复请求，失败可重试并明确到底', (tester) async {
    final key = await _mount(tester, _page(1, more: true, end: 3));
    key.currentState!.nextPage();
    key.currentState!.nextPage();
    await tester.pump();
    expect(api.calls, [2]);
    expect(find.text('正在全力加载中'), findsOneWidget);
    final hidden = tester.widget<Opacity>(find
        .ancestor(of: find.text('正在全力加载中'), matching: find.byType(Opacity))
        .first);
    expect(hidden.opacity, 0);
    api.pending!.completeError(StateError('offline'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('正在浏览缓存，自动请求已暂停'), findsOneWidget);
    expect(find.text('苏格拉也有底'), findsNothing);
    key.currentState!.nextPage();
    key.currentState!.prevPage();
    key.currentState!.onlyLz();
    expect(api.calls, [2]);
    key.currentState!.onlyLz();
    await tester.ensureVisible(find.text('刷新'));
    await tester.tap(find.text('刷新'));
    await tester.pump();
    expect(api.calls, [2, 1]);
    api.pending!.complete(_page(1));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    final scrollable = find.byType(CustomScrollView);
    final position =
        tester.state<ScrollableState>(find.byType(Scrollable).first).position;
    position.jumpTo(position.maxScrollExtent);
    await tester.pump();
    expect(find.text('苏格拉也有底'), findsNothing);
    final gesture = await tester.startGesture(tester.getCenter(scrollable));
    await gesture.moveBy(const Offset(0, -30));
    await gesture.moveBy(const Offset(0, -140));
    await tester.pump();
    final revealed = tester.widget<Opacity>(find
        .ancestor(of: find.text('松开刷新'), matching: find.byType(Opacity))
        .first);
    expect(revealed.opacity, greaterThan(0));
    await gesture.up();
    for (int i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(api.calls, [2, 1, 1]);
    api.pending!.complete(_page(1));
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('未到底时上拉显示全力加载和跳动动画，松手隐藏', (tester) async {
    await _mount(tester, _page(1, more: true, end: 3));
    final scrollable = find.byType(CustomScrollView);
    final position =
        tester.state<ScrollableState>(find.byType(Scrollable).first).position;
    position.jumpTo(position.maxScrollExtent);
    await tester.pump();
    final gesture = await tester.startGesture(tester.getCenter(scrollable));
    await gesture.moveBy(const Offset(0, -30));
    await gesture.moveBy(const Offset(0, -140));
    await tester.pump();
    expect(api.calls, [2]);
    final caption = find.text('正在全力加载中');
    final opacity =
        find.ancestor(of: caption, matching: find.byType(Opacity)).first;
    expect(tester.widget<Opacity>(opacity).opacity, greaterThan(0));
    final dots = find.descendant(
        of: find.ancestor(of: caption, matching: find.byType(Row)).first,
        matching: find.byType(Transform));
    final before =
        tester.widget<Transform>(dots.first).transform.getTranslation().y;
    await tester.pump(const Duration(milliseconds: 150));
    final after =
        tester.widget<Transform>(dots.first).transform.getTranslation().y;
    expect(after, isNot(before));
    await gesture.up();
    for (int i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(tester.widget<Opacity>(opacity).opacity, 0);
    api.pending!.complete(_page(2));
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('距离底部一屏左右即预取，不必触底', (tester) async {
    await _mount(tester, _page(1, more: true, end: 20));
    final scrollable = find.byType(CustomScrollView);
    final position =
        tester.state<ScrollableState>(find.byType(Scrollable).first).position;
    position.jumpTo(position.maxScrollExtent - 500);
    await tester.pump();
    expect(api.calls, isEmpty);
    await tester.drag(scrollable, const Offset(0, -80));
    await tester.pump();
    expect(position.extentAfter, greaterThan(0));
    expect(api.calls, [2]);
    api.pending!.complete(_page(2));
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('默认正序，追加新页不按赞数重排已读楼层', (tester) async {
    final page = _page(1, more: true, end: 3);
    page.posts.first.agreeNum = '0';
    page.posts.last.agreeNum = '999';
    await _mount(tester, page);
    final floors = tester
        .widgetList<ThreadFloorComment>(find.byType(ThreadFloorComment))
        .map((w) => w.postMain.id)
        .toList();
    expect(floors, ['2', '3']);
  });

  testWidgets('最后一页继续上拉只刷新一次末页，新回复追加到底部', (tester) async {
    final key = await _mount(tester, _page(1, end: 20));
    await _pullUpAtBottom(tester);
    expect(find.text('正在刷新…'), findsOneWidget);
    expect(api.calls, [1]);
    // 刷新请求还在进行中，再次上拉不会重复请求。
    await _pullUpAtBottom(tester);
    expect(api.calls, [1]);
    api.pending!.complete(_page(1, end: 22));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(key.currentState!.info.postList.map((p) => p.id),
        containsAll(<String>['21', '22']));
    expect(key.currentState!.info.hasMore, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('底部刷新提示落在列表末尾空白区，不覆盖楼层内容', (tester) async {
    await _mount(tester, _page(1, end: 20));
    await _pullUpAtBottom(tester);
    expect(find.text('正在刷新…'), findsOneWidget);
    final Rect caption = tester.getRect(find.text('正在刷新…'));
    final List<ThreadFloorComment> floors = tester
        .widgetList<ThreadFloorComment>(find.byType(ThreadFloorComment))
        .toList();
    final Rect lastFloor = tester.getRect(find.byWidget(floors.last));
    expect(caption.top, greaterThanOrEqualTo(lastFloor.bottom));
    api.pending!.complete(_page(1, end: 20));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.takeException(), isNull);
  });

  testWidgets('底部提示跟手、松开回弹到文字高度，无新内容显示到底再收起', (tester) async {
    await _mount(tester, _page(1, end: 20));
    final scrollable = find.byType(CustomScrollView);
    final position =
        tester.state<ScrollableState>(find.byType(Scrollable).first).position;
    position.jumpTo(position.maxScrollExtent);
    await tester.pump();
    final gesture = await tester.startGesture(tester.getCenter(scrollable));
    await gesture.moveBy(const Offset(0, -30));
    await gesture.moveBy(const Offset(0, -24));
    await tester.pump();
    expect(find.text('下拉刷新'), findsOneWidget);
    await gesture.moveBy(const Offset(0, -140));
    await tester.pump();
    expect(find.text('松开刷新'), findsOneWidget);
    final footer = find.byKey(const ValueKey('thread-bottom-refresh-space'));
    final expandedHeight = tester.getSize(footer).height;
    final lastFloor = find.byWidgetPredicate(
        (widget) => widget is ThreadFloorComment && widget.postMain.id == '20');
    final expandedBottom = tester.getBottomLeft(lastFloor).dy;
    await gesture.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(api.calls, [1]);
    expect(find.text('正在刷新…'), findsOneWidget);
    expect(tester.getSize(footer).height, inExclusiveRange(56, expandedHeight));
    expect(tester.getBottomLeft(lastFloor).dy, greaterThan(expandedBottom));
    await tester.pump(const Duration(seconds: 2));
    expect(tester.getSize(footer).height, closeTo(56, .1));
    api.pending!.complete(_page(1, end: 20));
    await tester.pump();
    expect(find.text('苏格拉也有底'), findsOneWidget);
    expect(tester.getSize(footer).height, closeTo(56, .1));
    await tester.pump(const Duration(milliseconds: 850));
    await tester.pump(const Duration(milliseconds: 140));
    expect(tester.getSize(footer).height, lessThan(expandedHeight));
    await tester.pump(const Duration(milliseconds: 200));
    expect(tester.getSize(footer).height, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('松开刷新状态往回拖逐步收起，不突然弹回也不请求刷新', (tester) async {
    await _mount(tester, _page(1, end: 20));
    final scrollable = find.byType(CustomScrollView);
    final position =
        tester.state<ScrollableState>(find.byType(Scrollable).first).position;
    position.jumpTo(position.maxScrollExtent);
    await tester.pump();
    final gesture = await tester.startGesture(tester.getCenter(scrollable));
    await gesture.moveBy(const Offset(0, -30));
    await gesture.moveBy(const Offset(0, -160));
    await tester.pump();
    expect(find.text('松开刷新'), findsOneWidget);
    final footer = find.byKey(const ValueKey('thread-bottom-refresh-space'));
    final height = tester.getSize(footer).height;
    final offset = position.pixels;
    final lastFloor = find.byWidgetPredicate(
        (widget) => widget is ThreadFloorComment && widget.postMain.id == '20');
    final bottom = tester.getBottomLeft(lastFloor).dy;
    await gesture.moveBy(const Offset(0, 12));
    await tester.pump();
    expect(tester.getSize(footer).height, closeTo(height - 12, 1));
    expect(position.pixels, closeTo(offset, 1));
    expect(tester.getBottomLeft(lastFloor).dy, closeTo(bottom + 12, 1));
    await gesture.moveBy(Offset(0, height - 40));
    await tester.pump();
    expect(find.text('下拉刷新'), findsOneWidget);
    expect(tester.getSize(footer).height, greaterThan(0));
    await gesture.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.getSize(footer).height, 0);
    expect(api.calls, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('继续上拉有渐增阻尼，没有固定高度硬限位', (tester) async {
    await _mount(tester, _page(1, end: 20));
    final scrollable = find.byType(CustomScrollView);
    final position =
        tester.state<ScrollableState>(find.byType(Scrollable).first).position;
    position.jumpTo(position.maxScrollExtent);
    await tester.pump();
    final gesture = await tester.startGesture(tester.getCenter(scrollable));
    final footer = find.byKey(const ValueKey('thread-bottom-refresh-space'));
    await gesture.moveBy(const Offset(0, -30));
    await gesture.moveBy(const Offset(0, -140));
    await tester.pump();
    final first = tester.getSize(footer).height;
    await gesture.moveBy(const Offset(0, -140));
    await tester.pump();
    final second = tester.getSize(footer).height;
    await gesture.moveBy(const Offset(0, -140));
    await tester.pump();
    final third = tester.getSize(footer).height;
    expect(second, greaterThan(first));
    expect(third, greaterThan(second));
    expect(second, greaterThan(96));
    expect(third - second, lessThan(second - first));
    expect(second - first, lessThan(140));
    await gesture.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(tester.getSize(footer).height, closeTo(56, .1));
    expect(api.calls, [1]);
    api.pending!.complete(_page(1, end: 20));
    await tester.pump();
    await tester.pumpWidget(const SizedBox());
    expect(tester.takeException(), isNull);
  });

  testWidgets('底部刷新的新楼层淡入，已有楼层保持不透明', (tester) async {
    await _mount(tester, _page(1, end: 20));
    await _pullUpAtBottom(tester);
    api.pending!.complete(_page(1, end: 22));
    await tester.pump();
    FadeTransition fade(String id) => tester.widget<FadeTransition>(
        find.byKey(ValueKey('bottom-floor-$id'), skipOffstage: false));
    expect(fade('21').opacity.value, 0);
    expect(fade('20').opacity.value, 1);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 180));
    expect(fade('21').opacity.value, inExclusiveRange(0, 1));
    expect(fade('20').opacity.value, 1);
    await tester.pump(const Duration(milliseconds: 220));
    expect(fade('21').opacity.value, 1);
    expect(find.text('苏格拉也有底'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('末页刷新发现新页时继续加载', (tester) async {
    final key = await _mount(tester, _page(1, end: 20));
    await _pullUpAtBottom(tester);
    expect(api.calls, [1]);
    api.pending!.complete(_page(1, more: true, end: 20));
    await tester.pump();
    expect(api.calls, [1, 2]);
    api.pending!.complete(_page(2, start: 21, end: 25));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(key.currentState!.info.postList.map((p) => p.id), contains('25'));
    expect(key.currentState!.info.bottomPn, 2);
    expect(key.currentState!.info.hasMore, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('有下一页且加载失败时，上拉优先重试下一页', (tester) async {
    final key = await _mount(tester, _page(1, more: true, end: 20));
    key.currentState!.nextPage();
    expect(api.calls, [2]);
    api.pending!.completeError(StateError('offline'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await _pullUpAtBottom(tester);
    expect(api.calls, [2, 2]);
    api.pending!.complete(_page(2, start: 21, end: 25));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(key.currentState!.info.postList.map((p) => p.id), contains('21'));
    expect(key.currentState!.info.hasMore, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('末页刷新失败显示重试条，点击可重试', (tester) async {
    final key = await _mount(tester, _page(1, end: 20));
    await _pullUpAtBottom(tester);
    api.pending!.completeError(StateError('offline'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('刷新失败，点击重试'), findsOneWidget);
    await tester.tap(find.text('刷新失败，点击重试'));
    await tester.pump();
    expect(api.calls, [1, 1]);
    api.pending!.complete(_page(1, end: 21));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(key.currentState!.info.postList.map((p) => p.id), contains('21'));
    expect(tester.takeException(), isNull);
  });

  testWidgets('从 pid 进入中间页并向上加载前页，跨页顺延楼层不误标已删除', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(ChangeNotifierProvider(
      create: (_) => APPSettingProvider(),
      child: MaterialApp(
        theme: TiebananaTheme.light(seedOf('blue'), 16),
        home: const ThreadPageRoute(kz: '123', pid: '9'),
      ),
    ));
    await tester.pump();
    expect(api.pidCalls, ['9']);

    // 真实接口带 pid 会从目标楼层起返回一页数量，跨越到下一页（9..11 为第 2 页，12..14 属于第 3 页）。
    api.pending!.complete(_page(2, more: true, start: 9, end: 14));
    await tester.pumpAndSettle();

    final state =
        tester.state<ThreadPageMainState>(find.byType(ThreadPageMain));
    // 向上滑动加载前面的楼层：先补全第 2 页（7..11），再加载第 1 页（1..6）。
    state.prevPage();
    expect(api.calls, [1, 2]);
    api.pending!.complete(_page(2, more: true, start: 7, end: 11));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('已删除'), findsNothing);
    expect(state.info.postList.where((p) => p.isDeleted), isEmpty);

    state.prevPage();
    expect(api.calls, [1, 2, 1]);
    api.pending!.complete(_page(1, more: true, start: 1, end: 6));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('已删除'), findsNothing);
    expect(state.info.postList.map((p) => p.id),
        [for (int i = 1; i <= 14; i++) '$i']);
    expect(state.info.postList.where((p) => p.isDeleted), isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('已有旧页缓存时从 pid 进入中间页，切换连续窗口后可正常向上加载前页', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final stateKey = GlobalKey<ThreadPageMainState>();
    // 模拟挂载旧的第 1 页缓存后，收到 pid 定位到第 3 页的后台刷新。
    await tester.pumpWidget(ChangeNotifierProvider(
      create: (_) => APPSettingProvider(),
      child: MaterialApp(
        theme: TiebananaTheme.light(seedOf('blue'), 16),
        home: Scaffold(
          body: ThreadPageMain(
            key: stateKey,
            kz: '123',
            page: _page(1, more: true, start: 1, end: 5),
            pid: '15',
            pn: 1,
            initPost: [for (int i = 1; i <= 5; i++) _post(i)],
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    stateKey.currentState!
        .applyFreshPage(_page(3, more: true, start: 15, end: 18));
    await tester.pumpAndSettle();
    expect(stateKey.currentState!.info.topPn, 3);
    expect(stateKey.currentState!.info.hasPrev, isTrue);

    stateKey.currentState!.prevPage();
    expect(api.calls, [3]);
    api.pending!.complete(_page(3, more: true, start: 12, end: 16));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('已删除'), findsNothing);
    stateKey.currentState!.prevPage();
    expect(api.calls, [3, 2]);
    api.pending!.complete(_page(2, more: true, start: 7, end: 11));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('已删除'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('悬停保活楼层包含多个富文本片段时，查看更早楼层不触发 !debugNeedsLayout 异常',
      (tester) async {
    TiebaThreadPagePost richPost(int floor) => TiebaThreadPagePost(
          id: '$floor',
          title: '',
          floor: '$floor',
          lbsInfo: '',
          subPostList: [],
          subPostNumber: '0',
          agreeNum: '10',
          content: [
            TiebaTextContent(text: '楼层内容 $floor '),
            TiebaLinkContent(text: '查看链接', link: 'https://example.com/$floor'),
          ],
          createTime: '1700000000',
          isFirstFloor: floor == 1,
          isInnerFloor: false,
          portrait: '',
          uid: '7',
          nameShow: '测试用户',
          username: 'test',
        );

    final page2 = _page(2, more: true, start: 21, end: 25);
    page2.posts
      ..clear()
      ..addAll([for (int i = 21; i <= 25; i++) richPost(i)]);
    final key = await _mount(tester, page2);
    await tester.pumpAndSettle();

    // 桌面鼠标悬停在首个楼层卡片上，触发 InkWell 的 AutomaticKeepAliveClientMixin 保活。
    final firstFloor = find.byWidgetPredicate(
        (w) => w is ThreadFloorComment && w.postMain.id == '21');
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: tester.getCenter(firstFloor));
    addTearDown(mouse.removePointer);
    await tester.pump();

    key.currentState!.prevPage();
    expect(api.calls, [1]);
    final page1 = _page(1, more: true, start: 1, end: 20);
    page1.posts
      ..clear()
      ..addAll([for (int i = 1; i <= 20; i++) richPost(i)]);
    api.pending!.complete(page1);
    await tester.pump();
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('中间页向上加载高差悬殊的大页时，首条可见楼层原地不动、不超界白屏也不连环翻页',
      (tester) async {
    TiebaThreadPagePost sizedPost(int floor, int lines) => TiebaThreadPagePost(
          id: '$floor',
          title: '',
          floor: '$floor',
          lbsInfo: '',
          subPostList: [],
          subPostNumber: '0',
          agreeNum: '10',
          content: [
            TiebaTextContent(
              text: [
                for (int l = 0; l < lines; l++) '第$floor楼第${l + 1}行内容用于拉开高度差',
              ].join('\n'),
            ),
          ],
          createTime: '1700000000',
          isFirstFloor: floor == 1,
          isInnerFloor: false,
          portrait: '',
          uid: '7',
          nameShow: '测试用户',
          username: 'test',
        );

    // 从第 3 页（30 条短楼层）开始。
    final page3 = _page(3, more: true, start: 62, end: 91);
    page3.posts
      ..clear()
      ..addAll([for (int i = 62; i <= 91; i++) sizedPost(i, 1)]);
    final key = await _mount(tester, page3);
    await tester.pumpAndSettle();

    final position =
        tester.state<ScrollableState>(find.byType(Scrollable).first).position;
    final anchor = find.byWidgetPredicate(
        (w) => w is ThreadFloorComment && w.postMain.id == '62');

    // 向上拉动触发加载第 2 页：前 5 层极高、后 25 层极矮。
    await tester.drag(find.byType(CustomScrollView), const Offset(0, 80));
    await tester.pump();
    expect(api.calls, [2]);
    final double beforeY = tester.getTopLeft(anchor).dy;

    final page2 = _page(2, more: true, start: 32, end: 61);
    page2.posts
      ..clear()
      ..addAll([
        for (int i = 32; i <= 36; i++) sizedPost(i, 24),
        for (int i = 37; i <= 61; i++) sizedPost(i, 1),
      ]);
    api.pending!.complete(page2);
    await tester.pump();

    // 同一帧完成后，第 62 楼仍停在原本位置且没有超出 maxScrollExtent，也没连环请求第 1 页。
    expect(anchor, findsOneWidget);
    expect(tester.getTopLeft(anchor).dy, closeTo(beforeY, 0.5));
    expect(position.pixels, lessThanOrEqualTo(position.maxScrollExtent));
    expect(api.calls, [2]);

    // 再继续向上滑到顶部并加载第 1 页（前矮后高 + 首楼 1 楼出现），第 32 楼同样原地不动。
    await tester.pumpAndSettle();
    position.jumpTo(position.minScrollExtent + 120);
    await tester.pumpAndSettle();

    final anchor32 = find.byWidgetPredicate(
        (w) => w is ThreadFloorComment && w.postMain.id == '32');

    await tester.drag(find.byType(CustomScrollView), const Offset(0, 80));
    await tester.pump();
    expect(api.calls, [2, 1]);
    final double before32Y = tester.getTopLeft(anchor32).dy;

    final page1 = _page(1, more: true, start: 1, end: 31);
    page1.posts
      ..clear()
      ..addAll([
        sizedPost(1, 10)..title = '主楼标题',
        for (int i = 2; i <= 10; i++) sizedPost(i, 1),
        for (int i = 11; i <= 31; i++) sizedPost(i, 12),
      ]);
    api.pending!.complete(page1);
    await tester.pump();

    expect(anchor32, findsOneWidget);
    expect(tester.getTopLeft(anchor32).dy, closeTo(before32Y, 0.5));
    expect(position.pixels, lessThanOrEqualTo(position.maxScrollExtent));
    expect(key.currentState!.info.postList.length, 91);
    expect(tester.takeException(), isNull);
  });

  testWidgets('宽屏模式从中间页向上翻阅，补入前页后锚点楼层位置保持不变', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final page3 = _page(3, more: true, start: 62, end: 91);
    final key = GlobalKey<ThreadPageMainState>();
    await tester.pumpWidget(ChangeNotifierProvider(
      create: (_) => APPSettingProvider(),
      child: MaterialApp(
        theme: TiebananaTheme.light(seedOf('blue'), 16),
        home: ThreadPageMain(
          key: key,
          kz: '123',
          page: page3,
          pid: null,
          pn: 3,
          initPost: page3.posts,
        ),
      ),
    ));
    await tester.pumpAndSettle();

    final anchor = find.byWidgetPredicate(
        (w) => w is ThreadFloorComment && w.postMain.id == '62');
    final double beforeY = tester.getTopLeft(anchor).dy;

    key.currentState!.prevPage();
    await tester.pump();
    expect(api.calls, [2]);
    api.pending!.complete(_page(2, more: true, start: 32, end: 61));
    await tester.pump();

    expect(anchor, findsOneWidget);
    expect(tester.getTopLeft(anchor).dy, closeTo(beforeY, 0.5));
    expect(tester.takeException(), isNull);
  });

  testWidgets('applyFreshPage 收到 currentPage 为 0 时不会清空已有楼层', (tester) async {
    final key = await _mount(tester, _page(2, more: true, start: 10, end: 15));
    await tester.pumpAndSettle();

    final weirdPage = _page(0, more: true, start: 10, end: 15);
    key.currentState!.applyFreshPage(weirdPage);
    await tester.pump();

    expect(key.currentState!.info.postList, isNotEmpty);
    expect(key.currentState!.info.postPage.keys, isNot(contains(0)));
    expect(tester.takeException(), isNull);
  });

  testWidgets('惯性向上滑动期间前页返回，列表继续平滑滚动且不丢失或卡住', (tester) async {
    TiebaThreadPagePost sizedPost(int floor) => TiebaThreadPagePost(
          id: '$floor',
          title: '',
          floor: '$floor',
          lbsInfo: '',
          subPostList: [],
          subPostNumber: '0',
          agreeNum: '5',
          content: [
            TiebaTextContent(text: '第$floor楼内容\n第二行\n第三行'),
          ],
          createTime: '1700000000',
          isFirstFloor: false,
          isInnerFloor: false,
          portrait: '',
          uid: '7',
          nameShow: '测试用户',
          username: 'test',
        );

    final page3 = _page(3, more: true, start: 62, end: 91);
    page3.posts
      ..clear()
      ..addAll([for (int i = 62; i <= 91; i++) sizedPost(i)]);
    await _mount(tester, page3);
    await tester.pumpAndSettle();

    final position =
        tester.state<ScrollableState>(find.byType(Scrollable).first).position;
    position.jumpTo(700);
    await tester.pumpAndSettle();

    // 向下轻滑（向上翻阅）并带惯性。
    await tester.fling(find.byType(CustomScrollView), const Offset(0, 220), 900);
    await tester.pump();
    expect(api.calls, [2]);

    final page2 = _page(2, more: true, start: 32, end: 61);
    page2.posts
      ..clear()
      ..addAll([for (int i = 32; i <= 61; i++) sizedPost(i)]);
    api.pending!.complete(page2);
    for (int i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    if (api.calls.length > 1) {
      final page1 = _page(1, more: true, start: 1, end: 31);
      page1.posts
        ..clear()
        ..addAll([for (int i = 1; i <= 31; i++) sizedPost(i)]);
      api.pending!.complete(page1);
      for (int i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    expect(position.pixels, greaterThanOrEqualTo(0));
    expect(position.pixels, lessThanOrEqualTo(position.maxScrollExtent));
    expect(find.byType(ThreadFloorComment), findsWidgets);
    expect(tester.takeException(), isNull);
  });
}
