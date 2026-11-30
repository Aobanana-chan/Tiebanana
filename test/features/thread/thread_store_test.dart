import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tieba_contract/testing.dart';
import 'package:tieba_contract/tieba_contract.dart';
import 'package:tiebanana/app/global.dart';
import 'package:tiebanana/core/config/default_config.dart';
import 'package:tiebanana/features/account/state/user_state.dart';
import 'package:tiebanana/features/history/data/dao_api.dart';
import 'package:tiebanana/features/message/state/message_reminder.dart';
import 'package:tiebanana/features/settings/state/app_settings.dart';
import 'package:tiebanana/features/thread/data/thread_cache.dart';
import 'package:tiebanana/features/thread/pages/thread_page.dart';
import 'package:tiebanana/features/thread/widgets/thread_reply_bar.dart';
import 'package:tiebanana/shared/theme/tiebanana_seed.dart';
import 'package:tiebanana/shared/theme/tiebanana_theme.dart';
import 'package:tiebanana/shared/widgets/app_toast.dart';

TiebaThreadPagePost _post(int floor) => TiebaThreadPagePost(
      id: '$floor',
      title: floor == 1 ? '收藏数量测试帖' : '',
      floor: '$floor',
      lbsInfo: '',
      subPostList: const <TiebaSubPost>[],
      subPostNumber: '0',
      agreeNum: '3',
      content: <TiebaPostContent>[TiebaTextContent(text: '第 $floor 楼内容')],
      createTime: '1700000000',
      isFirstFloor: floor == 1,
      isInnerFloor: false,
      portrait: '',
      uid: '7',
      nameShow: '测试用户',
      username: 'test',
    );

TiebaThreadPage _page({
  int storeCount = 10,
  bool isStored = false,
}) =>
    TiebaThreadPage(
      posts: <TiebaThreadPagePost>[_post(1), _post(2)],
      page: TiebaPageInfo(currentPage: 1, hasMore: false, hasPrev: false),
      thread: TiebaThreadData(agreeType: '0', storeCount: storeCount),
      userListSet: <String, TiebaAuthor>{
        '7': TiebaAuthor(
          icons: const <String>[],
          levelID: '5',
          nameShow: '测试用户',
          portrait: '',
          uid: '7',
          username: 'test',
        ),
      },
      videoInfo: null,
      isStored: isStored,
      tid: '123',
      title: '收藏数量测试帖',
      fid: '1',
      forumName: '测试',
      avatar: '',
    );

class _Dao extends DAOAPI {
  @override
  void storeViewHistory(String tid, String title, String forumName) {}
}

class _RecordingStoreApi extends DemoTiebaApi {
  _RecordingStoreApi() : super(latency: Duration.zero);

  int addCalls = 0;
  int removeCalls = 0;
  TiebaThreadPage? nextRefreshPage;

  @override
  Future<void> threadAddStore(String tid, String pid, {int status = 1}) async {
    addCalls++;
  }

  @override
  Future<void> threadRemoveStore(String tid) async {
    removeCalls++;
  }

  @override
  Future<TiebaThreadPage> getThreadPage(
    String kz, {
    String? pid,
    int pn = 1,
    int rn = 30,
    bool onlyLz = false,
  }) async {
    return nextRefreshPage ?? _page();
  }
}

Future<GlobalKey<ThreadPageMainState>> _mountThread(
  WidgetTester tester,
  TiebaThreadPage page, {
  Size size = const Size(390, 844),
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);

  final GlobalKey<ThreadPageMainState> key = GlobalKey<ThreadPageMainState>();
  await tester.pumpWidget(
    MultiProvider(
      providers: <ChangeNotifierProvider<dynamic>>[
        ChangeNotifierProvider<APPSettingProvider>(
          create: (_) => APPSettingProvider(),
        ),
        ChangeNotifierProvider<User>(
          create: (_) => User(),
        ),
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        scaffoldMessengerKey: Fluttertoast.messengerKey,
        theme: TiebananaTheme.light(seedOf('blue'), 16),
        home: Scaffold(
          body: ThreadPageMain(
            key: key,
            kz: page.tid,
            page: page,
            pid: null,
            pn: 1,
            initPost: page.posts,
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return key;
}

void main() {
  late _RecordingStoreApi api;
  late DAOAPI oldDao;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'uid': '10001',
      'userName': '烤面包边',
    });
    Global.profile = await SharedPreferences.getInstance();
    Global.setting = APPSetting.fromJson(defaultAPPSetting);
    Global.threadCache = ThreadCache();
    api = _RecordingStoreApi();
    Global.tiebaAPI = api;
    oldDao = Global.daoapi;
    Global.daoapi = _Dao();
    MessageReminder.reset();
  });

  tearDown(() {
    Global.daoapi = oldDao;
    Global.tiebaAPI = DemoTiebaApi();
  });

  testWidgets('竖屏底栏点击收藏与取消收藏时收藏数量同步增减（初始未收藏）', (
    WidgetTester tester,
  ) async {
    await _mountThread(tester, _page(storeCount: 10, isStored: false));

    final Finder replyBar = find.byType(ThreadReplyBar);
    expect(find.descendant(of: replyBar, matching: find.text('10')),
        findsOneWidget);

    await tester.tap(find.byTooltip('收藏'));
    await tester.pumpAndSettle();

    expect(api.addCalls, 1);
    expect(find.descendant(of: replyBar, matching: find.text('11')),
        findsOneWidget);
    expect(find.byTooltip('取消收藏'), findsOneWidget);

    await tester.tap(find.byTooltip('取消收藏'));
    await tester.pumpAndSettle();

    expect(api.removeCalls, 1);
    expect(find.descendant(of: replyBar, matching: find.text('10')),
        findsOneWidget);
    expect(find.byTooltip('收藏'), findsOneWidget);
  });

  testWidgets('竖屏底栏点击取消收藏与重新收藏时收藏数量同步增减（初始已收藏）', (
    WidgetTester tester,
  ) async {
    await _mountThread(tester, _page(storeCount: 10, isStored: true));

    final Finder replyBar = find.byType(ThreadReplyBar);
    expect(find.descendant(of: replyBar, matching: find.text('10')),
        findsOneWidget);

    await tester.tap(find.byTooltip('取消收藏'));
    await tester.pumpAndSettle();

    expect(api.removeCalls, 1);
    expect(find.descendant(of: replyBar, matching: find.text('9')),
        findsOneWidget);

    await tester.tap(find.byTooltip('收藏'));
    await tester.pumpAndSettle();

    expect(api.addCalls, 1);
    expect(find.descendant(of: replyBar, matching: find.text('10')),
        findsOneWidget);
  });

  testWidgets('宽屏右侧栏点击收藏与取消收藏时收藏数量同步增减', (WidgetTester tester) async {
    await _mountThread(
      tester,
      _page(storeCount: 10, isStored: false),
      size: const Size(1280, 800),
    );

    expect(find.text('10'), findsOneWidget);
    expect(find.text('收藏'), findsNWidgets(2));

    await tester.tap(find.text('10'));
    await tester.pumpAndSettle();

    expect(api.addCalls, 1);
    expect(find.text('11'), findsOneWidget);
    expect(find.text('已收藏'), findsNWidgets(2));

    await tester.tap(find.text('11'));
    await tester.pumpAndSettle();

    expect(api.removeCalls, 1);
    expect(find.text('10'), findsOneWidget);
    expect(find.text('收藏'), findsNWidgets(2));
  });

  testWidgets('收藏后翻页刷新返回最新服务端收藏数时不重复累加', (WidgetTester tester) async {
    final GlobalKey<ThreadPageMainState> key =
        await _mountThread(tester, _page(storeCount: 10, isStored: false));

    await tester.tap(find.byTooltip('收藏'));
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: find.byType(ThreadReplyBar), matching: find.text('11')),
      findsOneWidget,
    );

    api.nextRefreshPage = _page(storeCount: 11, isStored: true);
    key.currentState!.applyFreshPage(api.nextRefreshPage!, completePage: true);
    await tester.pumpAndSettle();

    expect(
      find.descendant(of: find.byType(ThreadReplyBar), matching: find.text('11')),
      findsOneWidget,
    );

    await tester.tap(find.byTooltip('取消收藏'));
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: find.byType(ThreadReplyBar), matching: find.text('10')),
      findsOneWidget,
    );
  });
}
