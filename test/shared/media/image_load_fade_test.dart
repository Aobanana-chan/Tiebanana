import 'dart:async';
import 'dart:ui' as ui;

import 'package:extended_image/extended_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tiebanana/core/cache/post_image_provider.dart';
import 'package:provider/provider.dart';
import 'package:tieba_contract/tieba_contract.dart';
import 'package:tiebanana/app/global.dart';
import 'package:tiebanana/core/config/default_config.dart';
import 'package:tiebanana/features/settings/state/app_settings.dart';
import 'package:tiebanana/features/thread/widgets/thread_first_comment.dart';
import 'package:tiebanana/features/thread/widgets/thread_floor_card.dart';
import 'package:tiebanana/shared/content/thread_preview_content.dart';
import 'package:tiebanana/shared/media/image_load_fade.dart';
import 'package:tiebanana/shared/theme/tiebanana_metrics.dart';
import 'package:tiebanana/shared/theme/tiebanana_seed.dart';
import 'package:tiebanana/shared/theme/tiebanana_theme.dart';

import '../../support/fake_thread.dart';

void main() {
  setUp(() {
    Global.setting = APPSetting.fromJson(defaultAPPSetting);
    PaintingBinding.instance.imageCache.clear();
    PaintingBinding.instance.imageCache.clearLiveImages();
  });

  tearDown(() {
    PaintingBinding.instance.imageCache.clear();
    PaintingBinding.instance.imageCache.clearLiveImages();
  });

  Future<ui.Image> makeImage(WidgetTester tester, int w, int h) async {
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawColor(Colors.blue, BlendMode.src);
    final picture = recorder.endRecording();
    final image = await tester.runAsync(() => picture.toImage(w, h));
    picture.dispose();
    return image!;
  }

  /// 预先向缓存注入尚未完成的 completer，模拟异步网络加载完成时的过渡。
  Completer<ImageInfo> registerPendingImage(String url) {
    final completer = Completer<ImageInfo>();
    PaintingBinding.instance.imageCache.putIfAbsent(
      PostImageProvider(url),
      () => OneFrameImageStreamCompleter(completer.future),
    );
    return completer;
  }

  Future<void> verifyAsyncFade(
    WidgetTester tester,
    Completer<ImageInfo> completer,
    ui.Image image,
  ) async {
    expect(find.byType(ImageLoadFade), findsNothing);

    completer.complete(ImageInfo(image: image));
    await tester.pump();
    await tester.pump();

    expect(find.byType(ImageLoadFade), findsOneWidget);
    final fadeFinder = find.descendant(
      of: find.byType(ImageLoadFade),
      matching: find.byType(FadeTransition),
    );
    expect(fadeFinder, findsOneWidget);
    expect(tester.widget<FadeTransition>(fadeFinder).opacity.value,
        closeTo(0.0, 0.01));

    await tester.pump(TiebananaMetrics.durationBase ~/ 2);
    final midOpacity = tester.widget<FadeTransition>(fadeFinder).opacity.value;
    expect(midOpacity, greaterThan(0.0));
    expect(midOpacity, lessThan(1.0));

    await tester.pumpAndSettle();
    expect(fadeFinder, findsNothing);
    expect(find.byType(ExtendedRawImage), findsOneWidget);
  }

  testWidgets('帖预览卡片图片异步加载完成后透明度渐变出现', (tester) async {
    const url = 'https://test.invalid/preview-fade.jpg';
    final completer = registerPendingImage(url);
    final image = await makeImage(tester, 160, 90);

    await tester.pumpWidget(
      MaterialApp(
        theme: TiebananaTheme.light(seedOf('blue'), 16),
        home: Scaffold(
          body: SizedBox(
            width: 360,
            child: ThreadPreviewMedia(
              threadId: '1',
              contents: [TiebaImageContent(src: url, bsize: '160,90')],
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    await verifyAsyncFade(tester, completer, image);
    expect(tester.takeException(), isNull);
  });

  testWidgets('帖详情楼层图片异步加载完成后透明度渐变出现', (tester) async {
    const url = 'https://test.invalid/floor-fade.jpg';
    final completer = registerPendingImage(url);
    final image = await makeImage(tester, 160, 90);

    await tester.pumpWidget(
      ChangeNotifierProvider<APPSettingProvider>(
        create: (_) => APPSettingProvider(),
        child: MaterialApp(
          theme: TiebananaTheme.light(seedOf('blue'), 16),
          home: Scaffold(
            body: SingleChildScrollView(
              child: SizedBox(
                width: 390,
                child: ThreadFloorComment(
                  author: fakeAuthor(),
                  allImgs: const [url],
                  allOrgImgs: const [url],
                  postMain: TiebaThreadPagePost(
                    id: '2',
                    title: '',
                    floor: '2',
                    lbsInfo: '',
                    subPostList: const [],
                    subPostNumber: '0',
                    agreeNum: '0',
                    content: [TiebaImageContent(src: url, bsize: '160,90')],
                    createTime: '1700000000',
                    isFirstFloor: false,
                    isInnerFloor: false,
                    portrait: '',
                    uid: '7',
                    nameShow: '回复者',
                    username: 'user',
                  ),
                  userList: {'7': fakeAuthor()},
                  threadID: '100',
                  threadTitle: '标题',
                  forum: TiebaForumData(avatar: '', fid: '1', forumName: '测试吧'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    await verifyAsyncFade(tester, completer, image);
    expect(tester.takeException(), isNull);
  });

  testWidgets('桌面端首楼大图与楼中楼小图异步加载完成后透明度渐变出现', (tester) async {
    const desktopUrl = 'https://test.invalid/desktop-first-fade.jpg';
    final desktopCompleter = registerPendingImage(desktopUrl);
    final desktopImage = await makeImage(tester, 160, 90);

    await tester.pumpWidget(
      ChangeNotifierProvider<APPSettingProvider>(
        create: (_) => APPSettingProvider(),
        child: MaterialApp(
          theme: TiebananaTheme.light(seedOf('blue'), 16),
          home: Scaffold(
            body: SingleChildScrollView(
              child: SizedBox(
                width: 720,
                child: ThreadFirstComment(
                  postMain: TiebaThreadPagePost(
                    id: '1',
                    title: '首楼标题',
                    floor: '1',
                    lbsInfo: '',
                    subPostList: const [],
                    subPostNumber: '0',
                    agreeNum: '0',
                    content: [
                      TiebaImageContent(src: desktopUrl, bsize: '160,90')
                    ],
                    createTime: '1700000000',
                    isFirstFloor: true,
                    isInnerFloor: false,
                    portrait: '',
                    uid: '7',
                    nameShow: '楼主',
                    username: 'op',
                  ),
                  author: fakeAuthor(),
                  allImgs: const [desktopUrl],
                  allOrgImgs: const [desktopUrl],
                  threadID: '100',
                  threadTitle: '首楼标题',
                  desktop: true,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await verifyAsyncFade(tester, desktopCompleter, desktopImage);

    const innerUrl = 'https://test.invalid/inner-fade.jpg';
    final innerCompleter = registerPendingImage(innerUrl);
    final innerImage = await makeImage(tester, 80, 80);

    await tester.pumpWidget(
      ChangeNotifierProvider<APPSettingProvider>(
        create: (_) => APPSettingProvider(),
        child: MaterialApp(
          theme: TiebananaTheme.light(seedOf('blue'), 16),
          home: Scaffold(
            body: SizedBox(
              width: 220,
              child: InnerPost(
                posts: [TiebaImageContent(src: innerUrl)],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await verifyAsyncFade(tester, innerCompleter, innerImage);
    expect(tester.takeException(), isNull);
  });

  testWidgets('内存命中同步加载时直接展示，不播放多余淡入', (tester) async {
    const url = 'https://test.invalid/sync-hit.jpg';
    final image = await makeImage(tester, 160, 90);
    PaintingBinding.instance.imageCache.putIfAbsent(
      PostImageProvider(url),
      () => OneFrameImageStreamCompleter(Future.value(ImageInfo(image: image))),
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: TiebananaTheme.light(seedOf('blue'), 16),
        home: Scaffold(
          body: SizedBox(
            width: 360,
            child: ThreadPreviewMedia(
              threadId: '1',
              contents: [TiebaImageContent(src: url, bsize: '160,90')],
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.byType(ImageLoadFade), findsNothing);
    expect(find.byType(ExtendedRawImage), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
