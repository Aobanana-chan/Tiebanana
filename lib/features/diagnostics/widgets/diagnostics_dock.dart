import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:tiebanana/core/diagnostics/app_log.dart';
import 'package:tiebanana/shared/theme/tiebanana_metrics.dart';
import 'package:tiebanana/shared/theme/tiebanana_tokens.dart';
import 'package:tiebanana/shared/widgets/desktop_panel.dart';

/// 诊断侧栏布局形态。
enum DiagnosticsDockLayout {
  /// `≥ 900dp` 左侧停靠竖栏。
  vertical,

  /// `720–899dp` 半屏双列横卡 + 满宽隐私卡。
  mediumGrid,

  /// `< 720dp` 移动端单列堆叠。
  compact,
}

/// 格式化日志字节数（与既有逻辑一致保留 KB 单位，大文件自动切 MB）。
String formatDiagnosticsBytes(int bytes) {
  if (bytes >= 1024 * 1024) {
    return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
  }
  return '${(bytes / 1024).toStringAsFixed(1)} KB';
}

/// 格式化本地时间显示（用于日志列表与最近写入行）。
String formatDiagnosticsLocalTime(DateTime? utcTime, {DateTime? now}) {
  if (utcTime == null) return '—';
  final DateTime local = utcTime.toLocal();
  final DateTime current = (now ?? DateTime.now()).toLocal();
  final DateTime today = DateTime(current.year, current.month, current.day);
  final DateTime date = DateTime(local.year, local.month, local.day);
  final String hh = local.hour.toString().padLeft(2, '0');
  final String mm = local.minute.toString().padLeft(2, '0');
  final String ss = local.second.toString().padLeft(2, '0');
  final int dayDiff = today.difference(date).inDays;
  if (dayDiff == 0) return '今天 $hh:$mm:$ss';
  if (dayDiff == 1) return '昨天 $hh:$mm:$ss';
  final String m = local.month.toString().padLeft(2, '0');
  final String d = local.day.toString().padLeft(2, '0');
  if (local.year == current.year) return '$m-$d $hh:$mm:$ss';
  return '${local.year}-$m-$d $hh:$mm';
}

/// 左侧停靠信息区：存储概览、设备与环境、隐私保护说明。
class DiagnosticsDock extends StatelessWidget {
  const DiagnosticsDock({
    super.key,
    required this.layout,
    required this.overview,
    required this.loading,
    required this.maxTotalBytes,
    required this.retentionDays,
    required this.environment,
    required this.onCopySummary,
  });

  final DiagnosticsDockLayout layout;
  final DiagnosticLogOverview? overview;
  final bool loading;
  final int maxTotalBytes;
  final int retentionDays;
  final Map<String, Object?> environment;
  final VoidCallback onCopySummary;

  @override
  Widget build(BuildContext context) {
    final Widget storageCard = _StorageCard(
      overview: overview,
      loading: loading,
      maxTotalBytes: maxTotalBytes,
      retentionDays: retentionDays,
    );
    final Widget envCard = _EnvironmentCard(
      environment: environment,
      onCopySummary: onCopySummary,
    );
    const Widget privacyCard = _PrivacyCard();

    if (layout == DiagnosticsDockLayout.mediumGrid) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Expanded(child: storageCard),
                const SizedBox(width: 12),
                Expanded(child: envCard),
              ],
            ),
          ),
          const SizedBox(height: 12),
          privacyCard,
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        storageCard,
        const SizedBox(height: 12),
        envCard,
        const SizedBox(height: 12),
        privacyCard,
      ],
    );
  }
}

class _StorageCard extends StatelessWidget {
  const _StorageCard({
    required this.overview,
    required this.loading,
    required this.maxTotalBytes,
    required this.retentionDays,
  });

  final DiagnosticLogOverview? overview;
  final bool loading;
  final int maxTotalBytes;
  final int retentionDays;

  @override
  Widget build(BuildContext context) {
    final TiebananaTokens tokens = TiebananaTokens.of(context);
    final TextTheme textTheme = Theme.of(context).textTheme;
    final DiagnosticLogOverview? data = overview;
    final bool available = data?.available ?? false;
    final int totalBytes = data?.totalBytes ?? 0;
    final double ratio = (!available || totalBytes <= 0 || maxTotalBytes <= 0)
        ? 0.0
        : (totalBytes / maxTotalBytes).clamp(0.02, 1.0);
    final int maxMb = (maxTotalBytes / (1024 * 1024)).round();
    final bool recording = data?.recordingEnabled ?? !kDebugMode;

    return DesktopPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          _DockCardHeader(
            title: '日志存储',
            trailing: _SoftPill(
              label: available ? '保留 $retentionDays 天' : '存储受限',
              background: tokens.fill,
              foreground: tokens.textSecondary,
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(15, 12, 15, 2),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: <Widget>[
                    Text(
                      loading && data == null
                          ? '读取中…'
                          : (available
                              ? formatDiagnosticsBytes(totalBytes)
                              : '—'),
                      style: textTheme.titleSmall?.copyWith(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                        color: tokens.textPrimary,
                        fontFeatures: const <FontFeature>[
                          FontFeature.tabularFigures(),
                        ],
                      ),
                    ),
                    Text(
                      '上限 $maxMb MB',
                      style: textTheme.labelSmall?.copyWith(
                        color: tokens.textTertiary,
                        fontFeatures: const <FontFeature>[
                          FontFeature.tabularFigures(),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                ClipRRect(
                  borderRadius: TiebananaMetrics.brPill,
                  child: LinearProgressIndicator(
                    value: ratio,
                    minHeight: 7,
                    backgroundColor: tokens.fill,
                    color: tokens.primary,
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(15, 11, 15, 13),
            child: Column(
              children: <Widget>[
                _KvRow(
                  label: '记录统计',
                  value: available
                      ? '${data!.errorCount} 错误 · ${data.warningCount} 警告'
                      : '—',
                ),
                const SizedBox(height: 8),
                _KvRow(
                  label: '最近记录',
                  value: available && data!.entries.isNotEmpty
                      ? formatDiagnosticsLocalTime(data.entries.first.time)
                      : '—',
                ),
                const SizedBox(height: 8),
                _KvRow(
                  label: '自动记录',
                  value: recording ? '已开启' : '未开启（调试构建）',
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _EnvironmentCard extends StatelessWidget {
  const _EnvironmentCard({
    required this.environment,
    required this.onCopySummary,
  });

  final Map<String, Object?> environment;
  final VoidCallback onCopySummary;

  @override
  Widget build(BuildContext context) {
    final TiebananaTokens tokens = TiebananaTokens.of(context);
    final String platform =
        environment['platform']?.toString().trim().isNotEmpty == true
            ? environment['platform'].toString()
            : defaultTargetPlatform.name;
    final String? version = environment['version']?.toString();
    final String? build = environment['build']?.toString();
    final String versionText = (version != null && version.isNotEmpty)
        ? (build != null && build.isNotEmpty
            ? '$version (Build $build)'
            : version)
        : '—';
    final String? osVersion = environment['osVersion']?.toString();
    final String? model = environment['model']?.toString();
    final String? abis = environment['abis']?.toString();

    return DesktopPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          _DockCardHeader(
            title: '设备与环境',
            trailing: OutlinedButton.icon(
              onPressed: onCopySummary,
              icon: const Icon(Icons.copy_rounded, size: 13),
              label: const Text('复制'),
              style: OutlinedButton.styleFrom(
                foregroundColor: tokens.textSecondary,
                side: BorderSide(color: tokens.line),
                minimumSize: const Size(0, 26),
                padding: const EdgeInsets.symmetric(horizontal: 9),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
                textStyle: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(15, 11, 15, 13),
            child: Column(
              children: <Widget>[
                _KvRow(label: '应用版本', value: versionText),
                const SizedBox(height: 8),
                _KvRow(label: '运行平台', value: platform),
                if (osVersion != null && osVersion.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 8),
                  _KvRow(label: '系统版本', value: osVersion),
                ],
                if (model != null && model.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 8),
                  _KvRow(label: '设备型号', value: model),
                ],
                if (abis != null && abis.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 8),
                  _KvRow(label: '支持架构', value: abis, monospace: true),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PrivacyCard extends StatelessWidget {
  const _PrivacyCard();

  @override
  Widget build(BuildContext context) {
    final TiebananaTokens tokens = TiebananaTokens.of(context);
    return DesktopPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          _DockCardHeader(
            title: '隐私保护',
            trailing: _SoftPill(
              label: '已脱敏',
              background: tokens.primaryContainer,
              foreground: tokens.onPrimaryContainer,
            ),
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(15, 11, 15, 13),
            child: Column(
              children: <Widget>[
                _PrivacyLine(
                  text: '仅记录异常与排查所需的基本上下文，不记录日常浏览内容。',
                ),
                SizedBox(height: 8),
                _PrivacyLine(
                  text: '登录凭证、Cookie 与账号信息会自动脱敏处理。',
                ),
                SizedBox(height: 8),
                _PrivacyLine(
                  text: '不包含私信正文或本地数据库文件。',
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PrivacyLine extends StatelessWidget {
  const _PrivacyLine({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final TiebananaTokens tokens = TiebananaTokens.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Icon(
            Icons.verified_user_outlined,
            size: 14,
            color: tokens.primary,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            text,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  fontSize: 11.5,
                  height: 1.5,
                  color: tokens.textSecondary,
                ),
          ),
        ),
      ],
    );
  }
}

class _DockCardHeader extends StatelessWidget {
  const _DockCardHeader({required this.title, this.trailing});

  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final TiebananaTokens tokens = TiebananaTokens.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(15, 12, 15, 10),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: tokens.line)),
      ),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: tokens.textPrimary,
                  ),
            ),
          ),
          if (trailing != null) ...<Widget>[
            const SizedBox(width: 8),
            trailing!,
          ],
        ],
      ),
    );
  }
}

class _SoftPill extends StatelessWidget {
  const _SoftPill({
    required this.label,
    required this.background,
    required this.foreground,
  });

  final String label;
  final Color background;
  final Color foreground;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
      decoration: BoxDecoration(
        color: background,
        borderRadius: TiebananaMetrics.brPill,
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: foreground,
            ),
      ),
    );
  }
}

class _KvRow extends StatelessWidget {
  const _KvRow({
    required this.label,
    required this.value,
    this.monospace = false,
  });

  final String label;
  final String value;
  final bool monospace;

  @override
  Widget build(BuildContext context) {
    final TiebananaTokens tokens = TiebananaTokens.of(context);
    final TextTheme textTheme = Theme.of(context).textTheme;
    return Row(
      children: <Widget>[
        Text(
          label,
          style: textTheme.bodySmall?.copyWith(
            fontSize: 12,
            color: tokens.textTertiary,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.right,
            style: textTheme.bodySmall?.copyWith(
              fontSize: monospace ? 11.5 : 12,
              fontFamily: monospace ? 'monospace' : null,
              fontWeight: FontWeight.w600,
              color: tokens.textPrimary,
              fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
            ),
          ),
        ),
      ],
    );
  }
}
