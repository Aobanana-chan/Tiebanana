import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:tieba_contract/tieba_contract.dart';
import 'package:tiebanana/app/navigation/app_page_route.dart';
import 'package:tiebanana/app/navigation/route_names.dart';
import 'package:tiebanana/features/moderation/state/report_records_controller.dart';
import 'package:tiebanana/features/moderation/widgets/report_content_segments.dart';
import 'package:tiebanana/features/moderation/widgets/report_progress_view.dart';
import 'package:tiebanana/shared/layout/app_breakpoints.dart';
import 'package:tiebanana/shared/layout/page_wrap.dart';
import 'package:tiebanana/shared/theme/tiebanana_metrics.dart';
import 'package:tiebanana/shared/theme/tiebanana_tokens.dart';
import 'package:tiebanana/shared/widgets/avatar_image.dart';
import 'package:tiebanana/shared/widgets/broadcast_image_lightbox.dart';
import 'package:tiebanana/shared/widgets/desktop_panel.dart';
import 'package:tiebanana/shared/widgets/desktop_shell.dart';
import 'package:tiebanana/shared/widgets/keep_alive_wrapper.dart';
import 'package:tiebanana/shared/widgets/skeleton.dart';
import 'package:tiebanana/shared/widgets/state_view.dart';
import 'package:tiebanana/shared/widgets/tiebanana_refresh_indicator.dart';
import 'package:tiebanana/shared/widgets/tiebanana_tab_indicator.dart';

/// 举报记录与处理进度页面。
///
/// 宽屏（`>= 900dp`）采用「左列表 + 右进度详情」Master-Detail 同屏对照；
/// 半屏（`720–899dp`）采用单栏满宽列表 ↔ 详情切换；
/// 窄屏（`< 720dp`）保持移动端 `Scaffold + TabBar + TabBarView`（支持左右滑动切换页签），点击条目压栈推入 [ReportProgressPage]。
class ReportRecordsPage extends StatefulWidget {
  const ReportRecordsPage({
    super.key,
    this.fromReport = false,
  });

  final bool fromReport;

  @override
  State<ReportRecordsPage> createState() => _ReportRecordsPageState();
}

class _ReportRecordsPageState extends State<ReportRecordsPage>
    with SingleTickerProviderStateMixin {
  late final ReportRecordsController _controller = ReportRecordsController()
    ..addListener(_onControllerChanged);
  late final TabController _mobileTabController =
      TabController(length: 2, vsync: this);
  final ScrollController _desktopListScroll = ScrollController();
  final Map<TiebaReportRecordTab, ScrollController> _mobileListScrolls =
      <TiebaReportRecordTab, ScrollController>{
    TiebaReportRecordTab.accepted: ScrollController(),
    TiebaReportRecordTab.processing: ScrollController(),
  };
  final Map<TiebaReportRecordTab, TiebananaRefreshController> _mobileRefreshes =
      <TiebaReportRecordTab, TiebananaRefreshController>{
    TiebaReportRecordTab.accepted: TiebananaRefreshController(),
    TiebaReportRecordTab.processing: TiebananaRefreshController(),
  };

  /// `720–899dp` 半屏模式下是否正处于单栏详情视图。
  bool _mediumDetailOpen = false;

  @override
  void initState() {
    super.initState();
    _mobileTabController.addListener(_onMobileTabChanged);
    _desktopListScroll.addListener(() => _onScrollNearBottom(_desktopListScroll));
    for (final MapEntry<TiebaReportRecordTab, ScrollController> entry
        in _mobileListScrolls.entries) {
      entry.value.addListener(
        () => _onScrollNearBottom(entry.value, tab: entry.key),
      );
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final bool autoSelect =
          MediaQuery.sizeOf(context).width >= AppBreakpoints.mediumMax;
      unawaited(_controller.loadInitial(selectFirstOnDesktop: autoSelect));
    });
  }

  @override
  void dispose() {
    _mobileTabController.removeListener(_onMobileTabChanged);
    _mobileTabController.dispose();
    _desktopListScroll.dispose();
    for (final ScrollController scroll in _mobileListScrolls.values) {
      scroll.dispose();
    }
    _controller.removeListener(_onControllerChanged);
    _controller.dispose();
    super.dispose();
  }

  void _onControllerChanged() {
    if (!mounted) return;
    final int targetIndex =
        _controller.activeTab == TiebaReportRecordTab.accepted ? 0 : 1;
    if (!_mobileTabController.indexIsChanging &&
        _mobileTabController.index != targetIndex) {
      _mobileTabController.animateTo(targetIndex);
    }
    setState(() {});
  }

  void _onMobileTabChanged() {
    final TiebaReportRecordTab next = _mobileTabController.index == 0
        ? TiebaReportRecordTab.accepted
        : TiebaReportRecordTab.processing;
    if (next != _controller.activeTab) {
      unawaited(_controller.switchTab(next, autoSelectFirst: false));
    }
  }

  void _onScrollNearBottom(
    ScrollController scroll, {
    TiebaReportRecordTab? tab,
  }) {
    if (!scroll.hasClients) return;
    if (scroll.position.extentAfter < 220) {
      unawaited(_controller.loadMore(tab: tab));
    }
  }

  Future<void> _refresh() async {
    final bool twoCol =
        MediaQuery.sizeOf(context).width >= AppBreakpoints.mediumMax;
    await _controller.refreshCurrent(selectFirstOnDesktop: twoCol);
  }

  Future<void> _refreshTab(TiebaReportRecordTab tab) async {
    final bool twoCol =
        MediaQuery.sizeOf(context).width >= AppBreakpoints.mediumMax;
    await _controller.loadInitial(
      tab: tab,
      refresh: true,
      selectFirstOnDesktop: twoCol,
    );
  }

  void _handleRecordTap(TiebaReportRecord item, {required double width}) {
    if (width < AppBreakpoints.compactMax) {
      Navigator.of(context).push(
        appPageRoute<void>(
          builder: (_) => ReportProgressPage(
            complaintId: item.complaintId,
            record: item,
          ),
        ),
      );
      return;
    }
    unawaited(_controller.selectRecord(item.complaintId));
    if (width < AppBreakpoints.mediumMax) {
      setState(() => _mediumDetailOpen = true);
    }
  }

  void _moveSelection(int delta) {
    final List<TiebaReportRecord> items = _controller.currentTabState.items;
    if (items.isEmpty) return;
    final int currentIndex = items.indexWhere(
        (TiebaReportRecord e) => e.complaintId == _controller.selectedId);
    final int nextIndex = currentIndex < 0
        ? 0
        : (currentIndex + delta).clamp(0, items.length - 1);
    unawaited(_controller.selectRecord(items[nextIndex].complaintId));
  }

  Future<void> _openLogin() async {
    await Navigator.pushNamed(context, PageRouter.login);
    if (mounted) {
      unawaited(_refresh());
    }
  }

  @override
  Widget build(BuildContext context) {
    final double windowWidth = MediaQuery.sizeOf(context).width;
    if (windowWidth >= AppBreakpoints.compactMax) {
      return _buildDesktop(context, windowWidth);
    }
    return _buildMobile(context);
  }

  Widget _buildDesktop(BuildContext context, double windowWidth) {
    final TiebananaTokens tokens = TiebananaTokens.of(context);
    final bool twoCol = windowWidth >= AppBreakpoints.mediumMax;
    final ReportRecordTabState activeState = _controller.currentTabState;
    final ReportRecordTabState acceptedState =
        _controller.tabState(TiebaReportRecordTab.accepted);
    final ReportRecordTabState processingState =
        _controller.tabState(TiebaReportRecordTab.processing);

    final bool showingMediumDetail =
        !twoCol && _mediumDetailOpen && _controller.selectedId != null;

    final String shellTitle = showingMediumDetail ? '举报进度' : '举报记录';
    final String shellSubtitle = showingMediumDetail
        ? '编号 ${_controller.selectedId}'
        : (widget.fromReport ? '举报中心 · 只读进度查询' : '我的空间 · 只读进度查询');

    final String headerSubtitle;
    if (!_controller.supported) {
      headerSubtitle = '当前后端暂未接入举报记录只读接口';
    } else if (activeState.loaded && !activeState.sessionConfirmed) {
      headerSubtitle = '登录会话未确认，请刷新验证或重新登录后查看';
    } else if (acceptedState.loaded && processingState.loaded) {
      headerSubtitle =
          '已受理 ${acceptedState.total} 条 · 受理中 ${processingState.total} 条 · 状态以官方审核为准';
    } else if (activeState.loaded) {
      headerSubtitle =
          '${_controller.activeTab.label}共 ${activeState.total} 条记录 · 状态以官方审核为准';
    } else {
      headerSubtitle = '查看已提交举报的处理状态与官方审核结果 · 只读记录';
    }

    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.escape): () {
          if (showingMediumDetail) {
            setState(() => _mediumDetailOpen = false);
          }
        },
        const SingleActivator(LogicalKeyboardKey.digit1): () {
          if (_controller.activeTab != TiebaReportRecordTab.accepted) {
            setState(() => _mediumDetailOpen = false);
            unawaited(_controller.switchTab(
              TiebaReportRecordTab.accepted,
              autoSelectFirst: twoCol,
            ));
          }
        },
        const SingleActivator(LogicalKeyboardKey.digit2): () {
          if (_controller.activeTab != TiebaReportRecordTab.processing) {
            setState(() => _mediumDetailOpen = false);
            unawaited(_controller.switchTab(
              TiebaReportRecordTab.processing,
              autoSelectFirst: twoCol,
            ));
          }
        },
        const SingleActivator(LogicalKeyboardKey.arrowDown): () {
          if (twoCol) _moveSelection(1);
        },
        const SingleActivator(LogicalKeyboardKey.arrowUp): () {
          if (twoCol) _moveSelection(-1);
        },
      },
      child: DesktopShellFrame(
        title: shellTitle,
        subtitle: shellSubtitle,
        activeTab: widget.fromReport ? -1 : 3,
        onRefresh: _refresh,
        onBack: showingMediumDetail
            ? () => setState(() => _mediumDetailOpen = false)
            : null,
        child: SingleChildScrollView(
          controller: _desktopListScroll,
          physics: const AlwaysScrollableScrollPhysics(),
          child: PageWrap(
            maxWidth: AppBreakpoints.pageMaxWidth,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                DesktopPageHeader(
                  title: '举报记录',
                  subtitle: headerSubtitle,
                  tools: <Widget>[
                    OutlinedButton.icon(
                      onPressed: _refresh,
                      icon: const Icon(Icons.refresh_rounded, size: 15),
                      label: const Text('刷新'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: tokens.textSecondary,
                        side: BorderSide(color: tokens.line),
                        minimumSize: const Size(0, 32),
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10)),
                        textStyle: const TextStyle(
                            fontSize: 12, fontWeight: FontWeight.w600),
                      ),
                    ),
                  ],
                ),
                if (!_controller.supported)
                  const DesktopPanel(
                    borderRadius: BorderRadius.all(
                        Radius.circular(TiebananaMetrics.radiusXl)),
                    child: StateView(
                      icon: Icons.info_outline_rounded,
                      title: '暂不支持查询举报记录',
                      body: '当前后端未实现举报记录查询能力。',
                    ),
                  )
                else if (activeState.loaded && !activeState.sessionConfirmed)
                  DesktopPanel(
                    borderRadius: TiebananaMetrics.brXl,
                    child: StateView(
                      icon: Icons.lock_outline_rounded,
                      title: '登录会话未确认，暂无法读取举报记录',
                      body:
                          '接口未确认当前账号会话（user_id = 0），可能尚未登录或网页 Cookie 会话已失效，不能作为没有记录的依据。',
                      primaryLabel: '重新验证会话',
                      primaryIcon: Icons.refresh_rounded,
                      onPrimary: _refresh,
                      secondaryLabel: '去登录',
                      onSecondary: _openLogin,
                    ),
                  )
                else if (twoCol)
                  LayoutBuilder(
                    builder:
                        (BuildContext context, BoxConstraints constraints) {
                      final double leftWidth =
                          constraints.maxWidth >= 980 ? 404 : 356;
                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          SizedBox(
                            width: leftWidth,
                            child: _buildMasterPanel(
                              context,
                              tokens,
                              windowWidth: windowWidth,
                              twoCol: true,
                            ),
                          ),
                          const SizedBox(width: 16),
                          Expanded(
                            child: DesktopPanel(
                              borderRadius: TiebananaMetrics.brXl,
                              child: ReportProgressView(
                                record: _controller.selectedRecord,
                                progress: _controller.selectedProgress,
                                loading: _controller.loadingDetail,
                                error: _controller.detailError,
                                onRetry: () {
                                  final String? id = _controller.selectedId;
                                  if (id != null) {
                                    unawaited(_controller.loadDetail(id,
                                        forceReload: true));
                                  }
                                },
                                desktop: true,
                              ),
                            ),
                          ),
                        ],
                      );
                    },
                  )
                else if (showingMediumDetail)
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: OutlinedButton.icon(
                            onPressed: () =>
                                setState(() => _mediumDetailOpen = false),
                            icon:
                                const Icon(Icons.arrow_back_rounded, size: 15),
                            label: const Text('返回举报记录'),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: tokens.textSecondary,
                              side: BorderSide(color: tokens.line),
                              minimumSize: const Size(0, 32),
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 12),
                              shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10)),
                              textStyle: const TextStyle(
                                  fontSize: 12, fontWeight: FontWeight.w700),
                            ),
                          ),
                        ),
                      ),
                      DesktopPanel(
                        borderRadius: TiebananaMetrics.brXl,
                        child: ReportProgressView(
                          record: _controller.selectedRecord,
                          progress: _controller.selectedProgress,
                          loading: _controller.loadingDetail,
                          error: _controller.detailError,
                          onRetry: () {
                            final String? id = _controller.selectedId;
                            if (id != null) {
                              unawaited(_controller.loadDetail(id,
                                  forceReload: true));
                            }
                          },
                          desktop: true,
                        ),
                      ),
                    ],
                  )
                else
                  _buildMasterPanel(
                    context,
                    tokens,
                    windowWidth: windowWidth,
                    twoCol: false,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildMasterPanel(
    BuildContext context,
    TiebananaTokens tokens, {
    required double windowWidth,
    required bool twoCol,
  }) {
    final ReportRecordTabState accepted =
        _controller.tabState(TiebaReportRecordTab.accepted);
    final ReportRecordTabState processing =
        _controller.tabState(TiebaReportRecordTab.processing);
    final ReportRecordTabState active = _controller.currentTabState;

    return DesktopPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: tokens.fill,
                    borderRadius: BorderRadius.circular(13),
                  ),
                  child: Row(
                    children: <Widget>[
                      Expanded(
                        child: _TabPillButton(
                          label: TiebaReportRecordTab.accepted.label,
                          count: accepted.loaded && accepted.sessionConfirmed
                              ? accepted.total
                              : null,
                          selected: _controller.activeTab ==
                              TiebaReportRecordTab.accepted,
                          onTap: () {
                            setState(() => _mediumDetailOpen = false);
                            unawaited(_controller.switchTab(
                              TiebaReportRecordTab.accepted,
                              autoSelectFirst: twoCol,
                            ));
                          },
                        ),
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: _TabPillButton(
                          label: TiebaReportRecordTab.processing.label,
                          count:
                              processing.loaded && processing.sessionConfirmed
                                  ? processing.total
                                  : null,
                          selected: _controller.activeTab ==
                              TiebaReportRecordTab.processing,
                          onTap: () {
                            setState(() => _mediumDetailOpen = false);
                            unawaited(_controller.switchTab(
                              TiebaReportRecordTab.processing,
                              autoSelectFirst: twoCol,
                            ));
                          },
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                _buildListSummaryRow(context, tokens, active),
              ],
            ),
          ),
          Divider(height: 1, color: tokens.line),
          _buildListContent(
            context,
            tokens,
            active,
            tab: _controller.activeTab,
            windowWidth: windowWidth,
            highlightSelection: twoCol,
          ),
        ],
      ),
    );
  }

  Widget _buildListSummaryRow(
    BuildContext context,
    TiebananaTokens tokens,
    ReportRecordTabState active,
  ) {
    return Row(
      children: <Widget>[
        Text(
          active.loaded
              ? '已加载 ${active.items.length} / 共 ${active.total} 条'
              : (active.error != null ? '加载失败' : '正在加载…'),
          style: Theme.of(context).textTheme.labelSmall?.copyWith(
            fontSize: 11.5,
            color: tokens.textTertiary,
            fontFeatures: const <FontFeature>[
              FontFeature.tabularFigures(),
            ],
          ),
        ),
        const Spacer(),
        if (active.loaded && active.pn > 0)
          Text(
            '第 ${active.pn} 页',
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              fontSize: 11,
              color: tokens.textTertiary,
              fontFeatures: const <FontFeature>[
                FontFeature.tabularFigures(),
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildListContent(
    BuildContext context,
    TiebananaTokens tokens,
    ReportRecordTabState active, {
    required TiebaReportRecordTab tab,
    required double windowWidth,
    required bool highlightSelection,
  }) {
    if ((active.loading || !active.loaded) &&
        active.error == null &&
        active.items.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: const <Widget>[
            _RecordSkeletonItem(),
            SizedBox(height: 14),
            _RecordSkeletonItem(),
            SizedBox(height: 14),
            _RecordSkeletonItem(),
          ],
        ),
      );
    }

    if (active.error != null && active.items.isEmpty) {
      return StateView(
        icon: Icons.cloud_off_rounded,
        title: '举报记录加载失败',
        body: '${active.error}',
        primaryLabel: '重试',
        primaryIcon: Icons.refresh_rounded,
        onPrimary: () => unawaited(_controller.loadInitial(
          tab: tab,
          selectFirstOnDesktop: highlightSelection,
        )),
      );
    }

    if (active.loaded && active.items.isEmpty) {
      final TiebaReportRecordTab other = tab == TiebaReportRecordTab.accepted
          ? TiebaReportRecordTab.processing
          : TiebaReportRecordTab.accepted;
      return StateView(
        icon: Icons.flag_outlined,
        title: '暂无${tab.label}的举报记录',
        body: '当前账号在「${tab.label}」页签下没有历史举报记录。',
        primaryLabel: '查看「${other.label}」',
        onPrimary: () => unawaited(_controller.switchTab(
          other,
          autoSelectFirst: highlightSelection,
        )),
        secondaryLabel: '刷新',
        onSecondary: () => unawaited(_controller.loadInitial(
          tab: tab,
          refresh: true,
          selectFirstOnDesktop: highlightSelection,
        )),
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        for (int i = 0; i < active.items.length; i++) ...<Widget>[
          if (i > 0) Divider(height: 1, color: tokens.line),
          _ReportRecordTile(
            record: active.items[i],
            tab: tab,
            selected: highlightSelection &&
                active.items[i].complaintId == _controller.selectedId,
            desktop: windowWidth >= AppBreakpoints.compactMax,
            onTap: () => _handleRecordTap(active.items[i], width: windowWidth),
          ),
        ],
        _buildPaginationFooter(context, tokens, active, tab: tab),
      ],
    );
  }

  Widget _buildPaginationFooter(
    BuildContext context,
    TiebananaTokens tokens,
    ReportRecordTabState active, {
    required TiebaReportRecordTab tab,
  }) {
    if (active.items.isEmpty) return const SizedBox.shrink();

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: tokens.fill.withValues(alpha: 0.35),
        border: Border(top: BorderSide(color: tokens.line)),
      ),
      child: active.loadMoreError != null
          ? Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: tokens.danger.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(10),
                border:
                    Border.all(color: tokens.danger.withValues(alpha: 0.28)),
              ),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      '加载下一页失败：${active.loadMoreError}',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            fontSize: 11.5,
                            color: tokens.danger,
                          ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  TextButton(
                    onPressed: () => unawaited(_controller.loadMore(tab: tab)),
                    child: const Text('重试'),
                  ),
                ],
              ),
            )
          : active.loadingMore
              ? const Center(
                  child: SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                )
              : active.hasMore
                  ? Center(
                      child: OutlinedButton(
                        onPressed: () =>
                            unawaited(_controller.loadMore(tab: tab)),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: tokens.primary,
                          side: BorderSide(color: tokens.line),
                          minimumSize: const Size(0, 32),
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10)),
                          textStyle: const TextStyle(
                              fontSize: 12, fontWeight: FontWeight.w700),
                        ),
                        child: Text(
                          '加载更多（还有 ${active.total - active.items.length} 条）',
                        ),
                      ),
                    )
                  : Center(
                      child: Text(
                        '已显示全部 ${active.items.length} 条记录',
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                              fontSize: 11.5,
                              color: tokens.textTertiary,
                            ),
                      ),
                    ),
    );
  }

  Widget _buildMobile(BuildContext context) {
    final TiebananaTokens tokens = TiebananaTokens.of(context);

    return Scaffold(
      backgroundColor: tokens.bg,
      appBar: AppBar(
        backgroundColor: tokens.bg,
        surfaceTintColor: Colors.transparent,
        foregroundColor: tokens.textPrimary,
        title: const Text('举报记录'),
        bottom: _controller.supported
            ? TabBar(
                controller: _mobileTabController,
                dividerColor: Colors.transparent,
                indicatorSize: TabBarIndicatorSize.label,
                splashFactory: NoSplash.splashFactory,
                overlayColor:
                    const WidgetStatePropertyAll<Color>(Colors.transparent),
                indicator: TiebananaPillTabIndicator(
                  color: tokens.primaryContainer,
                ),
                labelColor: tokens.onPrimaryContainer,
                unselectedLabelColor: tokens.textSecondary,
                tabs: <Widget>[
                  Tab(
                    height: TiebananaPillTabIndicator.tabHeight,
                    text: TiebaReportRecordTab.accepted.label,
                  ),
                  Tab(
                    height: TiebananaPillTabIndicator.tabHeight,
                    text: TiebaReportRecordTab.processing.label,
                  ),
                ],
              )
            : null,
      ),
      body: !_controller.supported
          ? const Center(
              child: StateView(
                icon: Icons.info_outline_rounded,
                title: '暂不支持查询举报记录',
                body: '当前后端未实现举报记录查询能力。',
              ),
            )
          : TabBarView(
              controller: _mobileTabController,
              children: <Widget>[
                _buildMobileTabPage(
                  context,
                  tokens,
                  TiebaReportRecordTab.accepted,
                ),
                _buildMobileTabPage(
                  context,
                  tokens,
                  TiebaReportRecordTab.processing,
                ),
              ],
            ),
    );
  }

  Widget _buildMobileTabPage(
    BuildContext context,
    TiebananaTokens tokens,
    TiebaReportRecordTab tab,
  ) {
    final ReportRecordTabState tabState = _controller.tabState(tab);

    if (tabState.loaded && !tabState.sessionConfirmed) {
      return KeepAliveWrapper(
        child: Center(
          child: StateView(
            icon: Icons.lock_outline_rounded,
            title: '登录会话未确认，暂无法读取举报记录',
            body:
                '接口未确认当前账号会话（user_id = 0），可能尚未登录或网页 Cookie 已失效，请重新验证或登录后查看。',
            primaryLabel: '重新验证会话',
            primaryIcon: Icons.refresh_rounded,
            onPrimary: () => unawaited(_refreshTab(tab)),
            secondaryLabel: '去登录',
            onSecondary: _openLogin,
          ),
        ),
      );
    }

    return KeepAliveWrapper(
      child: TiebananaRefreshIndicator(
        controller: _mobileRefreshes[tab]!,
        onRefresh: () => _refreshTab(tab),
        child: ListView(
          key: PageStorageKey<String>('report-records-${tab.name}'),
          controller: _mobileListScrolls[tab]!,
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(TiebananaMetrics.pageGutter),
          children: <Widget>[
            Container(
              decoration: BoxDecoration(
                color: tokens.surface,
                borderRadius: TiebananaMetrics.brLg,
                boxShadow: tokens.cardShadow,
              ),
              clipBehavior: Clip.antiAlias,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    child: _buildListSummaryRow(
                      context,
                      tokens,
                      tabState,
                    ),
                  ),
                  Divider(height: 1, color: tokens.line),
                  _buildListContent(
                    context,
                    tokens,
                    tabState,
                    tab: tab,
                    windowWidth: MediaQuery.sizeOf(context).width,
                    highlightSelection: false,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TabPillButton extends StatelessWidget {
  const _TabPillButton({
    required this.label,
    required this.count,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final int? count;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final TiebananaTokens tokens = TiebananaTokens.of(context);
    return Material(
      color: selected ? tokens.surface : Colors.transparent,
      borderRadius: BorderRadius.circular(10),
      elevation: selected ? 0.5 : 0,
      shadowColor: tokens.shadow,
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: SizedBox(
          height: 33,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              Text(
                label,
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: selected
                          ? tokens.onPrimaryContainer
                          : tokens.textSecondary,
                    ),
              ),
              if (count != null) ...<Widget>[
                const SizedBox(width: 6),
                Container(
                  constraints: const BoxConstraints(minWidth: 19),
                  height: 18,
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  decoration: BoxDecoration(
                    color: selected ? tokens.primaryContainer : tokens.fill,
                    borderRadius: BorderRadius.circular(9),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    '$count',
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      color: selected
                          ? tokens.onPrimaryContainer
                          : tokens.textSecondary,
                      height: 1,
                      fontFeatures: const <FontFeature>[
                        FontFeature.tabularFigures(),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _ReportRecordTile extends StatelessWidget {
  const _ReportRecordTile({
    required this.record,
    required this.tab,
    required this.selected,
    required this.desktop,
    required this.onTap,
  });

  final TiebaReportRecord record;
  final TiebaReportRecordTab tab;
  final bool selected;
  final bool desktop;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final TiebananaTokens tokens = TiebananaTokens.of(context);
    final Color okColor = tokens.statusOk;
    final Color warnColor = tokens.statusWarn;

    final bool isProcessing = tab == TiebaReportRecordTab.processing;
    final bool isSuccess = !isProcessing && record.complaintResult == 1;
    final Color statusColor =
        isProcessing ? warnColor : (isSuccess ? okColor : tokens.danger);
    final IconData statusIcon = isProcessing
        ? Icons.schedule_rounded
        : (isSuccess ? Icons.check_rounded : Icons.close_rounded);

    final Uri? picUri = Uri.tryParse(record.contentPic);
    final bool hasValidPic = picUri != null &&
        (picUri.scheme == 'http' || picUri.scheme == 'https') &&
        picUri.host.isNotEmpty;
    final bool hasSnippet = record.content.isNotEmpty || hasValidPic;

    return Material(
      color: selected
          ? tokens.primaryContainer.withValues(alpha: 0.36)
          : Colors.transparent,
      child: InkWell(
        onTap: onTap,
        hoverColor: tokens.primary.withValues(alpha: 0.05),
        child: Stack(
          children: <Widget>[
            if (selected)
              Positioned(
                left: 0,
                top: 10,
                bottom: 10,
                width: 3,
                child: Container(
                  decoration: BoxDecoration(
                    color: tokens.primary,
                    borderRadius: const BorderRadius.horizontal(
                      right: Radius.circular(3),
                    ),
                  ),
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 13, 14, 13),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  // 第一行：状态图标标签 + 对象类型 + 视频标记 + 时间
                  Row(
                    children: <Widget>[
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: statusColor.withValues(alpha: 0.12),
                          borderRadius: TiebananaMetrics.brPill,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            Icon(statusIcon, size: 12, color: statusColor),
                            const SizedBox(width: 4),
                            Text(
                              tab.label,
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: statusColor,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: tokens.fill,
                          borderRadius: TiebananaMetrics.brPill,
                        ),
                        child: Text(
                          record.objectType.label,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: tokens.textSecondary,
                          ),
                        ),
                      ),
                      if (record.isVideoThread) ...<Widget>[
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 7, vertical: 3),
                          decoration: BoxDecoration(
                            color: tokens.primaryContainer,
                            borderRadius: TiebananaMetrics.brPill,
                          ),
                          child: Text(
                            '视频',
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                              color: tokens.onPrimaryContainer,
                            ),
                          ),
                        ),
                      ],
                      const Spacer(),
                      Tooltip(
                        message:
                            formatReportRecordFullTime(record.complaintTime),
                        child: Text(
                          formatReportRecordShortTime(record.complaintTime),
                          style:
                              Theme.of(context).textTheme.labelSmall?.copyWith(
                            fontSize: 11,
                            color: tokens.textTertiary,
                            fontFeatures: const <FontFeature>[
                              FontFeature.tabularFigures(),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  // 第二行：被举报人 + 举报原因
                  Row(
                    children: <Widget>[
                      _SmallUserAvatar(
                        url: record.complaintedAvatar,
                        name: record.complaintedUserName,
                      ),
                      const SizedBox(width: 7),
                      Flexible(
                        child: Text(
                          record.complaintedUserName.isNotEmpty
                              ? record.complaintedUserName
                              : '未知用户',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style:
                              Theme.of(context).textTheme.bodySmall?.copyWith(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: tokens.textPrimary,
                                  ),
                        ),
                      ),
                      if (record.complaintReason.isNotEmpty) ...<Widget>[
                        Text(
                          ' · ',
                          style: TextStyle(color: tokens.textTertiary),
                        ),
                        Flexible(
                          child: Text(
                            record.complaintReason,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context)
                                .textTheme
                                .bodySmall
                                ?.copyWith(
                                  fontSize: 12,
                                  color: tokens.textSecondary,
                                ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  // 第三行：内容摘要 + 可选图片缩略图
                  if (hasSnippet) ...<Widget>[
                    const SizedBox(height: 8),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Expanded(
                          child: record.content.isNotEmpty
                              ? ReportContentSegmentsText(
                                  segments: record.content,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: Theme.of(context)
                                      .textTheme
                                      .bodySmall
                                      ?.copyWith(
                                        fontSize: 12.5,
                                        height: 1.5,
                                        color: tokens.textSecondary,
                                      ),
                                )
                              : Text(
                                  '[附图内容]',
                                  style: Theme.of(context)
                                      .textTheme
                                      .bodySmall
                                      ?.copyWith(
                                        fontSize: 12.5,
                                        color: tokens.textTertiary,
                                      ),
                                ),
                        ),
                        if (hasValidPic) ...<Widget>[
                          const SizedBox(width: 10),
                          Image.network(
                            record.contentPic,
                            width: 64,
                            height: 48,
                            fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) =>
                                const SizedBox.shrink(),
                            frameBuilder: (
                              BuildContext context,
                              Widget child,
                              int? frame,
                              bool wasSynchronouslyLoaded,
                            ) {
                              if (frame == null && !wasSynchronouslyLoaded) {
                                return const SizedBox.shrink();
                              }
                              return GestureDetector(
                                onTap: () => showBroadcastImageLightbox(
                                  context,
                                  url: record.contentPic,
                                  title:
                                      '举报编号 ${record.complaintId} · 内容预览图',
                                  desktop: desktop,
                                ),
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(10),
                                  child: Container(
                                    width: 64,
                                    height: 48,
                                    decoration: BoxDecoration(
                                      color: tokens.fill,
                                      border: Border.all(color: tokens.line),
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: child,
                                  ),
                                ),
                              );
                            },
                          ),
                        ],
                      ],
                    ),
                  ],
                  const SizedBox(height: 8),
                  // 第四行：编号 + 箭头
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          '编号 ${record.complaintId}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style:
                              Theme.of(context).textTheme.labelSmall?.copyWith(
                            fontSize: 10.5,
                            fontFamily: 'monospace',
                            color: tokens.textTertiary,
                            fontFeatures: const <FontFeature>[
                              FontFeature.tabularFigures(),
                            ],
                          ),
                        ),
                      ),
                      Icon(
                        Icons.chevron_right_rounded,
                        size: 16,
                        color: selected ? tokens.primary : tokens.textTertiary,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SmallUserAvatar extends StatelessWidget {
  const _SmallUserAvatar({required this.url, required this.name});

  final String url;
  final String name;

  @override
  Widget build(BuildContext context) {
    final TiebananaTokens tokens = TiebananaTokens.of(context);
    final String fallbackChar =
        name.trim().isNotEmpty ? name.trim().substring(0, 1) : '匿';
    if (url.trim().isEmpty) {
      return CircleAvatar(
        radius: 11,
        backgroundColor: tokens.primaryContainer,
        child: Text(
          fallbackChar,
          style: TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.w800,
            color: tokens.onPrimaryContainer,
          ),
        ),
      );
    }
    return SizedBox.square(
      dimension: 22,
      child: ClipOval(
        child: Container(
          color: tokens.primaryContainer,
          child: AvatarImage(url: url),
        ),
      ),
    );
  }
}

class _RecordSkeletonItem extends StatelessWidget {
  const _RecordSkeletonItem();

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: const <Widget>[
        SkeletonBox(width: 180, height: 18),
        SizedBox(height: 8),
        SkeletonBox(width: 240, height: 14),
        SizedBox(height: 6),
        SkeletonBox(width: 200, height: 12),
      ],
    );
  }
}
