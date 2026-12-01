import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';
import 'package:dio/dio.dart';
import 'package:tieba_contract/tieba_contract.dart';

/// 本地诊断日志，只记录白名单字段。
class AppLog {
  AppLog({
    this.recordingEnabled = true,
    this.maxFileBytes = 2 * 1024 * 1024,
    this.maxTotalBytes = 20 * 1024 * 1024,
    this.retention = const Duration(days: 7),
  });

  static final shared = AppLog(recordingEnabled: !kDebugMode);
  static const _fields = {
    'phase',
    'durationMs',
    'method',
    'endpoint',
    'requestId',
    'operationId',
    'statusCode',
    'businessCode',
    'errorType',
    'stateErrorKind',
    'network',
    'state',
    'route',
    'action',
    'version',
    'build',
    'platform',
    'osVersion',
    'model',
    'abis',
    'dropped',
    'source',
    'tid',
    'pid',
    'page',
    'onlyLz',
    'parser',
    'rawType',
  };
  final bool recordingEnabled;
  final int maxFileBytes;
  final int maxTotalBytes;
  final Duration retention;
  final String sessionId = const Uuid().v4();
  final List<String> _pending = [];
  Future<void> _tail = Future<void>.value();
  Timer? _timer;
  Directory? _directory;
  File? _current;
  int _bytes = 0;
  int _sequence = 0;
  int _dropped = 0;
  bool _available = false;
  bool _flushScheduled = false;
  final Set<String> _unknownContent = {};

  bool get available => _available;

  Future<void> initialize(Directory directory) async {
    await _serial(() async {
      try {
        await directory.create(recursive: true);
        _directory = directory;
        _current = null;
        _bytes = 0;
        _available = true;
        await _prune();
      } catch (_) {
        _available = false;
      }
    });
    if (_available) await flush();
  }

  /// 保留异常类型、已知原因分类和脱敏后的 Dart 栈帧。
  void error(String event, Object error, StackTrace? stack,
      {Map<String, Object?> data = const {}}) {
    // 已知传输失败、业务拒绝由原有 UI 处理，不属于未处理异常。
    if (!event.startsWith('uncaught.') &&
        (error is DioException ||
            error is NetAPIError ||
            error is TiebaPublishUncertain)) {
      return;
    }
    record(event,
        level: 'error',
        data: {
          ...data,
          'errorType': error.runtimeType.toString(),
          if (error is StateError) 'stateErrorKind': _stateErrorKind(error),
        },
        stack: stack ?? (error is Error ? error.stackTrace : null));
  }

  // 只输出固定分类，异常消息可能包含账号、正文或其他用户输入。
  static String _stateErrorKind(StateError error) => switch (error.message) {
        'No element' || 'No elements.' || 'No such element' => 'no_element',
        'Too many elements' => 'too_many_elements',
        'Future already completed' => 'future_already_completed',
        'Stream has already been listened to.' => 'stream_already_listened',
        'Cannot add event after closing' ||
        'Cannot add new events after calling close' =>
          'stream_closed',
        'Cannot add new events while doing an addStream' => 'stream_adding',
        '日志目录不可用' => 'log_directory_unavailable',
        _ => 'unclassified',
      };

  void record(String event,
      {String level = 'info',
      Map<String, Object?> data = const {},
      StackTrace? stack,
      Map<String, Object?>? snapshot}) {
    if (!recordingEnabled || level != 'error') return;
    if (!RegExp(r'^[a-z][a-z0-9_.]{0,79}$').hasMatch(event)) return;
    final safe = <String, Object?>{};
    for (final entry in data.entries) {
      if (!_fields.contains(entry.key)) continue;
      final value = entry.value;
      if (value is num && !value.isFinite) continue;
      if (value is num || value is bool || value == null) {
        safe[entry.key] = value;
      } else if (value is String) {
        // 字段值限定为代码生成的标识、枚举和环境信息。
        if (RegExp(r'bduss|stoken|authorization|cookie|password|[?=&\r\n]',
                caseSensitive: false)
            .hasMatch(value)) {
          safe[entry.key] = '<redacted>';
        } else {
          safe[entry.key] = value.substring(0, value.length.clamp(0, 256));
        }
      }
    }
    final rawStack = stack?.toString().trim();
    final frames = rawStack
        ?.split('\n')
        .map((line) => line.trim())
        .map(_safeStackFrame)
        .whereType<String>()
        .take(40)
        .toList();
    if (stack != null ||
        event.startsWith('uncaught.') ||
        safe.containsKey('stateErrorKind')) {
      safe['stackStatus'] = switch (rawStack) {
        null => 'missing',
        '' => 'empty',
        _ when frames?.isEmpty == true => 'filtered',
        _ => 'captured',
      };
    }
    final line = jsonEncode({
      'schema': 2,
      'time': DateTime.now().toUtc().toIso8601String(),
      'sessionId': sessionId,
      'level': level,
      'event': event,
      'data': safe,
      if (snapshot != null) 'snapshot': _safeStructure(snapshot),
      if (frames != null && frames.isNotEmpty) 'stack': frames,
    });
    if (_pending.length >= 500) {
      _dropped++;
      return;
    }
    _pending.add('$line\n');
    if (!_available) return;
    if (level == 'error' || _pending.length >= 50) {
      if (!_flushScheduled) {
        _flushScheduled = true;
        unawaited(flush().whenComplete(() {
          _flushScheduled = false;
          if (_available && _pending.isNotEmpty) {
            _timer ??= Timer(const Duration(seconds: 1), () {
              _timer = null;
              unawaited(flush());
            });
          }
        }));
      }
    } else {
      _timer ??= Timer(const Duration(seconds: 1), () {
        _timer = null;
        unawaited(flush());
      });
    }
  }

  /// 协议侧传来的快照已脱敏，这里再次做结构过滤。
  void protocolException(String event, Map<String, Object?> data) {
    if (!recordingEnabled) return;
    // 私信长连接只记录失败与慢登录；成功事件不进日志，避免刷屏。
    const Set<String> chatEvents = <String>{
      'chat.login_failed',
      'chat.login_slow',
    };
    if (!chatEvents.contains(event) &&
        event != 'parser.unknown_content' &&
        event != 'parser.failed' &&
        event != 'protocol.failed') {
      return;
    }
    Map<String, Object?>? snapshot;
    if (event.startsWith('parser.')) {
      final key =
          '$event:${data['parser']}:${data['rawType']}:${data['tid']}:${data['pid']}';
      if (_unknownContent.contains(key) || _unknownContent.length >= 200) {
        return;
      }
      _unknownContent.add(key);
      snapshot = {
        'structure': _safeStructure(data['snapshot']),
        'stringsRedacted': true
      };
    }
    record(event,
        level: 'error',
        data: data,
        snapshot: snapshot,
        stack: data['stackTrace'] is StackTrace
            ? data['stackTrace'] as StackTrace
            : null);
  }

  static final RegExp _packageFramePattern = RegExp(
    r'^(#\d+)\s+(.+?)\s+\(((?:package:|dart:)[\w./:@+-]+)\)$',
  );
  static final RegExp _dartSymbolPattern =
      RegExp(r'^[\w.$<>=+*%&|^~!\[\]:/-]+(?: [\w.$<>=+*%&|^~!\[\]:/-]+)*$');
  static final RegExp _aotFramePattern = RegExp(
    r'^#\d+\s+abs\s+[0-9a-fA-F]+(?:\s+virt\s+[0-9a-fA-F]+)?(?:\s+[\w.$+<>:-]+)?$',
  );

  static String? _safeStackFrame(String line) {
    if (line.length > 1024) return null;
    if (_aotFramePattern.hasMatch(line)) return line;
    final match = _packageFramePattern.firstMatch(line);
    if (match == null) return null;
    if (_dartSymbolPattern.hasMatch(match[2]!)) return line;
    // 符号格式无法确认时仍保留包内位置，不写入原始符号。
    return '${match[1]} <symbol omitted> (${match[3]})';
  }

  static Object? _safeStructure(Object? input, [int depth = 0]) {
    if (depth > 12) return '<truncated>';
    if (input == null || input is bool) return input;
    if (input is num) return input.isFinite ? input : '<non-finite>';
    if (input is String) {
      return RegExp(
                  r'^<(?:redacted(?::length=\d+|:number)?|truncated|non-finite)>$')
              .hasMatch(input)
          ? input
          : '<redacted>';
    }
    if (input is List) {
      return input.take(12).map((v) => _safeStructure(v, depth + 1)).toList();
    }
    if (input is Map) {
      return {
        for (final entry in input.entries.take(32))
          if (entry.key is String &&
              RegExp(r'^[a-zA-Z_][a-zA-Z_0-9]{0,63}$')
                  .hasMatch(entry.key as String))
            entry.key as String:
                RegExp(r'cookie|token|bduss|tbs|auth|password|uid|portrait|user|phone|email|device|cuid|imei',
                            caseSensitive: false)
                        .hasMatch(entry.key as String)
                    ? '<redacted>'
                    : _safeStructure(entry.value, depth + 1),
      };
    }
    return '<redacted>';
  }

  Future<void> _serial(Future<void> Function() work) {
    final next = _tail.then((_) => work());
    // 日志故障不允许递归进入全局错误处理。
    final guarded = next.catchError((Object _) {});
    _tail = guarded;
    guarded.whenComplete(() {
      if (identical(_tail, guarded)) {
        _tail = Zone.root.run(() => Future<void>.value());
      }
    });
    return next;
  }

  Future<void> flush() {
    _timer?.cancel();
    _timer = null;
    return _serial(_write);
  }

  Future<void> _write() async {
    if (!_available || _pending.isEmpty) return;
    final lines = List<String>.of(_pending);
    _pending.clear();
    if (_dropped > 0) {
      lines.add('${jsonEncode({
            'schema': 2,
            'time': DateTime.now().toUtc().toIso8601String(),
            'sessionId': sessionId,
            'level': 'warning',
            'event': 'log.dropped',
            'data': {'dropped': _dropped}
          })}\n');
      _dropped = 0;
    }
    try {
      final batch = <int>[];
      Future<void> writeBatch() async {
        if (batch.isEmpty) return;
        await _current!.writeAsBytes(batch, mode: FileMode.append, flush: true);
        batch.clear();
      }

      for (final line in lines) {
        final bytes = utf8.encode(line);
        if (bytes.length > maxFileBytes) {
          _dropped++;
          continue;
        }
        if (_current == null || _bytes + bytes.length > maxFileBytes) {
          await writeBatch();
          _current = File(
              '${_directory!.path}/log-${DateTime.now().microsecondsSinceEpoch}-${_sequence++}.jsonl');
          _bytes = 0;
        }
        batch.addAll(bytes);
        _bytes += bytes.length;
      }
      await writeBatch();
      await _prune();
    } catch (_) {
      _available = false;
    }
  }

  Future<List<File>> _files() async {
    if (_directory == null) return [];
    final files = await _directory!
        .list()
        .where((f) =>
            f is File && RegExp(r'[/\\]log-\d+-\d+\.jsonl$').hasMatch(f.path))
        .cast<File>()
        .toList();
    files.sort((a, b) => a.path.compareTo(b.path));
    return files;
  }

  Future<void> _prune() async {
    final files = await _files();
    var total = 0;
    final cutoff = DateTime.now().subtract(retention);
    for (final file in files.reversed) {
      final stat = await file.stat();
      if (stat.modified.isBefore(cutoff) || total + stat.size > maxTotalBytes) {
        await file.delete();
        if (file.path == _current?.path) {
          _current = null;
          _bytes = 0;
        }
      } else {
        total += stat.size;
      }
    }
  }

  /// 与写入共用队列，返回稳定的字节快照。
  Future<Map<String, List<int>>> snapshot() async {
    if (!_available && _directory == null) {
      throw StateError('日志目录不可用');
    }
    final result = <String, List<int>>{};
    await _serial(() async {
      await _write();
      if (!_available) throw StateError('日志目录不可用');
      await _prune();
      for (final file in await _files()) {
        result[file.uri.pathSegments.last] = await file.readAsBytes();
      }
    });
    if (!_available) throw StateError('日志目录不可用');
    return result;
  }

  Future<int> sizeBytes() async {
    if (!_available && _directory == null) {
      throw StateError('日志目录不可用');
    }
    var total = 0;
    await _serial(() async {
      await _write();
      if (!_available) throw StateError('日志目录不可用');
      await _prune();
      for (final file in await _files()) {
        total += (await file.stat()).size;
      }
    });
    if (!_available) throw StateError('日志目录不可用');
    return total;
  }

  /// 读取并解析本地已脱敏的 JSON Lines 日志概览，供诊断界面展示。
  ///
  /// 传入 [maxEntries] 时仅完整解码最新的若干条记录，其余分片做轻量计数；
  /// 非空日志统一在后台 isolate 解析。
  Future<DiagnosticLogOverview> inspect({int? maxEntries}) async {
    final files = await snapshot();
    if (files.isEmpty) {
      return DiagnosticLogOverview(
        available: true,
        recordingEnabled: recordingEnabled,
        totalBytes: 0,
        shards: const <DiagnosticLogShard>[],
        entries: const <DiagnosticLogEntry>[],
        totalEntryCount: 0,
        errorCount: 0,
        warningCount: 0,
      );
    }
    final payload = _InspectPayload(
      files: files,
      recordingEnabled: recordingEnabled,
      maxEntries: maxEntries,
    );
    return compute(_parseInspectPayload, payload);
  }

  Future<void> clear() => _serial(() async {
        _pending.clear();
        _timer?.cancel();
        _timer = null;
        for (final file in await _files()) {
          await file.delete();
        }
        _current = null;
        _bytes = 0;
        _dropped = 0;
        _unknownContent.clear();
      });
}

/// 单个本地 `.jsonl` 日志分片的元信息。
class DiagnosticLogShard {
  const DiagnosticLogShard({
    required this.name,
    required this.bytes,
    required this.entryCount,
  });

  final String name;
  final int bytes;
  final int entryCount;
}

/// 解析后的单条脱敏日志记录。
class DiagnosticLogEntry {
  const DiagnosticLogEntry({
    required this.shardName,
    required this.time,
    required this.sessionId,
    required this.level,
    required this.event,
    required this.data,
    this.snapshot,
    this.stack = const <String>[],
    required this.rawJson,
  });

  final String shardName;
  final DateTime? time;
  final String sessionId;
  final String level;
  final String event;
  final Map<String, Object?> data;
  final Map<String, Object?>? snapshot;
  final List<String> stack;
  final Map<String, Object?> rawJson;
}

/// 本地诊断日志只读概览快照。
class DiagnosticLogOverview {
  const DiagnosticLogOverview({
    required this.available,
    required this.recordingEnabled,
    required this.totalBytes,
    required this.shards,
    required this.entries,
    int? totalEntryCount,
    int? errorCount,
    int? warningCount,
  })  : _totalEntryCount = totalEntryCount,
        _errorCount = errorCount,
        _warningCount = warningCount;

  final bool available;
  final bool recordingEnabled;
  final int totalBytes;
  final List<DiagnosticLogShard> shards;
  final List<DiagnosticLogEntry> entries;
  final int? _totalEntryCount;
  final int? _errorCount;
  final int? _warningCount;

  int get totalEntryCount => _totalEntryCount ?? entries.length;

  bool get hasMoreEntries => totalEntryCount > entries.length;

  int get errorCount =>
      _errorCount ??
      entries.where((e) => e.level.toLowerCase() == 'error').length;

  int get warningCount =>
      _warningCount ??
      entries.where((e) => e.level.toLowerCase() != 'error').length;
}

class _InspectPayload {
  const _InspectPayload({
    required this.files,
    required this.recordingEnabled,
    this.maxEntries,
  });

  final Map<String, List<int>> files;
  final bool recordingEnabled;
  final int? maxEntries;
}

DiagnosticLogOverview _parseInspectPayload(_InspectPayload payload) {
  final shards = <DiagnosticLogShard>[];
  final entries = <DiagnosticLogEntry>[];
  var totalBytes = 0;
  var totalEntryCount = 0;
  var errorCount = 0;
  var warningCount = 0;
  final maxEntries = payload.maxEntries;

  for (final entry in payload.files.entries.toList().reversed) {
    totalBytes += entry.value.length;
    final text = utf8.decode(entry.value, allowMalformed: true);
    final lines = const LineSplitter().convert(text);
    var shardEntries = 0;

    for (final line in lines.reversed) {
      final trimmed = line.trim();
      if (trimmed.isEmpty) continue;

      if (maxEntries != null && entries.length >= maxEntries) {
        if (trimmed.startsWith('{') && trimmed.contains('"event":')) {
          shardEntries++;
          totalEntryCount++;
          if (trimmed.contains('"level":"warning"')) {
            warningCount++;
          } else {
            errorCount++;
          }
        }
        continue;
      }

      try {
        final decoded = jsonDecode(trimmed);
        if (decoded is! Map) continue;
        final rawJson = Map<String, Object?>.from(decoded);
        final event = rawJson['event']?.toString();
        if (event == null || event.isEmpty) continue;
        final timeRaw = rawJson['time']?.toString();
        final time = timeRaw == null ? null : DateTime.tryParse(timeRaw);
        final dataRaw = rawJson['data'];
        final data = dataRaw is Map
            ? Map<String, Object?>.from(dataRaw)
            : const <String, Object?>{};
        final snapRaw = rawJson['snapshot'];
        final snap = snapRaw is Map ? Map<String, Object?>.from(snapRaw) : null;
        final stackRaw = rawJson['stack'];
        final stack = stackRaw is List
            ? stackRaw.map((e) => e.toString()).toList(growable: false)
            : const <String>[];
        final level = rawJson['level']?.toString() ?? 'error';

        entries.add(DiagnosticLogEntry(
          shardName: entry.key,
          time: time,
          sessionId: rawJson['sessionId']?.toString() ?? '',
          level: level,
          event: event,
          data: data,
          snapshot: snap,
          stack: stack,
          rawJson: rawJson,
        ));
        shardEntries++;
        totalEntryCount++;
        if (level.toLowerCase() == 'error') {
          errorCount++;
        } else {
          warningCount++;
        }
      } catch (_) {
        // 跳过局部损坏行，不影响其余记录展示与诊断包导出。
      }
    }

    shards.add(DiagnosticLogShard(
      name: entry.key,
      bytes: entry.value.length,
      entryCount: shardEntries,
    ));
  }

  entries.sort((a, b) {
    final at = a.time;
    final bt = b.time;
    if (at == null && bt == null) return 0;
    if (at == null) return 1;
    if (bt == null) return -1;
    return bt.compareTo(at);
  });

  return DiagnosticLogOverview(
    available: true,
    recordingEnabled: payload.recordingEnabled,
    totalBytes: totalBytes,
    shards: shards,
    entries: entries,
    totalEntryCount: totalEntryCount,
    errorCount: errorCount,
    warningCount: warningCount,
  );
}
