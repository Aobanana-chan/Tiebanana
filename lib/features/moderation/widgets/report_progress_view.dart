import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:tieba_contract/tieba_contract.dart';
import 'package:tiebanana/app/global.dart';
import 'package:tiebanana/features/moderation/widgets/report_content_segments.dart';
import 'package:tiebanana/shared/theme/tiebanana_metrics.dart';
import 'package:tiebanana/shared/theme/tiebanana_tokens.dart';
import 'package:tiebanana/shared/widgets/app_toast.dart';
import 'package:tiebanana/shared/widgets/broadcast_image_lightbox.dart';
import 'package:tiebanana/shared/widgets/skeleton.dart';
import 'package:tiebanana/shared/widgets/state_view.dart';

String formatReportRecordShortTime(DateTime? time) {
  if (time == null) return '—';
  final DateTime local = time.toLocal();
  final DateTime now = DateTime.now();
  final String hm = '${local.hour.toString().padLeft(2, '0')}:'
      '${local.minute.toString().padLeft(2, '0')}';
  if (local.year == now.year &&
      local.month == now.month &&
      local.day == now.day) {
    return '今天 $hm';
  }
  final DateTime yesterday = now.subtract(const Duration(days: 1));
  if (local.year == yesterday.year &&
      local.month == yesterday.month &&
      local.day == yesterday.day) {
    return '昨天 $hm';
  }
  if (local.year == now.year) {
    return '${local.month.toString().padLeft(2, '0')}-'
        '${local.day.toString().padLeft(2, '0')} $hm';
  }
  return '${local.year}-'
      '${local.month.toString().padLeft(2, '0')}-'
      '${local.day.toString().padLeft(2, '0')}';
}

String formatReportRecordFullTime(DateTime? time) {
  if (time == null) return '—';
  final DateTime local = time.toLocal();
  return '${local.year}-'
      '${local.month.toString().padLeft(2, '0')}-'
      '${local.day.toString().padLeft(2, '0')} '
      '${local.hour.toString().padLeft(2, '0')}:'
      '${local.minute.toString().padLeft(2, '0')}:'
      '${local.second.toString().padLeft(2, '0')}';
}

/// 举报进度详情面板内容（可嵌入宽屏右栏 `.panel-xl`，或由 [ReportProgressPage] 独立承载）。
class ReportProgressView extends StatefulWidget {
  const ReportProgressView({
    super.key,
    required this.record,
    required this.progress,
    required this.loading,
    required this.error,
    required this.onRetry,
    this.desktop = true,
  });

  final TiebaReportRecord? record;
  final TiebaReportProgress? progress;
  final bool loading;
  final Object? error;
  final VoidCallback onRetry;
  final bool desktop;

  @override
  State<ReportProgressView> createState() => _ReportProgressViewState();
}

class _ReportProgressViewState extends State<ReportProgressView> {
  final Set<int> _openFaqs = <int>{};

  @override
  void didUpdateWidget(covariant ReportProgressView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.record?.complaintId != widget.record?.complaintId) {
      _openFaqs.clear();
    }
  }

  Future<void> _copyComplaintId(String id) async {
    if (id.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: id));
    Fluttertoast.showToast(msg: '已复制举报编号 $id');
  }

  void _openPic(String url, String complaintId) {
    showBroadcastImageLightbox(
      context,
      url: url,
      title: '举报编号 $complaintId · 内容预览图',
      desktop: widget.desktop,
    );
  }

  @override
  Widget build(BuildContext context) {
    final TiebananaTokens tokens = TiebananaTokens.of(context);
    final TiebaReportRecord? record = widget.record;

    if (record == null && widget.progress == null) {
      return const StateView(
        icon: Icons.flag_outlined,
        title: '未选择举报记录',
        body: '在左侧选择一条举报记录后，此处将展示受理进度、举报档案与处理说明。',
      );
    }

    if (widget.loading && widget.progress == null) {
      return Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: const <Widget>[
            SkeletonBox(height: 76, radius: 14),
            SizedBox(height: 16),
            SkeletonBox(height: 112, radius: 14),
            SizedBox(height: 14),
            SkeletonBox(height: 82, radius: 14),
          ],
        ),
      );
    }

    if (widget.error != null && widget.progress == null) {
      return StateView(
        icon: Icons.error_outline_rounded,
        title: '进度详情加载失败',
        body: '${widget.error}',
        primaryLabel: '重试加载详情',
        primaryIcon: Icons.refresh_rounded,
        onPrimary: widget.onRetry,
      );
    }

    final TiebaReportProgress progress = widget.progress!;
    final bool isProcessing =
        progress.stateIconType == TiebaReportProgressIconType.processing;
    final bool isCompleted =
        progress.stateIconType == TiebaReportProgressIconType.completed;

    final Color okColor = tokens.statusOk;
    final Color warnColor = tokens.statusWarn;
    final Color accentColor = isProcessing
        ? warnColor
        : (isCompleted ? okColor : tokens.primary);

    final List<TiebaReportRecordSegment> effectiveSegments =
        progress.content.isNotEmpty
            ? progress.content
            : (record?.content ?? const <TiebaReportRecordSegment>[]);
    final String rawPic = record?.contentPic ?? '';
    final Uri? picUri = Uri.tryParse(rawPic);
    final String contentPic = picUri != null &&
            (picUri.scheme == 'http' || picUri.scheme == 'https') &&
            picUri.host.isNotEmpty
        ? rawPic
        : '';
    final bool showSnippet = progress.objectType.showsContentOnProgress &&
        (effectiveSegments.isNotEmpty || contentPic.isNotEmpty);

    final String effectiveUserName = progress.complaintedUserName.isNotEmpty
        ? progress.complaintedUserName
        : (record?.complaintedUserName ?? '');
    final String effectiveReason = progress.complaintReason.isNotEmpty
        ? progress.complaintReason
        : (record?.complaintReason ?? '');
    final DateTime? effectiveTime =
        progress.complaintTime ?? record?.complaintTime;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        // 顶部状态 Hero + 3 步状态进度条
        Container(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: <Color>[
                accentColor.withValues(alpha: 0.10),
                tokens.surface,
              ],
            ),
            border: Border(bottom: BorderSide(color: tokens.line)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Container(
                    width: 46,
                    height: 46,
                    decoration: BoxDecoration(
                      color: accentColor.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Icon(
                      isProcessing
                          ? Icons.schedule_rounded
                          : (isCompleted
                              ? Icons.check_circle_outline_rounded
                              : Icons.info_outline_rounded),
                      color: accentColor,
                      size: 24,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          progress.stateTitle.isNotEmpty
                              ? progress.stateTitle
                              : (isProcessing ? '正在受理处理中' : '已完成处理'),
                          style:
                              Theme.of(context).textTheme.titleMedium?.copyWith(
                                    fontSize: 17,
                                    fontWeight: FontWeight.w800,
                                    color: tokens.textPrimary,
                                  ),
                        ),
                        if (progress.stateDesc.isNotEmpty) ...<Widget>[
                          const SizedBox(height: 5),
                          Text(
                            progress.stateDesc,
                            style:
                                Theme.of(context).textTheme.bodySmall?.copyWith(
                                      fontSize: 13,
                                      height: 1.6,
                                      color: tokens.textSecondary,
                                    ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              _ProgressStepper(
                isProcessing: isProcessing,
                isCompleted: isCompleted,
                okColor: okColor,
                warnColor: warnColor,
              ),
            ],
          ),
        ),

        // 举报档案 & 内容摘录 & FAQ
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      '举报档案',
                      style: Theme.of(context).textTheme.labelMedium?.copyWith(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                            color: tokens.textSecondary,
                          ),
                    ),
                  ),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: tokens.fill,
                      borderRadius: TiebananaMetrics.brPill,
                    ),
                    child: Text(
                      progress.displayObjectTypeText,
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: tokens.textSecondary,
                          ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 9),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: tokens.bg,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: tokens.line),
                ),
                child: LayoutBuilder(
                  builder: (BuildContext context, BoxConstraints constraints) {
                    final bool twoCol = constraints.maxWidth >= 340;
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        _MetaField(
                          label: '举报编号（complaint_id）',
                          value: progress.complaintId,
                          mono: true,
                          trailing: IconButton(
                            tooltip: '复制举报编号',
                            visualDensity: VisualDensity.compact,
                            constraints: const BoxConstraints.tightFor(
                                width: 28, height: 28),
                            padding: EdgeInsets.zero,
                            onPressed: () =>
                                _copyComplaintId(progress.complaintId),
                            icon: Icon(Icons.copy_rounded,
                                size: 15, color: tokens.textTertiary),
                          ),
                        ),
                        const SizedBox(height: 10),
                        if (twoCol)
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Expanded(
                                child: _MetaField(
                                  label: '被举报用户',
                                  value: effectiveUserName.isNotEmpty
                                      ? effectiveUserName
                                      : '—',
                                ),
                              ),
                              const SizedBox(width: 16),
                              Expanded(
                                child: _MetaField(
                                  label: '举报时间',
                                  value: formatReportRecordFullTime(
                                      effectiveTime),
                                  tabular: true,
                                ),
                              ),
                            ],
                          )
                        else ...<Widget>[
                          _MetaField(
                            label: '被举报用户',
                            value: effectiveUserName.isNotEmpty
                                ? effectiveUserName
                                : '—',
                          ),
                          const SizedBox(height: 10),
                          _MetaField(
                            label: '举报时间',
                            value: formatReportRecordFullTime(effectiveTime),
                            tabular: true,
                          ),
                        ],
                        const SizedBox(height: 10),
                        _MetaField(
                          label: '举报原因',
                          value: effectiveReason.isNotEmpty
                              ? effectiveReason
                              : '—',
                        ),
                      ],
                    );
                  },
                ),
              ),
              const SizedBox(height: 16),
              if (showSnippet) ...<Widget>[
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        '被举报内容摘录',
                        style: Theme.of(context).textTheme.labelMedium?.copyWith(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w800,
                              color: tokens.textSecondary,
                            ),
                      ),
                    ),
                    if (record?.isVideoThread == true)
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: tokens.primaryContainer,
                          borderRadius: TiebananaMetrics.brPill,
                        ),
                        child: Text(
                          '视频帖',
                          style:
                              Theme.of(context).textTheme.labelSmall?.copyWith(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w700,
                                    color: tokens.onPrimaryContainer,
                                  ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 9),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: tokens.quoteBackground,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: tokens.line),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      if (effectiveSegments.isNotEmpty)
                        ReportContentSegmentsText(
                          segments: effectiveSegments,
                          style:
                              Theme.of(context).textTheme.bodyMedium?.copyWith(
                                    fontSize: 13.5,
                                    height: 1.65,
                                    color: tokens.textPrimary,
                                  ),
                        ),
                      if (contentPic.isNotEmpty) ...<Widget>[
                        if (effectiveSegments.isNotEmpty)
                          const SizedBox(height: 10),
                        _ProgressPreviewImage(
                          url: contentPic,
                          onTap: () =>
                              _openPic(contentPic, progress.complaintId),
                        ),
                      ],
                    ],
                  ),
                ),
              ] else if (!progress.objectType.showsContentOnProgress) ...<Widget>[
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(
                    color: tokens.bg,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: tokens.line),
                  ),
                  child: Text(
                    '当前举报对象为「${progress.displayObjectTypeText}」——按官方进度页规则，仅为主题贴与回复贴展示内容片段。',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          fontSize: 11.5,
                          color: tokens.textTertiary,
                        ),
                  ),
                ),
              ],
              if (!progress.faq.isEmpty) ...<Widget>[
                const SizedBox(height: 18),
                Text(
                  progress.faq.title.isNotEmpty
                      ? progress.faq.title
                      : '常见问题',
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w800,
                        color: tokens.textSecondary,
                      ),
                ),
                const SizedBox(height: 9),
                Container(
                  decoration: BoxDecoration(
                    color: tokens.surface,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: tokens.line),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    children: <Widget>[
                      for (int i = 0; i < progress.faq.list.length; i++) ...<Widget>[
                        if (i > 0) Divider(height: 1, color: tokens.line),
                        _FaqRow(
                          item: progress.faq.list[i],
                          expanded: _openFaqs.contains(i),
                          onToggle: () {
                            setState(() {
                              if (_openFaqs.contains(i)) {
                                _openFaqs.remove(i);
                              } else {
                                _openFaqs.add(i);
                              }
                            });
                          },
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _ProgressStepper extends StatelessWidget {
  const _ProgressStepper({
    required this.isProcessing,
    required this.isCompleted,
    required this.okColor,
    required this.warnColor,
  });

  final bool isProcessing;
  final bool isCompleted;
  final Color okColor;
  final Color warnColor;

  @override
  Widget build(BuildContext context) {
    final TiebananaTokens tokens = TiebananaTokens.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: tokens.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: tokens.line),
      ),
      child: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints constraints) {
          final bool compact = constraints.maxWidth < 330;
          if (compact) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                _StepItem(
                  label: '提交举报',
                  state: _StepState.done,
                  okColor: okColor,
                  warnColor: warnColor,
                  indexLabel: '1',
                ),
                const SizedBox(height: 6),
                _StepItem(
                  label: '平台受理审核',
                  state: isProcessing ? _StepState.current : _StepState.done,
                  okColor: okColor,
                  warnColor: warnColor,
                  indexLabel: '2',
                ),
                const SizedBox(height: 6),
                _StepItem(
                  label: '处理结果反馈',
                  state: isCompleted ? _StepState.done : _StepState.pending,
                  okColor: okColor,
                  warnColor: warnColor,
                  indexLabel: '3',
                ),
              ],
            );
          }
          return Row(
            children: <Widget>[
              _StepItem(
                label: '提交举报',
                state: _StepState.done,
                okColor: okColor,
                warnColor: warnColor,
                indexLabel: '1',
              ),
              Expanded(
                child: Container(
                  height: 2,
                  margin: const EdgeInsets.symmetric(horizontal: 8),
                  color: okColor.withValues(alpha: 0.5),
                ),
              ),
              _StepItem(
                label: '平台受理审核',
                state: isProcessing ? _StepState.current : _StepState.done,
                okColor: okColor,
                warnColor: warnColor,
                indexLabel: '2',
              ),
              Expanded(
                child: Container(
                  height: 2,
                  margin: const EdgeInsets.symmetric(horizontal: 8),
                  color: isCompleted
                      ? okColor.withValues(alpha: 0.5)
                      : tokens.line,
                ),
              ),
              _StepItem(
                label: '处理结果反馈',
                state: isCompleted ? _StepState.done : _StepState.pending,
                okColor: okColor,
                warnColor: warnColor,
                indexLabel: '3',
              ),
            ],
          );
        },
      ),
    );
  }
}

enum _StepState { done, current, pending }

class _StepItem extends StatelessWidget {
  const _StepItem({
    required this.label,
    required this.state,
    required this.okColor,
    required this.warnColor,
    required this.indexLabel,
  });

  final String label;
  final _StepState state;
  final Color okColor;
  final Color warnColor;
  final String indexLabel;

  @override
  Widget build(BuildContext context) {
    final TiebananaTokens tokens = TiebananaTokens.of(context);
    final Color bg = switch (state) {
      _StepState.done => okColor.withValues(alpha: 0.14),
      _StepState.current => warnColor.withValues(alpha: 0.16),
      _StepState.pending => tokens.fill,
    };
    final Color fg = switch (state) {
      _StepState.done => okColor,
      _StepState.current => warnColor,
      _StepState.pending => tokens.textTertiary,
    };
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Container(
          width: 20,
          height: 20,
          decoration: BoxDecoration(color: bg, shape: BoxShape.circle),
          alignment: Alignment.center,
          child: state == _StepState.done
              ? Icon(Icons.check_rounded, size: 13, color: fg)
              : Text(
                  state == _StepState.current ? '•' : indexLabel,
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                    color: fg,
                  ),
                ),
        ),
        const SizedBox(width: 6),
        Text(
          label,
          style: Theme.of(context).textTheme.labelSmall?.copyWith(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: state == _StepState.pending
                    ? tokens.textTertiary
                    : tokens.textPrimary,
              ),
        ),
      ],
    );
  }
}

class _MetaField extends StatelessWidget {
  const _MetaField({
    required this.label,
    required this.value,
    this.mono = false,
    this.tabular = false,
    this.trailing,
  });

  final String label;
  final String value;
  final bool mono;
  final bool tabular;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final TiebananaTokens tokens = TiebananaTokens.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          label,
          style: Theme.of(context).textTheme.labelSmall?.copyWith(
                fontSize: 11,
                color: tokens.textTertiary,
              ),
        ),
        const SizedBox(height: 3),
        Row(
          children: <Widget>[
            Expanded(
              child: SelectableText(
                value,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      fontSize: mono ? 12 : 13,
                      fontWeight: FontWeight.w600,
                      fontFamily: mono ? 'monospace' : null,
                      color: tokens.textPrimary,
                      fontFeatures: tabular || mono
                          ? const <FontFeature>[FontFeature.tabularFigures()]
                          : null,
                    ),
              ),
            ),
            if (trailing != null) trailing!,
          ],
        ),
      ],
    );
  }
}

class _FaqRow extends StatelessWidget {
  const _FaqRow({
    required this.item,
    required this.expanded,
    required this.onToggle,
  });

  final TiebaReportFaqItem item;
  final bool expanded;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final TiebananaTokens tokens = TiebananaTokens.of(context);
    final bool hasAnswer = item.answer.trim().isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        InkWell(
          onTap: hasAnswer ? onToggle : null,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    item.question,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: tokens.textPrimary,
                        ),
                  ),
                ),
                if (hasAnswer)
                  Icon(
                    expanded
                        ? Icons.keyboard_arrow_down_rounded
                        : Icons.chevron_right_rounded,
                    size: 18,
                    color: expanded ? tokens.primary : tokens.textTertiary,
                  ),
              ],
            ),
          ),
        ),
        if (hasAnswer && expanded)
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
            child: Text(
              item.answer,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    fontSize: 12.5,
                    height: 1.6,
                    color: tokens.textSecondary,
                  ),
            ),
          ),
      ],
    );
  }
}

class _ProgressPreviewImage extends StatelessWidget {
  const _ProgressPreviewImage({
    required this.url,
    required this.onTap,
  });

  final String url;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final TiebananaTokens tokens = TiebananaTokens.of(context);
    return Image.network(
      url,
      fit: BoxFit.cover,
      errorBuilder: (_, __, ___) => const SizedBox.shrink(),
      frameBuilder: (
        BuildContext context,
        Widget child,
        int? frame,
        bool wasSynchronouslyLoaded,
      ) {
        if (frame == null && !wasSynchronouslyLoaded) {
          return const SizedBox.shrink();
        }
        return InkWell(
          borderRadius: TiebananaMetrics.brSm,
          onTap: onTap,
          child: ClipRRect(
            borderRadius: TiebananaMetrics.brSm,
            child: Stack(
              children: <Widget>[
                ConstrainedBox(
                  constraints: const BoxConstraints(
                    maxWidth: 260,
                    maxHeight: 175,
                  ),
                  child: child,
                ),
                Positioned(
                  right: 8,
                  bottom: 8,
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: tokens.imageScrim.withValues(alpha: 0.62),
                      borderRadius: TiebananaMetrics.brPill,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Icon(Icons.zoom_in_rounded,
                            size: 12, color: tokens.onImage),
                        const SizedBox(width: 4),
                        Text(
                          '查看大图',
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w600,
                            color: tokens.onImage,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// 窄屏（`< 720dp`）独立举报进度详情页。
class ReportProgressPage extends StatefulWidget {
  const ReportProgressPage({
    super.key,
    required this.complaintId,
    this.record,
  });

  final String complaintId;
  final TiebaReportRecord? record;

  @override
  State<ReportProgressPage> createState() => _ReportProgressPageState();
}

class _ReportProgressPageState extends State<ReportProgressPage> {
  TiebaReportProgress? _progress;
  bool _loading = true;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final TiebaApi api = Global.tiebaAPI;
      if (api is! TiebaReportRecordApi) {
        throw StateError('当前后端不支持查询举报进度');
      }
      final TiebaReportProgress result = await (api as TiebaReportRecordApi)
          .getReportProgress(widget.complaintId);
      if (!mounted) return;
      setState(() {
        _progress = result;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error;
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final TiebananaTokens tokens = TiebananaTokens.of(context);
    return Scaffold(
      backgroundColor: tokens.bg,
      appBar: AppBar(
        backgroundColor: tokens.bg,
        surfaceTintColor: Colors.transparent,
        foregroundColor: tokens.textPrimary,
        title: const Text('举报进度'),
        actions: <Widget>[
          IconButton(
            tooltip: '刷新',
            onPressed: _load,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(TiebananaMetrics.pageGutter),
        child: Container(
          decoration: BoxDecoration(
            color: tokens.surface,
            borderRadius: TiebananaMetrics.brXl,
            boxShadow: tokens.cardShadow,
          ),
          clipBehavior: Clip.antiAlias,
          child: ReportProgressView(
            record: widget.record,
            progress: _progress,
            loading: _loading,
            error: _error,
            onRetry: _load,
            desktop: false,
          ),
        ),
      ),
    );
  }
}
