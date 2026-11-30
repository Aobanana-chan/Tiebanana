import 'package:extended_image/extended_image.dart';
import 'package:flutter/material.dart';
import 'package:tiebanana/shared/theme/tiebanana_metrics.dart';

/// 图片异步加载完成后的透明度渐变过渡。
///
/// 内存命中同步出图时直接返回成图，避免列表滚动复用时重复闪烁；
/// 异步加载完成时在 [placeholder] 之上做一次淡入，过渡结束后移除占位层。
class ImageLoadFade extends StatefulWidget {
  const ImageLoadFade({
    super.key,
    required this.state,
    this.placeholder,
    this.duration = TiebananaMetrics.durationBase,
    this.curve = TiebananaMetrics.curveStandard,
  });

  final ExtendedImageState state;
  final Widget? placeholder;
  final Duration duration;
  final Curve curve;

  /// 供 `ExtendedImage.loadStateChanged` 在 `LoadState.completed` 时调用。
  static Widget fromState(
    ExtendedImageState state, {
    Key? key,
    Widget? placeholder,
    Duration duration = TiebananaMetrics.durationBase,
    Curve curve = TiebananaMetrics.curveStandard,
  }) {
    if (state.wasSynchronouslyLoaded) {
      return state.completedWidget;
    }
    return ImageLoadFade(
      key: key ?? ValueKey<Object?>(state.imageProvider),
      state: state,
      placeholder: placeholder,
      duration: duration,
      curve: curve,
    );
  }

  @override
  State<ImageLoadFade> createState() => _ImageLoadFadeState();
}

class _ImageLoadFadeState extends State<ImageLoadFade>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: widget.duration,
  )..addStatusListener((AnimationStatus status) {
      if (status == AnimationStatus.completed && mounted) {
        setState(() {});
      }
    });

  late CurvedAnimation _opacity = CurvedAnimation(
    parent: _controller,
    curve: widget.curve,
  );

  @override
  void initState() {
    super.initState();
    _controller.forward();
  }

  @override
  void didUpdateWidget(covariant ImageLoadFade oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.duration != widget.duration) {
      _controller.duration = widget.duration;
    }
    if (oldWidget.curve != widget.curve) {
      _opacity.dispose();
      _opacity = CurvedAnimation(
        parent: _controller,
        curve: widget.curve,
      );
    }
    if (oldWidget.state.imageProvider != widget.state.imageProvider) {
      _controller.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _opacity.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final Widget completed = widget.state.completedWidget;
    if (_controller.isCompleted) {
      return completed;
    }
    final Widget faded = FadeTransition(
      opacity: _opacity,
      child: completed,
    );
    if (widget.placeholder == null) {
      return faded;
    }
    return Stack(
      fit: StackFit.passthrough,
      children: <Widget>[
        Positioned.fill(child: widget.placeholder!),
        faded,
      ],
    );
  }
}
