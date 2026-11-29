import 'dart:io';

import 'package:extended_text_field/extended_text_field.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tieba_contract/testing.dart';
import 'package:tieba_contract/tieba_contract.dart';
import 'package:tiebanana/app/global.dart';
import 'package:tiebanana/core/config/default_config.dart';
import 'package:tiebanana/features/account/state/user_state.dart';
import 'package:tiebanana/features/history/data/dao_api.dart';
import 'package:tiebanana/features/media/state/image_upload.dart';
import 'package:tiebanana/features/message/state/message_reminder.dart';
import 'package:tiebanana/features/settings/state/app_settings.dart';
import 'package:tiebanana/features/thread/data/thread_cache.dart';
import 'package:tiebanana/features/thread/pages/thread_page.dart';
import 'package:tiebanana/features/thread/state/thread_reply_draft.dart';
import 'package:tiebanana/features/thread/widgets/thread_reply_bar.dart';
import 'package:tiebanana/shared/content/special_span.dart';
import 'package:tiebanana/shared/content/tieba_parser.dart';
import 'package:tiebanana/shared/theme/tiebanana_seed.dart';
import 'package:tiebanana/shared/theme/tiebanana_theme.dart';
import 'package:tiebanana/shared/widgets/app_toast.dart';

class _NoopDao extends DAOAPI {
  @override
  void storeViewHistory(String tid, String title, String forumName) {}
}

class _TestReplyApi extends DemoTiebaApi {
  _TestReplyApi() : super(latency: Duration.zero);

  String? lastContent;
  String? lastPid;
  List<String>? lastPhotos;
  ImageWatermark? lastUploadWatermark;
  int replyCalls = 0;

  @override
  Future<TiebaThreadPage> getThreadPage(
    String kz, {
    String? pid,
    int pn = 1,
    int rn = 30,
    bool onlyLz = false,
  }) async =>
      _threadPage();

  @override
  Future<TiebaUploadedImage> uploadPicture(
    String forumName,
    bool saveOrigin,
    UploadFile file,
  ) async {
    lastUploadWatermark = file.watermark;
    return TiebaUploadedImage(
      picId: 'pic_001',
      width: file.width,
      height: file.height,
    );
  }

  @override
  Future<String> replyThread(
    String content,
    String kw,
    String fid,
    String tid, {
    List<String>? photos,
  }) async {
    replyCalls++;
    lastContent = content;
    lastPid = null;
    lastPhotos = photos;
    return '发送成功';
  }

  @override
  Future<String> replyFloor(
    String content,
    String kw,
    String fid,
    String tid,
    String pid, {
    String? replyUID,
    List<String>? photos,
  }) async {
    replyCalls++;
    lastContent = content;
    lastPid = pid;
    lastPhotos = photos;
    return '发送成功';
  }
}

TiebaThreadPagePost _post(int floor, {String text = ''}) => TiebaThreadPagePost(
      id: '$floor',
      title: floor == 1 ? '回复体验测试帖' : '',
      floor: '$floor',
      lbsInfo: '',
      subPostList: const <TiebaSubPost>[],
      subPostNumber: '0',
      agreeNum: '2',
      content: <TiebaPostContent>[
        TiebaTextContent(text: text.isEmpty ? '第 $floor 楼正文内容' : text),
      ],
      createTime: '1700000000',
      isFirstFloor: floor == 1,
      isInnerFloor: false,
      portrait: '',
      uid: '7',
      nameShow: '测试用户',
      username: 'test',
    );

TiebaThreadPage _threadPage() => TiebaThreadPage(
      posts: <TiebaThreadPagePost>[_post(1), _post(2, text: '二楼原回复内容')],
      page: TiebaPageInfo(currentPage: 1, hasMore: false, hasPrev: false),
      thread: TiebaThreadData(agreeType: '0'),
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
      isStored: false,
      tid: '555',
      title: '回复体验测试帖',
      fid: '1',
      forumName: '测试',
      avatar: '',
    );

class _FakeImageAsset extends AssetEntity {
  _FakeImageAsset({
    required super.id,
    required File file,
    required Uint8List bytes,
    required super.width,
    required super.height,
  })  : _file = file,
        _bytes = bytes,
        super(typeInt: 1);

  final File _file;
  final Uint8List _bytes;

  @override
  Future<File?> get file async => _file;

  @override
  Future<File?> get originFile async => _file;

  @override
  Future<Uint8List?> thumbnailDataWithSize(
    ThumbnailSize size, {
    ThumbnailFormat format = ThumbnailFormat.jpeg,
    int quality = 100,
    PMProgressHandler? progressHandler,
    PMCancelToken? cancelToken,
    int frame = 0,
  }) async =>
      _bytes;
}

// 1×1 透明 PNG
final Uint8List _samplePngBytes = Uint8List.fromList(<int>[
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D,
  0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00,
  0x0A, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
  0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49,
  0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
]);

_FakeImageAsset _createFakeAsset(
  Directory dir, {
  String id = 'fake-1',
  int width = 120,
  int height = 60,
}) {
  final File file = File('${dir.path}/$id.png')
    ..writeAsBytesSync(_samplePngBytes);
  return _FakeImageAsset(
    id: id,
    file: file,
    bytes: _samplePngBytes,
    width: width,
    height: height,
  );
}

Widget _wrapThread(Widget child) {
  return MultiProvider(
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
      home: child,
    ),
  );
}

void main() {
  late _TestReplyApi api;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'uid': '10001',
      'userName': '烤面包边',
    });
    Global.profile = await SharedPreferences.getInstance();
    Global.setting = APPSetting.fromJson(defaultAPPSetting)
      ..showPostingRiskWarning = false;
    Global.threadCache = ThreadCache();
    Global.daoapi = _NoopDao();
    api = _TestReplyApi();
    Global.tiebaAPI = api;
    MessageReminder.reset();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('PonnamKarthik/fluttertoast'),
      (_) async => true,
    );
  });

  tearDown(() {
    Global.tiebaAPI = DemoTiebaApi();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('PonnamKarthik/fluttertoast'),
      null,
    );
  });

  testWidgets('插入图片在输入框内直接展示实际缩略图而非仅图标，且移除图片会同步清理占位符', (
    WidgetTester tester,
  ) async {
    final Directory dir =
        Directory.systemTemp.createTempSync('tiebanana-reply-img-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final _FakeImageAsset asset = _createFakeAsset(dir, width: 120, height: 60);

    final ThreadReplyDraftController draft =
        ThreadReplyDraftController(forumName: '测试');
    addTearDown(draft.dispose);

    final ImageUploadTask task = draft.uploads.enqueue(asset, false);
    await draft.uploadTask(task);
    await draft.uploads.thumbnailFor(asset);

    await tester.pumpWidget(
      MaterialApp(
        theme: TiebananaTheme.light(seedOf('blue'), 16),
        home: Scaffold(
          body: ChangeNotifierProvider<ImageUploadProviderModel>.value(
            value: draft.uploads,
            child: Column(
              children: <Widget>[
                ExtendedTextField(
                  controller: draft.textController,
                  specialTextSpanBuilder:
                      TiebaSpanBuilder(uploadImages: draft.uploads),
                ),
                ReplyAttachmentStrip(
                  uploads: draft.uploads,
                  onRetry: (_) {},
                  onRemove: draft.removeImage,
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 输入框内和缩略图预览条都渲染了真实图片 Image，不再只显示通用 Icons.image 图标
    expect(find.byIcon(Icons.image), findsNothing);
    expect(find.byType(Image), findsNWidgets(2));
    expect(
      draft.textController.text,
      TiebaParser.contentBuilder(
        ContentBuilderType.Picture,
        image: task.result!,
      ),
    );

    // 点击缩略图右上角移除按钮，应同时移除任务和文本里的图片占位符
    await tester.tap(find.byTooltip('移除图片'));
    await tester.pumpAndSettle();
    expect(draft.uploads.tasks, isEmpty);
    expect(draft.textController.text, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('宽屏输入内容、回复楼层与配图后切到中屏和竖屏，草稿完整保留并可双向同步', (
    WidgetTester tester,
  ) async {
    final Directory dir =
        Directory.systemTemp.createTempSync('tiebanana-reply-draft-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final _FakeImageAsset asset =
        _createFakeAsset(dir, id: 'fake-2', width: 80, height: 80);

    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 800);
    addTearDown(tester.view.reset);

    await tester.pumpWidget(_wrapThread(
      const ThreadPageRoute(kz: '555'),
    ));
    await tester.pumpAndSettle();

    // 1. 宽屏模式下选择楼层回复并输入内容 + 上传一张图片
    // 悬停到 2 楼卡片使操作行显露，再点击回复按钮
    final TestGesture mouse =
        await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer();
    addTearDown(mouse.removePointer);
    await mouse.moveTo(tester.getCenter(find.text('二楼原回复内容')));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.reply_rounded).first);
    await tester.pumpAndSettle();

    // 停靠回复框出现目标楼层标签
    expect(find.textContaining('回复 @测试用户（#2）'), findsOneWidget);

    final Finder dockedField = find.byType(ExtendedTextField);
    await tester.tap(dockedField);
    await tester.pump();
    tester.testTextInput.enterText('宽屏输入的一段话');
    await tester.pump();

    // 通过停靠回复框持有的 ImageUploadProviderModel 完成一次图片上传并插入占位符
    final ImageUploadProviderModel uploads = Provider.of<ImageUploadProviderModel>(
      tester.element(dockedField),
      listen: false,
    );
    final ImageUploadTask uploadedTask =
        uploads.enqueue(asset, false, watermark: ImageWatermark.none);
    await uploads.upload(uploadedTask);
    expect(api.lastUploadWatermark, ImageWatermark.none);
    await uploads.thumbnailFor(asset);
    final String picToken = TiebaParser.contentBuilder(
      ContentBuilderType.Picture,
      image: uploadedTask.result!,
    );
    final TextEditingController sharedController =
        tester.widget<ExtendedTextField>(dockedField).controller!;
    sharedController.text = '${sharedController.text}$picToken';
    await tester.pumpAndSettle();

    // 校验宽屏停靠输入框内联图片缩略图完全落在输入框边界内，不向上溢出
    final Rect dockedRect = tester.getRect(dockedField);
    final Finder dockedInlineThumb = find.descendant(
      of: dockedField,
      matching: find.byType(Image),
    );
    expect(dockedInlineThumb, findsOneWidget);
    final Rect dockedThumbRect = tester.getRect(dockedInlineThumb);
    expect(dockedThumbRect.top, greaterThanOrEqualTo(dockedRect.top));
    expect(dockedThumbRect.bottom, lessThanOrEqualTo(dockedRect.bottom));
    expect(dockedThumbRect.left, greaterThanOrEqualTo(dockedRect.left));
    expect(dockedThumbRect.right, lessThanOrEqualTo(dockedRect.right));

    // 2. 窗口缩窄到中屏（820dp，右侧停靠回复框收起，底栏回复条出现）
    tester.view.physicalSize = const Size(820, 1180);
    await tester.pumpAndSettle();

    expect(find.text('回复帖子'), findsNothing);
    expect(find.byType(ThreadReplyBar), findsOneWidget);
    expect(find.text('草稿'), findsOneWidget);
    expect(find.textContaining('宽屏输入的一段话'), findsOneWidget);

    // 3. 继续缩窄到竖屏（390dp，切换到紧凑 Scaffold + 底栏回复条）
    tester.view.physicalSize = const Size(390, 844);
    await tester.pumpAndSettle();

    expect(find.byType(ThreadReplyBar), findsOneWidget);
    expect(find.text('草稿'), findsOneWidget);
    expect(find.textContaining('宽屏输入的一段话'), findsOneWidget);

    // 打开竖屏回复弹层：文字、目标楼层引用、配图全部保留
    await tester.tap(find.byType(ThreadReplyBar));
    await tester.pumpAndSettle();

    expect(find.byType(ReplyBottomSheet), findsOneWidget);
    expect(find.text('原回复 · 2楼'), findsOneWidget);
    expect(find.byType(ReplyAttachmentStrip), findsOneWidget);
    final ExtendedTextField sheetField = tester.widget<ExtendedTextField>(
      find.descendant(
        of: find.byType(ReplyBottomSheet),
        matching: find.byType(ExtendedTextField),
      ),
    );
    expect(sheetField.controller!.text, contains('宽屏输入的一段话'));
    expect(sheetField.controller!.text, contains(picToken));

    // 校验竖屏弹层输入框内联图片缩略图同样不超出输入框边界
    final Finder sheetFieldFinder = find.descendant(
      of: find.byType(ReplyBottomSheet),
      matching: find.byType(ExtendedTextField),
    );
    final Rect sheetFieldRect = tester.getRect(sheetFieldFinder);
    final Rect sheetThumbRect = tester.getRect(
      find.descendant(
        of: sheetFieldFinder,
        matching: find.byType(Image),
      ),
    );
    expect(sheetThumbRect.top, greaterThanOrEqualTo(sheetFieldRect.top));
    expect(sheetThumbRect.bottom, lessThanOrEqualTo(sheetFieldRect.bottom));

    // 在竖屏弹层里改为回复主题并补充文字，关闭弹层后切回宽屏依然保留
    await tester.tap(find.text('改为回复主题'));
    await tester.pumpAndSettle();
    expect(find.text('回复主题'), findsOneWidget);
    sheetField.controller!.text = '竖屏修改后继续$picToken';
    await tester.pump();
    await tester.tap(
      find
          .descendant(
            of: find.byType(ReplyBottomSheet),
            matching: find.byIcon(Icons.close_rounded),
          )
          .first,
    );
    await tester.pumpAndSettle();

    expect(find.byType(ReplyBottomSheet), findsNothing);
    expect(find.textContaining('竖屏修改后继续'), findsOneWidget);

    // 4. 切回宽屏（1280dp）：修改后的内容与图片依旧在停靠回复框里
    tester.view.physicalSize = const Size(1280, 800);
    await tester.pumpAndSettle();

    expect(find.text('回复帖子'), findsOneWidget);
    expect(find.textContaining('回复 @测试用户（#2）'), findsNothing);
    final ExtendedTextField restoredDockedField =
        tester.widget<ExtendedTextField>(find.byType(ExtendedTextField));
    expect(restoredDockedField.controller!.text, '竖屏修改后继续$picToken');
    expect(find.byType(ReplyAttachmentStrip), findsOneWidget);

    // 5. 发送成功后清空草稿
    await tester.tap(find.widgetWithText(FilledButton, '发送'));
    await tester.pumpAndSettle();
    expect(api.replyCalls, 1);
    expect(api.lastPid, isNull);
    expect(api.lastPhotos, <String>['pic_001']);
    expect(restoredDockedField.controller!.text, isEmpty);
    expect(find.byType(ReplyAttachmentStrip), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('ThreadPageRoute 从宽屏直接切到竖屏（跨 GlobalKey 重挂载）不丢失回复输入', (
    WidgetTester tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 800);
    addTearDown(tester.view.reset);

    await tester.pumpWidget(_wrapThread(
      const ThreadPageRoute(kz: '8301124590'),
    ));
    await tester.pumpAndSettle();

    // 在宽屏右侧停靠框输入文本
    final Finder dockedField = find.byType(ExtendedTextField);
    await tester.tap(dockedField);
    await tester.pump();
    tester.testTextInput.enterText('跨断点保留的输入');
    await tester.pump();

    // 直接从 1280 变为 390（ThreadPageRoute 跨越 desktop -> compact Scaffold 重挂载）
    tester.view.physicalSize = const Size(390, 844);
    await tester.pumpAndSettle();

    expect(find.byType(ThreadReplyBar), findsOneWidget);
    expect(find.text('草稿'), findsOneWidget);
    expect(find.text('跨断点保留的输入'), findsOneWidget);

    await tester.tap(find.byType(ThreadReplyBar));
    await tester.pumpAndSettle();
    final ExtendedTextField sheetField = tester.widget<ExtendedTextField>(
      find.descendant(
        of: find.byType(ReplyBottomSheet),
        matching: find.byType(ExtendedTextField),
      ),
    );
    expect(sheetField.controller!.text, '跨断点保留的输入');
    expect(tester.takeException(), isNull);
  });
}
