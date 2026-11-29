import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:tiebanana/core/diagnostics/app_log.dart';
import 'package:tiebanana/core/diagnostics/diagnostics.dart';
import 'package:tiebanana/features/diagnostics/widgets/diagnostics_dock.dart';
import 'package:tiebanana/features/diagnostics/widgets/diagnostics_log_inspector.dart';
import 'package:tiebanana/features/settings/state/app_settings.dart';
import 'package:tiebanana/shared/layout/app_breakpoints.dart';
import 'package:tiebanana/shared/layout/page_wrap.dart';
import 'package:tiebanana/shared/theme/tiebanana_metrics.dart';
import 'package:tiebanana/shared/theme/tiebanana_seed.dart';
import 'package:tiebanana/shared/theme/tiebanana_theme.dart';
import 'package:tiebanana/shared/theme/tiebanana_tokens.dart';
import 'package:tiebanana/shared/widgets/app_toast.dart';
import 'package:tiebanana/shared/widgets/desktop_panel.dart';
import 'package:tiebanana/shared/widgets/desktop_shell.dart';

enum _FeedbackKind { success, neutral, error }

/// 日志与诊断页面（同时服务应用内「存储与诊断」与启动失败应急导出）。
///
/// - 应用内进入且窗口 `>= 720dp`：接入 `DesktopShellFrame(activeTab: 3)` +
///   `PageWrap(1060)` + `DesktopPageHeader`；
/// - 启动失败应急进入（`standalone: true`）或无 `Provider` 上下文：自动使用无依赖的
///   独立应急顶栏（`>= 720dp`）或紧凑 `Scaffold + AppBar`（`< 720dp`），
///   并在缺失 `TiebananaTokens` 时自动补全兜底主题，保证脱离 `Global` 仍可正常工作。
class DiagnosticsPage extends StatefulWidget {
  const DiagnosticsPage({
    super.key,
    this.onExport,
    this.onShare,
    this.onInspect,
    this.onClear,
    this.environment,
    this.sessionId,
    this.standalone = false,
    this.bootError,
  });

  /// 可注入系统操作与数据读取，便于 widget 测试。
  final Future<Uri?> Function()? onExport;
  final Future<void> Function(Rect origin)? onShare;
  final Future<DiagnosticLogOverview> Function()? onInspect;
  final Future<void> Function()? onClear;
  final Map<String, Object?>? environment;
  final String? sessionId;

  /// 是否强制以无壳层应急模式渲染（用于 `BootstrapApp` 启动失败页面）。
  final bool standalone;

  /// 启动失败时的异常摘要，仅在应急模式下展示并支持一键复制。
  final Object? bootError;

  @override
  State<DiagnosticsPage> createState() => _DiagnosticsPageState();
}

class _DiagnosticsPageState extends State<DiagnosticsPage> {
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();

  DiagnosticLogOverview? _overview;
  int _inspectLimit = 200;
  bool _loading = true;
  bool _busy = false;
  String? _message;
  _FeedbackKind _feedbackKind = _FeedbackKind.neutral;

  @override
  void initState() {
    super.initState();
    unawaited(_refresh());
  }

  @override
  void dispose() {
    _searchController.dispose();
    _searchFocusNode.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    if (mounted && !_loading) {
      setState(() => _loading = true);
    }
    try {
      final DiagnosticLogOverview data = await (widget.onInspect != null
          ? widget.onInspect!()
          : AppLog.shared.inspect(maxEntries: _inspectLimit));
      if (!mounted) return;
      setState(() {
        _overview = data;
        _loading = false;
        if (_feedbackKind == _FeedbackKind.error) {
          _message = null;
        }
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _overview = DiagnosticLogOverview(
          available: false,
          recordingEnabled: AppLog.shared.recordingEnabled,
          totalBytes: 0,
          shards: const <DiagnosticLogShard>[],
          entries: const <DiagnosticLogEntry>[],
        );
        _loading = false;
        _message = '日志存储不可用，请检查剩余空间后重启应用。';
        _feedbackKind = _FeedbackKind.error;
      });
    }
  }

  Future<void> _run(Future<void> Function() work) async {
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      await work();
    } catch (error, stack) {
      AppLog.shared.error('log.action_failed', error, stack);
      if (mounted) {
        setState(() {
          _message = '操作失败，请检查存储空间或稍后重试。';
          _feedbackKind = _FeedbackKind.error;
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _export() => _run(() async {
        final Uri? saved =
            await (widget.onExport ?? Diagnostics.shared.saveToExternal)();
        if (!mounted) return;
        setState(() {
          if (saved == null) {
            _message = '已取消导出';
            _feedbackKind = _FeedbackKind.neutral;
          } else {
            _message = '诊断包已保存到所选位置，可在系统文件管理器中查看。';
            _feedbackKind = _FeedbackKind.success;
          }
        });
      });

  void _share(BuildContext buttonContext) {
    final RenderBox box = buttonContext.findRenderObject()! as RenderBox;
    final Rect origin = box.localToGlobal(Offset.zero) & box.size;
    unawaited(_run(() => (widget.onShare ?? Diagnostics.shared.share)(origin)));
  }

  ThemeData _resolvedTheme(BuildContext context) {
    final ThemeData current = Theme.of(context);
    if (current.extension<TiebananaTokens>() != null) {
      return current;
    }
    final bool isDark = current.brightness == Brightness.dark;
    final TiebananaSeed fallbackSeed = seedOf('blue');
    return isDark
        ? TiebananaTheme.dark(fallbackSeed, 15)
        : TiebananaTheme.light(fallbackSeed, 15);
  }

  Future<void> _confirmAndClear(BuildContext scopedContext) async {
    final bool desktop =
        MediaQuery.sizeOf(scopedContext).width >= AppBreakpoints.compactMax;
    final ThemeData capturedTheme = _resolvedTheme(scopedContext);
    final TiebananaTokens tokens = capturedTheme.extension<TiebananaTokens>()!;
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) {
        if (!desktop) {
          return Theme(
            data: capturedTheme,
            child: AlertDialog(
              title: const Text('清空本地日志？'),
              content: const Text('清空后将无法导出此前的问题记录，已分享的诊断包不受影响。'),
              actions: <Widget>[
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext, false),
                  child: const Text('取消'),
                ),
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext, true),
                  child: const Text('清空'),
                ),
              ],
            ),
          );
        }
        return Theme(
          data: capturedTheme,
          child: Dialog(
            backgroundColor: tokens.surface,
            surfaceTintColor: Colors.transparent,
            elevation: 16,
            insetPadding: const EdgeInsets.all(24),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
              side: BorderSide(color: tokens.line),
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 400),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Text(
                      '清空本地日志？',
                      style: capturedTheme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: tokens.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      '清空后将无法导出此前的问题记录，已分享的诊断包不受影响。',
                      style: capturedTheme.textTheme.bodySmall?.copyWith(
                        color: tokens.textSecondary,
                        height: 1.55,
                      ),
                    ),
                    const SizedBox(height: 18),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: <Widget>[
                        TextButton(
                          onPressed: () => Navigator.pop(dialogContext, false),
                          child: const Text('取消'),
                        ),
                        const SizedBox(width: 8),
                        FilledButton(
                          onPressed: () => Navigator.pop(dialogContext, true),
                          style: FilledButton.styleFrom(
                            backgroundColor: tokens.danger,
                            foregroundColor: Colors.white,
                          ),
                          child: const Text('清空'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );

    if (confirmed == true && mounted) {
      await _run(() async {
        await (widget.onClear ?? AppLog.shared.clear)();
        await _refresh();
        if (mounted && (_overview?.available ?? false)) {
          setState(() {
            _message = '已清空本地诊断日志';
            _feedbackKind = _FeedbackKind.success;
          });
        }
      });
    }
  }

  Future<void> _copyText(
    BuildContext context,
    String text,
    String feedbackMessage,
  ) async {
    try {
      await Clipboard.setData(ClipboardData(text: text));
      if (!context.mounted) return;
      _notify(context, feedbackMessage);
    } catch (_) {
      if (!context.mounted) return;
      _notify(context, '复制失败');
    }
  }

  void _notify(BuildContext context, String msg) {
    if (Fluttertoast.messengerKey.currentState != null) {
      unawaited(Fluttertoast.showToast(msg: msg));
      return;
    }
    final ScaffoldMessengerState? messenger =
        ScaffoldMessenger.maybeOf(context);
    if (messenger != null) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(msg)));
    }
  }

  bool _hasShellContext(BuildContext context) {
    if (widget.standalone) return false;
    try {
      Provider.of<APPSettingProvider>(context, listen: false);
      return true;
    } catch (_) {
      return false;
    }
  }

  Map<String, Object?> get _resolvedEnvironment =>
      widget.environment ?? Diagnostics.shared.environment;

  @override
  Widget build(BuildContext context) {
    final bool hasTokens =
        Theme.of(context).extension<TiebananaTokens>() != null;
    if (hasTokens) {
      return _buildScoped(context);
    }
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    final TiebananaSeed fallbackSeed = seedOf('blue');
    final ThemeData fallbackTheme = isDark
        ? TiebananaTheme.dark(fallbackSeed, 15)
        : TiebananaTheme.light(fallbackSeed, 15);
    return Theme(
      data: fallbackTheme,
      child: Builder(builder: _buildScoped),
    );
  }

  Widget _buildScoped(BuildContext context) {
    final double width = MediaQuery.sizeOf(context).width;
    final bool isDesktop = AppBreakpoints.isDesktopWidth(width);
    final bool useShell = isDesktop && _hasShellContext(context);

    final Widget workspace = _buildWorkspace(
      context,
      width: width,
      standaloneDesktop: isDesktop && !useShell,
    );

    final Map<ShortcutActivator, VoidCallback> pageShortcuts =
        <ShortcutActivator, VoidCallback>{
      const SingleActivator(LogicalKeyboardKey.keyF, control: true): () {
        if (_searchFocusNode.canRequestFocus) {
          _searchFocusNode.requestFocus();
        }
      },
      const SingleActivator(LogicalKeyboardKey.keyE, control: true): () {
        if (!_busy) unawaited(_export());
      },
      const SingleActivator(LogicalKeyboardKey.escape): () {
        if (_searchController.text.isNotEmpty) {
          setState(() => _searchController.clear());
        }
      },
      if (!useShell) ...<ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.f5): () =>
            unawaited(_refresh()),
        const SingleActivator(LogicalKeyboardKey.keyR, control: true): () =>
            unawaited(_refresh()),
        const SingleActivator(LogicalKeyboardKey.arrowLeft, alt: true): () =>
            Navigator.of(context).maybePop(),
        const SingleActivator(LogicalKeyboardKey.bracketLeft, control: true):
            () => Navigator.of(context).maybePop(),
      },
    };

    if (useShell) {
      return DesktopShellFrame(
        activeTab: 3,
        title: '日志与诊断',
        subtitle: '存储与诊断',
        onRefresh: _refresh,
        child: CallbackShortcuts(
          bindings: pageShortcuts,
          child: workspace,
        ),
      );
    }

    final TiebananaTokens tokens = TiebananaTokens.of(context);
    if (isDesktop) {
      return CallbackShortcuts(
        bindings: pageShortcuts,
        child: FocusScope(
          autofocus: true,
          child: Scaffold(
            backgroundColor: tokens.bg,
            body: Column(
              children: <Widget>[
                _StandaloneEmergencyTopBar(
                  isBootMode: widget.bootError != null,
                  loading: _loading,
                  onRefresh: () => unawaited(_refresh()),
                ),
                Expanded(child: workspace),
              ],
            ),
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: tokens.bg,
      appBar: AppBar(
        backgroundColor: tokens.bg,
        foregroundColor: tokens.textPrimary,
        surfaceTintColor: Colors.transparent,
        title: const Text('日志与诊断'),
        actions: <Widget>[
          IconButton(
            tooltip: '刷新读取',
            onPressed: _loading ? null : () => unawaited(_refresh()),
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: workspace,
    );
  }

  Widget _buildWorkspace(
    BuildContext context, {
    required double width,
    required bool standaloneDesktop,
  }) {
    final TiebananaTokens tokens = TiebananaTokens.of(context);
    final bool twoCol = AppBreakpoints.isTwoColumnWidth(width);
    final bool isDesktop = AppBreakpoints.isDesktopWidth(width);
    final double dockWidth = width >= 1100 ? 316 : 284;

    final String platform =
        _resolvedEnvironment['platform']?.toString().trim().isNotEmpty == true
            ? _resolvedEnvironment['platform'].toString()
            : defaultTargetPlatform.name;
    final String? version = _resolvedEnvironment['version']?.toString();
    final String? build = _resolvedEnvironment['build']?.toString();
    final String envSummary = <String>[
      'Tiebanana ${version ?? 'unknown'}${build != null && build.isNotEmpty ? '+$build' : ''}',
      'platform=$platform',
      if (_resolvedEnvironment['osVersion']?.toString().isNotEmpty == true)
        'os=${_resolvedEnvironment['osVersion']}',
      if (_resolvedEnvironment['model']?.toString().isNotEmpty == true)
        'model=${_resolvedEnvironment['model']}',
    ].join(' | ');

    final Widget dock = DiagnosticsDock(
      layout: twoCol
          ? DiagnosticsDockLayout.vertical
          : (isDesktop
              ? DiagnosticsDockLayout.mediumGrid
              : DiagnosticsDockLayout.compact),
      overview: _overview,
      loading: _loading,
      maxTotalBytes: AppLog.shared.maxTotalBytes,
      retentionDays: AppLog.shared.retention.inDays,
      environment: _resolvedEnvironment,
      onCopySummary: () => _copyText(context, envSummary, '已复制环境信息'),
    );

    final Widget inspector = DiagnosticsLogInspector(
      overview: _overview,
      loading: _loading,
      searchController: _searchController,
      searchFocusNode: _searchFocusNode,
      onRetryLoad: () => unawaited(_refresh()),
      onCopyText: (String text, String msg) => _copyText(context, text, msg),
      onLoadMoreHistory: widget.onInspect == null
          ? () {
              setState(() => _inspectLimit += 200);
              unawaited(_refresh());
            }
          : null,
    );

    return SingleChildScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      child: PageWrap(
        maxWidth: AppBreakpoints.pageMaxWidth,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            if (isDesktop)
              DesktopPageHeader(
                title: '日志与诊断',
                subtitle: '查看本地脱敏异常记录，导出或分享 ZIP 诊断包以协助定位问题',
                tools: <Widget>[
                  _RecordingStatusPill(
                    overview: _overview,
                    loading: _loading,
                  ),
                  OutlinedButton.icon(
                    onPressed: _loading ? null : () => unawaited(_refresh()),
                    icon: const Icon(Icons.refresh_rounded, size: 15),
                    label: const Text('刷新读取'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: tokens.textSecondary,
                      side: BorderSide(color: tokens.line),
                      minimumSize: const Size(0, 30),
                      padding: const EdgeInsets.symmetric(horizontal: 11),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                      textStyle: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            if (widget.bootError != null) ...<Widget>[
              _BootErrorBanner(
                errorText: '${widget.bootError}',
                onCopy: () => _copyText(
                  context,
                  '${widget.bootError}',
                  '已复制启动报错文本',
                ),
              ),
              const SizedBox(height: 14),
            ],
            _DiagnosticsHeroCard(
              overview: _overview,
              loading: _loading,
              busy: _busy,
              message: _message,
              feedbackKind: _feedbackKind,
              compactActions: !isDesktop,
              onExport: _export,
              onShare: _share,
              onClear: () => _confirmAndClear(context),
              onDismissMessage: () => setState(() => _message = null),
            ),
            SizedBox(height: standaloneDesktop ? 16 : 14),
            if (twoCol)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  SizedBox(width: dockWidth, child: dock),
                  const SizedBox(width: 16),
                  Expanded(child: inspector),
                ],
              )
            else ...<Widget>[
              dock,
              const SizedBox(height: 14),
              inspector,
            ],
          ],
        ),
      ),
    );
  }
}

class _StandaloneEmergencyTopBar extends StatelessWidget {
  const _StandaloneEmergencyTopBar({
    required this.isBootMode,
    required this.loading,
    required this.onRefresh,
  });

  final bool isBootMode;
  final bool loading;
  final VoidCallback onRefresh;

  @override
  Widget build(BuildContext context) {
    final TiebananaTokens tokens = TiebananaTokens.of(context);
    final bool canPop = Navigator.of(context).canPop();
    return Container(
      height: AppBreakpoints.topBarHeight,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(
        color: tokens.bar,
        border: Border(bottom: BorderSide(color: tokens.line)),
      ),
      child: Row(
        children: <Widget>[
          IconButton(
            tooltip: '返回 (Alt + ←)',
            onPressed: canPop ? () => Navigator.of(context).maybePop() : null,
            icon: Icon(
              Icons.arrow_back_rounded,
              size: 19,
              color: canPop
                  ? tokens.textSecondary
                  : tokens.textTertiary.withValues(alpha: 0.45),
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  '日志与诊断',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        color: tokens.textPrimary,
                      ),
                ),
                Text(
                  isBootMode ? '启动应急模式 · 离线导出诊断包' : '离线诊断',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        fontSize: 10.5,
                        color: tokens.textTertiary,
                      ),
                ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: tokens.primaryContainer,
              borderRadius: TiebananaMetrics.brPill,
            ),
            child: Text(
              isBootMode ? '启动应急模式' : '独立诊断模式',
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: tokens.onPrimaryContainer,
                  ),
            ),
          ),
          const SizedBox(width: 8),
          IconButton(
            tooltip: '刷新快照 (F5)',
            onPressed: loading ? null : onRefresh,
            icon: Icon(
              Icons.refresh_rounded,
              size: 18,
              color: tokens.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}

class _RecordingStatusPill extends StatelessWidget {
  const _RecordingStatusPill({
    required this.overview,
    required this.loading,
  });

  final DiagnosticLogOverview? overview;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final TiebananaTokens tokens = TiebananaTokens.of(context);
    if (loading && overview == null) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: tokens.fill,
          borderRadius: TiebananaMetrics.brPill,
        ),
        child: Text(
          '读取状态中…',
          style: Theme.of(context).textTheme.labelSmall?.copyWith(
                fontWeight: FontWeight.w700,
                color: tokens.textSecondary,
              ),
        ),
      );
    }

    final bool available = overview?.available ?? false;
    final bool recording = overview?.recordingEnabled ?? !kDebugMode;
    const Color okColor = Color(0xFF1B7F4B);
    const Color warnColor = Color(0xFFB45309);
    final Color fg =
        !available ? tokens.danger : (recording ? okColor : warnColor);
    final String label =
        !available ? '日志存储不可用' : (recording ? '已启用异常记录' : 'Debug 模式未记录');

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: fg.withValues(alpha: 0.13),
        borderRadius: TiebananaMetrics.brPill,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(color: fg, shape: BoxShape.circle),
          ),
          const SizedBox(width: 6),
          Text(
            label,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: fg,
                ),
          ),
        ],
      ),
    );
  }
}

class _BootErrorBanner extends StatelessWidget {
  const _BootErrorBanner({
    required this.errorText,
    required this.onCopy,
  });

  final String errorText;
  final VoidCallback onCopy;

  @override
  Widget build(BuildContext context) {
    final TiebananaTokens tokens = TiebananaTokens.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      decoration: BoxDecoration(
        color: tokens.danger.withValues(alpha: 0.10),
        borderRadius: TiebananaMetrics.brMd,
        border: Border.all(color: tokens.danger.withValues(alpha: 0.34)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: <Widget>[
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: tokens.danger.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(10),
            ),
            alignment: Alignment.center,
            child: Icon(
              Icons.warning_amber_rounded,
              size: 18,
              color: tokens.danger,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  '应用初始化失败，已进入无依赖诊断应急模式',
                  style: Theme.of(context).textTheme.labelLarge?.copyWith(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: tokens.danger,
                      ),
                ),
                const SizedBox(height: 2),
                SelectableText(
                  errorText,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        fontFamily: 'monospace',
                        fontSize: 11.5,
                        color: tokens.textPrimary,
                      ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          OutlinedButton.icon(
            onPressed: onCopy,
            icon: const Icon(Icons.copy_rounded, size: 13),
            label: const Text('复制报错'),
            style: OutlinedButton.styleFrom(
              foregroundColor: tokens.textSecondary,
              side: BorderSide(color: tokens.line),
              minimumSize: const Size(0, 28),
              padding: const EdgeInsets.symmetric(horizontal: 10),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
              textStyle: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DiagnosticsHeroCard extends StatelessWidget {
  const _DiagnosticsHeroCard({
    required this.overview,
    required this.loading,
    required this.busy,
    required this.message,
    required this.feedbackKind,
    required this.compactActions,
    required this.onExport,
    required this.onShare,
    required this.onClear,
    required this.onDismissMessage,
  });

  final DiagnosticLogOverview? overview;
  final bool loading;
  final bool busy;
  final String? message;
  final _FeedbackKind feedbackKind;
  final bool compactActions;
  final VoidCallback onExport;
  final void Function(BuildContext buttonContext) onShare;
  final VoidCallback onClear;
  final VoidCallback onDismissMessage;

  @override
  Widget build(BuildContext context) {
    final TiebananaTokens tokens = TiebananaTokens.of(context);
    final TextTheme textTheme = Theme.of(context).textTheme;
    final DiagnosticLogOverview? data = overview;
    final bool available = data?.available ?? false;
    final int count = data?.totalEntryCount ?? 0;
    final int bytes = data?.totalBytes ?? 0;

    final String title;
    final List<Widget> badges = <Widget>[];
    if (loading && data == null) {
      title = '正在读取日志大小…';
    } else if (!available) {
      title = '日志存储不可用';
      badges.add(_HeroBadge(
        label: '读写受限',
        background: tokens.danger.withValues(alpha: 0.13),
        foreground: tokens.danger,
      ));
    } else if (count > 0) {
      title = '本地诊断日志 · ${formatDiagnosticsBytes(bytes)}';
      badges.add(_HeroBadge(
        label: '$count 条记录',
        background: tokens.primaryContainer,
        foreground: tokens.onPrimaryContainer,
      ));
    } else {
      title = '暂无本地异常记录 · ${formatDiagnosticsBytes(bytes)}';
      const Color okColor = Color(0xFF1B7F4B);
      badges.add(_HeroBadge(
        label: '运行平稳',
        background: okColor.withValues(alpha: 0.13),
        foreground: okColor,
      ));
    }

    final Widget iconBox = Container(
      width: 48,
      height: 48,
      decoration: BoxDecoration(
        color: (!loading && data != null && !available)
            ? tokens.danger.withValues(alpha: 0.14)
            : tokens.primaryContainer,
        borderRadius: BorderRadius.circular(14),
      ),
      alignment: Alignment.center,
      child: Icon(
        (!loading && data != null && !available)
            ? Icons.warning_amber_rounded
            : Icons.bug_report_outlined,
        size: 23,
        color: (!loading && data != null && !available)
            ? tokens.danger
            : tokens.onPrimaryContainer,
      ),
    );

    final Widget infoCol = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Wrap(
          spacing: 8,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: <Widget>[
            Text(
              title,
              style: textTheme.titleMedium?.copyWith(
                fontSize: 16,
                fontWeight: FontWeight.w800,
                color: tokens.textPrimary,
                fontFeatures: const <FontFeature>[
                  FontFeature.tabularFigures(),
                ],
              ),
            ),
            ...badges,
          ],
        ),
        const SizedBox(height: 4),
        Text(
          '点击「导出诊断包」选择保存位置保存 ZIP，或点击「分享诊断包」通过系统分享面板发送。诊断包仅包含脱敏的异常记录，不包含凭证等敏感数据。',
          style: textTheme.bodySmall?.copyWith(
            fontSize: 12,
            height: 1.55,
            color: tokens.textSecondary,
          ),
        ),
      ],
    );

    final Widget actions = Wrap(
      spacing: 8,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: <Widget>[
        FilledButton.icon(
          onPressed: busy ? null : onExport,
          icon: busy
              ? SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: tokens.accentOn,
                  ),
                )
              : const Icon(Icons.save_alt, size: 16),
          label: Text(busy ? '正在打包…' : '导出诊断包'),
          style: FilledButton.styleFrom(
            backgroundColor: tokens.primary,
            foregroundColor: tokens.accentOn,
            minimumSize: const Size(0, 36),
            padding: const EdgeInsets.symmetric(horizontal: 14),
            shape: RoundedRectangleBorder(
              borderRadius: TiebananaMetrics.brCtl,
            ),
            textStyle: const TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        Builder(
          builder: (BuildContext buttonContext) => FilledButton.tonalIcon(
            onPressed: busy ? null : () => onShare(buttonContext),
            icon: const Icon(Icons.ios_share, size: 15),
            label: const Text('分享诊断包'),
            style: FilledButton.styleFrom(
              backgroundColor: tokens.primaryContainer,
              foregroundColor: tokens.onPrimaryContainer,
              minimumSize: const Size(0, 36),
              padding: const EdgeInsets.symmetric(horizontal: 14),
              shape: RoundedRectangleBorder(
                borderRadius: TiebananaMetrics.brCtl,
              ),
              textStyle: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
        OutlinedButton.icon(
          onPressed: busy ? null : onClear,
          icon: const Icon(Icons.delete_outline_rounded, size: 16),
          label: const Text('清空日志'),
          style: OutlinedButton.styleFrom(
            foregroundColor: tokens.danger,
            side: BorderSide(color: tokens.danger.withValues(alpha: 0.35)),
            minimumSize: const Size(0, 36),
            padding: const EdgeInsets.symmetric(horizontal: 12),
            shape: RoundedRectangleBorder(
              borderRadius: TiebananaMetrics.brCtl,
            ),
            textStyle: const TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    );

    return DesktopPanel(
      borderRadius: TiebananaMetrics.brXl,
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          LayoutBuilder(
            builder: (BuildContext context, BoxConstraints box) {
              if (compactActions || box.maxWidth < 740) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        iconBox,
                        const SizedBox(width: 14),
                        Expanded(child: infoCol),
                      ],
                    ),
                    const SizedBox(height: 14),
                    actions,
                  ],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: <Widget>[
                  iconBox,
                  const SizedBox(width: 16),
                  Expanded(child: infoCol),
                  const SizedBox(width: 16),
                  actions,
                ],
              );
            },
          ),
          if (message != null) ...<Widget>[
            const SizedBox(height: 12),
            _InlineFeedbackBar(
              message: message!,
              kind: feedbackKind,
              onDismiss: onDismissMessage,
            ),
          ],
        ],
      ),
    );
  }
}

class _HeroBadge extends StatelessWidget {
  const _HeroBadge({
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

class _InlineFeedbackBar extends StatelessWidget {
  const _InlineFeedbackBar({
    required this.message,
    required this.kind,
    required this.onDismiss,
  });

  final String message;
  final _FeedbackKind kind;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final TiebananaTokens tokens = TiebananaTokens.of(context);
    const Color okColor = Color(0xFF1B7F4B);
    final Color fg = switch (kind) {
      _FeedbackKind.success => okColor,
      _FeedbackKind.error => tokens.danger,
      _FeedbackKind.neutral => tokens.textSecondary,
    };
    final Color bg = switch (kind) {
      _FeedbackKind.success => okColor.withValues(alpha: 0.11),
      _FeedbackKind.error => tokens.danger.withValues(alpha: 0.10),
      _FeedbackKind.neutral => tokens.fill,
    };
    final IconData icon = switch (kind) {
      _FeedbackKind.success => Icons.check_circle_outline_rounded,
      _FeedbackKind.error => Icons.error_outline_rounded,
      _FeedbackKind.neutral => Icons.info_outline_rounded,
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: <Widget>[
          Icon(icon, size: 16, color: fg),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              message,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: fg,
                  ),
            ),
          ),
          IconButton(
            tooltip: '关闭提示',
            onPressed: onDismiss,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints.tightFor(width: 24, height: 24),
            visualDensity: VisualDensity.compact,
            icon: Icon(Icons.close_rounded, size: 14, color: fg),
          ),
        ],
      ),
    );
  }
}
