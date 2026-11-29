import 'package:flutter/widgets.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:tieba_contract/tieba_contract.dart';
import 'package:tiebanana/features/media/state/image_upload.dart';
import 'package:tiebanana/features/thread/widgets/thread_common.dart';
import 'package:tiebanana/shared/content/tieba_parser.dart';

/// 在控制器当前光标或选区位置插入文本，兼容反向选区与无选区状态。
void insertTextIntoController(TextEditingController controller, String text) {
  final TextEditingValue value = controller.value;
  if (value.selection.isValid) {
    final int start = value.selection.start.clamp(0, value.text.length);
    final int end = value.selection.end.clamp(0, value.text.length);
    final String newText = value.text.replaceRange(start, end, text);
    final int nextOffset = start + text.length;
    controller.value = value.copyWith(
      text: newText,
      selection: TextSelection.collapsed(offset: nextOffset),
    );
  } else {
    final String next = value.text + text;
    controller.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: next.length),
    );
  }
}

/// 帖子详情页的回复草稿控制器。
///
/// 由 [ThreadPageMainState] 持有并在宽屏停靠回复框、中屏/竖屏底栏入口与
/// [ReplyBottomSheet] 之间共享，确保屏幕尺寸或方向切换时不丢失已输入内容、
/// 已选图片与回复目标楼层。
class ThreadReplyDraftController extends ChangeNotifier {
  ThreadReplyDraftController({required String forumName})
      : uploads = ImageUploadProviderModel(forumName) {
    textController.addListener(_onChanged);
    uploads.addListener(_onChanged);
  }

  final TextEditingController textController = TextEditingController();
  final ImageUploadProviderModel uploads;

  TiebaThreadPagePost? _targetFloor;
  String? _targetAuthorName;
  String? _targetMeta;
  String? _targetReplyText;
  bool _disposed = false;

  TiebaThreadPagePost? get targetFloor => _targetFloor;
  String? get targetAuthorName => _targetAuthorName;
  String? get targetMeta => _targetMeta;
  String? get targetReplyText => _targetReplyText;

  bool get hasTarget => _targetFloor != null;
  bool get hasDraft =>
      textController.text.trim().isNotEmpty || uploads.tasks.isNotEmpty;

  static final RegExp _picTokenPattern = RegExp(r'#\(pic,[^)]*\)');

  /// 供窄屏底部回复条展示的可读摘要（将图片占位符替换为 `[图片]`）。
  String get previewText {
    String raw = textController.text.replaceAll(_picTokenPattern, '[图片]');
    raw = raw.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (raw.isEmpty && uploads.tasks.isNotEmpty) {
      return '[图片 ×${uploads.tasks.length}]';
    }
    return raw;
  }

  void _onChanged() {
    if (!_disposed) notifyListeners();
  }

  void setTargetFloor(
    TiebaThreadPagePost floor, {
    required String authorName,
  }) {
    _targetFloor = floor;
    _targetAuthorName = authorName;
    _targetMeta = '${floor.floor}楼 · '
        '${threadMetaText(threadTimeText(floor.createTime), floor.ipLocation)}';
    _targetReplyText = TiebaParser.parserContentString(floor.content);
    _onChanged();
  }

  void clearTarget() {
    if (_targetFloor == null &&
        _targetAuthorName == null &&
        _targetMeta == null &&
        _targetReplyText == null) {
      return;
    }
    _targetFloor = null;
    _targetAuthorName = null;
    _targetMeta = null;
    _targetReplyText = null;
    _onChanged();
  }

  void insertText(String text) {
    insertTextIntoController(textController, text);
  }

  Future<TiebaUploadedImage?> uploadTask(
    ImageUploadTask task, {
    bool newlineBefore = false,
  }) async {
    final TiebaUploadedImage? image = await uploads.upload(task);
    if (_disposed || image == null) return null;
    final String token =
        TiebaParser.contentBuilder(ContentBuilderType.Picture, image: image);
    final bool needsNewline = newlineBefore &&
        textController.text.isNotEmpty &&
        !textController.text.endsWith('\n');
    insertText(needsNewline ? '\n$token' : token);
    return image;
  }

  Future<void> enqueueAndUpload(
    Set<AssetEntity> assets, {
    required bool saveOrigin,
    ImageWatermark watermark = ImageWatermark.forumName,
    bool newlineBefore = false,
  }) async {
    final List<ImageUploadTask> tasks = <ImageUploadTask>[
      for (final AssetEntity p in assets)
        uploads.enqueue(p, saveOrigin, watermark: watermark),
    ];
    for (final ImageUploadTask task in tasks) {
      if (_disposed) return;
      await uploadTask(task, newlineBefore: newlineBefore);
    }
  }

  void removeImage(ImageUploadTask task) {
    if (task.uploading) return;
    final TiebaUploadedImage? image = task.result;
    if (image != null) {
      final String token =
          TiebaParser.contentBuilder(ContentBuilderType.Picture, image: image);
      final String next = textController.text.replaceAll(token, '');
      if (next != textController.text) {
        final int offset = textController.selection.isValid
            ? textController.selection.extentOffset.clamp(0, next.length)
            : next.length;
        textController.value = TextEditingValue(
          text: next,
          selection: TextSelection.collapsed(offset: offset),
        );
      }
    }
    uploads.remove(task);
  }

  void clearAll() {
    textController.clear();
    uploads.clear();
    clearTarget();
  }

  @override
  void dispose() {
    _disposed = true;
    textController.removeListener(_onChanged);
    uploads.removeListener(_onChanged);
    textController.dispose();
    uploads.dispose();
    super.dispose();
  }
}
