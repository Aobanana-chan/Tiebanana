import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:tiebanana/shared/layout/app_breakpoints.dart';
import 'package:tiebanana/shared/media/img_explorer.dart';
import 'package:tiebanana/shared/theme/tiebanana_tokens.dart';
import 'package:tiebanana/shared/widgets/windows_right_click_back.dart';

/// 吧广播配图预览：窄屏沿用全屏图片浏览，桌面端（`>= 720dp`）弹出居中灯箱，
/// 支持滚轮/按钮缩放与 `Esc` 关闭，避免强行跳出当前广播上下文。
Future<void> showBroadcastImageLightbox(
  BuildContext context, {
  required String url,
  String title = '',
  String forumName = '',
  bool? desktop,
}) async {
  if (url.isEmpty) return;
  final bool isDesktop =
      desktop ?? MediaQuery.sizeOf(context).width >= AppBreakpoints.compactMax;
  if (!isDesktop) {
    await Navigator.of(context).push(
      ImageExplorerRoute(
        builder: (_) => ZoomedImgExplorer(
          imgUrls: <String>[url],
          heroTagSalt: 'broadcast-$url',
        ),
      ),
    );
    return;
  }

  final TiebananaTokens tokens = TiebananaTokens.of(context);
  await showDialog<void>(
    context: context,
    barrierColor: tokens.imageScrim.withValues(alpha: 0.56),
    builder: (BuildContext dialogContext) => _DesktopBroadcastLightbox(
      url: url,
      title: title,
      forumName: forumName,
    ),
  );
}

class _DesktopBroadcastLightbox extends StatefulWidget {
  const _DesktopBroadcastLightbox({
    required this.url,
    required this.title,
    required this.forumName,
  });

  final String url;
  final String title;
  final String forumName;

  @override
  State<_DesktopBroadcastLightbox> createState() =>
      _DesktopBroadcastLightboxState();
}

class _DesktopBroadcastLightboxState extends State<_DesktopBroadcastLightbox> {
  final TransformationController _transform = TransformationController();
  double _scale = 1.0;
  ImageStream? _imageStream;
  ImageStreamListener? _imageListener;
  Size? _imageSize;
  Size _viewportSize = Size.zero;
  Offset? _doubleTapLocalPosition;

  @override
  void initState() {
    super.initState();
    _resolveImageSize();
  }

  @override
  void didUpdateWidget(covariant _DesktopBroadcastLightbox oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url) {
      _imageSize = null;
      _resolveImageSize();
    }
  }

  @override
  void dispose() {
    if (_imageStream != null && _imageListener != null) {
      _imageStream!.removeListener(_imageListener!);
    }
    _transform.dispose();
    super.dispose();
  }

  void _resolveImageSize() {
    if (_imageStream != null && _imageListener != null) {
      _imageStream!.removeListener(_imageListener!);
    }
    final ImageStream stream =
        NetworkImage(widget.url).resolve(ImageConfiguration.empty);
    final ImageStreamListener listener = ImageStreamListener(
      (ImageInfo info, bool _) {
        final Size next = Size(
          info.image.width / info.scale,
          info.image.height / info.scale,
        );
        if (!mounted || next == _imageSize) return;
        setState(() => _imageSize = next);
      },
      onError: (_, __) {},
    );
    _imageStream = stream;
    _imageListener = listener;
    stream.addListener(listener);
  }

  ({double maxScale, double doubleTapScale}) _zoomScales(Size viewportSize) {
    final Size? img = _imageSize;
    if (img == null || viewportSize.isEmpty) {
      return (maxScale: 5.0, doubleTapScale: 2.5);
    }
    return computeImageZoomScales(
      imageSize: img,
      viewportSize: viewportSize,
    );
  }

  void _setScale(double next, {Offset? focalPoint}) {
    final double maxScale = _zoomScales(_viewportSize).maxScale;
    final double clamped = next.clamp(1.0, maxScale).toDouble();
    final Matrix4 matrix = computeAnchoredZoomMatrix(
      current: _transform.value,
      nextScale: clamped,
      maxScale: maxScale,
      viewportSize: _viewportSize,
      focalPoint: focalPoint,
    );
    _transform.value = matrix;
    setState(() => _scale = matrix.getMaxScaleOnAxis());
  }

  @override
  Widget build(BuildContext context) {
    final TiebananaTokens tokens = TiebananaTokens.of(context);
    final Size size = MediaQuery.sizeOf(context);
    final String titleText =
        widget.title.trim().isNotEmpty ? widget.title.trim() : '广播配图预览';
    final String forumText = widget.forumName.trim();
    final String forumLabel = forumText.isEmpty
        ? ''
        : (forumText.endsWith('吧') ? forumText : '$forumText吧');
    final double viewerHeight = (size.height * 0.52).clamp(240.0, 420.0);

    return Dialog(
      backgroundColor: tokens.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 18,
      insetPadding: const EdgeInsets.all(24),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: tokens.line),
      ),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 760,
          maxHeight: size.height * 0.86,
        ),
        child: LayoutBuilder(
          builder: (BuildContext context, BoxConstraints constraints) {
            final Size viewportSize = Size(
              math.max(0.0, constraints.maxWidth - 36),
              viewerHeight,
            );
            _viewportSize = viewportSize;
            final ({double maxScale, double doubleTapScale}) scales =
                _zoomScales(viewportSize);
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Container(
                  padding: const EdgeInsets.fromLTRB(18, 12, 10, 12),
                  decoration: BoxDecoration(
                    border: Border(bottom: BorderSide(color: tokens.line)),
                  ),
                  child: Row(
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          titleText,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style:
                              Theme.of(context).textTheme.titleSmall?.copyWith(
                                    color: tokens.textPrimary,
                                    fontSize: 14.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                        ),
                      ),
                      IconButton(
                        tooltip: '关闭 (Esc)',
                        onPressed: () => Navigator.of(context).pop(),
                        icon: Icon(Icons.close_rounded,
                            size: 18, color: tokens.textTertiary),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 16, 18, 12),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(14),
                    child: Container(
                      height: viewerHeight,
                      color: const Color(0xFF0E1218),
                      child: Listener(
                        onPointerSignal: (PointerSignalEvent event) {
                          if (event is PointerScrollEvent) {
                            final double factor =
                                event.scrollDelta.dy < 0 ? 1.2 : 1 / 1.2;
                            _setScale(_scale * factor,
                                focalPoint: event.localPosition);
                          }
                        },
                        child: RightClickBackRegion(
                          behavior: RightClickBackBehavior.allowCanvas,
                          child: GestureDetector(
                            onDoubleTapDown: (TapDownDetails details) =>
                                _doubleTapLocalPosition = details.localPosition,
                            onDoubleTap: () => _setScale(
                              _scale > 1.01 ? 1.0 : scales.doubleTapScale,
                              focalPoint: _doubleTapLocalPosition,
                            ),
                            child: InteractiveViewer(
                              transformationController: _transform,
                              minScale: 1.0,
                              maxScale: scales.maxScale,
                              onInteractionEnd: (_) {
                                final double current =
                                    _transform.value.getMaxScaleOnAxis();
                                if (mounted) setState(() => _scale = current);
                              },
                              child: Center(
                                child: Image.network(
                                  widget.url,
                                  fit: BoxFit.contain,
                                  errorBuilder: (BuildContext context,
                                      Object error, StackTrace? stack) {
                                    return Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: <Widget>[
                                        Icon(Icons.broken_image_outlined,
                                            size: 32, color: Colors.white54),
                                        const SizedBox(height: 8),
                                        const Text(
                                          '图片未能加载',
                                          style: TextStyle(
                                              color: Colors.white60,
                                              fontSize: 12),
                                        ),
                                      ],
                                    );
                                  },
                                  loadingBuilder: (BuildContext context,
                                      Widget child,
                                      ImageChunkEvent? progress) {
                                    if (progress == null) return child;
                                    return const Center(
                                      child: SizedBox(
                                        width: 24,
                                        height: 24,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                          color: Colors.white70,
                                        ),
                                      ),
                                    );
                                  },
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 0, 18, 14),
                  child: Row(
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          forumLabel.isEmpty
                              ? '按 Esc 或点击空白处关闭'
                              : '来源：$forumLabel',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: tokens.textSecondary,
                            fontSize: 12,
                          ),
                        ),
                      ),
                      _ZoomBtn(
                        label: '-',
                        tooltip: '缩小',
                        onTap: _scale > 1.01
                            ? () =>
                                _setScale(math.min(_scale - 0.25, _scale / 1.25))
                            : null,
                      ),
                      SizedBox(
                        width: 56,
                        child: Text(
                          '${(_scale * 100).round()}%',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: tokens.textSecondary,
                            fontSize: 12,
                            fontFeatures: const <FontFeature>[
                              FontFeature.tabularFigures(),
                            ],
                          ),
                        ),
                      ),
                      _ZoomBtn(
                        label: '+',
                        tooltip: '放大',
                        onTap: _scale < scales.maxScale - 0.01
                            ? () =>
                                _setScale(math.max(_scale + 0.25, _scale * 1.25))
                            : null,
                      ),
                      const SizedBox(width: 6),
                      _ZoomBtn(
                        label: '1:1',
                        tooltip: '重置缩放',
                        onTap: _scale != 1.0 ? () => _setScale(1.0) : null,
                      ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _ZoomBtn extends StatelessWidget {
  const _ZoomBtn({
    required this.label,
    required this.tooltip,
    required this.onTap,
  });

  final String label;
  final String tooltip;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final TiebananaTokens tokens = TiebananaTokens.of(context);
    return Tooltip(
      message: tooltip,
      child: OutlinedButton(
        onPressed: onTap,
        style: OutlinedButton.styleFrom(
          foregroundColor: tokens.textPrimary,
          side: BorderSide(color: tokens.line),
          minimumSize: const Size(32, 28),
          padding: const EdgeInsets.symmetric(horizontal: 10),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
          textStyle:
              const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
        ),
        child: Text(label),
      ),
    );
  }
}
