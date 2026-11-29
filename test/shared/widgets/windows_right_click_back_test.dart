import 'package:extended_image/extended_image.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tiebanana/app/global.dart';
import 'package:tiebanana/app/navigation/app_route_observer.dart';
import 'package:tiebanana/core/config/default_config.dart';
import 'package:tiebanana/shared/media/img_explorer.dart';
import 'package:tiebanana/shared/theme/tiebanana_seed.dart';
import 'package:tiebanana/shared/theme/tiebanana_theme.dart';
import 'package:tiebanana/shared/widgets/broadcast_image_lightbox.dart';
import 'package:tiebanana/shared/widgets/desktop_shell.dart';
import 'package:tiebanana/shared/widgets/windows_right_click_back.dart';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    Global.profile = await SharedPreferences.getInstance();
    Global.setting = APPSetting.fromJson(defaultAPPSetting)
      ..pictureLoadSetting = 1
      ..sidebarFolded = false;
  });

  Future<void> rightClickAt(WidgetTester tester, Offset position) async {
    final TestGesture gesture = await tester.startGesture(
      position,
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryMouseButton,
    );
    await gesture.up();
    await tester.pump();
  }

  Future<({GlobalKey<NavigatorState> navKey, PageRouteObserver observer})>
      pumpShell(
    WidgetTester tester, {
    required Widget home,
    Size size = const Size(1000, 700),
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);

    final GlobalKey<NavigatorState> navKey = GlobalKey<NavigatorState>();
    final PageRouteObserver observer = PageRouteObserver();

    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navKey,
        navigatorObservers: <NavigatorObserver>[observer],
        theme: TiebananaTheme.light(seedOf('blue'), 16),
        builder: (BuildContext context, Widget? child) => WindowsRightClickBack(
          navigatorKey: navKey,
          currentRoute: () => observer.currentRoute,
          child: child ?? const SizedBox.shrink(),
        ),
        home: home,
      ),
    );
    await tester.pump();
    return (navKey: navKey, observer: observer);
  }

  testWidgets('Windows 端右键点击空白区域可返回上一页，根路由不退出', (WidgetTester tester) async {
    await pumpShell(
      tester,
      home: Builder(
        builder: (BuildContext context) => Scaffold(
          body: Stack(
            children: <Widget>[
              const Positioned(
                left: 20,
                top: 20,
                child: Text('首页空白'),
              ),
              Center(
                child: FilledButton(
                  onPressed: () {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => Scaffold(
                          body: Stack(
                            children: <Widget>[
                              const Positioned(
                                left: 20,
                                top: 20,
                                child: Text('二级页标题'),
                              ),
                              Center(
                                child: ElevatedButton(
                                  onPressed: () {},
                                  child: const Text('普通按钮'),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                  child: const Text('进入二级页'),
                ),
              ),
            ],
          ),
        ),
      ),
    );

    // 根路由右键空白不会退出或报错。
    await rightClickAt(tester, const Offset(900, 600));
    await tester.pumpAndSettle();
    expect(find.text('进入二级页'), findsOneWidget);

    await tester.tap(find.text('进入二级页'));
    await tester.pumpAndSettle();
    expect(find.text('二级页标题'), findsOneWidget);

    // 右键点击按钮不会返回。
    await rightClickAt(tester, tester.getCenter(find.text('普通按钮')));
    await tester.pumpAndSettle();
    expect(find.text('二级页标题'), findsOneWidget);

    // 右键点击空白区域返回首页。
    await rightClickAt(tester, const Offset(900, 600));
    await tester.pumpAndSettle();
    expect(find.text('二级页标题'), findsNothing);
    expect(find.text('进入二级页'), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('非 Windows 平台右键点击空白区域不触发返回', (WidgetTester tester) async {
    await pumpShell(
      tester,
      home: Builder(
        builder: (BuildContext context) => Scaffold(
          body: Center(
            child: FilledButton(
              onPressed: () {
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const Scaffold(body: SizedBox.expand()),
                  ),
                );
              },
              child: const Text('进入二级页'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('进入二级页'));
    await tester.pumpAndSettle();
    expect(find.text('进入二级页'), findsNothing);

    await rightClickAt(tester, const Offset(900, 600));
    await tester.pumpAndSettle();
    expect(find.text('进入二级页'), findsNothing);
  },
      variant: const TargetPlatformVariant(<TargetPlatform>{
        TargetPlatform.android,
        TargetPlatform.macOS,
      }));

  testWidgets('按钮、禁用按钮、输入框、可选中文本、链接与显式阻止区均不触发右键返回',
      (WidgetTester tester) async {
    final TextEditingController textController =
        TextEditingController(text: '可编辑文本');
    addTearDown(textController.dispose);
    final TapGestureRecognizer linkRecognizer = TapGestureRecognizer()
      ..onTap = () {};
    addTearDown(linkRecognizer.dispose);

    await pumpShell(
      tester,
      home: Builder(
        builder: (BuildContext context) => Scaffold(
          body: Center(
            child: FilledButton(
              onPressed: () {
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => Scaffold(
                      body: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          const IconButton(
                            onPressed: null,
                            icon: Icon(Icons.block),
                            tooltip: '禁用按钮',
                          ),
                          InkWell(
                            onTap: () {},
                            child: const Padding(
                              padding: EdgeInsets.all(12),
                              child: Text('InkWell区域'),
                            ),
                          ),
                          GestureDetector(
                            onTap: () {},
                            child: const Padding(
                              padding: EdgeInsets.all(12),
                              child: Text('手势点击区域'),
                            ),
                          ),
                          SizedBox(
                            width: 240,
                            child: TextField(controller: textController),
                          ),
                          const SelectionArea(
                            child: Text('这是一段可以复制的正文内容'),
                          ),
                          Text.rich(
                            TextSpan(
                              text: '@某用户',
                              recognizer: linkRecognizer,
                            ),
                          ),
                          const RightClickBackRegion(
                            behavior: RightClickBackBehavior.block,
                            child: SizedBox(
                              width: 120,
                              height: 60,
                              child: Center(child: Text('保留右键区域')),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
              child: const Text('打开测试页'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('打开测试页'));
    await tester.pumpAndSettle();

    for (final Finder target in <Finder>[
      find.byTooltip('禁用按钮'),
      find.text('InkWell区域'),
      find.text('手势点击区域'),
      find.byType(TextField),
      find.text('这是一段可以复制的正文内容'),
      find.text('@某用户'),
      find.text('保留右键区域'),
    ]) {
      await rightClickAt(tester, tester.getCenter(target));
      await tester.pumpAndSettle();
      expect(find.text('保留右键区域'), findsOneWidget,
          reason: '右键点击 $target 不应触发返回');
    }

    // 右键拖拽超过阈值也不应触发返回。
    final TestGesture drag = await tester.startGesture(
      const Offset(800, 500),
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryMouseButton,
    );
    await drag.moveBy(const Offset(40, 0));
    await drag.up();
    await tester.pumpAndSettle();
    expect(find.text('保留右键区域'), findsOneWidget);

    // 右键点击真正空白区域可正常返回。
    await rightClickAt(tester, const Offset(800, 500));
    await tester.pumpAndSettle();
    expect(find.text('打开测试页'), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('图片预览打开后，右键点非按钮区域退出预览，右键点按钮不退出',
      (WidgetTester tester) async {
    await pumpShell(
      tester,
      home: Builder(
        builder: (BuildContext context) => Scaffold(
          body: Center(
            child: FilledButton(
              onPressed: () {
                Navigator.of(context).push(
                  ImageExplorerRoute(
                    builder: (_) => const ZoomedImgExplorer(
                      imgUrls: <String>['https://test.invalid/preview.png'],
                      highQualityUrls: <String>[
                        'https://test.invalid/preview-org.png'
                      ],
                      heroTagSalt: 'win-right-click',
                    ),
                  ),
                );
              },
              child: const Text('打开图片预览'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('打开图片预览'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(ZoomedImgExplorer), findsOneWidget);

    // 右键点击保存按钮 / 返回按钮 / 查看原图按钮均不退出预览。
    await rightClickAt(tester, tester.getCenter(find.byTooltip('保存原图')));
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.byType(ZoomedImgExplorer), findsOneWidget);

    await rightClickAt(tester, tester.getCenter(find.text('查看原图')));
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.byType(ZoomedImgExplorer), findsOneWidget);

    await rightClickAt(tester, tester.getCenter(find.byTooltip('返回')));
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.byType(ZoomedImgExplorer), findsOneWidget);

    // 右键点击图片画布 / 黑底空白区域，退出预览。
    final Offset canvasCenter =
        tester.getCenter(find.byType(ExtendedImageGesturePageView));
    await rightClickAt(tester, canvasCenter);
    await tester.pump();
    // 连续快速再右键一次，冷却时间内不会误退下层页面。
    await rightClickAt(tester, canvasCenter);
    await tester.pump(const Duration(milliseconds: 350));

    expect(find.byType(ZoomedImgExplorer), findsNothing);
    expect(find.text('打开图片预览'), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('桌面灯箱预览右键点非按钮区域关闭，右键点缩放或关闭按钮不触发重复关闭',
      (WidgetTester tester) async {
    await pumpShell(
      tester,
      home: Builder(
        builder: (BuildContext context) => Scaffold(
          body: Center(
            child: FilledButton(
              onPressed: () {
                showBroadcastImageLightbox(
                  context,
                  url: 'https://test.invalid/broadcast.png',
                  title: '灯箱标题',
                  desktop: true,
                );
              },
              child: const Text('打开灯箱'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('打开灯箱'));
    await tester.pumpAndSettle();
    expect(find.text('灯箱标题'), findsOneWidget);

    // 右键点击放大按钮不关闭灯箱。
    await rightClickAt(tester, tester.getCenter(find.text('+')));
    await tester.pumpAndSettle();
    expect(find.text('灯箱标题'), findsOneWidget);

    // 右键点击图片画布（InteractiveViewer）非按钮区域关闭灯箱。
    await rightClickAt(tester, tester.getCenter(find.byType(InteractiveViewer)));
    await tester.pumpAndSettle();
    expect(find.text('灯箱标题'), findsNothing);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('不可点遮罩关闭的弹窗不被右键关闭，可关闭弹窗遵循 PopScope',
      (WidgetTester tester) async {
    bool popInvoked = false;
    await pumpShell(
      tester,
      home: Builder(
        builder: (BuildContext context) => Scaffold(
          body: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                FilledButton(
                  onPressed: () {
                    showDialog<void>(
                      context: context,
                      barrierDismissible: false,
                      builder: (BuildContext dialogContext) => AlertDialog(
                        title: const Text('强制弹窗'),
                        actions: <Widget>[
                          TextButton(
                            onPressed: () => Navigator.of(dialogContext).pop(),
                            child: const Text('关闭弹窗'),
                          ),
                        ],
                      ),
                    );
                  },
                  child: const Text('打开强制弹窗'),
                ),
                FilledButton(
                  onPressed: () {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => PopScope<void>(
                          canPop: false,
                          onPopInvokedWithResult: (bool didPop, void _) {
                            if (!didPop) popInvoked = true;
                          },
                          child: const Scaffold(body: Text('带退出确认的页面')),
                        ),
                      ),
                    );
                  },
                  child: const Text('打开确认页'),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('打开强制弹窗'));
    await tester.pumpAndSettle();
    expect(find.text('强制弹窗'), findsOneWidget);

    // barrierDismissible == false：右键遮罩不关闭。
    await rightClickAt(tester, const Offset(20, 20));
    await tester.pumpAndSettle();
    expect(find.text('强制弹窗'), findsOneWidget);

    await tester.tap(find.text('关闭弹窗'));
    await tester.pumpAndSettle();

    // 右键空白页走 maybePop，正确触发 PopScope。
    await tester.tap(find.text('打开确认页'));
    await tester.pumpAndSettle();
    await rightClickAt(tester, const Offset(900, 600));
    await tester.pumpAndSettle();
    expect(popInvoked, isTrue);
    expect(find.text('带退出确认的页面'), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('DesktopShellFrame 二级页右键侧栏/内容空白可返回，按钮与导航项不触发',
      (WidgetTester tester) async {
    await pumpShell(
      tester,
      size: const Size(1280, 800),
      home: Builder(
        builder: (BuildContext context) => Scaffold(
          body: Center(
            child: FilledButton(
              onPressed: () {
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const DesktopShellFrame(
                      title: '帖子详情',
                      activeTab: -1,
                      child: Center(
                        child: Text('静态内容区域'),
                      ),
                    ),
                  ),
                );
              },
              child: const Text('进入桌面二级页'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('进入桌面二级页'));
    await tester.pumpAndSettle();
    expect(find.text('静态内容区域'), findsOneWidget);

    // 右键点击导航按钮 / 搜索栏不返回。
    await rightClickAt(tester, tester.getCenter(find.text('首页')));
    await tester.pumpAndSettle();
    expect(find.text('静态内容区域'), findsOneWidget);

    await rightClickAt(tester, tester.getCenter(find.text('搜索吧、贴、用户')));
    await tester.pumpAndSettle();
    expect(find.text('静态内容区域'), findsOneWidget);

    // 右键点击内容区空白处可返回。
    await rightClickAt(tester, const Offset(1100, 600));
    await tester.pumpAndSettle();
    expect(find.text('静态内容区域'), findsNothing);
    expect(find.text('进入桌面二级页'), findsOneWidget);

    // 再次进入，右键点击侧边栏空白处也能返回。
    await tester.tap(find.text('进入桌面二级页'));
    await tester.pumpAndSettle();
    await rightClickAt(tester, const Offset(110, 400));
    await tester.pumpAndSettle();
    expect(find.text('静态内容区域'), findsNothing);
    expect(find.text('进入桌面二级页'), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('空图片列表预览页右键空白区域也能正常退出', (WidgetTester tester) async {
    await pumpShell(
      tester,
      home: Builder(
        builder: (BuildContext context) => Scaffold(
          body: Center(
            child: FilledButton(
              onPressed: () {
                Navigator.of(context).push(
                  ImageExplorerRoute(
                    builder: (_) => const ZoomedImgExplorer(
                      imgUrls: <String>[],
                      heroTagSalt: 'empty-right-click',
                    ),
                  ),
                );
              },
              child: const Text('打开空预览'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('打开空预览'));
    await tester.pumpAndSettle();
    expect(find.text('暂无图片'), findsOneWidget);

    await rightClickAt(tester, const Offset(500, 350));
    await tester.pumpAndSettle();
    expect(find.text('暂无图片'), findsNothing);
    expect(find.text('打开空预览'), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
}
