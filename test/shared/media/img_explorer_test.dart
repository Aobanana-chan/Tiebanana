import 'dart:ui' as ui;

import 'package:extended_image/extended_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:tiebanana/core/cache/post_image_provider.dart';
import 'package:tiebanana/core/config/default_config.dart';
import 'package:tiebanana/app/global.dart';
import 'package:tiebanana/shared/theme/tiebanana_seed.dart';
import 'package:tiebanana/shared/theme/tiebanana_theme.dart';
import 'package:tiebanana/shared/media/img_explorer.dart';
import 'package:tiebanana/shared/content/thread_summary.dart';
import 'package:tiebanana/shared/widgets/broadcast_image_lightbox.dart';

void main() {
  setUp(() {
    Global.setting = APPSetting.fromJson(defaultAPPSetting)
      ..pictureLoadSetting = 1;
  });

  Future<void> open(WidgetTester tester, Widget page,
      {bool dark = false, Size size = const Size(390, 844)}) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(
      theme: dark
          ? TiebananaTheme.dark(seedOf('blue'), 16)
          : TiebananaTheme.light(seedOf('blue'), 16),
      home: page,
    ));
    await tester.pump();
  }

  for (final dark in [false, true]) {
    testWidgets('单图共用黑底浏览器且无原图时不显示原图按钮 dark=$dark', (tester) async {
      await open(
          tester,
          const ImgExplorer(
              imgUrl: 'https://test.invalid/avatar.png', heroTagSalt: 'avatar'),
          dark: dark);
      expect(find.text('1 / 1'), findsOneWidget);
      expect(find.byTooltip('保存图片'), findsOneWidget);
      expect(find.text('保存图片'), findsNothing);
      expect(find.text('查看原图'), findsNothing);
      expect(tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor,
          Colors.black);
      expect(find.bySemanticsLabel('第 1 张图片'), findsNothing);
      expect(find.text('预览'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('图片浏览器反转鼠标滚轮缩放方向', (tester) async {
    await open(
        tester,
        const ImgExplorer(
            imgUrl: 'https://test.invalid/avatar.png', heroTagSalt: 'wheel'));
    final images = tester.widgetList<ExtendedImage>(find.byType(ExtendedImage));
    final image =
        images.firstWhere((image) => image.initGestureConfigHandler != null);
    final config = image.initGestureConfigHandler!(
        tester.state(find.byWidget(image)) as ExtendedImageState);
    expect(config.reverseMousePointerScrollDirection, isTrue);
    expect(config.minScale, 1);
    expect(config.maxScale, 5);
  });

  testWidgets('初始下标、缩略图切页与滑动同步页码', (tester) async {
    await open(
        tester,
        const ZoomedImgExplorer(
          imgUrls: [
            'https://test.invalid/a.png',
            'https://test.invalid/b.png',
            'https://test.invalid/c.png'
          ],
          highQualityUrls: ['https://test.invalid/a-original.png'],
          index: 1,
          heroTagSalt: 'pages',
        ));
    expect(find.text('2 / 3'), findsOneWidget);
    expect(find.bySemanticsLabel('第 1 张图片'), findsNothing);
    await tester.tap(find.byTooltip('展开缩略图'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.bySemanticsLabel('第 1 张图片'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
    expect(find.text('1 / 3'), findsOneWidget);
    expect(find.text('查看原图'), findsOneWidget);
    expect(find.byTooltip('保存原图'), findsOneWidget);
    await tester.drag(
        find.byType(ExtendedImageGesturePageView), const Offset(-350, 0));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('2 / 3'), findsOneWidget);
    expect(find.text('查看原图'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('预览按需展开收起，保存操作使用半透明胶囊', (tester) async {
    await open(
        tester,
        const ZoomedImgExplorer(
          imgUrls: ['https://test.invalid/a.png', 'https://test.invalid/b.png'],
          heroTagSalt: 'compact',
        ),
        size: const Size(600, 300));
    expect(find.bySemanticsLabel('第 1 张图片'), findsNothing);
    final saveButton = tester.widget<TextButton>(find.ancestor(
        of: find.byIcon(Icons.download_rounded),
        matching: find.byType(TextButton)));
    final color = saveButton.style!.backgroundColor!.resolve({})!;
    expect(color.a, greaterThan(0));
    expect(color.a, lessThan(1));
    expect(saveButton.style!.shape!.resolve({}), isA<StadiumBorder>());
    final savePosition = tester.getRect(find.byTooltip('保存图片'));
    expect(savePosition.center.dx, greaterThan(450));
    expect(savePosition.bottom, lessThan(80));
    expect(find.text('—'), findsOneWidget);
    final togglePosition = tester.getRect(find.text('1 / 2'));
    expect(tester.getCenter(find.byTooltip('展开缩略图')).dx, closeTo(300, .1));
    await tester.tap(find.byTooltip('展开缩略图'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.bySemanticsLabel('第 1 张图片'), findsOneWidget);
    expect(tester.getRect(find.byTooltip('保存图片')), savePosition);
    expect(tester.getRect(find.text('1 / 2')), togglePosition);
    expect(find.text('收起预览'), findsNothing);
    expect(tester.widget<AnimatedRotation>(find.byType(AnimatedRotation)).turns,
        .5);
    await tester.tap(find.byTooltip('收起缩略图'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.bySemanticsLabel('第 1 张图片'), findsNothing);
    expect(find.byTooltip('展开缩略图'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('单击图片隐藏与恢复控件，不影响看图', (tester) async {
    await open(
        tester,
        const ImgExplorer(
            imgUrl: 'https://test.invalid/toggle.png', heroTagSalt: 'toggle'));
    final center = tester.getCenter(find.byType(ExtendedImageGesturePageView));
    await tester.tapAt(center);
    await tester.pump(const Duration(milliseconds: 200));
    expect(
        tester
            .widget<AnimatedOpacity>(find.ancestor(
                of: find.byTooltip('保存图片'),
                matching: find.byType(AnimatedOpacity)))
            .opacity,
        0);
    await tester.tapAt(center);
    await tester.pump(const Duration(milliseconds: 200));
    expect(
        tester
            .widget<AnimatedOpacity>(find.ancestor(
                of: find.byTooltip('保存图片'),
                matching: find.byType(AnimatedOpacity)))
            .opacity,
        1);
    expect(tester.takeException(), isNull);
  });

  for (final systemBack in [false, true]) {
    testWidgets('图片打开与关闭均有 Hero 飞行 systemBack=$systemBack', (tester) async {
      const url = 'https://test.invalid/route.png';
      await open(tester, Builder(builder: (context) {
        return Align(
          alignment: Alignment.topLeft,
          child: GestureDetector(
            onTap: () => Navigator.of(context).push(ImageExplorerRoute(
              builder: (_) =>
                  const ImgExplorer(imgUrl: url, heroTagSalt: 'route'),
            )),
            child: const Hero(
              tag: '${url}route',
              child: SizedBox(
                width: 80,
                height: 80,
                child: ColoredBox(color: Colors.blue),
              ),
            ),
          ),
        );
      }));
      final image = find.byWidgetPredicate((widget) =>
          widget is ExtendedImage &&
          widget.image is PostImageProvider &&
          (widget.image as PostImageProvider).url == url);
      await tester.tap(find.byType(Hero));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      // 飞行图位于 Overlay；宽度介于入口和全屏之间，而非只淡入整页。
      expect(
          tester.getSize(image).width, allOf(greaterThan(80), lessThan(390)));
      await tester.pump(const Duration(milliseconds: 200));
      expect(tester.getSize(image).width, closeTo(390, .1));
      if (systemBack) {
        await tester.binding.handlePopRoute();
      } else {
        await tester.tap(find.byTooltip('返回'));
      }
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(
          tester.getSize(image).width, allOf(greaterThan(80), lessThan(390)));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.byType(ImgExplorer), findsNothing);
      expect(find.byType(Hero), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('缩略图地址不同仍匹配 Hero，切页及切换原图后回到点击入口', (tester) async {
    final controller = ExtendedPageController(initialPage: 0);
    addTearDown(controller.dispose);
    await open(
        tester,
        Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 80,
            height: 80,
            child: Thumbnail(
              imgs: const [
                'https://test.invalid/a.png',
                'https://test.invalid/b.png'
              ],
              imgsOriginSrc: const [
                null,
                'https://test.invalid/b-original.png'
              ],
              controller: controller,
              img: 'https://test.invalid/low-flow-a.png',
            ),
          ),
        ));
    final sourceTag = tester.widget<Hero>(find.byType(Hero)).tag;
    await tester.tap(find.byType(Thumbnail));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(
        tester
            .widget<ZoomedImgExplorer>(find.byType(ZoomedImgExplorer))
            .imgUrls
            .first,
        'https://test.invalid/low-flow-a.png');
    await tester.drag(
        find.byType(ExtendedImageGesturePageView), const Offset(-350, 0));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('2 / 2'), findsOneWidget);
    await tester.tap(find.text('查看原图'));
    await tester.pump();
    final viewerHero = find.descendant(
        of: find.byType(ZoomedImgExplorer), matching: find.byType(Hero));
    expect(tester.widgetList<Hero>(viewerHero).map((hero) => hero.tag),
        everyElement(sourceTag));
    await tester.tap(find.byTooltip('返回'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    // 返回时当前图片进入 Overlay，目标仍是最初点击的缩略图。
    final flyingImage = find.byWidgetPredicate((widget) =>
        widget is ExtendedImage &&
        widget.image is PostImageProvider &&
        (widget.image as PostImageProvider).url ==
            'https://test.invalid/b-original.png');
    expect(tester.getSize(flyingImage).width,
        allOf(greaterThan(80), lessThan(390)));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(ZoomedImgExplorer), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('沿用外部控制器且不销毁调用方控制器', (tester) async {
    final controller = ExtendedPageController(initialPage: 1);
    await open(
        tester,
        ZoomedImgExplorer(
          imgUrls: const [
            'https://test.invalid/a.png',
            'https://test.invalid/b.png'
          ],
          pageController: controller,
          heroTagSalt: 'external',
        ));
    expect(find.text('2 / 2'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    void listener() {}
    controller.addListener(listener);
    controller.removeListener(listener);
    controller.dispose();
    expect(tester.takeException(), isNull);
  });

  testWidgets('空列表与横屏小尺寸不溢出', (tester) async {
    await open(
        tester, const ZoomedImgExplorer(imgUrls: [], heroTagSalt: 'empty'),
        size: const Size(600, 300));
    expect(find.text('暂无图片'), findsOneWidget);
    expect(find.text('0 / 0'), findsOneWidget);
    expect(find.byTooltip('保存图片'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('原图加载状态与相册权限拒绝反馈', (tester) async {
    const channel = MethodChannel('com.fluttercandies/photo_manager');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        (call) async => call.method == 'requestPermissionExtend'
            ? PermissionState.denied.index
            : null);
    addTearDown(() => tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null));
    await open(
        tester,
        const ZoomedImgExplorer(
          imgUrls: ['https://test.invalid/loading.png'],
          highQualityUrls: ['https://test.invalid/loading-original.png'],
          heroTagSalt: 'loading',
        ));
    await tester.tap(find.text('查看原图'));
    await tester.pump();
    expect(find.text('正在加载原图…'), findsOneWidget);
    await tester.tap(find.byTooltip('保存原图'));
    await tester.pump();
    await tester.pump();
    expect(find.text('需要相册权限才能保存图片，请在系统设置中允许'), findsOneWidget);
    expect(find.byTooltip('正在保存…'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('宽屏放大后可斜向上下拖动，双击还原后恢复滑动切图', (tester) async {
    const url = 'https://test.invalid/loaded.png';
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawColor(Colors.blue, BlendMode.src);
    final picture = recorder.endRecording();
    final image = await tester.runAsync(() => picture.toImage(80, 80));
    picture.dispose();
    final provider = PostImageProvider(url);
    PaintingBinding.instance.imageCache.putIfAbsent(
        provider,
        () => OneFrameImageStreamCompleter(
            Future.value(ImageInfo(image: image!))));
    final controller = ExtendedPageController();
    addTearDown(controller.dispose);
    await open(
        tester,
        ZoomedImgExplorer(
          imgUrls: const [url, 'https://test.invalid/zoom-next.png'],
          pageController: controller,
          heroTagSalt: 'zoom',
        ),
        size: const Size(1200, 300));
    await tester.pump();
    final gesture = tester
        .state<ExtendedImageGestureState>(find.byType(ExtendedImageGesture));
    final center = tester.getCenter(find.byType(ExtendedImageGesture));
    Future<void> doubleTap() async {
      await tester.tapAt(center);
      await tester.pump(const Duration(milliseconds: 60));
      await tester.tapAt(center);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 220));
    }

    await doubleTap();
    expect(gesture.gestureDetails!.totalScale, closeTo(2.5, .01));
    // 图片放大后仍比视口窄。模拟上下拖动时夹杂一小段偏横的位移。
    for (final direction in [1, -1]) {
      final before = gesture.gestureDetails!.offset!.dy;
      final drag = await tester.startGesture(center);
      await drag.moveBy(Offset(0, 25.0 * direction));
      await drag.moveBy(const Offset(-30, 0));
      await drag.moveBy(Offset(-8, 50.0 * direction));
      await tester.pump();
      expect((gesture.gestureDetails!.offset!.dy - before) * direction,
          greaterThan(20));
      expect(controller.page, closeTo(0, .001));
      await drag.up();
      await tester.pumpAndSettle();
      expect(find.text('1 / 2'), findsOneWidget);
    }

    await doubleTap();
    expect(gesture.gestureDetails!.totalScale, closeTo(1, .01));
    await tester.dragFrom(center, const Offset(-850, 0));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('2 / 2'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    PaintingBinding.instance.imageCache.clear();
    PaintingBinding.instance.imageCache.clearLiveImages();
  });

  testWidgets('自动加载原图时保留可缩放预览，中央不覆盖加载框', (tester) async {
    Global.setting.pictureLoadSetting = 2;
    const preview = 'https://test.invalid/cached-preview.png';
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawColor(Colors.blue, BlendMode.src);
    final picture = recorder.endRecording();
    final image = await tester.runAsync(() => picture.toImage(80, 80));
    picture.dispose();
    PaintingBinding.instance.imageCache.putIfAbsent(
        PostImageProvider(preview),
        () => OneFrameImageStreamCompleter(
            Future.value(ImageInfo(image: image!))));
    await open(
        tester,
        const ZoomedImgExplorer(
          imgUrls: [preview, 'https://test.invalid/second.png'],
          highQualityUrls: ['https://test.invalid/slow-original.png'],
          heroTagSalt: 'progressive',
        ));
    await tester.pump();
    expect(find.byType(ExtendedImageGesture), findsOneWidget);
    expect(find.text('原图加载中…'), findsNothing);
    expect(find.text('正在加载原图…'), findsOneWidget);
    final progress = find.byType(CircularProgressIndicator);
    expect(progress, findsOneWidget);
    expect(tester.getCenter(progress).dy, greaterThan(750));
    final gesture = tester
        .state<ExtendedImageGestureState>(find.byType(ExtendedImageGesture));
    final center = tester.getCenter(find.byType(ExtendedImageGesture));
    await tester.tapAt(center);
    await tester.pump(const Duration(milliseconds: 60));
    await tester.tapAt(center);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 220));
    expect(gesture.gestureDetails!.totalScale, closeTo(2.5, .01));
    expect(
        tester
            .widget<TextButton>(find.ancestor(
                of: find.byIcon(Icons.download_rounded),
                matching: find.byType(TextButton)))
            .onPressed,
        isNotNull);
    await tester.tapAt(center);
    await tester.pump(const Duration(milliseconds: 60));
    await tester.tapAt(center);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 220));
    await tester.drag(
        find.byType(ExtendedImageGesturePageView), const Offset(-350, 0));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('2 / 2'), findsOneWidget);
    expect(find.text('正在加载原图…'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    PaintingBinding.instance.imageCache.clear();
    PaintingBinding.instance.imageCache.clearLiveImages();
  });

  testWidgets('省流量模式复用缓存预览，点击查看原图才请求未缓存的原图', (tester) async {
    Global.setting.pictureLoadSetting = 0;
    const preview = 'https://test.invalid/data-saving-preview.png';
    const original = 'https://test.invalid/data-saving-original.png';
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawColor(Colors.blue, BlendMode.src);
    final picture = recorder.endRecording();
    final image = await tester.runAsync(() => picture.toImage(80, 80));
    picture.dispose();
    final provider = PostImageProvider(preview);
    addTearDown(provider.evict);
    PaintingBinding.instance.imageCache.putIfAbsent(
        provider,
        () => OneFrameImageStreamCompleter(
            Future.value(ImageInfo(image: image!))));

    final originalImage = find.byWidgetPredicate((widget) =>
        widget is ExtendedImage && widget.image == PostImageProvider(original));
    await open(
        tester,
        const ZoomedImgExplorer(
          imgUrls: [preview],
          highQualityUrls: [original],
          heroTagSalt: 'data-saving',
        ));
    expect(find.byType(ExtendedImageGesture), findsOneWidget);
    expect(originalImage, findsNothing);

    await tester.tap(find.text('查看原图'));
    await tester.pump();
    expect(originalImage, findsOneWidget);
    expect(find.byType(ExtendedImageGesture), findsOneWidget);
  });

  testWidgets('右上角只保留图标保存入口，删除复制链接和更多菜单', (tester) async {
    await open(
        tester,
        const ZoomedImgExplorer(
          imgUrls: ['https://test.invalid/a.png'],
          highQualityUrls: ['https://test.invalid/original.png'],
          heroTagSalt: 'copy',
        ));
    expect(find.byTooltip('复制图片链接'), findsNothing);
    expect(find.byType(PopupMenuButton<String>), findsNothing);
    expect(find.byIcon(Icons.download_rounded), findsOneWidget);
    expect(find.byTooltip('保存原图'), findsOneWidget);
    expect(find.text('保存原图'), findsNothing);
  });

  test('computeImageZoomScales 为长竖图与长横图计算足够的双击和最大缩放倍率', () {
    final tallOnPhone = computeImageZoomScales(
      imageSize: const Size(800, 16000),
      viewportSize: const Size(390, 844),
    );
    expect(tallOnPhone.doubleTapScale, closeTo(390 / (844 * 800 / 16000), .01));
    expect(tallOnPhone.maxScale, greaterThan(20));

    final tallOnDesktop = computeImageZoomScales(
      imageSize: const Size(800, 16000),
      viewportSize: const Size(1280, 720),
    );
    expect(tallOnDesktop.doubleTapScale, closeTo(20, .01));
    expect(tallOnDesktop.maxScale, greaterThan(80));

    final wideOnPhone = computeImageZoomScales(
      imageSize: const Size(12000, 800),
      viewportSize: const Size(390, 844),
    );
    expect(wideOnPhone.doubleTapScale, closeTo(15, .01));
    expect(wideOnPhone.maxScale, greaterThan(70));

    final normal = computeImageZoomScales(
      imageSize: const Size(1080, 1920),
      viewportSize: const Size(390, 844),
    );
    expect(normal.doubleTapScale, 2.5);
    expect(normal.maxScale, 5.0);
  });

  for (final viewport in [const Size(390, 844), const Size(1280, 720)]) {
    testWidgets('长图双击可放大至可读宽度并上下滚动浏览 viewport=$viewport', (tester) async {
      const url = 'https://test.invalid/long-vertical.png';
      final recorder = ui.PictureRecorder();
      Canvas(recorder).drawColor(Colors.blue, BlendMode.src);
      final picture = recorder.endRecording();
      final image = await tester.runAsync(() => picture.toImage(40, 800));
      picture.dispose();
      final provider = PostImageProvider(url);
      PaintingBinding.instance.imageCache.putIfAbsent(
          provider,
          () => OneFrameImageStreamCompleter(
              Future.value(ImageInfo(image: image!))));
      await open(
          tester,
          const ZoomedImgExplorer(
            imgUrls: [url],
            heroTagSalt: 'long-img',
          ),
          size: viewport);
      await tester.pump();
      final gesture = tester
          .state<ExtendedImageGestureState>(find.byType(ExtendedImageGesture));
      final config = gesture.imageGestureConfig!;
      final expected = computeImageZoomScales(
        imageSize: const Size(40, 800),
        viewportSize: viewport,
      );
      expect(config.maxScale, closeTo(expected.maxScale, .01));
      expect(config.maxScale, greaterThan(15));

      final center = tester.getCenter(find.byType(ExtendedImageGesture));
      await tester.tapAt(center);
      await tester.pump(const Duration(milliseconds: 60));
      await tester.tapAt(center);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 220));
      expect(gesture.gestureDetails!.totalScale,
          closeTo(expected.doubleTapScale, .05));
      expect(gesture.gestureDetails!.destinationRect!.width,
          closeTo(viewport.shortestSide, 1));

      final beforeDy = gesture.gestureDetails!.offset!.dy;
      await tester.timedDragFrom(
          center, const Offset(0, -120), const Duration(milliseconds: 200));
      await tester.pumpAndSettle();
      expect(gesture.gestureDetails!.offset!.dy, lessThan(beforeDy));

      await tester.tapAt(center);
      await tester.pump(const Duration(milliseconds: 60));
      await tester.tapAt(center);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 220));
      expect(gesture.gestureDetails!.totalScale, closeTo(1, .01));

      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      PaintingBinding.instance.imageCache.clear();
      PaintingBinding.instance.imageCache.clearLiveImages();
    });
  }

  testWidgets('桌面端广播灯箱长图可放大超过 300% 且围绕中心缩放不偏移出界', (tester) async {
    const url = 'https://test.invalid/broadcast-long.png';
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawColor(Colors.green, BlendMode.src);
    final picture = recorder.endRecording();
    final image = await tester.runAsync(() => picture.toImage(40, 800));
    picture.dispose();
    PaintingBinding.instance.imageCache.putIfAbsent(
        NetworkImage(url),
        () => OneFrameImageStreamCompleter(
            Future.value(ImageInfo(image: image!))));

    await open(
      tester,
      Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: FilledButton(
              onPressed: () => showBroadcastImageLightbox(
                context,
                url: url,
                title: '长图广播',
                desktop: true,
              ),
              child: const Text('打开'),
            ),
          ),
        ),
      ),
      size: const Size(1280, 800),
    );
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();

    for (var i = 0; i < 8; i++) {
      await tester.tap(find.text('+'));
      await tester.pump();
    }
    final viewer =
        tester.widget<InteractiveViewer>(find.byType(InteractiveViewer));
    final matrix = viewer.transformationController!.value;
    final scale = matrix.getMaxScaleOnAxis();
    expect(scale, greaterThan(5.0));
    final viewerBox = tester.getSize(find.byType(InteractiveViewer));
    final centerPoint = MatrixUtils.transformPoint(
        matrix, Offset(viewerBox.width / 2, viewerBox.height / 2));
    expect(centerPoint.dx, closeTo(viewerBox.width / 2, .5));
    expect(centerPoint.dy, closeTo(viewerBox.height / 2, .5));
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox());
    PaintingBinding.instance.imageCache.clear();
    PaintingBinding.instance.imageCache.clearLiveImages();
  });

  testWidgets('放大后未超出视口宽度的图片可直接横向滑动切图，且上下拖带偏移不误切图', (tester) async {
    const url1 = 'https://test.invalid/zoom-narrow-1.png';
    const url2 = 'https://test.invalid/zoom-narrow-2.png';
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawColor(Colors.blue, BlendMode.src);
    final picture = recorder.endRecording();
    final image1 = await tester.runAsync(() => picture.toImage(40, 800));
    final image2 = image1!.clone();
    picture.dispose();
    PaintingBinding.instance.imageCache.putIfAbsent(
        PostImageProvider(url1),
        () => OneFrameImageStreamCompleter(
            Future.value(ImageInfo(image: image1))));
    PaintingBinding.instance.imageCache.putIfAbsent(
        PostImageProvider(url2),
        () => OneFrameImageStreamCompleter(
            Future.value(ImageInfo(image: image2))));

    final controller = ExtendedPageController();
    addTearDown(controller.dispose);
    await open(
      tester,
      ZoomedImgExplorer(
        imgUrls: const [url1, url2],
        pageController: controller,
        heroTagSalt: 'zoom-narrow-swipe',
      ),
      size: const Size(390, 844),
    );
    await tester.pump();

    final gesture = tester
        .state<ExtendedImageGestureState>(find.byType(ExtendedImageGesture));
    final center = tester.getCenter(find.byType(ExtendedImageGesture));
    await tester.tapAt(center);
    await tester.pump(const Duration(milliseconds: 60));
    await tester.tapAt(center);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 220));
    expect(gesture.gestureDetails!.totalScale, greaterThan(5.0));

    // 先上下拖动超过 20 次采样再夹杂小幅横向抖动，不应误切页。
    final beforeDy = gesture.gestureDetails!.offset!.dy;
    final verticalDrag = await tester.startGesture(center);
    for (var i = 0; i < 24; i++) {
      await verticalDrag.moveBy(const Offset(0, -3));
    }
    await verticalDrag.moveBy(const Offset(-25, 0));
    await verticalDrag.moveBy(const Offset(0, -30));
    await tester.pump();
    expect(gesture.gestureDetails!.offset!.dy, lessThan(beforeDy - 30));
    expect(controller.page, closeTo(0, .001));
    await verticalDrag.up();
    await tester.pumpAndSettle();
    expect(find.text('1 / 2'), findsOneWidget);

    // 放大状态下明确横向左滑，可直接切到下一张。
    await tester.dragFrom(center, const Offset(-320, 0));
    await tester.pumpAndSettle();
    expect(find.text('2 / 2'), findsOneWidget);

    // 第二张也放大后，向右滑动可切回第一张。
    final gesture2 = tester
        .state<ExtendedImageGestureState>(find.byType(ExtendedImageGesture));
    await tester.tapAt(center);
    await tester.pump(const Duration(milliseconds: 60));
    await tester.tapAt(center);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 220));
    expect(gesture2.gestureDetails!.totalScale, greaterThan(5.0));

    await tester.dragFrom(center, const Offset(320, 0));
    await tester.pumpAndSettle();
    expect(find.text('1 / 2'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox());
    PaintingBinding.instance.imageCache.clear();
    PaintingBinding.instance.imageCache.clearLiveImages();
  });

  testWidgets('放大后宽于视口的图片先平移至边缘，到达边缘后可滑动切图', (tester) async {
    const url1 = 'https://test.invalid/zoom-wide-1.png';
    const url2 = 'https://test.invalid/zoom-wide-2.png';
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawColor(Colors.green, BlendMode.src);
    final picture = recorder.endRecording();
    final image1 = await tester.runAsync(() => picture.toImage(400, 400));
    final image2 = image1!.clone();
    picture.dispose();
    PaintingBinding.instance.imageCache.putIfAbsent(
        PostImageProvider(url1),
        () => OneFrameImageStreamCompleter(
            Future.value(ImageInfo(image: image1))));
    PaintingBinding.instance.imageCache.putIfAbsent(
        PostImageProvider(url2),
        () => OneFrameImageStreamCompleter(
            Future.value(ImageInfo(image: image2))));

    final controller = ExtendedPageController();
    addTearDown(controller.dispose);
    await open(
      tester,
      ZoomedImgExplorer(
        imgUrls: const [url1, url2],
        pageController: controller,
        heroTagSalt: 'zoom-wide-swipe',
      ),
      size: const Size(390, 844),
    );
    await tester.pump();

    final gesture = tester
        .state<ExtendedImageGestureState>(find.byType(ExtendedImageGesture));
    final center = tester.getCenter(find.byType(ExtendedImageGesture));
    await tester.tapAt(center);
    await tester.pump(const Duration(milliseconds: 60));
    await tester.tapAt(center);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 220));
    expect(gesture.gestureDetails!.totalScale, closeTo(2.5, .01));
    expect(gesture.gestureDetails!.boundary.right, isFalse);

    // 处于中心时向左拖动先平移图片到右边缘，不切页。
    await tester.timedDragFrom(
        center, const Offset(-400, 0), const Duration(milliseconds: 200));
    await tester.pumpAndSettle();
    expect(find.text('1 / 2'), findsOneWidget);
    expect(gesture.gestureDetails!.boundary.right, isTrue);

    // 在右边缘向右拖动应回拉平移图片，不切页。
    await tester.timedDragFrom(
        center, const Offset(120, 0), const Duration(milliseconds: 160));
    await tester.pumpAndSettle();
    expect(find.text('1 / 2'), findsOneWidget);
    expect(gesture.gestureDetails!.boundary.right, isFalse);

    // 再次平移回右边缘后，继续向左滑动可切到下一张。
    await tester.timedDragFrom(
        center, const Offset(-260, 0), const Duration(milliseconds: 160));
    await tester.pumpAndSettle();
    expect(gesture.gestureDetails!.boundary.right, isTrue);
    await tester.dragFrom(center, const Offset(-320, 0));
    await tester.pumpAndSettle();
    expect(find.text('2 / 2'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox());
    PaintingBinding.instance.imageCache.clear();
    PaintingBinding.instance.imageCache.clearLiveImages();
  });
}
