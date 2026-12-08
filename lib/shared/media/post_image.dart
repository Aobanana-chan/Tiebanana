import 'package:extended_image/extended_image.dart';
import 'package:flutter/material.dart';
import 'package:tieba_contract/tieba_contract.dart';
import 'package:tiebanana/app/global.dart';
import 'package:tiebanana/core/cache/post_image_provider.dart';

String postImageUrl(TiebaImageContent image) =>
    (Global.setting.pictureLoadSetting == 2
            ? image.originalSrc
            : image.lowFlowSrc)
        .trim();

/// Keep the already displayed variant available when the viewer opens. Other
/// pages of the gallery retain the URLs supplied by the caller.
List<String> withCurrentImage(List<String> urls, int index, String displayed) {
  if (urls.isEmpty) return [displayed];
  if (index < 0 || index >= urls.length || urls[index] == displayed) {
    return urls;
  }
  return [...urls]..[index] = displayed;
}

class PostImage extends StatefulWidget {
  const PostImage(this.url,
      {super.key,
      this.width,
      this.fit,
      this.mode = ExtendedImageMode.none,
      this.extendedImageGestureKey,
      this.handleLoadingProgress = false,
      this.initGestureConfigHandler,
      this.onDoubleTap,
      required this.loadStateChanged});

  final String url;
  final double? width;
  final BoxFit? fit;
  final ExtendedImageMode mode;
  final GlobalKey<ExtendedImageGestureState>? extendedImageGestureKey;
  final bool handleLoadingProgress;
  final GestureConfig Function(ExtendedImageState)? initGestureConfigHandler;
  final void Function(ExtendedImageGestureState)? onDoubleTap;
  final Widget? Function(ExtendedImageState, VoidCallback retry)
      loadStateChanged;

  @override
  State<PostImage> createState() => _PostImageState();
}

class _PostImageState extends State<PostImage> {
  int _networkAtAttempt = Global.imageNetworkChanges.value;
  LoadState _state = LoadState.loading;
  int _attempt = 0;

  @override
  void initState() {
    super.initState();
    Global.imageNetworkChanges.addListener(_onNetworkChanged);
  }

  @override
  void didUpdateWidget(covariant PostImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url) {
      _state = LoadState.loading;
      _networkAtAttempt = Global.imageNetworkChanges.value;
    }
  }

  @override
  void dispose() {
    Global.imageNetworkChanges.removeListener(_onNetworkChanged);
    super.dispose();
  }

  void _onNetworkChanged() {
    if (mounted &&
        _state == LoadState.failed &&
        _networkAtAttempt != Global.imageNetworkChanges.value) {
      _retry();
    }
  }

  void _retry() => setState(() {
        _networkAtAttempt = Global.imageNetworkChanges.value;
        _state = LoadState.loading;
        _attempt++;
      });

  @override
  Widget build(BuildContext context) => ExtendedImage(
        key: ValueKey((widget.url, _attempt)),
        image: PostImageProvider(widget.url),
        width: widget.width,
        fit: widget.fit,
        mode: widget.mode,
        extendedImageGestureKey: widget.extendedImageGestureKey,
        handleLoadingProgress: widget.handleLoadingProgress,
        initGestureConfigHandler: widget.initGestureConfigHandler,
        onDoubleTap: widget.onDoubleTap,
        enableLoadState: true,
        clearMemoryCacheIfFailed: false,
        loadStateChanged: (state) {
          _state = state.extendedImageLoadState;
          if (_state == LoadState.failed &&
              _networkAtAttempt != Global.imageNetworkChanges.value) {
            // The connection may have changed before the old transfer timed out.
            WidgetsBinding.instance
                .addPostFrameCallback((_) => _onNetworkChanged());
          }
          return widget.loadStateChanged(state, _retry);
        },
      );
}
