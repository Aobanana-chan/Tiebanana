import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:extended_image/extended_image.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:file_picker/file_picker.dart';
import 'package:tiebanana/core/platform/platform_capabilities.dart';
import 'package:tiebanana/app/global.dart';
import 'package:tiebanana/core/cache/post_image_provider.dart';
import 'package:tiebanana/shared/media/post_image.dart';
import 'package:tiebanana/shared/theme/tiebanana_seed.dart';
import 'package:tiebanana/shared/theme/tiebanana_theme.dart';
import 'package:tiebanana/shared/widgets/windows_right_click_back.dart';

// 媒体覆盖层固定黑底，控件使用白色。
const _ink = Colors.white;
const _backdrop = Colors.black;
const _placeholder = Color(0xFF1B1B1F);

/// 根据图片与视口尺寸计算缩放上限和双击目标倍率。
///
/// 长图在 `BoxFit.contain` 下初始短边极窄，固定 `2.5x`/`5x` 会导致放大后依然无法阅读；
/// 按视口短边补足双击倍率，并按铺满视口所需倍率放宽最大缩放上限。
({double maxScale, double doubleTapScale}) computeImageZoomScales({
  required Size imageSize,
  required Size viewportSize,
  double defaultMaxScale = 5.0,
  double defaultDoubleTapScale = 2.5,
  double maxScaleCap = 200.0,
}) {
  if (imageSize.isEmpty || viewportSize.isEmpty) {
    return (
      maxScale: defaultMaxScale,
      doubleTapScale: defaultDoubleTapScale,
    );
  }
  final fitted =
      applyBoxFit(BoxFit.contain, imageSize, viewportSize).destination;
  if (fitted.width <= 0 || fitted.height <= 0) {
    return (
      maxScale: defaultMaxScale,
      doubleTapScale: defaultDoubleTapScale,
    );
  }
  final fillWidthScale = viewportSize.width / fitted.width;
  final fillHeightScale = viewportSize.height / fitted.height;
  final coverScale = math.max(fillWidthScale, fillHeightScale);
  final maxScale = math
      .max(defaultMaxScale, coverScale * 2.5)
      .clamp(defaultMaxScale, maxScaleCap)
      .toDouble();
  final targetSpan = math.min(viewportSize.width, viewportSize.height);
  final fitSpanScale = targetSpan / fitted.shortestSide;
  final doubleTapScale = math
      .max(defaultDoubleTapScale, fitSpanScale)
      .clamp(defaultDoubleTapScale, maxScale)
      .toDouble();
  return (maxScale: maxScale, doubleTapScale: doubleTapScale);
}

/// 计算围绕视口内指定锚点缩放到目标倍率后的变换矩阵，并将平移限制在视口边界内。
Matrix4 computeAnchoredZoomMatrix({
  required Matrix4 current,
  required double nextScale,
  required double maxScale,
  required Size viewportSize,
  Offset? focalPoint,
}) {
  final clamped = nextScale.clamp(1.0, maxScale).toDouble();
  if (clamped <= 1.001) return Matrix4.identity();
  final w = viewportSize.width;
  final h = viewportSize.height;
  final oldScale = current.getMaxScaleOnAxis();
  if (w <= 0 || h <= 0 || oldScale <= 0) {
    return Matrix4.diagonal3Values(clamped, clamped, 1.0);
  }
  final tx = current.storage[12];
  final ty = current.storage[13];
  final focal = focalPoint ?? Offset(w / 2, h / 2);
  final cx = (focal.dx - tx) / oldScale;
  final cy = (focal.dy - ty) / oldScale;
  final newTx = (focal.dx - cx * clamped).clamp(w * (1 - clamped), 0.0);
  final newTy = (focal.dy - cy * clamped).clamp(h * (1 - clamped), 0.0);
  return Matrix4.diagonal3Values(clamped, clamped, 1.0)
    ..setTranslationRaw(newTx, newTy, 0.0);
}

/// 图片由 Hero 展开/回缩，背景与控件单独淡入淡出。
class ImageExplorerRoute extends PageRouteBuilder<void> {
  ImageExplorerRoute({required WidgetBuilder builder})
      : super(
          transitionDuration: const Duration(milliseconds: 220),
          reverseTransitionDuration: const Duration(milliseconds: 220),
          pageBuilder: (context, animation, secondaryAnimation) =>
              builder(context),
          transitionsBuilder: (context, animation, secondaryAnimation, child) =>
              FadeTransition(opacity: animation, child: child),
        );
}

/// 头像等单图入口，与贴内多图共用同一套浏览界面。
class ImgExplorer extends StatelessWidget {
  final String heroTagSalt;

  /// 固定回到点击入口，切页或切换预览图/原图时保持不变。
  final Object? heroTag;
  final String imgUrl;
  final String? highQualityUrl;

  const ImgExplorer({
    super.key,
    required this.imgUrl,
    this.highQualityUrl,
    required this.heroTagSalt,
    this.heroTag,
  });

  @override
  Widget build(BuildContext context) => ZoomedImgExplorer(
        imgUrls: [imgUrl],
        highQualityUrls: [highQualityUrl],
        heroTagSalt: heroTagSalt,
        heroTag: heroTag,
      );
}

class ZoomedImgExplorer extends StatefulWidget {
  final List<String> imgUrls;
  final List<String?>? highQualityUrls;
  final ExtendedPageController? pageController;
  final int index;
  final String heroTagSalt;
  final Object? heroTag;

  const ZoomedImgExplorer({
    super.key,
    required this.imgUrls,
    this.pageController,
    this.index = 0,
    this.highQualityUrls,
    required this.heroTagSalt,
    this.heroTag,
  });

  @override
  State<ZoomedImgExplorer> createState() => _ZoomedImgExplorerState();
}

class _ZoomedImgExplorerState extends State<ZoomedImgExplorer> {
  late final ExtendedPageController _pages;
  final _thumbnails = ScrollController();
  final _originals = <int>{};
  final _failedOriginals = <int>{};
  final _loaded = <String, int?>{};
  final _gestures = <int, GlobalKey<ExtendedImageGestureState>>{};
  final _pointerDownPositions = <int, Offset>{};
  final _pointerLastPositions = <int, Offset>{};
  final _pointerMaxAbsDy = <int, double>{};
  late int _current;
  late final Object? _heroTag;
  bool _saving = false;
  bool _controlsVisible = true;
  bool _thumbnailsVisible = false;

  void _trackPointerEvent(PointerEvent event) {
    if (event is PointerDownEvent) {
      _pointerDownPositions[event.pointer] = event.position;
      _pointerLastPositions[event.pointer] = event.position;
      _pointerMaxAbsDy[event.pointer] = 0.0;
    } else if (event is PointerMoveEvent) {
      _pointerLastPositions[event.pointer] = event.position;
      final down = _pointerDownPositions[event.pointer];
      if (down != null) {
        final absDy = (event.position.dy - down.dy).abs();
        final prev = _pointerMaxAbsDy[event.pointer] ?? 0.0;
        if (absDy > prev) _pointerMaxAbsDy[event.pointer] = absDy;
      }
    } else if (event is PointerPanZoomStartEvent) {
      _pointerDownPositions[event.pointer] = Offset.zero;
      _pointerLastPositions[event.pointer] = Offset.zero;
      _pointerMaxAbsDy[event.pointer] = 0.0;
    } else if (event is PointerPanZoomUpdateEvent) {
      _pointerLastPositions[event.pointer] = event.pan;
      final absDy = event.pan.dy.abs();
      final prev = _pointerMaxAbsDy[event.pointer] ?? 0.0;
      if (absDy > prev) _pointerMaxAbsDy[event.pointer] = absDy;
    } else if (event is PointerUpEvent ||
        event is PointerCancelEvent ||
        event is PointerPanZoomEndEvent) {
      _pointerDownPositions.remove(event.pointer);
      _pointerLastPositions.remove(event.pointer);
      _pointerMaxAbsDy.remove(event.pointer);
    }
  }

  bool _shouldAcceptPageDrag(Map<int, VelocityTracker> pointers) {
    if (pointers.length != 1) return false;
    final details = _gestures[_current]?.currentState?.gestureDetails;
    final scale = details?.totalScale ?? 1.0;
    if (scale <= 1.001) return true;
    if (widget.imgUrls.length <= 1) return false;

    final pointerId = pointers.keys.first;
    final down = _pointerDownPositions[pointerId];
    final last = _pointerLastPositions[pointerId];
    if (down == null || last == null) return false;

    final delta = last - down;
    final maxAbsDy = _pointerMaxAbsDy[pointerId] ?? delta.dy.abs();
    // 放大状态下仅在明确水平滑动且当前方向已无可平移空间时才触发翻页，
    // 避免上下或斜向拖动浏览大图时误切页。
    if (delta.dx.abs() <= math.max(delta.dy.abs(), maxAbsDy) * 1.5) {
      return false;
    }

    final dest = details?.destinationRect;
    final layout = details?.layoutRect;
    if (dest == null || layout == null) return true;

    const edgeEpsilon = 0.5;
    if (delta.dx < 0) {
      return dest.right <= layout.right + edgeEpsilon;
    }
    if (delta.dx > 0) {
      return dest.left >= layout.left - edgeEpsilon;
    }
    return false;
  }

  String? _original(int index) {
    final urls = widget.highQualityUrls;
    if (urls == null || index >= urls.length) return null;
    final url = urls[index]?.trim();
    return url == null || url.isEmpty ? null : url;
  }

  String _source(int index) {
    final original = _original(index);
    // Opening the viewer in a data-saving mode should reuse the displayed
    // image. Only an explicit request (or a cached original) upgrades it.
    final autoOriginal = Global.setting.pictureLoadSetting == 2;
    return original != null &&
            !_failedOriginals.contains(index) &&
            (autoOriginal || _originals.contains(index))
        ? original
        : widget.imgUrls[index];
  }

  @override
  void initState() {
    super.initState();
    _current = widget.imgUrls.isEmpty
        ? 0
        : (widget.pageController?.initialPage ?? widget.index)
            .clamp(0, widget.imgUrls.length - 1);
    _pages =
        widget.pageController ?? ExtendedPageController(initialPage: _current);
    _heroTag = widget.heroTag ??
        (widget.imgUrls.isEmpty
            ? null
            : widget.imgUrls[_current] + widget.heroTagSalt);
    for (var i = 0; i < widget.imgUrls.length; i++) {
      final url = _original(i);
      if (url == null || url == widget.imgUrls[i]) continue;
      if (PaintingBinding.instance.imageCache
          .statusForKey(PostImageProvider(url))
          .keepAlive) {
        _originals.add(i);
      } else {
        _checkCachedOriginal(i, url);
      }
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _revealThumbnail());
  }

  Future<void> _checkCachedOriginal(int index, String url) async {
    final length = await PostImageProvider(url).cachedLength();
    if (!mounted || length == null || _original(index) != url) return;
    setState(() => _originals.add(index));
  }

  @override
  void dispose() {
    if (widget.pageController == null) _pages.dispose();
    _thumbnails.dispose();
    super.dispose();
  }

  void _revealThumbnail() {
    if (!mounted || !_thumbnails.hasClients) return;
    final position = _thumbnails.position;
    final target = (8 + _current * 52 + 24 - position.viewportDimension / 2)
        .clamp(0.0, position.maxScrollExtent);
    _thumbnails.animateTo(target,
        duration: const Duration(milliseconds: 180), curve: Curves.easeOut);
  }

  void _toggleThumbnails() {
    setState(() => _thumbnailsVisible = !_thumbnailsVisible);
    WidgetsBinding.instance.addPostFrameCallback((_) => _revealThumbnail());
  }

  Widget _chrome(Widget child) => IgnorePointer(
        ignoring: !_controlsVisible,
        child: AnimatedOpacity(
          opacity: _controlsVisible ? 1 : 0,
          duration: const Duration(milliseconds: 160),
          child: child,
        ),
      );

  ButtonStyle get _overlayButtonStyle => TextButton.styleFrom(
        foregroundColor: _ink,
        disabledForegroundColor: _ink.withValues(alpha: .6),
        backgroundColor: _backdrop.withValues(alpha: .36),
        minimumSize: const Size(48, 44),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
        shape: StadiumBorder(
          side: BorderSide(color: _ink.withValues(alpha: .1)),
        ),
      );

  Widget _glass(Widget child, {double radius = 24}) => ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
          child: child,
        ),
      );

  void _viewOriginal() => setState(() {
        _failedOriginals.remove(_current);
        _originals.add(_current);
      });

  void _message(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _save() async {
    if (_saving || widget.imgUrls.isEmpty) return;
    // 保存动作锁定点击时的图片，切页不改变正在保存的目标。
    final url = _original(_current) ?? widget.imgUrls[_current];
    setState(() => _saving = true);
    try {
      if (isDesktop) {
        final data = await getNetworkImageData(url);
        if (data == null || data.isEmpty) throw StateError('图片下载失败');
        // 根据文件头保留实际格式，避免 GIF/PNG 被误标为 JPEG。
        final extension = data.length >= 4 && data[0] == 0x89 && data[1] == 0x50
            ? 'png'
            : data.length >= 3 && data[0] == 0x47 && data[1] == 0x49
                ? 'gif'
                : data.length >= 12 && data[8] == 0x57 && data[9] == 0x45
                    ? 'webp'
                    : 'jpg';
        final path = await FilePicker.saveFile(
            dialogTitle: '保存图片',
            fileName: '${keyToMd5(url)}.$extension',
            bytes: data,
            mimeType: 'image/${extension == 'jpg' ? 'jpeg' : extension}');
        if (path == null) return;
        _message('图片已保存');
        return;
      }
      final permission = await PhotoManager.requestPermissionExtend(
        requestOption: const PermissionRequestOption(
          iosAccessLevel: IosAccessLevel.addOnly,
          androidPermission: AndroidPermission(
            type: RequestType.image,
            mediaLocation: false,
          ),
        ),
      );
      if (!permission.isAuth && !permission.hasAccess) {
        _message('需要相册权限才能保存图片，请在系统设置中允许');
        return;
      }
      final data = await getNetworkImageData(url);
      if (data == null || data.isEmpty) throw StateError('图片下载失败');
      await PhotoManager.editor.saveImage(data,
          filename: '${keyToMd5(url)}.jpg', title: keyToMd5(url));
      _message('图片已保存到相册');
    } catch (_) {
      _message('保存失败，请检查网络和相册权限后重试');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  String _sizeLabel(String url) {
    final bytes = _loaded[url];
    if (bytes == null) return '';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  void _prevImage() {
    if (_current <= 0) return;
    _pages.animateToPage(_current - 1,
        duration: const Duration(milliseconds: 200), curve: Curves.easeOut);
  }

  void _nextImage() {
    if (_current >= widget.imgUrls.length - 1) return;
    _pages.animateToPage(_current + 1,
        duration: const Duration(milliseconds: 200), curve: Curves.easeOut);
  }

  @override
  Widget build(BuildContext context) => Theme(
        data: TiebananaTheme.dark(
          seedOf(Global.setting.theme),
          Global.setting.fontSize,
        ),
        child: CallbackShortcuts(
          bindings: <ShortcutActivator, VoidCallback>{
            const SingleActivator(LogicalKeyboardKey.escape): () =>
                Navigator.maybePop(context),
            const SingleActivator(LogicalKeyboardKey.arrowLeft): _prevImage,
            const SingleActivator(LogicalKeyboardKey.arrowRight): _nextImage,
          },
          child: Focus(
            autofocus: true,
            child: Builder(builder: _buildViewer),
          ),
        ),
      );

  Widget _buildViewer(BuildContext context) {
    final hasImages = widget.imgUrls.isNotEmpty;
    final original = hasImages ? _original(_current) : null;
    final source = hasImages ? _source(_current) : '';
    final loadingOriginal = original != null &&
        source == original &&
        !_loaded.containsKey(original);
    final canViewOriginal = original != null && source != original;
    final sizeLabel = _sizeLabel(original ?? source);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light.copyWith(
        statusBarColor: Colors.transparent,
        systemNavigationBarColor: _backdrop,
      ),
      child: Scaffold(
        backgroundColor: _backdrop,
        body: SafeArea(
          child: Stack(
            children: [
              Positioned.fill(
                child: hasImages
                    ? RightClickBackRegion(
                        behavior: RightClickBackBehavior.allowCanvas,
                        child: ExtendedImageGesturePageView.builder(
                          controller: _pages,
                          itemCount: widget.imgUrls.length,
                          shouldAccpetHorizontalOrVerticalDrag:
                              _shouldAcceptPageDrag,
                          onPageChanged: (index) {
                            setState(() => _current = index);
                            _revealThumbnail();
                          },
                          itemBuilder: (context, index) => Listener(
                            behavior: HitTestBehavior.translucent,
                            onPointerDown: _trackPointerEvent,
                            onPointerMove: _trackPointerEvent,
                            onPointerUp: _trackPointerEvent,
                            onPointerCancel: _trackPointerEvent,
                            onPointerPanZoomStart: _trackPointerEvent,
                            onPointerPanZoomUpdate: _trackPointerEvent,
                            onPointerPanZoomEnd: _trackPointerEvent,
                            child: HeroMode(
                              enabled: index == _current,
                              child: Hero(
                                tag: _heroTag!,
                                flightShuttleBuilder: (flightContext, animation,
                                    direction, fromContext, toContext) {
                                  // 回缩沿用浏览中的图片，切页时画面连续。
                                  final hero =
                                      (direction == HeroFlightDirection.pop
                                          ? fromContext.widget
                                          : toContext.widget) as Hero;
                                  return hero.child;
                                },
                                child: _ExplorerImage(
                                  key: ValueKey(index),
                                  gestureKey: _gestures.putIfAbsent(
                                      index,
                                      () => GlobalKey<
                                          ExtendedImageGestureState>()),
                                  url: _source(index),
                                  preview: widget.imgUrls[index],
                                  onTap: () => setState(() =>
                                      _controlsVisible = !_controlsVisible),
                                  isOriginal:
                                      _source(index) == _original(index),
                                  onLoaded: (url, bytes) {
                                    if (!mounted ||
                                        (_loaded.containsKey(url) &&
                                            (bytes == null ||
                                                _loaded[url] == bytes))) {
                                      return;
                                    }
                                    setState(() => _loaded[url] = bytes);
                                  },
                                  onOriginalFailed: () {
                                    if (!mounted) return;
                                    setState(() => _failedOriginals.add(index));
                                    _message('原图加载失败，已显示预览图，可重试');
                                  },
                                ),
                              ),
                            ),
                          ),
                        ),
                      )
                    : const Center(
                        child: Text('暂无图片', style: TextStyle(color: _ink))),
              ),
              if (hasImages &&
                  isDesktop &&
                  widget.imgUrls.length > 1) ...<Widget>[
                Align(
                  alignment: Alignment.centerLeft,
                  child: Padding(
                    padding: const EdgeInsets.only(left: 16),
                    child: _chrome(_glass(IconButton(
                      tooltip: '上一张 (←)',
                      onPressed: _current > 0 ? _prevImage : null,
                      style: IconButton.styleFrom(
                        foregroundColor: _ink,
                        disabledForegroundColor: _ink.withValues(alpha: .3),
                        backgroundColor: _backdrop.withValues(alpha: .36),
                        fixedSize: const Size(44, 44),
                        side: BorderSide(color: _ink.withValues(alpha: .1)),
                      ),
                      icon: const Icon(Icons.chevron_left_rounded, size: 24),
                    ))),
                  ),
                ),
                Align(
                  alignment: Alignment.centerRight,
                  child: Padding(
                    padding: const EdgeInsets.only(right: 16),
                    child: _chrome(_glass(IconButton(
                      tooltip: '下一张 (→)',
                      onPressed: _current < widget.imgUrls.length - 1
                          ? _nextImage
                          : null,
                      style: IconButton.styleFrom(
                        foregroundColor: _ink,
                        disabledForegroundColor: _ink.withValues(alpha: .3),
                        backgroundColor: _backdrop.withValues(alpha: .36),
                        fixedSize: const Size(44, 44),
                        side: BorderSide(color: _ink.withValues(alpha: .1)),
                      ),
                      icon: const Icon(Icons.chevron_right_rounded, size: 24),
                    ))),
                  ),
                ),
              ],
              Align(
                alignment: Alignment.topCenter,
                child: _chrome(Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                  child: Row(children: [
                    Expanded(
                        child: Align(
                      heightFactor: 1,
                      alignment: Alignment.centerLeft,
                      child: _glass(IconButton(
                        tooltip: '返回',
                        onPressed: () => Navigator.maybePop(context),
                        style: IconButton.styleFrom(
                          foregroundColor: _ink,
                          backgroundColor: _backdrop.withValues(alpha: .36),
                          fixedSize: const Size(44, 44),
                          side: BorderSide(color: _ink.withValues(alpha: .1)),
                        ),
                        icon: const Icon(Icons.arrow_back_rounded, size: 20),
                      )),
                    )),
                    if (widget.imgUrls.length > 1)
                      Semantics(
                        expanded: _thumbnailsVisible,
                        child: Tooltip(
                          message: _thumbnailsVisible ? '收起缩略图' : '展开缩略图',
                          child: _glass(TextButton(
                            onPressed: _toggleThumbnails,
                            style: _overlayButtonStyle.copyWith(
                              padding: const WidgetStatePropertyAll(
                                  EdgeInsets.symmetric(horizontal: 12)),
                            ),
                            child:
                                Row(mainAxisSize: MainAxisSize.min, children: [
                              Text('${_current + 1} / ${widget.imgUrls.length}',
                                  style: const TextStyle(
                                      fontSize: 14,
                                      fontFeatures: [
                                        FontFeature.tabularFigures()
                                      ])),
                              const SizedBox(width: 4),
                              AnimatedRotation(
                                turns: _thumbnailsVisible ? .5 : 0,
                                duration: const Duration(milliseconds: 180),
                                child: const Icon(Icons.expand_more_rounded,
                                    size: 18),
                              ),
                            ]),
                          )),
                        ),
                      )
                    else
                      SizedBox(
                          height: 44,
                          child: Center(
                              child: Text(
                                  hasImages
                                      ? '${_current + 1} / ${widget.imgUrls.length}'
                                      : '0 / 0',
                                  style: const TextStyle(
                                      color: _ink,
                                      fontSize: 14,
                                      fontFeatures: [
                                        FontFeature.tabularFigures()
                                      ])))),
                    Expanded(
                        child: Align(
                      heightFactor: 1,
                      alignment: Alignment.centerRight,
                      child: hasImages
                          ? Tooltip(
                              message: _saving
                                  ? '正在保存…'
                                  : original == null
                                      ? '保存图片'
                                      : '保存原图',
                              child: _glass(TextButton.icon(
                                onPressed: _saving ? null : _save,
                                style: _overlayButtonStyle,
                                icon: _saving
                                    ? const SizedBox(
                                        width: 18,
                                        height: 18,
                                        child: CircularProgressIndicator(
                                            strokeWidth: 2))
                                    : const Icon(Icons.download_rounded,
                                        size: 19),
                                label: Text(sizeLabel.isEmpty ? '—' : sizeLabel,
                                    style: const TextStyle(
                                        fontSize: 13,
                                        fontFeatures: [
                                          FontFeature.tabularFigures()
                                        ])),
                              )),
                            )
                          : const SizedBox.shrink(),
                    )),
                  ]),
                )),
              ),
              if (hasImages)
                Align(
                  alignment: Alignment.bottomCenter,
                  child: _chrome(Padding(
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      AnimatedSize(
                          duration: const Duration(milliseconds: 180),
                          curve: Curves.easeOut,
                          alignment: Alignment.bottomCenter,
                          child: !_thumbnailsVisible ||
                                  widget.imgUrls.length < 2
                              ? const SizedBox(width: double.infinity)
                              : _glass(
                                  Container(
                                    width: double.infinity,
                                    constraints: BoxConstraints(
                                        maxWidth:
                                            widget.imgUrls.length * 52.0 + 12),
                                    height: 64,
                                    margin: const EdgeInsets.only(bottom: 8),
                                    decoration: BoxDecoration(
                                      color: _backdrop.withValues(alpha: .36),
                                      borderRadius: BorderRadius.circular(20),
                                      border: Border.all(
                                          color: _ink.withValues(alpha: .1)),
                                    ),
                                    child: LayoutBuilder(
                                        builder: (context, constraints) {
                                      final width =
                                          widget.imgUrls.length * 52.0 - 4;
                                      return ListView.separated(
                                        controller: _thumbnails,
                                        scrollDirection: Axis.horizontal,
                                        padding: EdgeInsets.symmetric(
                                            horizontal:
                                                width < constraints.maxWidth
                                                    ? (constraints.maxWidth -
                                                            width) /
                                                        2
                                                    : 8),
                                        itemCount: widget.imgUrls.length,
                                        separatorBuilder: (context, index) =>
                                            const SizedBox(width: 4),
                                        itemBuilder: (context, index) =>
                                            SizedBox(
                                          width: 48,
                                          child: Center(
                                            child: Semantics(
                                              button: true,
                                              selected: index == _current,
                                              label: '第 ${index + 1} 张图片',
                                              child: InkWell(
                                                onTap: () =>
                                                    _pages.animateToPage(index,
                                                        duration:
                                                            const Duration(
                                                                milliseconds:
                                                                    220),
                                                        curve: Curves.easeOut),
                                                borderRadius:
                                                    BorderRadius.circular(8),
                                                child: Padding(
                                                  padding:
                                                      const EdgeInsets.all(4),
                                                  child: AnimatedContainer(
                                                    duration: const Duration(
                                                        milliseconds: 180),
                                                    width: index == _current
                                                        ? 40
                                                        : 36,
                                                    height: index == _current
                                                        ? 40
                                                        : 36,
                                                    decoration: BoxDecoration(
                                                      color: _placeholder,
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                              8),
                                                      border: Border.all(
                                                        color: index == _current
                                                            ? _ink.withValues(
                                                                alpha: .9)
                                                            : Colors
                                                                .transparent,
                                                        width: 2,
                                                      ),
                                                    ),
                                                    clipBehavior:
                                                        Clip.antiAlias,
                                                    child: PostImage(
                                                      widget.imgUrls[index],
                                                      fit: BoxFit.cover,
                                                      loadStateChanged: (state,
                                                              _) =>
                                                          state.extendedImageLoadState ==
                                                                  LoadState
                                                                      .completed
                                                              ? null
                                                              : const Icon(
                                                                  Icons
                                                                      .image_outlined,
                                                                  size: 16,
                                                                  color: _ink),
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                      );
                                    }),
                                  ),
                                  radius: 20)),
                      Wrap(
                          alignment: WrapAlignment.center,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            if (canViewOriginal || loadingOriginal)
                              IgnorePointer(
                                ignoring: loadingOriginal,
                                child: _glass(TextButton(
                                  onPressed:
                                      loadingOriginal ? null : _viewOriginal,
                                  style: _overlayButtonStyle,
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      if (loadingOriginal) ...[
                                        SizedBox(
                                          width: 12,
                                          height: 12,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 1.5,
                                            color: _ink.withValues(alpha: .6),
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                      ],
                                      Text(loadingOriginal
                                          ? '正在加载原图…'
                                          : _failedOriginals.contains(_current)
                                              ? '重试原图'
                                              : '查看原图'),
                                    ],
                                  ),
                                )),
                              ),
                          ]),
                    ]),
                  )),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 每页独立管理手势、重试和渐进加载状态。
class _ExplorerImage extends StatefulWidget {
  const _ExplorerImage(
      {super.key,
      required this.gestureKey,
      required this.url,
      required this.preview,
      required this.onTap,
      required this.isOriginal,
      required this.onLoaded,
      required this.onOriginalFailed});

  final GlobalKey<ExtendedImageGestureState> gestureKey;
  final String url;
  final String preview;
  final VoidCallback onTap;
  final bool isOriginal;
  final void Function(String, int?) onLoaded;
  final VoidCallback onOriginalFailed;

  @override
  State<_ExplorerImage> createState() => _ExplorerImageState();
}

class _ExplorerImageState extends State<_ExplorerImage>
    with SingleTickerProviderStateMixin {
  late final _zoom = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 180));
  VoidCallback? _zoomListener;
  String? _reported;
  Size _viewportSize = Size.zero;

  @override
  void didUpdateWidget(covariant _ExplorerImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url) _reported = null;
  }

  @override
  void dispose() {
    _zoom.dispose();
    super.dispose();
  }

  void _report(ExtendedImageState state, {bool failed = false}) {
    final url = widget.url;
    if (_reported == url) return;
    _reported = url;
    final bytes = state.loadingProgress?.expectedTotalBytes;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted || widget.url != url) return;
      if (failed) {
        widget.onOriginalFailed();
      } else {
        widget.onLoaded(url, bytes);
        // 内存/磁盘命中时没有下载进度，从缓存读取真实文件大小。
        if (bytes == null) {
          final length = await PostImageProvider(url).cachedLength();
          if (!mounted || widget.url != url || length == null) return;
          widget.onLoaded(url, length);
        }
      }
    });
  }

  ({double maxScale, double doubleTapScale}) _zoomScales(
      ExtendedImageState state) {
    final info = state.extendedImageInfo;
    if (info == null || _viewportSize.isEmpty) {
      return (maxScale: 5.0, doubleTapScale: 2.5);
    }
    return computeImageZoomScales(
      imageSize: Size(
        info.image.width / info.scale,
        info.image.height / info.scale,
      ),
      viewportSize: _viewportSize,
    );
  }

  void _doubleTap(ExtendedImageGestureState state) {
    if (_zoomListener != null) _zoom.removeListener(_zoomListener!);
    _zoom.stop();
    _zoom.reset();
    final scales = _zoomScales(state.widget.extendedImageState);
    final begin = state.gestureDetails?.totalScale ?? 1.0;
    final animation = Tween<double>(
            begin: begin, end: begin > 1.01 ? 1.0 : scales.doubleTapScale)
        .animate(CurvedAnimation(parent: _zoom, curve: Curves.easeOut));
    final position = state.pointerDownPosition;
    _zoomListener = () => state.handleDoubleTap(
        scale: animation.value, doubleTapPosition: position);
    _zoom.addListener(_zoomListener!);
    _zoom.forward();
  }

  GestureConfig _gestureConfig(ExtendedImageState state) {
    final scales = _zoomScales(state);
    return GestureConfig(
      // 翻页由外层识别，避免图片将拖动中途转交给分页器。
      inPageView: false,
      reverseMousePointerScrollDirection: true,
      initialScale: 1,
      minScale: 1,
      maxScale: scales.maxScale,
    );
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, constraints) {
          _viewportSize =
              constraints.hasBoundedWidth && constraints.hasBoundedHeight
                  ? constraints.biggest
                  : MediaQuery.sizeOf(context);
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.onTap,
            child: PostImage(
              widget.url,
              fit: BoxFit.contain,
              mode: ExtendedImageMode.gesture,
              extendedImageGestureKey: widget.gestureKey,
              handleLoadingProgress: true,
              initGestureConfigHandler: _gestureConfig,
              onDoubleTap: _doubleTap,
              loadStateChanged: (state, retry) {
                switch (state.extendedImageLoadState) {
                  case LoadState.completed:
                    _report(state);
                    return null;
                  case LoadState.failed:
                    if (widget.isOriginal && widget.url != widget.preview) {
                      _report(state, failed: true);
                      return _preview();
                    }
                    return Center(
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        const Icon(Icons.broken_image_outlined,
                            color: _ink, size: 40),
                        const SizedBox(height: 12),
                        const Text('图片加载失败', style: TextStyle(color: _ink)),
                        TextButton(
                          onPressed: () {
                            _reported = null;
                            retry();
                          },
                          child: const Text('重新加载'),
                        ),
                      ]),
                    );
                  case LoadState.loading:
                    // 原图下载期间保持预览图可看、可缩放，不在图片中央覆盖进度。
                    if (widget.url != widget.preview) return _preview();
                    final progress = state.loadingProgress;
                    final total = progress?.expectedTotalBytes;
                    final value = total != null && total > 0
                        ? (progress!.cumulativeBytesLoaded / total)
                            .clamp(0.0, 1.0)
                        : null;
                    return Center(
                      child: SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                            value: value,
                            strokeWidth: 1.5,
                            color: _ink.withValues(alpha: .5)),
                      ),
                    );
                }
              },
            ),
          );
        },
      );

  Widget _preview() => PostImage(
        widget.preview,
        fit: BoxFit.contain,
        mode: ExtendedImageMode.gesture,
        extendedImageGestureKey: widget.gestureKey,
        initGestureConfigHandler: _gestureConfig,
        onDoubleTap: _doubleTap,
        loadStateChanged: (state, _) =>
            state.extendedImageLoadState == LoadState.completed
                ? null
                : const SizedBox.shrink(),
      );
}
