import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:tiebanana/core/diagnostics/app_log.dart';
import 'package:tiebanana/features/diagnostics/widgets/diagnostics_dock.dart';
import 'package:tiebanana/shared/theme/tiebanana_metrics.dart';
import 'package:tiebanana/shared/theme/tiebanana_tokens.dart';
import 'package:tiebanana/shared/widgets/desktop_panel.dart';
import 'package:tiebanana/shared/widgets/state_view.dart';

/// 本地脱敏日志分类（按 `AppLog` 真实事件前缀归类）。
enum DiagnosticLogCategory {
  all('全部'),
  parser('协议/解析'),
  network('网络/消息'),
  system('缓存/启动'),
  uncaught('未捕获');

  const DiagnosticLogCategory(this.label);
  final String label;
}

DiagnosticLogCategory classifyDiagnosticEvent(String event) {
  if (event.startsWith('parser.') || event.startsWith('protocol.')) {
    return DiagnosticLogCategory.parser;
  }
  if (event.startsWith('uncaught.')) {
    return DiagnosticLogCategory.uncaught;
  }
  if (event.startsWith('chat.') ||
      event.startsWith('publish.') ||
      event.startsWith('sign.') ||
      event.startsWith('update.') ||
      event.startsWith('notification.') ||
      event.startsWith('messages.') ||
      event.startsWith('forum.')) {
    return DiagnosticLogCategory.network;
  }
  return DiagnosticLogCategory.system;
}

/// 右侧只读脱敏日志检视器。
class DiagnosticsLogInspector extends StatefulWidget {
  const DiagnosticsLogInspector({
    super.key,
    required this.overview,
    required this.loading,
    required this.searchController,
    required this.searchFocusNode,
    required this.onRetryLoad,
    required this.onCopyText,
    this.onLoadMoreHistory,
  });

  final DiagnosticLogOverview? overview;
  final bool loading;
  final TextEditingController searchController;
  final FocusNode searchFocusNode;
  final VoidCallback onRetryLoad;
  final void Function(String text, String feedbackMessage) onCopyText;
  final VoidCallback? onLoadMoreHistory;

  @override
  State<DiagnosticsLogInspector> createState() =>
      _DiagnosticsLogInspectorState();
}

class _DiagnosticsLogInspectorState extends State<DiagnosticsLogInspector> {
  static const int _pageSize = 30;

  DiagnosticLogCategory _category = DiagnosticLogCategory.all;
  String? _selectedShard;
  final Set<String> _expandedKeys = <String>{};
  int _displayLimit = _pageSize;

  String _entryKey(DiagnosticLogEntry entry, int index) =>
      '${entry.shardName}:${entry.time?.microsecondsSinceEpoch ?? 0}:${entry.event}:$index';

  @override
  void didUpdateWidget(covariant DiagnosticsLogInspector oldWidget) {
    super.didUpdateWidget(oldWidget);
    final shards = widget.overview?.shards ?? const <DiagnosticLogShard>[];
    if (_selectedShard != null &&
        shards.every((DiagnosticLogShard s) => s.name != _selectedShard)) {
      _selectedShard = null;
    }
    if ((widget.overview?.entries.isEmpty ?? true) &&
        _expandedKeys.isNotEmpty) {
      _expandedKeys.clear();
    }
  }

  List<DiagnosticLogEntry> _filterEntries(List<DiagnosticLogEntry> entries) {
    final String query = widget.searchController.text.trim().toLowerCase();
    return entries.where((DiagnosticLogEntry item) {
      if (_category != DiagnosticLogCategory.all &&
          classifyDiagnosticEvent(item.event) != _category) {
        return false;
      }
      if (_selectedShard != null && item.shardName != _selectedShard) {
        return false;
      }
      if (query.isEmpty) return true;
      if (item.event.toLowerCase().contains(query)) return true;
      if (item.level.toLowerCase().contains(query)) return true;
      for (final MapEntry<String, Object?> e in item.data.entries) {
        if (e.key.toLowerCase().contains(query) ||
            '${e.value}'.toLowerCase().contains(query)) {
          return true;
        }
      }
      for (final String frame in item.stack) {
        if (frame.toLowerCase().contains(query)) return true;
      }
      return false;
    }).toList(growable: false);
  }

  void _resetFilters() {
    widget.searchController.clear();
    setState(() {
      _category = DiagnosticLogCategory.all;
      _selectedShard = null;
      _displayLimit = _pageSize;
    });
  }

  @override
  Widget build(BuildContext context) {
    final TiebananaTokens tokens = TiebananaTokens.of(context);
    final TextTheme textTheme = Theme.of(context).textTheme;
    final DiagnosticLogOverview? overview = widget.overview;
    final bool available = overview?.available ?? false;
    final List<DiagnosticLogEntry> allEntries =
        overview?.entries ?? const <DiagnosticLogEntry>[];
    final List<DiagnosticLogShard> shards =
        overview?.shards ?? const <DiagnosticLogShard>[];
    final List<DiagnosticLogEntry> filtered =
        available ? _filterEntries(allEntries) : const <DiagnosticLogEntry>[];
    final List<DiagnosticLogEntry> visibleEntries =
        filtered.take(_displayLimit).toList(growable: false);
    final int remainingCount = filtered.length - visibleEntries.length;

    final Map<DiagnosticLogCategory, int> categoryCounts =
        <DiagnosticLogCategory, int>{
      for (final DiagnosticLogCategory cat in DiagnosticLogCategory.values)
        cat: cat == DiagnosticLogCategory.all
            ? allEntries.length
            : allEntries
                .where((DiagnosticLogEntry e) =>
                    classifyDiagnosticEvent(e.event) == cat)
                .length,
    };

    return DesktopPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Container(
            padding: const EdgeInsets.fromLTRB(16, 13, 16, 12),
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: tokens.line)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                LayoutBuilder(
                  builder: (BuildContext context, BoxConstraints box) {
                    final Widget titleAndCount = Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: <Widget>[
                        Text(
                          '脱敏日志检视器',
                          style: textTheme.titleSmall?.copyWith(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w700,
                            color: tokens.textPrimary,
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 9,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: tokens.fill,
                            borderRadius: TiebananaMetrics.brPill,
                          ),
                          child: Text(
                            overview == null && widget.loading
                                ? '读取中…'
                                : (available
                                    ? '显示 ${filtered.length} / ${allEntries.length} 条'
                                    : '不可用'),
                            style: textTheme.labelSmall?.copyWith(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: tokens.textSecondary,
                              fontFeatures: const <FontFeature>[
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ),
                      ],
                    );

                    final bool showShardFilter = available && shards.length > 1;
                    if (!showShardFilter) {
                      return titleAndCount;
                    }

                    final bool compactHeader = box.maxWidth < 480;
                    final Widget shardDropdown = _ShardDropdown(
                      shards: shards,
                      selectedShard: _selectedShard,
                      isExpanded: compactHeader,
                      maxLabelWidth: compactHeader
                          ? null
                          : (box.maxWidth * 0.36).clamp(130.0, 200.0),
                      onChanged: (String? value) => setState(() {
                        _selectedShard = value;
                        _displayLimit = _pageSize;
                      }),
                    );

                    if (compactHeader) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[
                          titleAndCount,
                          const SizedBox(height: 10),
                          shardDropdown,
                        ],
                      );
                    }

                    return Row(
                      children: <Widget>[
                        Expanded(child: titleAndCount),
                        const SizedBox(width: 8),
                        shardDropdown,
                      ],
                    );
                  },
                ),
                if (available && allEntries.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 10),
                  LayoutBuilder(
                    builder: (BuildContext context, BoxConstraints box) {
                      final Widget searchField = _SearchFilterBox(
                        controller: widget.searchController,
                        focusNode: widget.searchFocusNode,
                        onChanged: () => setState(() {
                          _displayLimit = _pageSize;
                        }),
                      );
                      final Widget chips = Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: <Widget>[
                          for (final DiagnosticLogCategory cat
                              in DiagnosticLogCategory.values)
                            _CategoryChip(
                              label: cat.label,
                              count: categoryCounts[cat] ?? 0,
                              selected: _category == cat,
                              onTap: () => setState(() {
                                _category = cat;
                                _displayLimit = _pageSize;
                              }),
                            ),
                        ],
                      );
                      if (box.maxWidth < 540) {
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: <Widget>[
                            searchField,
                            const SizedBox(height: 8),
                            chips,
                          ],
                        );
                      }
                      return Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: <Widget>[
                          ConstrainedBox(
                            constraints: const BoxConstraints(
                              minWidth: 190,
                              maxWidth: 260,
                            ),
                            child: searchField,
                          ),
                          chips,
                        ],
                      );
                    },
                  ),
                ],
              ],
            ),
          ),
          if (widget.loading && overview == null)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 48),
              child: Center(child: CircularProgressIndicator(strokeWidth: 2.2)),
            )
          else if (!available)
            StateView(
              icon: Icons.warning_amber_rounded,
              title: '日志存储不可用',
              body: '无法读取或创建应用支持目录下的 diagnostics/ 文件夹，请检查剩余空间后重试或重启应用。',
              primaryLabel: '重试读取',
              primaryIcon: Icons.refresh_rounded,
              onPrimary: widget.onRetryLoad,
            )
          else if (allEntries.isEmpty)
            StateView(
              icon: Icons.check_circle_outline_rounded,
              title: '暂无本地异常记录',
              body: (overview?.recordingEnabled ?? true)
                  ? '当前会话及最近 7 天内未产生需要写入的异常日志。若正在排查问题，可复现操作后点击刷新读取。'
                  : '当前为调试构建（kDebugMode），AppLog 默认关闭自动写入；目前也没有留存的历史异常日志。',
            )
          else ...<Widget>[
            if (!(overview?.recordingEnabled ?? true)) _DebugModeBanner(),
            if (filtered.isEmpty)
              StateView(
                icon: Icons.search_off_rounded,
                title: '没有匹配的日志条目',
                body: '尝试清空搜索关键词或切换上方的事件分类与分片文件。',
                primaryLabel: '重置筛选条件',
                onPrimary: _resetFilters,
              )
            else ...<Widget>[
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  for (int i = 0; i < visibleEntries.length; i++)
                    _LogEntryTile(
                      entry: visibleEntries[i],
                      showTopBorder: i > 0,
                      expanded: _expandedKeys
                          .contains(_entryKey(visibleEntries[i], i)),
                      onToggle: () {
                        final String key = _entryKey(visibleEntries[i], i);
                        setState(() {
                          if (!_expandedKeys.remove(key)) {
                            _expandedKeys.add(key);
                          }
                        });
                      },
                      onCopyDetail: () {
                        final DiagnosticLogEntry item = visibleEntries[i];
                        widget.onCopyText(
                          formatDiagnosticEntryDetail(item),
                          '已复制 ${item.event} 详情',
                        );
                      },
                    ),
                ],
              ),
              if (remainingCount > 0 ||
                  ((overview?.hasMoreEntries ?? false) &&
                      widget.onLoadMoreHistory != null))
                _PaginationFooter(
                  visibleCount: visibleEntries.length,
                  totalCount: (overview?.hasMoreEntries ?? false) &&
                          _category == DiagnosticLogCategory.all &&
                          _selectedShard == null &&
                          widget.searchController.text.trim().isEmpty
                      ? overview!.totalEntryCount
                      : filtered.length,
                  remainingCount: remainingCount,
                  pageSize: _pageSize,
                  hasMoreHistory: overview?.hasMoreEntries ?? false,
                  loading: widget.loading,
                  onShowMore: () => setState(() => _displayLimit += _pageSize),
                  onShowAll: () =>
                      setState(() => _displayLimit = filtered.length),
                  onLoadMoreHistory: widget.onLoadMoreHistory,
                ),
            ],
          ],
        ],
      ),
    );
  }
}

class _ShardDropdown extends StatelessWidget {
  const _ShardDropdown({
    required this.shards,
    required this.selectedShard,
    required this.onChanged,
    this.isExpanded = false,
    this.maxLabelWidth,
  });

  final List<DiagnosticLogShard> shards;
  final String? selectedShard;
  final ValueChanged<String?> onChanged;
  final bool isExpanded;
  final double? maxLabelWidth;

  @override
  Widget build(BuildContext context) {
    final TiebananaTokens tokens = TiebananaTokens.of(context);
    final List<String> labels = <String>[
      '全部文件 (${shards.length})',
      for (final DiagnosticLogShard s in shards)
        '${s.name} (${formatDiagnosticsBytes(s.bytes)})',
    ];
    final int matchedIndex = selectedShard == null
        ? 0
        : shards.indexWhere((DiagnosticLogShard s) => s.name == selectedShard) +
            1;
    final int selectedIndex =
        (matchedIndex >= 0 && matchedIndex < labels.length) ? matchedIndex : 0;

    return Container(
      height: isExpanded ? 32 : 28,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      alignment: isExpanded ? Alignment.centerLeft : null,
      decoration: BoxDecoration(
        color: tokens.fill,
        borderRadius: BorderRadius.circular(isExpanded ? 10 : 9),
        border: Border.all(color: tokens.line),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String?>(
          value: selectedShard,
          isDense: true,
          isExpanded: isExpanded,
          dropdownColor: tokens.surface,
          borderRadius: BorderRadius.circular(12),
          icon: Icon(
            Icons.expand_more_rounded,
            size: 16,
            color: tokens.textSecondary,
          ),
          style: Theme.of(context).textTheme.labelSmall?.copyWith(
                fontFamily: 'monospace',
                fontSize: 11,
                color: tokens.textSecondary,
              ),
          selectedItemBuilder: (BuildContext context) {
            return List<Widget>.generate(labels.length, (int i) {
              if (!isExpanded && i != selectedIndex) {
                return const SizedBox.shrink();
              }
              final Widget label = Text(
                labels[i],
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              );
              if (isExpanded) {
                return Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: label,
                );
              }
              if (maxLabelWidth != null) {
                return ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: maxLabelWidth!),
                  child: label,
                );
              }
              return label;
            });
          },
          items: <DropdownMenuItem<String?>>[
            DropdownMenuItem<String?>(
              value: null,
              child: Text(
                labels[0],
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            for (int i = 0; i < shards.length; i++)
              DropdownMenuItem<String?>(
                value: shards[i].name,
                child: Text(
                  labels[i + 1],
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
          ],
          onChanged: onChanged,
        ),
      ),
    );
  }
}

class _SearchFilterBox extends StatelessWidget {
  const _SearchFilterBox({
    required this.controller,
    required this.focusNode,
    required this.onChanged,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final TiebananaTokens tokens = TiebananaTokens.of(context);
    return SizedBox(
      height: 32,
      child: TextField(
        controller: controller,
        focusNode: focusNode,
        onChanged: (_) => onChanged(),
        style: Theme.of(context).textTheme.bodySmall?.copyWith(
              fontSize: 12,
              color: tokens.textPrimary,
            ),
        decoration: InputDecoration(
          isDense: true,
          filled: true,
          fillColor: tokens.fill,
          hintText: '过滤 event、errorType、route 或 tid…',
          hintStyle: Theme.of(context).textTheme.bodySmall?.copyWith(
                fontSize: 11.5,
                color: tokens.textTertiary,
              ),
          prefixIcon: Icon(
            Icons.search_rounded,
            size: 15,
            color: tokens.textTertiary,
          ),
          prefixIconConstraints:
              const BoxConstraints(minWidth: 32, minHeight: 32),
          suffixIcon: controller.text.isEmpty
              ? null
              : IconButton(
                  tooltip: '清空过滤',
                  padding: EdgeInsets.zero,
                  constraints:
                      const BoxConstraints.tightFor(width: 28, height: 28),
                  icon: Icon(
                    Icons.close_rounded,
                    size: 14,
                    color: tokens.textTertiary,
                  ),
                  onPressed: () {
                    controller.clear();
                    onChanged();
                  },
                ),
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: BorderSide.none,
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: BorderSide(color: tokens.primary),
          ),
        ),
      ),
    );
  }
}

class _CategoryChip extends StatelessWidget {
  const _CategoryChip({
    required this.label,
    required this.count,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final int count;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final TiebananaTokens tokens = TiebananaTokens.of(context);
    final Color bg = selected ? tokens.primaryContainer : tokens.fill;
    final Color fg =
        selected ? tokens.onPrimaryContainer : tokens.textSecondary;
    return Material(
      color: bg,
      borderRadius: TiebananaMetrics.brPill,
      child: InkWell(
        borderRadius: TiebananaMetrics.brPill,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                label,
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: fg,
                    ),
              ),
              const SizedBox(width: 4),
              Text(
                '$count',
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  fontSize: 10.5,
                  color: fg.withValues(alpha: 0.78),
                  fontFeatures: const <FontFeature>[
                    FontFeature.tabularFigures(),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DebugModeBanner extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final TiebananaTokens tokens = TiebananaTokens.of(context);
    const Color warn = Color(0xFFB45309);
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: warn.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: warn.withValues(alpha: 0.28)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          const Padding(
            padding: EdgeInsets.only(top: 1),
            child: Icon(Icons.info_outline_rounded, size: 15, color: warn),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '当前处于 Debug 调试构建，AppLog.shared 默认关闭自动写入；下方仅展示此前非调试构建留存的历史脱敏日志。',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    fontSize: 11.5,
                    height: 1.5,
                    color: tokens.textPrimary,
                  ),
            ),
          ),
        ],
      ),
    );
  }
}

Map<String, Object?> buildDiagnosticEntryJson(DiagnosticLogEntry entry) {
  final Map<String, Object?> json = Map<String, Object?>.of(entry.rawJson);
  json.putIfAbsent('level', () => entry.level);
  json.putIfAbsent('event', () => entry.event);
  if (entry.time != null) {
    json.putIfAbsent('time', () => entry.time!.toUtc().toIso8601String());
  }
  if (entry.sessionId.isNotEmpty) {
    json.putIfAbsent('sessionId', () => entry.sessionId);
  }
  if (entry.data.isNotEmpty) {
    json.putIfAbsent('data', () => entry.data);
  }
  if (entry.snapshot != null) {
    json.putIfAbsent('snapshot', () => entry.snapshot);
  }
  if (entry.stack.isNotEmpty) {
    json.putIfAbsent('stack', () => entry.stack);
  }
  return json;
}

String formatDiagnosticEntryDetail(DiagnosticLogEntry entry) =>
    const JsonEncoder.withIndent('  ').convert(buildDiagnosticEntryJson(entry));

class _LogEntryTile extends StatelessWidget {
  const _LogEntryTile({
    required this.entry,
    required this.showTopBorder,
    required this.expanded,
    required this.onToggle,
    required this.onCopyDetail,
  });

  final DiagnosticLogEntry entry;
  final bool showTopBorder;
  final bool expanded;
  final VoidCallback onToggle;
  final VoidCallback onCopyDetail;

  @override
  Widget build(BuildContext context) {
    final TiebananaTokens tokens = TiebananaTokens.of(context);
    final TextTheme textTheme = Theme.of(context).textTheme;
    final bool isWarn = entry.level.toLowerCase() != 'error';
    const Color warnColor = Color(0xFFB45309);
    final Color levelColor = isWarn ? warnColor : tokens.danger;
    final String localTime = formatDiagnosticsLocalTime(entry.time);
    final String utcTooltip = entry.time?.toUtc().toIso8601String() ?? '未知时间';

    return Container(
      decoration: BoxDecoration(
        color: expanded
            ? tokens.primaryContainer.withValues(alpha: 0.16)
            : Colors.transparent,
        border:
            showTopBorder ? Border(top: BorderSide(color: tokens.line)) : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          InkWell(
            onTap: onToggle,
            hoverColor: tokens.primary.withValues(alpha: 0.04),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: levelColor.withValues(alpha: 0.13),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          entry.level.toUpperCase(),
                          style: textTheme.labelSmall?.copyWith(
                            fontFamily: 'monospace',
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                            color: levelColor,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          entry.event,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: textTheme.bodySmall?.copyWith(
                            fontFamily: 'monospace',
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: tokens.textPrimary,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Tooltip(
                        message: utcTooltip,
                        child: Text(
                          localTime,
                          style: textTheme.labelSmall?.copyWith(
                            fontFamily: 'monospace',
                            fontSize: 11,
                            color: tokens.textTertiary,
                            fontFeatures: const <FontFeature>[
                              FontFeature.tabularFigures(),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      AnimatedRotation(
                        turns: expanded ? 0.25 : 0,
                        duration: TiebananaMetrics.durationFast,
                        child: Icon(
                          Icons.chevron_right_rounded,
                          size: 16,
                          color:
                              expanded ? tokens.primary : tokens.textTertiary,
                        ),
                      ),
                    ],
                  ),
                  if (entry.data.isNotEmpty) ...<Widget>[
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 5,
                      children: <Widget>[
                        for (final MapEntry<String, Object?> kv
                            in entry.data.entries.take(5))
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: tokens.fill,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text.rich(
                              TextSpan(
                                children: <InlineSpan>[
                                  TextSpan(
                                    text: '${kv.key}: ',
                                    style:
                                        TextStyle(color: tokens.textTertiary),
                                  ),
                                  TextSpan(
                                    text: '${kv.value}',
                                    style:
                                        TextStyle(color: tokens.textSecondary),
                                  ),
                                ],
                              ),
                              style: const TextStyle(
                                fontFamily: 'monospace',
                                fontSize: 10.5,
                              ),
                            ),
                          ),
                        if (entry.data.length > 5)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: tokens.fill,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              '+${entry.data.length - 5}',
                              style: TextStyle(
                                fontFamily: 'monospace',
                                fontSize: 10.5,
                                color: tokens.textTertiary,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
          if (expanded)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  _DetailSectionBox(
                    title: '完整错误 JSON',
                    trailingText: entry.shardName,
                    child: _MonospaceScrollBox(
                      text: formatDiagnosticEntryDetail(entry),
                      maxHeight: 280,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerRight,
                    child: FilledButton.tonalIcon(
                      onPressed: onCopyDetail,
                      icon: const Icon(Icons.copy_rounded, size: 14),
                      label: const Text('复制'),
                      style: FilledButton.styleFrom(
                        backgroundColor: tokens.primaryContainer,
                        foregroundColor: tokens.onPrimaryContainer,
                        minimumSize: const Size(0, 30),
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                        textStyle: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _DetailSectionBox extends StatelessWidget {
  const _DetailSectionBox({
    required this.title,
    required this.trailingText,
    required this.child,
  });

  final String title;
  final String trailingText;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final TiebananaTokens tokens = TiebananaTokens.of(context);
    final TextTheme textTheme = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: tokens.bg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: tokens.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Text(
                title,
                style: textTheme.labelSmall?.copyWith(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  color: tokens.textTertiary,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  trailingText,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.right,
                  style: textTheme.labelSmall?.copyWith(
                    fontFamily: 'monospace',
                    fontSize: 10.5,
                    color: tokens.textTertiary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          child,
        ],
      ),
    );
  }
}

class _MonospaceScrollBox extends StatelessWidget {
  const _MonospaceScrollBox({required this.text, this.maxHeight = 170});

  final String text;
  final double maxHeight;

  @override
  Widget build(BuildContext context) {
    final TiebananaTokens tokens = TiebananaTokens.of(context);
    return Container(
      constraints: BoxConstraints(maxHeight: maxHeight),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: tokens.surface,
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: tokens.line),
      ),
      child: SingleChildScrollView(
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: SelectableText(
            text,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  fontFamily: 'monospace',
                  fontSize: 11,
                  height: 1.55,
                  color: tokens.textSecondary,
                ),
          ),
        ),
      ),
    );
  }
}

class _PaginationFooter extends StatelessWidget {
  const _PaginationFooter({
    required this.visibleCount,
    required this.totalCount,
    required this.remainingCount,
    required this.pageSize,
    required this.hasMoreHistory,
    required this.loading,
    required this.onShowMore,
    required this.onShowAll,
    this.onLoadMoreHistory,
  });

  final int visibleCount;
  final int totalCount;
  final int remainingCount;
  final int pageSize;
  final bool hasMoreHistory;
  final bool loading;
  final VoidCallback onShowMore;
  final VoidCallback onShowAll;
  final VoidCallback? onLoadMoreHistory;

  @override
  Widget build(BuildContext context) {
    final TiebananaTokens tokens = TiebananaTokens.of(context);
    final int nextBatch = remainingCount.clamp(1, pageSize);
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 11, 16, 12),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: tokens.line)),
      ),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 10,
        runSpacing: 8,
        children: <Widget>[
          Text(
            '已显示 $visibleCount / $totalCount 条',
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: tokens.textTertiary,
              fontFeatures: const <FontFeature>[
                FontFeature.tabularFigures(),
              ],
            ),
          ),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: <Widget>[
              if (remainingCount > 0) ...<Widget>[
                OutlinedButton(
                  onPressed: onShowMore,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: tokens.textPrimary,
                    side: BorderSide(color: tokens.line),
                    minimumSize: const Size(0, 30),
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(9),
                    ),
                    textStyle: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  child: Text('加载更多 (+$nextBatch)'),
                ),
                if (remainingCount > pageSize)
                  TextButton(
                    onPressed: onShowAll,
                    style: TextButton.styleFrom(
                      minimumSize: const Size(0, 30),
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      textStyle: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    child: Text('显示全部 ($remainingCount)'),
                  ),
              ] else if (hasMoreHistory && onLoadMoreHistory != null)
                OutlinedButton(
                  onPressed: loading ? null : onLoadMoreHistory,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: tokens.textPrimary,
                    side: BorderSide(color: tokens.line),
                    minimumSize: const Size(0, 30),
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(9),
                    ),
                    textStyle: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  child: const Text('加载更早记录'),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
