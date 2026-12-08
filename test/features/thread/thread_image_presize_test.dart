import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:tieba_contract/tieba_contract.dart';
import 'package:tiebanana/app/global.dart';
import 'package:tiebanana/core/config/default_config.dart';
import 'package:tiebanana/core/cache/post_image_provider.dart';
import 'package:tiebanana/features/settings/state/app_settings.dart';
import 'package:tiebanana/features/thread/widgets/thread_first_comment.dart';
import 'package:tiebanana/features/thread/widgets/thread_floor_card.dart';
import 'package:tiebanana/shared/content/thread_summary.dart';
import 'package:tiebanana/shared/media/img_explorer.dart';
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

  Future<void> mountFloor(
    WidgetTester tester, {
    required List<TiebaPostContent> content,
    List<String>? allImgs,
    double width = 390,
  }) async {
    final imgs = content
        .whereType<TiebaImageContent>()
        .map((e) => e.displaySrc)
        .toList();
    final orgImgs = content
        .whereType<TiebaImageContent>()
        .map((e) => e.originalSrc)
        .toList();
    await tester.pumpWidget(
      ChangeNotifierProvider<APPSettingProvider>(
        create: (_) => APPSettingProvider(),
        child: MaterialApp(
          theme: TiebananaTheme.light(seedOf('blue'), 16),
          home: Scaffold(
            body: SingleChildScrollView(
              child: SizedBox(
                width: width,
                child: ThreadFloorComment(
                  author: fakeAuthor(),
                  allImgs: allImgs ?? imgs,
                  allOrgImgs: orgImgs,
                  postMain: TiebaThreadPagePost(
                    id: '2',
                    title: '',
                    floor: '2',
                    lbsInfo: '',
                    subPostList: const [],
                    subPostNumber: '0',
                    agreeNum: '0',
                    content: content,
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
    await tester.pump(const Duration(milliseconds: 200));
  }

  testWidgets('楼层没传入全帖图集时，看图仍使用正文中每张图片的省流量地址', (tester) async {
    const first = 'https://test.invalid/first-thumb.jpg';
    const second = 'https://test.invalid/second-thumb.jpg';
    await mountFloor(tester, allImgs: const [], content: [
      TiebaImageContent(
          src: first, bigCdnSrc: 'https://test.invalid/first-large.jpg'),
      TiebaImageContent(
          src: second, bigCdnSrc: 'https://test.invalid/second-large.jpg'),
    ]);
    final thumbnail = find.byType(Thumbnail).last;
    await tester.ensureVisible(thumbnail);
    await tester.tap(thumbnail);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));

    final viewer =
        tester.widget<ZoomedImgExplorer>(find.byType(ZoomedImgExplorer));
    expect(viewer.imgUrls, [first, second]);
    expect(viewer.pageController?.initialPage, 1);
    expect(find.text('2 / 2'), findsOneWidget);
  });

  testWidgets('楼层图片加载前按 bsize 预占位，加载完成后卡片高度不变', (tester) async {
    const url = 'https://test.invalid/floor-portrait.jpg';
    await mountFloor(tester, content: [
      TiebaTextContent(text: '楼层正文'),
      TiebaImageContent(
        src: url,
        bigCdnSrc: url,
        originSrc: url,
        bsize: '900,1600',
      ),
    ]);

    final floorFinder = find.byType(ThreadFloorComment);
    final thumbFinder = find.byType(Thumbnail);
    final Size loadingCardSize = tester.getSize(floorFinder);
    final Size loadingThumbSize = tester.getSize(thumbFinder);
    final double contentWidth = loadingThumbSize.width - 5; // 扣除左右各 2.5 padding
    expect(contentWidth / loadingThumbSize.height, closeTo(900 / 1600, 0.01));

    // 将同比例图片注入内存缓存并重建，验证加载完成后尺寸不跳动。
    final image = await makeImage(tester, 90, 160);
    PaintingBinding.instance.imageCache.putIfAbsent(
      PostImageProvider(url),
      () => OneFrameImageStreamCompleter(Future.value(ImageInfo(image: image))),
    );

    await mountFloor(tester, content: [
      TiebaTextContent(text: '楼层正文'),
      TiebaImageContent(
        src: url,
        bigCdnSrc: url,
        originSrc: url,
        bsize: '900,1600',
      ),
    ]);
    await tester.pump();

    expect(tester.getSize(thumbFinder), equals(loadingThumbSize));
    expect(tester.getSize(floorFinder), equals(loadingCardSize));
    expect(tester.takeException(), isNull);
  });

  testWidgets('移动端首楼图片加载前按 bsize 预占位，缺失 bsize 时回退 16:9', (tester) async {
    const sizedUrl = 'https://test.invalid/mobile-first-sized.jpg';
    const unsizedUrl = 'https://test.invalid/mobile-first-unsized.jpg';
    final content = <TiebaPostContent>[
      TiebaImageContent(src: sizedUrl, bsize: '800,1200'),
      TiebaImageContent(src: unsizedUrl),
    ];
    await tester.pumpWidget(
      ChangeNotifierProvider<APPSettingProvider>(
        create: (_) => APPSettingProvider(),
        child: MaterialApp(
          theme: TiebananaTheme.light(seedOf('blue'), 16),
          home: Scaffold(
            body: SingleChildScrollView(
              child: SizedBox(
                width: 390,
                child: ThreadFirstComment(
                  postMain: TiebaThreadPagePost(
                    id: '1',
                    title: '首楼标题',
                    floor: '1',
                    lbsInfo: '',
                    subPostList: const [],
                    subPostNumber: '0',
                    agreeNum: '0',
                    content: content,
                    createTime: '1700000000',
                    isFirstFloor: true,
                    isInnerFloor: false,
                    portrait: '',
                    uid: '7',
                    nameShow: '楼主',
                    username: 'op',
                  ),
                  author: fakeAuthor(),
                  allImgs: const [sizedUrl, unsizedUrl],
                  allOrgImgs: const [sizedUrl, unsizedUrl],
                  threadID: '100',
                  threadTitle: '首楼标题',
                  desktop: false,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));

    final thumbs = find.byType(Thumbnail);
    expect(thumbs, findsNWidgets(2));

    final Size firstSize = tester.getSize(thumbs.at(0));
    final Size secondSize = tester.getSize(thumbs.at(1));
    expect((firstSize.width - 5) / firstSize.height, closeTo(800 / 1200, 0.01));
    expect((secondSize.width - 5) / secondSize.height, closeTo(16 / 9, 0.01));
    expect(tester.takeException(), isNull);
  });
}
