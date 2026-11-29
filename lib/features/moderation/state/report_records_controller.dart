import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:tieba_contract/tieba_contract.dart';
import 'package:tiebanana/app/global.dart';
import 'package:tiebanana/core/diagnostics/app_log.dart';
import 'package:tiebanana/features/account/data/account_store.dart';

/// 单个页签（已受理 / 受理中）的分页状态。
class ReportRecordTabState {
  const ReportRecordTabState({
    this.items = const <TiebaReportRecord>[],
    this.pn = 0,
    this.total = 0,
    this.lastPageCount = 0,
    this.loaded = false,
    this.loading = false,
    this.loadingMore = false,
    this.sessionConfirmed = true,
    this.error,
    this.loadMoreError,
  });

  final List<TiebaReportRecord> items;
  final int pn;
  final int total;
  final int lastPageCount;
  final bool loaded;
  final bool loading;
  final bool loadingMore;
  final bool sessionConfirmed;
  final Object? error;
  final Object? loadMoreError;

  /// 官方 Hybrid 分页停止条件：本页少于 20 条，或累计条数达到 `data.total`。
  bool get hasMore =>
      loaded &&
      sessionConfirmed &&
      lastPageCount >= ReportRecordsController.pageSize &&
      items.length < total;

  ReportRecordTabState copyWith({
    List<TiebaReportRecord>? items,
    int? pn,
    int? total,
    int? lastPageCount,
    bool? loaded,
    bool? loading,
    bool? loadingMore,
    bool? sessionConfirmed,
    Object? error = _sentinel,
    Object? loadMoreError = _sentinel,
  }) {
    return ReportRecordTabState(
      items: items ?? this.items,
      pn: pn ?? this.pn,
      total: total ?? this.total,
      lastPageCount: lastPageCount ?? this.lastPageCount,
      loaded: loaded ?? this.loaded,
      loading: loading ?? this.loading,
      loadingMore: loadingMore ?? this.loadingMore,
      sessionConfirmed: sessionConfirmed ?? this.sessionConfirmed,
      error: identical(error, _sentinel) ? this.error : error,
      loadMoreError: identical(loadMoreError, _sentinel)
          ? this.loadMoreError
          : loadMoreError,
    );
  }

  static const Object _sentinel = Object();
}

/// 举报记录列表与详情进度状态管理。
///
/// - 维护「已受理（done=1）」与「受理中（done=0）」两个完全独立的分页页签；
/// - 监听 [AccountStore.changes]，切换账号时清空双页签缓存并丢弃在途旧请求响应；
/// - 详情加载失败隔离在局部状态，不破坏已加载的列表。
class ReportRecordsController extends ChangeNotifier {
  ReportRecordsController({
    TiebaReportRecordTab initialTab = TiebaReportRecordTab.accepted,
  }) : _activeTab = initialTab {
    _captureAccountSnapshot();
    AccountStore.changes.addListener(_onAccountChanged);
  }

  static const int pageSize = 20;

  TiebaReportRecordTab _activeTab;
  final Map<TiebaReportRecordTab, ReportRecordTabState> _tabs =
      <TiebaReportRecordTab, ReportRecordTabState>{
    TiebaReportRecordTab.accepted: const ReportRecordTabState(),
    TiebaReportRecordTab.processing: const ReportRecordTabState(),
  };

  final Map<String, TiebaReportProgress> _detailCache =
      <String, TiebaReportProgress>{};

  String? _selectedId;
  bool _loadingDetail = false;
  Object? _detailError;
  bool _disposed = false;

  int _generation = 0;
  TiebaApi? _boundApi;
  String? _boundUid;

  TiebaReportRecordTab get activeTab => _activeTab;
  ReportRecordTabState tabState(TiebaReportRecordTab tab) => _tabs[tab]!;
  ReportRecordTabState get currentTabState => tabState(_activeTab);

  String? get selectedId => _selectedId;
  bool get loadingDetail => _loadingDetail;
  Object? get detailError => _detailError;

  TiebaReportRecordApi? get api {
    try {
      final TiebaApi current = Global.tiebaAPI;
      return current is TiebaReportRecordApi
          ? current as TiebaReportRecordApi
          : null;
    } catch (_) {
      return null;
    }
  }

  bool get supported => api != null;

  TiebaReportRecord? get selectedRecord {
    final String? id = _selectedId;
    if (id == null) return null;
    for (final TiebaReportRecord item in currentTabState.items) {
      if (item.complaintId == id) return item;
    }
    return null;
  }

  TiebaReportProgress? get selectedProgress {
    final String? id = _selectedId;
    if (id == null) return null;
    return _detailCache[id];
  }

  void _captureAccountSnapshot() {
    try {
      _boundApi = Global.tiebaAPI;
    } catch (_) {
      _boundApi = null;
    }
    _boundUid = AccountStore.currentUid;
  }

  bool _isSameAccount(int expectedGen) {
    if (_disposed || expectedGen != _generation) return false;
    try {
      return identical(_boundApi, Global.tiebaAPI) &&
          _boundUid == AccountStore.currentUid;
    } catch (_) {
      return false;
    }
  }

  void _onAccountChanged() {
    if (_disposed) return;
    resetForAccountChange();
    unawaited(loadInitial(selectFirstOnDesktop: true));
  }

  void resetForAccountChange() {
    _generation++;
    _captureAccountSnapshot();
    _tabs[TiebaReportRecordTab.accepted] = const ReportRecordTabState();
    _tabs[TiebaReportRecordTab.processing] = const ReportRecordTabState();
    _detailCache.clear();
    _selectedId = null;
    _loadingDetail = false;
    _detailError = null;
    if (!_disposed) notifyListeners();
  }

  void _ensureAccountFresh() {
    bool changed = false;
    try {
      if (!identical(_boundApi, Global.tiebaAPI) ||
          _boundUid != AccountStore.currentUid) {
        changed = true;
      }
    } catch (_) {}
    if (changed) {
      resetForAccountChange();
    }
  }

  Future<void> switchTab(
    TiebaReportRecordTab tab, {
    bool autoSelectFirst = true,
  }) async {
    _ensureAccountFresh();
    if (_activeTab != tab) {
      _activeTab = tab;
      _detailError = null;
      final List<TiebaReportRecord> items = tabState(tab).items;
      if (autoSelectFirst && items.isNotEmpty) {
        _selectedId = items.first.complaintId;
      } else {
        _selectedId = null;
      }
      notifyListeners();
      if (_selectedId != null && !_detailCache.containsKey(_selectedId)) {
        unawaited(loadDetail(_selectedId!));
      }
    }
    final ReportRecordTabState st = tabState(tab);
    if (!st.loaded && !st.loading) {
      await loadInitial(tab: tab, selectFirstOnDesktop: autoSelectFirst);
    }
  }

  Future<void> refreshCurrent({bool selectFirstOnDesktop = true}) async {
    _ensureAccountFresh();
    final TiebaReportRecordTab tab = _activeTab;
    final String? prevId = _selectedId;
    await loadInitial(
      tab: tab,
      refresh: true,
      selectFirstOnDesktop: selectFirstOnDesktop,
    );
    if (_disposed) return;
    final List<TiebaReportRecord> items = tabState(tab).items;
    if (prevId != null &&
        items.any((TiebaReportRecord e) => e.complaintId == prevId)) {
      await selectRecord(prevId, forceReload: true);
    } else if (selectFirstOnDesktop && items.isNotEmpty) {
      await selectRecord(items.first.complaintId, forceReload: true);
    }
  }

  Future<void> loadInitial({
    TiebaReportRecordTab? tab,
    bool refresh = false,
    bool selectFirstOnDesktop = true,
  }) async {
    _ensureAccountFresh();
    final TiebaReportRecordTab targetTab = tab ?? _activeTab;
    final ReportRecordTabState current = tabState(targetTab);
    if (current.loading) return;

    final TiebaReportRecordApi? recordApi = api;
    if (recordApi == null) {
      _tabs[targetTab] = current.copyWith(
        loading: false,
        loaded: true,
        error: StateError('当前后端不支持查询举报记录'),
      );
      notifyListeners();
      return;
    }

    final int gen = _generation;
    _tabs[targetTab] = current.copyWith(
      loading: true,
      error: null,
      loadMoreError: null,
    );
    notifyListeners();

    try {
      final TiebaReportRecordPage page = await recordApi.getReportRecords(
        tab: targetTab,
        pn: 1,
        rn: pageSize,
      );
      if (!_isSameAccount(gen)) return;

      final List<TiebaReportRecord> records = page.records;
      _tabs[targetTab] = ReportRecordTabState(
        items: records,
        pn: 1,
        total: page.total,
        lastPageCount: records.length,
        loaded: true,
        loading: false,
        loadingMore: false,
        sessionConfirmed: page.isSessionConfirmed,
        error: null,
        loadMoreError: null,
      );

      if (targetTab == _activeTab) {
        if (!page.isSessionConfirmed || records.isEmpty) {
          _selectedId = null;
          _detailError = null;
        } else if (_selectedId == null ||
            !records.any((TiebaReportRecord r) => r.complaintId == _selectedId)) {
          _selectedId = selectFirstOnDesktop ? records.first.complaintId : null;
        }
      }
      notifyListeners();

      if (targetTab == _activeTab &&
          _selectedId != null &&
          !_detailCache.containsKey(_selectedId)) {
        unawaited(loadDetail(_selectedId!));
      }
    } catch (error, stack) {
      AppLog.shared.error('moderation.report_records_failed', error, stack);
      if (!_isSameAccount(gen)) return;
      _tabs[targetTab] = tabState(targetTab).copyWith(
        loading: false,
        error: refresh && tabState(targetTab).items.isNotEmpty ? null : error,
        loadMoreError:
            refresh && tabState(targetTab).items.isNotEmpty ? error : null,
      );
      notifyListeners();
    }
  }

  Future<void> loadMore({TiebaReportRecordTab? tab}) async {
    _ensureAccountFresh();
    final TiebaReportRecordTab targetTab = tab ?? _activeTab;
    final ReportRecordTabState current = tabState(targetTab);
    if (current.loading || current.loadingMore || !current.hasMore) return;

    final TiebaReportRecordApi? recordApi = api;
    if (recordApi == null) return;

    final int gen = _generation;
    final int nextPn = current.pn + 1;
    _tabs[targetTab] = current.copyWith(
      loadingMore: true,
      loadMoreError: null,
    );
    notifyListeners();

    try {
      final TiebaReportRecordPage page = await recordApi.getReportRecords(
        tab: targetTab,
        pn: nextPn,
        rn: pageSize,
      );
      if (!_isSameAccount(gen)) return;

      final ReportRecordTabState latest = tabState(targetTab);
      final Set<String> existingIds =
          latest.items.map((TiebaReportRecord e) => e.complaintId).toSet();
      final List<TiebaReportRecord> merged = <TiebaReportRecord>[
        ...latest.items,
        for (final TiebaReportRecord item in page.records)
          if (existingIds.add(item.complaintId)) item,
      ];

      _tabs[targetTab] = latest.copyWith(
        items: merged,
        // 仅在成功后递增 pn（遵循文档第 1 节）。
        pn: nextPn,
        total: page.total,
        lastPageCount: page.records.length,
        loadingMore: false,
        sessionConfirmed: page.isSessionConfirmed,
        loadMoreError: null,
      );
      notifyListeners();
    } catch (error, stack) {
      AppLog.shared
          .error('moderation.report_records_more_failed', error, stack);
      if (!_isSameAccount(gen)) return;
      // 失败时保留当前 pn，便于原地重试。
      _tabs[targetTab] = tabState(targetTab).copyWith(
        loadingMore: false,
        loadMoreError: error,
      );
      notifyListeners();
    }
  }

  Future<void> selectRecord(
    String complaintId, {
    bool forceReload = false,
  }) async {
    _ensureAccountFresh();
    final bool selectionChanged = _selectedId != complaintId;
    _selectedId = complaintId;
    _detailError = null;
    if (selectionChanged) notifyListeners();
    if (forceReload || !_detailCache.containsKey(complaintId)) {
      await loadDetail(complaintId, forceReload: forceReload);
    }
  }

  Future<void> loadDetail(
    String complaintId, {
    bool forceReload = false,
  }) async {
    final TiebaReportRecordApi? recordApi = api;
    if (recordApi == null) return;
    if (!forceReload && _detailCache.containsKey(complaintId)) {
      if (_selectedId == complaintId) {
        _loadingDetail = false;
        _detailError = null;
        notifyListeners();
      }
      return;
    }

    final int gen = _generation;
    if (_selectedId == complaintId) {
      _loadingDetail = true;
      _detailError = null;
      notifyListeners();
    }

    try {
      final TiebaReportProgress progress =
          await recordApi.getReportProgress(complaintId);
      if (!_isSameAccount(gen)) return;
      _detailCache[complaintId] = progress;
      if (_selectedId == complaintId) {
        _loadingDetail = false;
        _detailError = null;
        notifyListeners();
      }
    } catch (error, stack) {
      AppLog.shared.error('moderation.report_progress_failed', error, stack);
      if (!_isSameAccount(gen)) return;
      if (_selectedId == complaintId) {
        _loadingDetail = false;
        _detailError = error;
        notifyListeners();
      }
    }
  }

  void clearSelection() {
    _selectedId = null;
    _detailError = null;
    _loadingDetail = false;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    AccountStore.changes.removeListener(_onAccountChanged);
    super.dispose();
  }
}
