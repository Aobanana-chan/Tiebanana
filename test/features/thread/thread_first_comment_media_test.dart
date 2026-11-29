import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:tieba_contract/tieba_contract.dart';
import 'package:tiebanana/app/global.dart';
import 'package:tiebanana/core/config/default_config.dart';
import 'package:tiebanana/features/settings/state/app_settings.dart';
import 'package:tiebanana/features/thread/widgets/thread_first_comment.dart';
import 'package:tiebanana/shared/media/img_explorer.dart';
import 'package:tiebanana/shared/theme/tiebanana_seed.dart';
import 'package:tiebanana/shared/theme/tiebanana_theme.dart';

import '../../support/fake_thread.dart';

void main() {
  setUp(() {
    Global.setting = APPSetting.fromJson(defaultAPPSetting);
  });

  Future<void> mount(
    WidgetTester tester, {
    required List<TiebaPostContent> content,
    required bool desktop,
    double width = 720,
  }) async {
    final List<String> imgs = content
        .whereType<TiebaImageContent>()
        .map((TiebaImageContent e) => e.displaySrc)
        .toList();
    final List<String> orgImgs = content
        .whereType<TiebaImageContent>()
        .map((TiebaImageContent e) => e.originalSrc)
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
                  allImgs: imgs,
                  allOrgImgs: orgImgs,
                  threadID: '100',
                  threadTitle: '首楼标题',
                  desktop: desktop,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));
  }

  testWidgets('桌面端首楼单张图片占满横向空间并可打开灯箱', (WidgetTester tester) async {
    const double cardWidth = 720;
    await mount(
      tester,
      desktop: true,
      width: cardWidth,
      content: <TiebaPostContent>[
        TiebaTextContent(text: '楼主正文'),
        TiebaImageContent(
          src: 'https://example.com/only.jpg',
          originSrc: 'https://example.com/only-org.jpg',
          bsize: '1600,900',
        ),
      ],
    );

    final Finder singlePhoto =
        find.byKey(const ValueKey<String>('first-photo-single'));
    expect(singlePhoto, findsOneWidget);
    final Size size = tester.getSize(singlePhoto);
    // 桌面端首楼左右内边距各 20dp，单张图占满正文可用宽度。
    expect(size.width, closeTo(cardWidth - 40, 0.5));
    expect(size.width / size.height, closeTo(16 / 9, 0.02));

    await tester.tap(singlePhoto);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.byType(ZoomedImgExplorer), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('桌面端首楼多张图片保持 2 列网格并占满横向空间', (WidgetTester tester) async {
    const double cardWidth = 720;
    await mount(
      tester,
      desktop: true,
      width: cardWidth,
      content: <TiebaPostContent>[
        TiebaImageContent(src: 'https://example.com/1.jpg'),
        TiebaImageContent(src: 'https://example.com/2.jpg'),
      ],
    );

    expect(
      find.byKey(const ValueKey<String>('first-photo-single')),
      findsNothing,
    );
    expect(find.text('1/2'), findsOneWidget);
    expect(find.text('2/2'), findsOneWidget);

    final Rect firstBadge = tester.getRect(find.text('1/2'));
    final Rect secondBadge = tester.getRect(find.text('2/2'));
    // 第二张位于同一行的右半列。
    expect(secondBadge.left, greaterThan(firstBadge.right + 100));
    expect(tester.takeException(), isNull);
  });
}
