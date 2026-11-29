import 'package:flutter/material.dart';
import 'package:tieba_contract/tieba_contract.dart';
import 'package:tiebanana/shared/theme/tiebanana_tokens.dart';

/// 渲染举报列表 / 进度详情中的 `complaint_content` 摘要片段。
///
/// 遵循 `docs/report-record-api.md`：
/// - `0`：文本；
/// - `2`：表情（有合法网络图时内联展示，失败/缺失回退 `[表情]`）；
/// - `3`：图片（渲染为 `[图片]` 提示片段）；
/// - 未知类型：降级渲染非空文本。
class ReportContentSegmentsText extends StatelessWidget {
  const ReportContentSegmentsText({
    super.key,
    required this.segments,
    this.style,
    this.maxLines,
    this.overflow = TextOverflow.clip,
  });

  final List<TiebaReportRecordSegment> segments;
  final TextStyle? style;
  final int? maxLines;
  final TextOverflow overflow;

  @override
  Widget build(BuildContext context) {
    final TiebananaTokens tokens = TiebananaTokens.of(context);
    final TextStyle baseStyle = style ??
        Theme.of(context).textTheme.bodySmall?.copyWith(
              color: tokens.textSecondary,
              height: 1.55,
            ) ??
        TextStyle(fontSize: 13, color: tokens.textSecondary, height: 1.55);

    final double emojiSize = (baseStyle.fontSize ?? 13) * 1.25;
    final List<InlineSpan> spans = <InlineSpan>[];

    for (final TiebaReportRecordSegment seg in segments) {
      switch (seg.type) {
        case TiebaReportSegmentType.text:
          if (seg.text.isNotEmpty) {
            spans.add(TextSpan(text: seg.text));
          }
          break;
        case TiebaReportSegmentType.emoticon:
          final Uri? uri = Uri.tryParse(seg.src);
          final bool validUrl = uri != null &&
              (uri.scheme == 'https' || uri.scheme == 'http') &&
              uri.host.isNotEmpty;
          final String fallback =
              seg.text.trim().isNotEmpty ? seg.text : '[表情]';
          if (validUrl) {
            spans.add(
              WidgetSpan(
                alignment: PlaceholderAlignment.middle,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 1.5),
                  child: Image.network(
                    seg.src,
                    width: emojiSize,
                    height: emojiSize,
                    fit: BoxFit.contain,
                    errorBuilder: (_, __, ___) => Text(
                      fallback,
                      style: baseStyle,
                    ),
                  ),
                ),
              ),
            );
          } else {
            spans.add(TextSpan(text: fallback));
          }
          break;
        case TiebaReportSegmentType.image:
          spans.add(
            TextSpan(
              text: seg.text.isNotEmpty ? seg.text : '[图片]',
              style: baseStyle.copyWith(
                color: tokens.primary,
                fontWeight: FontWeight.w600,
              ),
            ),
          );
          break;
        case TiebaReportSegmentType.unknown:
          if (seg.text.isNotEmpty) {
            spans.add(TextSpan(text: seg.text));
          }
          break;
      }
    }

    return Text.rich(
      TextSpan(style: baseStyle, children: spans),
      maxLines: maxLines,
      overflow: overflow,
    );
  }
}
