import 'dart:async';
import 'dart:ui' as ui;

import 'package:extended_image/extended_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tiebanana/app/global.dart';
import 'package:tiebanana/core/cache/post_image_provider.dart';
import 'package:tiebanana/shared/media/post_image.dart';

void main() {
  for (final changeBeforeFailure in [false, true]) {
    testWidgets('网络变化后重试失败的图片 changeBeforeFailure=$changeBeforeFailure',
        (tester) async {
      const url = 'https://example.test/retry.png';
      final provider = PostImageProvider(url);
      final first = Completer<ImageInfo>();
      final cache = PaintingBinding.instance.imageCache;
      addTearDown(provider.evict);
      cache.putIfAbsent(
          provider, () => OneFrameImageStreamCompleter(first.future));

      await tester.pumpWidget(MaterialApp(
        home: PostImage(url,
            loadStateChanged: (state, _) =>
                Text(state.extendedImageLoadState.name)),
      ));
      final original = tester.state(find.byType(ExtendedImage));
      expect(find.text('loading'), findsOneWidget);

      if (changeBeforeFailure) Global.imageNetworkChanges.value++;
      await tester.pump();
      expect(tester.state(find.byType(ExtendedImage)), same(original));

      final recorder = ui.PictureRecorder();
      Canvas(recorder).drawColor(Colors.blue, BlendMode.src);
      final picture = recorder.endRecording();
      final image = await tester.runAsync(() => picture.toImage(1, 1));
      picture.dispose();
      // The real provider removes its failed cache entry before reporting it.
      await provider.evict();
      first.completeError(StateError('network unavailable'));
      await tester.idle();
      await tester.pump();
      expect(find.text('failed'), findsOneWidget);
      cache.putIfAbsent(
          provider,
          () => OneFrameImageStreamCompleter(
              Future.value(ImageInfo(image: image!))));
      if (!changeBeforeFailure) Global.imageNetworkChanges.value++;
      await tester.pump();
      await tester.pump();
      expect(find.text('completed'), findsOneWidget);
      final reloaded = tester.state(find.byType(ExtendedImage));
      expect(reloaded, isNot(same(original)));
      Global.imageNetworkChanges.value++;
      await tester.pump();
      expect(tester.state(find.byType(ExtendedImage)), same(reloaded));
    });
  }
}
