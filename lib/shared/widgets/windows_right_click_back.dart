import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:tiebanana/core/platform/platform_capabilities.dart';

/// 右键空白区域返回行为标记。
enum RightClickBackBehavior {
  /// 允许作为「非按钮画布」触发右键返回（如全屏图片预览、全屏视频播放画布），
  /// 跳过外层用于显隐控制栏的普通点击 `GestureDetector`，但仍尊重其内部更深层的按钮。
  allowCanvas,

  /// 明确阻止在此区域触发右键返回（如内嵌网页、裁切画布）。
  block,
}

/// 标记子树对 Windows 鼠标右键空白返回的处理策略。
class RightClickBackRegion extends StatelessWidget {
  const RightClickBackRegion({
    super.key,
    required this.behavior,
    required this.child,
  });

  final RightClickBackBehavior behavior;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return MetaData(
      metaData: behavior,
      behavior: HitTestBehavior.translucent,
      child: child,
    );
  }
}

/// 判断命中路径 [path] 是否属于可触发右键返回的空白或非按钮画布区域。
///
/// 路径需按命中测试结果从最深层（前景）到最浅层（背景）排列。
bool isRightClickBackBlankTarget(Iterable<HitTestEntry> path) {
  bool hasSoftTap = false;
  bool allowCanvas = false;

  for (final HitTestEntry entry in path) {
    final HitTestTarget target = entry.target;

    if (target is RenderMetaData) {
      final Object? data = target.metaData;
      if (data == RightClickBackBehavior.block) {
        return false;
      }
      if (data == RightClickBackBehavior.allowCanvas) {
        allowCanvas = true;
      }
    }

    if (target is TextSpan && target.recognizer != null) {
      return false;
    }

    if (target is RenderEditable) {
      return false;
    }

    if (target is RenderMouseRegion) {
      final MouseCursor cursor = target.cursor;
      if (_isInteractiveCursor(cursor)) {
        return false;
      }
    }

    if (target is RenderSemanticsGestureHandler) {
      if (target.onTap != null || target.onLongPress != null) {
        hasSoftTap = true;
      }
    }

    if (target is RenderSemanticsAnnotations) {
      final SemanticsProperties props = target.properties;
      if (props.button == true ||
          props.link == true ||
          props.textField == true ||
          props.slider == true ||
          props.toggled != null ||
          props.checked != null ||
          props.onIncrease != null ||
          props.onDecrease != null ||
          props.onCopy != null ||
          props.onCut != null ||
          props.onPaste != null) {
        return false;
      }
      if (props.onTap != null || props.onLongPress != null) {
        hasSoftTap = true;
      }
    }
  }

  if (hasSoftTap && !allowCanvas) {
    return false;
  }
  return true;
}

bool _isInteractiveCursor(MouseCursor cursor) {
  return cursor == SystemMouseCursors.click ||
      cursor == SystemMouseCursors.text ||
      cursor == SystemMouseCursors.grab ||
      cursor == SystemMouseCursors.grabbing ||
      cursor == SystemMouseCursors.move ||
      cursor == SystemMouseCursors.resizeLeftRight ||
      cursor == SystemMouseCursors.resizeUpDown ||
      cursor == SystemMouseCursors.resizeColumn ||
      cursor == SystemMouseCursors.resizeRow ||
      cursor == SystemMouseCursors.resizeUpLeftDownRight ||
      cursor == SystemMouseCursors.resizeUpRightDownLeft ||
      cursor == SystemMouseCursors.resizeUp ||
      cursor == SystemMouseCursors.resizeDown ||
      cursor == SystemMouseCursors.resizeLeft ||
      cursor == SystemMouseCursors.resizeRight;
}

/// Windows 端鼠标右键点击空白区域（或预览页的非按钮区域）时触发后退。
class WindowsRightClickBack extends StatefulWidget {
  const WindowsRightClickBack({
    super.key,
    required this.navigatorKey,
    required this.child,
    this.currentRoute,
  });

  final GlobalKey<NavigatorState> navigatorKey;
  final Route<dynamic>? Function()? currentRoute;
  final Widget child;

  @override
  State<WindowsRightClickBack> createState() => _WindowsRightClickBackState();
}

class _WindowsRightClickBackState extends State<WindowsRightClickBack> {
  static const double _maxClickDistance = 12.0;
  static const Duration _popCooldownDuration = Duration(milliseconds: 280);

  _PendingSecondaryClick? _pending;
  bool _popCooldown = false;
  Timer? _cooldownTimer;

  @override
  void dispose() {
    _cooldownTimer?.cancel();
    super.dispose();
  }

  void _startCooldown() {
    _cooldownTimer?.cancel();
    _popCooldown = true;
    _cooldownTimer = Timer(_popCooldownDuration, () {
      _popCooldown = false;
    });
  }

  void _onPointerDown(PointerDownEvent event) {
    if (!isWindows || _popCooldown) return;
    if (event.kind != PointerDeviceKind.mouse) return;
    if (event.buttons != kSecondaryMouseButton) return;
    _pending = _PendingSecondaryClick(
      pointer: event.pointer,
      downPosition: event.position,
    );
  }

  void _onPointerMove(PointerMoveEvent event) {
    final _PendingSecondaryClick? pending = _pending;
    if (pending == null || pending.pointer != event.pointer) return;
    if (event.buttons != kSecondaryMouseButton ||
        (event.position - pending.downPosition).distance > _maxClickDistance) {
      _pending = null;
    }
  }

  void _onPointerCancel(PointerCancelEvent event) {
    if (_pending?.pointer == event.pointer) {
      _pending = null;
    }
  }

  void _onPointerUp(PointerUpEvent event) {
    final _PendingSecondaryClick? pending = _pending;
    if (pending == null || pending.pointer != event.pointer) return;
    _pending = null;

    if (!isWindows || _popCooldown) return;
    if (event.kind != PointerDeviceKind.mouse) return;
    if ((event.position - pending.downPosition).distance > _maxClickDistance) {
      return;
    }

    final NavigatorState? navigator = widget.navigatorKey.currentState;
    if (navigator == null || !navigator.canPop()) return;

    final Route<dynamic>? topRoute = widget.currentRoute?.call();
    if (topRoute != null) {
      if (!topRoute.isCurrent) return;
      if (topRoute is PopupRoute<dynamic> && !topRoute.barrierDismissible) {
        return;
      }
    }

    if (!_isBlankAt(pending.downPosition, event.viewId)) return;
    if (event.position != pending.downPosition &&
        !_isBlankAt(event.position, event.viewId)) {
      return;
    }

    _startCooldown();
    unawaited(navigator.maybePop());
  }

  bool _isBlankAt(Offset position, int viewId) {
    final HitTestResult result = HitTestResult();
    WidgetsBinding.instance.hitTestInView(result, position, viewId);
    return isRightClickBackBlankTarget(result.path);
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: _onPointerDown,
      onPointerMove: _onPointerMove,
      onPointerUp: _onPointerUp,
      onPointerCancel: _onPointerCancel,
      child: widget.child,
    );
  }
}

class _PendingSecondaryClick {
  const _PendingSecondaryClick({
    required this.pointer,
    required this.downPosition,
  });

  final int pointer;
  final Offset downPosition;
}
