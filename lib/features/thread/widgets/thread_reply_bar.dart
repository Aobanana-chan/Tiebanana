import 'package:extended_text_field/extended_text_field.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:tiebanana/core/diagnostics/app_log.dart';
import 'package:tiebanana/features/thread/state/thread_reply_draft.dart';
import 'package:tiebanana/shared/layout/app_breakpoints.dart';
import 'package:tiebanana/shared/widgets/adaptive_panel.dart';
import 'package:tiebanana/shared/widgets/app_toast.dart';
import 'package:provider/provider.dart';

import 'package:tieba_contract/tieba_contract.dart';
import 'package:tiebanana/app/global.dart';
import 'package:tiebanana/features/thread/state/reply_events.dart';
import 'package:tiebanana/core/platform/official_tieba.dart';
import 'package:tiebanana/shared/content/posting_risk_warning.dart';
import 'package:tiebanana/features/account/data/account_store.dart';
import 'package:tiebanana/features/media/state/image_upload.dart';
import 'package:tiebanana/features/media/pages/image_picker_page.dart';
import 'package:tiebanana/app/navigation/route_names.dart';
import 'package:tiebanana/features/thread/pages/thread_page.dart';
import 'package:tiebanana/shared/theme/tiebanana_metrics.dart';
import 'package:tiebanana/shared/theme/tiebanana_tokens.dart';
import 'package:tiebanana/shared/content/emoji_panel.dart';
import 'package:tiebanana/shared/content/special_span.dart';
import 'package:tiebanana/features/thread/widgets/thread_common.dart';
import 'package:tiebanana/shared/content/tieba_parser.dart';

/// 打开回复弹层：`< 720dp` 底部抽屉，`≥ 720dp` 560dp 居中对话框。
Future<void> showReplyPanel(BuildContext context, WidgetBuilder builder) {
  return showAdaptivePanel<void>(
    context: context,
    maxWidth: 560,
    builder: builder,
  );
}

/// 帖子底部回复条。
///
/// 对应概念图 `design/mockups/thread.html` 的 `.tbar`：
/// 左侧是回复入口药丸，右侧是主题赞 / 踩 / 收藏（图标在上、数量在下）。
/// 发送按钮只出现在回复弹层里。
class ThreadReplyBar extends StatelessWidget {
  final String fid;
  final String tid;
  final String kw;
  final String replyText;
  final ValueNotifier<bool> storedNotifier;
  final ThreadAgreeController? agreeController;
  final int storeCount;
  final bool initiallyStored;
  final ThreadReplyDraftController? draft;

  const ThreadReplyBar({
    super.key,
    required this.fid,
    required this.tid,
    required this.kw,
    required this.replyText,
    required this.storedNotifier,
    this.agreeController,
    this.storeCount = 0,
    this.initiallyStored = false,
    this.draft,
  });

  void _openReply(BuildContext context) {
    final ThreadReplyDraftController? d = draft;
    final bool hasTarget = d?.hasTarget ?? false;
    showReplyPanel(
      context,
      (BuildContext context) => ReplyBottomSheet(
        replyText: hasTarget ? (d!.targetReplyText ?? '') : replyText,
        targetName: hasTarget ? d!.targetAuthorName : null,
        targetMeta: hasTarget ? d!.targetMeta : null,
        threadTitle: replyText,
        kw: kw,
        fid: fid,
        tid: tid,
        floorId: hasTarget ? d!.targetFloor!.id : null,
        isReplyThread: !hasTarget,
        draft: d,
      ),
    );
  }

  Future<void> _toggleStore(BuildContext context) async {
    final ThreadPageMainState? page =
        context.findAncestorStateOfType<ThreadPageMainState>();
    final bool next = !storedNotifier.value;
    final uid = page?.cacheUid ?? AccountStore.currentUid ?? '';
    try {
      if (next) {
        await Global.tiebaAPI.threadAddStore(tid, page?.pid ?? '');
      } else {
        await Global.tiebaAPI.threadRemoveStore(tid);
      }
      await Global.threadCache.setStored(uid, tid, next,
          keepLongTerm: Global.setting.markedCache ?? true);
      if (!context.mounted) return;
      storedNotifier.value = next;
      page?.isStored = next;
      Fluttertoast.showToast(msg: next ? '收藏成功' : '取消收藏');
    } catch (e) {
      if (!context.mounted) return;
      Fluttertoast.showToast(msg: e.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    final TiebananaTokens tokens = TiebananaTokens.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
      decoration: BoxDecoration(
        color: tokens.bar,
        border: Border(top: BorderSide(color: tokens.line)),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: tokens.shadow,
            blurRadius: 10,
            offset: const Offset(0, -2),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: Row(
          children: <Widget>[
            Expanded(
              child: draft == null
                  ? _ReplyEntryPill(
                      onTap: () => _openReply(context),
                    )
                  : ListenableBuilder(
                      listenable: draft!,
                      builder: (BuildContext context, _) => _ReplyEntryPill(
                        onTap: () => _openReply(context),
                        draft: draft,
                      ),
                    ),
            ),
            if (agreeController != null) ...<Widget>[
              const SizedBox(width: TiebananaMetrics.gapSm),
              ThreadLikeAction(controller: agreeController!),
              const SizedBox(width: TiebananaMetrics.gapSm),
              ThreadLikeAction(controller: agreeController!, isDislike: true),
            ],
            const SizedBox(width: TiebananaMetrics.gapSm),
            ValueListenableBuilder<bool>(
              valueListenable: storedNotifier,
              builder: (BuildContext context, bool stored, Widget? child) {
                return _RoundAction(
                  active: stored,
                  icon: stored ? Icons.star_rounded : Icons.star_border_rounded,
                  label: threadCountText((storeCount +
                          (stored ? 1 : 0) -
                          (initiallyStored ? 1 : 0))
                      .clamp(0, 1 << 53)),
                  tooltip: stored ? '取消收藏' : '收藏',
                  onTap: () => _toggleStore(context),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

/// 楼中楼面板里的底部回复条。
class InnerFloorReplyBar extends StatelessWidget {
  final TiebaAuthor author;
  final TiebaForum forum;
  final String threadID;
  final TiebaPost postMain;

  const InnerFloorReplyBar({
    super.key,
    required this.author,
    required this.forum,
    required this.threadID,
    required this.postMain,
  });

  @override
  Widget build(BuildContext context) {
    final TiebananaTokens tokens = TiebananaTokens.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
      decoration: BoxDecoration(
        color: tokens.bar,
        border: Border(top: BorderSide(color: tokens.line)),
      ),
      child: SafeArea(
        top: false,
        child: _ReplyEntryPill(
          onTap: () {
            showReplyPanel(
              context,
              (BuildContext context) => ReplyBottomSheet(
                replyText: TiebaParser.parserContentString(postMain.content),
                targetName: author.name,
                targetMeta: '楼中楼回复',
                threadTitle: '',
                kw: forum.forumName,
                fid: forum.fid,
                tid: threadID,
                floorId: postMain.id,
                isReplyThread: false,
              ),
            );
          },
        ),
      ),
    );
  }
}

class _ReplyEntryPill extends StatelessWidget {
  const _ReplyEntryPill({required this.onTap, this.draft});

  final VoidCallback onTap;
  final ThreadReplyDraftController? draft;

  @override
  Widget build(BuildContext context) {
    final TiebananaTokens tokens = TiebananaTokens.of(context);
    final ThreadReplyDraftController? d = draft;
    final bool hasDraft = d != null && (d.hasDraft || d.hasTarget);
    final String preview = d?.previewText ?? '';
    final String targetName = d?.targetAuthorName ?? '';
    final String displayText = !hasDraft
        ? '写回复…'
        : (d.hasTarget
            ? (preview.isEmpty
                ? '回复 @$targetName（#${d.targetFloor?.floor ?? ''}）'
                : '回复 @$targetName：$preview')
            : preview);

    return Container(
      decoration: BoxDecoration(
        color: tokens.surface,
        borderRadius: TiebananaMetrics.brPill,
        boxShadow: tokens.cardShadow,
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: TiebananaMetrics.brPill,
        child: InkWell(
          borderRadius: TiebananaMetrics.brPill,
          onTap: onTap,
          child: SizedBox(
            height: 46,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: <Widget>[
                  Icon(
                    hasDraft ? Icons.edit_note_rounded : Icons.edit_outlined,
                    size: 18,
                    color: hasDraft ? tokens.primary : tokens.textSecondary,
                  ),
                  const SizedBox(width: TiebananaMetrics.gapSm),
                  if (hasDraft) ...<Widget>[
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: tokens.primaryContainer,
                        borderRadius: TiebananaMetrics.brPill,
                      ),
                      child: Text(
                        '草稿',
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              color: tokens.onPrimaryContainer,
                              height: 1.1,
                            ),
                      ),
                    ),
                    const SizedBox(width: 6),
                  ],
                  Expanded(
                    child: Text(
                      displayText,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            color: hasDraft
                                ? tokens.textPrimary
                                : tokens.textTertiary,
                          ),
                    ),
                  ),
                  Icon(Icons.emoji_emotions_outlined,
                      size: 20, color: tokens.textSecondary),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _RoundAction extends StatelessWidget {
  const _RoundAction({
    required this.active,
    required this.icon,
    required this.label,
    required this.onTap,
    required this.tooltip,
  });

  final bool active;
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final String tooltip;

  @override
  Widget build(BuildContext context) {
    final TiebananaTokens tokens = TiebananaTokens.of(context);
    final Color foreground =
        active ? tokens.onPrimaryContainer : tokens.textSecondary;
    return Tooltip(
      message: tooltip,
      child: Material(
        color: active ? tokens.primaryContainer : tokens.fill,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(
            width: 46,
            height: 46,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                Icon(icon, size: 18, color: foreground),
                const SizedBox(height: 2),
                SizedBox(
                  width: 40,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: foreground,
                            height: 1,
                          ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 回复弹层。
///
/// [replyText] 是被回复的正文（引用块），[targetName] / [targetMeta] 用于标题；
/// [isReplyThread] 为 true 时表示回复主题，隐藏引用块。
class ReplyBottomSheet extends StatefulWidget {
  final String replyText;
  final String? targetName;
  final String? targetMeta;
  final String? threadTitle;
  final String kw;
  final String fid;
  final String tid;
  final bool isReplyThread;
  final String? floorId;
  final TiebaAuthor? replyUser;
  final ThreadReplyDraftController? draft;

  const ReplyBottomSheet({
    super.key,
    required this.replyText,
    this.targetName,
    this.targetMeta,
    this.threadTitle,
    required this.kw,
    required this.fid,
    required this.tid,
    required this.isReplyThread,
    this.floorId,
    this.replyUser,
    this.draft,
  });

  @override
  State<ReplyBottomSheet> createState() => _ReplyBottomSheetState();
}

class _ReplyBottomSheetState extends State<ReplyBottomSheet>
    with WidgetsBindingObserver {
  late final TextEditingController controller;
  final FocusNode focusNode = FocusNode();
  late final ImageUploadProviderModel imagesUpload;
  bool emojiInputActive = false;
  bool imageInputActive = false;
  bool _sending = false;
  final double _keyboardHeight = 267;
  double _lastKeyboardInset = 0;
  late bool _riskAcknowledged;

  bool get showCustomKeyBoard => emojiInputActive || imageInputActive;
  bool get _useDraftTarget => widget.draft != null && widget.replyUser == null;
  bool get _isReplyThread =>
      _useDraftTarget ? !widget.draft!.hasTarget : widget.isReplyThread;
  String? get _floorId =>
      _useDraftTarget ? widget.draft!.targetFloor?.id : widget.floorId;
  String? get _targetName =>
      _useDraftTarget ? widget.draft!.targetAuthorName : widget.targetName;
  String? get _targetMeta =>
      _useDraftTarget ? widget.draft!.targetMeta : widget.targetMeta;
  String get _replyText => _useDraftTarget
      ? (widget.draft!.targetReplyText ?? '')
      : widget.replyText;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    controller = widget.draft?.textController ?? TextEditingController();
    imagesUpload = widget.draft?.uploads ?? ImageUploadProviderModel(widget.kw);
    controller.addListener(_onTextChanged);
    widget.draft?.addListener(_onDraftChanged);
    _riskAcknowledged = !Global.setting.showPostingRiskWarning;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      await showPostingRiskWarning(
          context,
          OfficialTiebaTarget(
              forumName: widget.kw, tid: widget.tid, pid: _floorId));
      if (!mounted) return;
      setState(() => _riskAcknowledged = true);
      focusNode.requestFocus();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    controller.removeListener(_onTextChanged);
    widget.draft?.removeListener(_onDraftChanged);
    if (widget.draft == null) {
      controller.dispose();
      imagesUpload.dispose();
    }
    focusNode.dispose();
    super.dispose();
  }

  void _onTextChanged() {
    if (mounted) setState(() {});
  }

  void _onDraftChanged() {
    if (mounted) setState(() {});
  }

  @override
  void didChangeMetrics() {
    final double inset = View.of(context).viewInsets.bottom;
    if (inset > _lastKeyboardInset && showCustomKeyBoard) {
      setState(() {
        emojiInputActive = false;
        imageInputActive = false;
      });
    }
    _lastKeyboardInset = inset;
  }

  void insertText(String text) {
    insertTextIntoController(controller, text);
  }

  void _toggleImagePanel() {
    _togglePanel(image: true);
  }

  void _toggleEmojiPanel() {
    _togglePanel(image: false);
  }

  void _togglePanel({required bool image}) {
    final bool closing = image ? imageInputActive : emojiInputActive;
    if (closing) {
      focusNode.requestFocus();
    } else {
      focusNode.unfocus();
    }
    setState(() {
      imageInputActive = image && !closing;
      emojiInputActive = !image && !closing;
    });
  }

  Future<void> _clear() async {
    final bool? action = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) {
        return AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: TiebananaMetrics.brLg),
          title: const Text('确认'),
          content: const Text('是否清空输入？'),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('取消'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('确认'),
            ),
          ],
        );
      },
    );
    if (action == true) {
      if (widget.draft != null) {
        widget.draft!.clearAll();
      } else {
        controller.clear();
      }
    }
  }

  Future<void> _send() async {
    if (_sending) return;
    if (imagesUpload.hasPending) {
      Fluttertoast.showToast(msg: '请等待图片上传完成，或重试/移除失败图片');
      setState(() {
        imageInputActive = true;
        emojiInputActive = false;
      });
      return;
    }
    final String text = controller.text.trim();
    final photos = imagesUpload.pictures.keys
        .where((image) => text.contains(TiebaParser.contentBuilder(
            ContentBuilderType.Picture,
            image: image)))
        .map((image) => image.picId)
        .toList();
    if (text.isEmpty) {
      Fluttertoast.showToast(msg: '说点什么吧');
      return;
    }
    if (text.length > 2000) {
      Fluttertoast.showToast(msg: '回复最多 2000 字');
      return;
    }
    final bool isReplyThread = _isReplyThread;
    final String? floorId = _floorId;
    setState(() => _sending = true);
    try {
      assert(!(isReplyThread == false && floorId == null));
      late String msg;
      if (isReplyThread) {
        msg = await Global.tiebaAPI.replyThread(
          text,
          widget.kw,
          widget.fid,
          widget.tid,
          photos: photos,
        );
      } else if (widget.replyUser == null) {
        msg = await Global.tiebaAPI.replyFloor(
          text,
          widget.kw,
          widget.fid,
          widget.tid,
          floorId!,
          photos: photos,
        );
      } else {
        msg = await Global.tiebaAPI.replyFloor(
          '${TiebaParser.contentBuilder(ContentBuilderType.Reply, replyUser: widget.replyUser)}'
          '$text',
          widget.kw,
          widget.fid,
          widget.tid,
          floorId!,
          replyUID: widget.replyUser!.id,
          photos: photos,
        );
      }
      widget.draft?.clearAll();
      Fluttertoast.showToast(msg: msg.isNotEmpty ? msg : '发送成功');
      if (mounted) {
        Navigator.pop(context);
      }
      replyEvents.sent(widget.tid, pid: isReplyThread ? null : floorId);
    } catch (e, stack) {
      AppLog.shared.error('publish.reply_failed', e, stack);
      if (!mounted) return;
      Fluttertoast.showToast(msg: e.toString());
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  String get _headerTitle {
    if (_isReplyThread) {
      return '回复主题';
    }
    final String? name = _targetName;
    if (name == null || name.isEmpty) {
      return '回复';
    }
    return '回复 @$name';
  }

  Future<void> _uploadTask(ImageUploadTask task) async {
    if (widget.draft != null) {
      await widget.draft!.uploadTask(task);
      return;
    }
    final image = await imagesUpload.upload(task);
    if (!mounted || image == null) return;
    insertText(
        TiebaParser.contentBuilder(ContentBuilderType.Picture, image: image));
  }

  void _removeImage(ImageUploadTask task) {
    if (task.uploading) return;
    if (widget.draft != null) {
      widget.draft!.removeImage(task);
      return;
    }
    final image = task.result;
    if (image != null) {
      controller.text = controller.text.replaceAll(
          TiebaParser.contentBuilder(ContentBuilderType.Picture, image: image),
          '');
    }
    imagesUpload.remove(task);
  }

  String get _headerSub {
    final String meta = _targetMeta ?? '';
    if (meta.isNotEmpty) {
      return meta;
    }
    return widget.threadTitle ?? '';
  }

  @override
  Widget build(BuildContext context) {
    final TiebananaTokens tokens = TiebananaTokens.of(context);
    final TextTheme textTheme = Theme.of(context).textTheme;
    final MediaQueryData media = MediaQuery.of(context);
    final double keyboardHeight = media.viewInsets.bottom;
    final bool compact = media.size.width < AppBreakpoints.compactMax;
    final bool isReplyThread = _isReplyThread;
    final String? targetName = _targetName;
    final String replyText = _replyText;
    final String scene = _targetMeta ?? '';
    final String quoteTitle =
        scene.contains('·') ? '原回复 · ${scene.split('·').first.trim()}' : '原回复';

    return Padding(
      padding: EdgeInsets.only(bottom: keyboardHeight),
      child: Container(
        constraints: BoxConstraints(
          maxHeight:
              (media.size.height - media.viewPadding.top - keyboardHeight)
                  .clamp(0.0, double.infinity),
        ),
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: tokens.surface,
          borderRadius: const BorderRadius.only(
            topLeft: Radius.circular(26),
            topRight: Radius.circular(26),
          ),
        ),
        child: ChangeNotifierProvider<ImageUploadProviderModel>.value(
          value: imagesUpload,
          child: SafeArea(
            top: false,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  if (compact) ...<Widget>[
                    const SizedBox(height: 8),
                    Container(
                      width: 36,
                      height: 4,
                      decoration: BoxDecoration(
                        color: tokens.lineStrong,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ],
                  //标题
                  Padding(
                    padding: EdgeInsets.fromLTRB(16, compact ? 12 : 16, 12, 12),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              if (!isReplyThread &&
                                  (targetName?.isNotEmpty ?? false))
                                Text.rich(
                                  TextSpan(
                                    children: <InlineSpan>[
                                      const TextSpan(text: '回复 '),
                                      TextSpan(
                                        text: '@$targetName',
                                        style: TextStyle(color: tokens.primary),
                                      ),
                                    ],
                                  ),
                                  style: textTheme.titleSmall
                                      ?.copyWith(color: tokens.textPrimary),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                )
                              else
                                Text(
                                  _headerTitle,
                                  style: textTheme.titleSmall
                                      ?.copyWith(color: tokens.textPrimary),
                                ),
                              if (_headerSub.isNotEmpty) ...<Widget>[
                                const SizedBox(height: 3),
                                Text(
                                  _headerSub,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: textTheme.labelSmall
                                      ?.copyWith(color: tokens.textTertiary),
                                ),
                              ],
                            ],
                          ),
                        ),
                        Material(
                          color: tokens.fill,
                          shape: const CircleBorder(),
                          child: InkWell(
                            customBorder: const CircleBorder(),
                            onTap: () => Navigator.pop(context),
                            child: SizedBox(
                              width: 32,
                              height: 32,
                              child: Icon(
                                Icons.close_rounded,
                                size: 19,
                                color: tokens.textSecondary,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  //引用
                  if (!isReplyThread && replyText.isNotEmpty)
                    Container(
                      width: double.infinity,
                      margin: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 9),
                      decoration: BoxDecoration(
                        color: tokens.fill,
                        borderRadius: TiebananaMetrics.brCtl,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Row(
                            children: <Widget>[
                              Expanded(
                                child: Text(
                                  quoteTitle,
                                  style: textTheme.labelSmall
                                      ?.copyWith(color: tokens.textTertiary),
                                ),
                              ),
                              if (_useDraftTarget)
                                InkWell(
                                  borderRadius: TiebananaMetrics.brPill,
                                  onTap: widget.draft!.clearTarget,
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 6, vertical: 2),
                                    child: Text(
                                      '改为回复主题',
                                      style: textTheme.labelSmall?.copyWith(
                                        fontSize: 11,
                                        color: tokens.primary,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 3),
                          Text(
                            replyText,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: textTheme.bodySmall
                                ?.copyWith(color: tokens.textSecondary),
                          ),
                        ],
                      ),
                    ),
                  //输入区
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Container(
                      padding: const EdgeInsets.fromLTRB(12, 12, 10, 6),
                      clipBehavior: Clip.antiAlias,
                      decoration: BoxDecoration(
                        color: tokens.surfaceAlt,
                        borderRadius: TiebananaMetrics.brLg,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[
                          ConstrainedBox(
                            constraints: const BoxConstraints(
                              minHeight: 62,
                              maxHeight: 160,
                            ),
                            child: Consumer<ImageUploadProviderModel>(
                              builder: (
                                BuildContext context,
                                ImageUploadProviderModel value,
                                Widget? child,
                              ) {
                                return CallbackShortcuts(
                                  bindings: <ShortcutActivator, VoidCallback>{
                                    const SingleActivator(
                                      LogicalKeyboardKey.enter,
                                      control: true,
                                    ): _send,
                                    const SingleActivator(
                                      LogicalKeyboardKey.numpadEnter,
                                      control: true,
                                    ): _send,
                                  },
                                  child: ExtendedTextField(
                                    specialTextSpanBuilder:
                                        TiebaSpanBuilder(uploadImages: value),
                                    controller: controller,
                                    maxLines: 7,
                                    minLines: 3,
                                    strutStyle: const StrutStyle(
                                        forceStrutHeight: false),
                                    style: textTheme.bodyLarge
                                        ?.copyWith(color: tokens.textPrimary),
                                    maxLength: 2000,
                                    buildCounter: (
                                      BuildContext context, {
                                      required int currentLength,
                                      required int? maxLength,
                                      required bool isFocused,
                                    }) =>
                                        null,
                                    focusNode: focusNode,
                                    autofocus: _riskAcknowledged,
                                    onTap: () {
                                      if (!showCustomKeyBoard) return;
                                      setState(() {
                                        emojiInputActive = false;
                                        imageInputActive = false;
                                      });
                                    },
                                    decoration: InputDecoration(
                                      hintText: isReplyThread
                                          ? '写点什么…'
                                          : (targetName?.isNotEmpty ?? false)
                                              ? '回复 @$targetName…'
                                              : '写点什么…',
                                      hintStyle: textTheme.bodyLarge?.copyWith(
                                          color: tokens.textTertiary),
                                      isCollapsed: true,
                                      filled: false,
                                      border: InputBorder.none,
                                      enabledBorder: InputBorder.none,
                                      focusedBorder: InputBorder.none,
                                      contentPadding: EdgeInsets.zero,
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
                          Consumer<ImageUploadProviderModel>(
                            builder: (
                              BuildContext context,
                              ImageUploadProviderModel value,
                              Widget? child,
                            ) {
                              if (value.tasks.isEmpty || imageInputActive) {
                                return const SizedBox.shrink();
                              }
                              return Padding(
                                padding:
                                    const EdgeInsets.only(top: 8, bottom: 4),
                                child: ReplyAttachmentStrip(
                                  uploads: value,
                                  onRetry: _uploadTask,
                                  onRemove: _removeImage,
                                  onTapItem: _toggleImagePanel,
                                ),
                              );
                            },
                          ),
                          const SizedBox(height: 2),
                          Row(
                            children: <Widget>[
                              _ToolButton(
                                icon: Icons.emoji_emotions_outlined,
                                active: emojiInputActive,
                                onTap: _toggleEmojiPanel,
                              ),
                              _ToolButton(
                                icon: Icons.image_outlined,
                                active: imageInputActive,
                                onTap: _toggleImagePanel,
                              ),
                              _ToolButton(
                                icon: Icons.backspace_outlined,
                                onTap: _clear,
                              ),
                              const Spacer(),
                              Padding(
                                padding: const EdgeInsets.only(right: 4),
                                child: Text(
                                  '${controller.text.length} / 2000',
                                  style: textTheme.labelSmall
                                      ?.copyWith(color: tokens.textTertiary),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                  //底部：提示 + 发送
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 18),
                    child: Row(
                      children: <Widget>[
                        Icon(Icons.check_circle_outline_rounded,
                            size: 14, color: tokens.textTertiary),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            '友善发言，理性讨论',
                            style: textTheme.labelSmall
                                ?.copyWith(color: tokens.textTertiary),
                          ),
                        ),
                        _SendButton(
                          sending: _sending,
                          onTap: _send,
                        ),
                      ],
                    ),
                  ),
                  //表情 / 图片面板
                  if (showCustomKeyBoard)
                    Consumer<ImageUploadProviderModel>(
                      builder: (
                        BuildContext context,
                        ImageUploadProviderModel value,
                        Widget? child,
                      ) {
                        if (emojiInputActive) {
                          return child!;
                        }
                        return SizedBox(
                          height: _keyboardHeight,
                          child: ImagePanel(
                            uploaded: value.pictures,
                            tasks: value.tasks,
                            onRetry: _uploadTask,
                            onRemove: _removeImage,
                            onAddImage: () async {
                              setState(() => imageInputActive = false);
                              final selection = await Navigator.pushNamed<
                                  ImagePickerSelection>(
                                context,
                                PageRouter.imagePicker,
                              );
                              if (!mounted) return;
                              if (selection != null) {
                                setState(() => imageInputActive = true);
                                if (widget.draft != null) {
                                  await widget.draft!.enqueueAndUpload(
                                    selection.assets,
                                    saveOrigin: selection.saveOrigin,
                                    watermark: selection.watermark,
                                  );
                                } else {
                                  final tasks = [
                                    for (final asset in selection.assets)
                                      imagesUpload.enqueue(
                                        asset,
                                        selection.saveOrigin,
                                        watermark: selection.watermark,
                                      ),
                                  ];
                                  for (final task in tasks) {
                                    if (!mounted) return;
                                    await _uploadTask(task);
                                  }
                                }
                              }
                            },
                          ),
                        );
                      },
                      child: EmojiPanel(
                        controller: controller,
                        height: _keyboardHeight,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ToolButton extends StatelessWidget {
  const _ToolButton({
    required this.icon,
    required this.onTap,
    this.active = false,
  });

  final IconData icon;
  final VoidCallback onTap;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final TiebananaTokens tokens = TiebananaTokens.of(context);
    return Material(
      color: active ? tokens.primaryContainer : Colors.transparent,
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: SizedBox(
          width: 34,
          height: 34,
          child: Icon(
            icon,
            size: 20,
            color: active ? tokens.onPrimaryContainer : tokens.textSecondary,
          ),
        ),
      ),
    );
  }
}

class _SendButton extends StatelessWidget {
  const _SendButton({required this.onTap, this.sending = false});

  final VoidCallback onTap;
  final bool sending;

  @override
  Widget build(BuildContext context) {
    final TiebananaTokens tokens = TiebananaTokens.of(context);
    return Material(
      color: sending
          ? tokens.accentFill.withValues(alpha: 0.6)
          : tokens.accentFill,
      borderRadius: TiebananaMetrics.brPill,
      child: InkWell(
        borderRadius: TiebananaMetrics.brPill,
        onTap: sending ? null : onTap,
        child: SizedBox(
          height: 42,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 26),
            child: Center(
              child: Text(
                sending ? '发送中' : '发送',
                style: Theme.of(context).textTheme.labelLarge?.copyWith(
                      color: tokens.accentOn,
                      fontWeight: FontWeight.w700,
                    ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 回复输入区内的缩略图预览条：显示已上传/上传中/失败图片，支持重试与移除。
class ReplyAttachmentStrip extends StatelessWidget {
  const ReplyAttachmentStrip({
    super.key,
    required this.uploads,
    required this.onRetry,
    required this.onRemove,
    this.onTapItem,
    this.tileSize = 50,
  });

  final ImageUploadProviderModel uploads;
  final ValueChanged<ImageUploadTask> onRetry;
  final ValueChanged<ImageUploadTask> onRemove;
  final VoidCallback? onTapItem;
  final double tileSize;

  @override
  Widget build(BuildContext context) {
    final List<ImageUploadTask> tasks = uploads.tasks;
    if (tasks.isEmpty) return const SizedBox.shrink();
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: <Widget>[
          for (int i = 0; i < tasks.length; i++) ...<Widget>[
            if (i > 0) const SizedBox(width: 8),
            _AttachmentTile(
              key: ValueKey<String>('reply-thumb-${tasks[i].asset.id}'),
              uploads: uploads,
              task: tasks[i],
              size: tileSize,
              onRetry: () => onRetry(tasks[i]),
              onRemove: () => onRemove(tasks[i]),
              onTap: onTapItem,
            ),
          ],
        ],
      ),
    );
  }
}

class _AttachmentTile extends StatefulWidget {
  const _AttachmentTile({
    super.key,
    required this.uploads,
    required this.task,
    required this.size,
    required this.onRetry,
    required this.onRemove,
    this.onTap,
  });

  final ImageUploadProviderModel uploads;
  final ImageUploadTask task;
  final double size;
  final VoidCallback onRetry;
  final VoidCallback onRemove;
  final VoidCallback? onTap;

  @override
  State<_AttachmentTile> createState() => _AttachmentTileState();
}

class _AttachmentTileState extends State<_AttachmentTile> {
  Future<Uint8List?>? _future;

  @override
  void initState() {
    super.initState();
    _initLoader();
  }

  @override
  void didUpdateWidget(covariant _AttachmentTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.task.asset.id != widget.task.asset.id ||
        oldWidget.uploads != widget.uploads) {
      _initLoader();
    }
  }

  void _initLoader() {
    if (widget.uploads.cachedThumbnail(widget.task.asset.id) == null) {
      _future = widget.uploads.thumbnailFor(widget.task.asset);
    } else {
      _future = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final TiebananaTokens tokens = TiebananaTokens.of(context);
    final ImageUploadTask task = widget.task;
    final Uint8List? cached = widget.uploads.cachedThumbnail(task.asset.id);
    final bool failed = !task.uploading && task.error != null;

    Widget buildThumb() {
      if (cached != null) {
        return Image.memory(
          cached,
          fit: BoxFit.cover,
          gaplessPlayback: true,
        );
      }
      return FutureBuilder<Uint8List?>(
        future: _future,
        builder: (BuildContext context, AsyncSnapshot<Uint8List?> snapshot) {
          final Uint8List? bytes = snapshot.data;
          if (bytes != null && bytes.isNotEmpty) {
            return Image.memory(
              bytes,
              fit: BoxFit.cover,
              gaplessPlayback: true,
            );
          }
          return Center(
            child: Icon(
              Icons.image_outlined,
              size: 20,
              color: tokens.textTertiary,
            ),
          );
        },
      );
    }

    return SizedBox(
      width: widget.size,
      height: widget.size,
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          Container(
            decoration: BoxDecoration(
              color: tokens.fill,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: failed ? tokens.danger : tokens.line,
              ),
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: failed ? widget.onRetry : widget.onTap,
              child: Stack(
                fit: StackFit.expand,
                children: <Widget>[
                  buildThumb(),
                  if (task.uploading)
                    ColoredBox(
                      color: tokens.surface.withValues(alpha: 0.78),
                      child: Center(
                        child: SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: tokens.primary,
                            value:
                                task.total > 0 ? task.sent / task.total : null,
                          ),
                        ),
                      ),
                    )
                  else if (failed)
                    Tooltip(
                      message: '上传失败，点击重试：${task.error}',
                      child: ColoredBox(
                        color: tokens.surface.withValues(alpha: 0.85),
                        child: Center(
                          child: Icon(
                            Icons.refresh_rounded,
                            size: 18,
                            color: tokens.danger,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          if (!task.uploading)
            Positioned(
              top: 2,
              right: 2,
              child: Tooltip(
                message: '移除图片',
                child: Material(
                  color: tokens.surface.withValues(alpha: 0.9),
                  shape: const CircleBorder(),
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: widget.onRemove,
                    child: SizedBox(
                      width: 18,
                      height: 18,
                      child: Icon(
                        Icons.close_rounded,
                        size: 12,
                        color: tokens.textPrimary,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
