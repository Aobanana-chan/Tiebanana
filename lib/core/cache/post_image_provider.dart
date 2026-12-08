import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:extended_image/extended_image.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:path_provider/path_provider.dart';

/// Shares decoded images and in-flight loads by URL, and keeps the existing
/// ExtendedImage disk layout so old downloads and the cache page still work.
class PostImageProvider extends ImageProvider<PostImageProvider> {
  PostImageProvider(String url) : url = url.trim();

  final String url;

  Future<File> _cacheFile() async {
    final root = await getTemporaryDirectory();
    return File('${root.path}/$cacheImageFolderName/${keyToMd5(url)}');
  }

  Future<int?> cachedLength() async {
    try {
      final length = await (await _cacheFile()).length();
      return length > 0 ? length : null;
    } on Exception {
      return null;
    }
  }

  @override
  Future<PostImageProvider> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(
      PostImageProvider key, ImageDecoderCallback decode) {
    final chunks = StreamController<ImageChunkEvent>();
    return MultiFrameImageStreamCompleter(
      codec: _load(decode, chunks),
      scale: 1,
      chunkEvents: chunks.stream,
      debugLabel: url,
    );
  }

  Future<ui.Codec> _load(ImageDecoderCallback decode,
      StreamController<ImageChunkEvent> chunks) async {
    Future<ui.Codec> decodeBytes(Uint8List bytes) async {
      final codec = await decode(await ui.ImmutableBuffer.fromUint8List(bytes));
      try {
        // A truncated image can have a valid header but fail to decode.
        return _PrimedCodec(codec, await codec.getNextFrame());
      } catch (_) {
        codec.dispose();
        rethrow;
      }
    }

    File? file;
    try {
      try {
        file = await _cacheFile();
        if (await file.exists()) {
          return await decodeBytes(await file.readAsBytes());
        }
      } on Exception {
        // An unreadable or corrupt disk entry must not block a fresh download.
      }

      final bytes = await _download(chunks);
      final codec = await decodeBytes(bytes);
      if (file != null) await _store(file, bytes);
      return codec;
    } catch (_) {
      // Remove failed pending and live entries before exposing a retry.
      PaintingBinding.instance.imageCache.evict(this);
      rethrow;
    } finally {
      unawaited(chunks.close());
    }
  }

  Future<Uint8List> _download(StreamController<ImageChunkEvent> chunks) async {
    final uri = Uri.base.resolve(url);
    // Own the client so a timeout aborts the transfer, including a stalled body.
    final client = HttpClient()..autoUncompress = false;
    const idleLimit = Duration(seconds: 15);
    final timeout = Completer<Uint8List>();
    Timer? idleTimer;
    void restartIdleTimer() {
      if (timeout.isCompleted) return;
      idleTimer?.cancel();
      idleTimer = Timer(idleLimit, () {
        timeout.completeError(
            TimeoutException('Image transfer stalled', idleLimit));
      });
    }

    restartIdleTimer();
    try {
      final transfer = () async {
        final request = await client.getUrl(uri);
        final response = await request.close();
        if (response.statusCode != HttpStatus.ok) {
          throw NetworkImageLoadException(
              statusCode: response.statusCode, uri: uri);
        }
        restartIdleTimer();
        return consolidateHttpClientResponseBytes(response,
            onBytesReceived: (loaded, total) {
          if (!chunks.isClosed) {
            restartIdleTimer();
            chunks.add(ImageChunkEvent(
                cumulativeBytesLoaded: loaded, expectedTotalBytes: total));
          }
        });
      }();
      return await Future.any([transfer, timeout.future]);
    } finally {
      idleTimer?.cancel();
      client.close(force: true);
    }
  }

  Future<void> _store(File file, Uint8List bytes) async {
    Directory? staging;
    try {
      await file.parent.create(recursive: true);
      staging = await file.parent.createTemp('.post-image-');
      final temporary = File('${staging.path}/image');
      await temporary.writeAsBytes(bytes);
      await temporary.rename(file.path);
    } on FileSystemException {
      // The decoded image can still be displayed if the disk cache is unavailable.
    } finally {
      try {
        await staging?.delete(recursive: true);
      } on FileSystemException {
        // Cache cleanup may already have removed the staging directory.
      }
    }
  }

  @override
  bool operator ==(Object other) =>
      other is PostImageProvider && url == other.url;

  @override
  int get hashCode => url.hashCode;
}

/// Pass the validated frame to Flutter without decoding it twice.
class _PrimedCodec implements ui.Codec {
  _PrimedCodec(this._codec, this._firstFrame);

  final ui.Codec _codec;
  ui.FrameInfo? _firstFrame;

  @override
  int get frameCount => _codec.frameCount;

  @override
  int get repetitionCount => _codec.repetitionCount;

  @override
  Future<ui.FrameInfo> getNextFrame() {
    final frame = _firstFrame;
    _firstFrame = null;
    return frame == null ? _codec.getNextFrame() : SynchronousFuture(frame);
  }

  @override
  void dispose() {
    _firstFrame?.image.dispose();
    _firstFrame = null;
    _codec.dispose();
  }
}
