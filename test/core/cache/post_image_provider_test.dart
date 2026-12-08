import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:extended_image/extended_image.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as image;
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:tiebanana/core/cache/post_image_provider.dart';

class _LoopbackHttpOverrides extends HttpOverrides {}

class _TempPathProvider extends PathProviderPlatform {
  _TempPathProvider(this.path);

  final String path;

  @override
  Future<String?> getTemporaryPath() async => path;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final png =
      Uint8List.fromList(image.encodePng(image.Image(width: 1, height: 1)));
  late Directory root;
  late HttpServer server;
  late int requests;
  late bool online;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('post_image_test_');
    final originalPathProvider = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _TempPathProvider(root.path);
    addTearDown(() async {
      PathProviderPlatform.instance = originalPathProvider;
      await root.delete(recursive: true);
    });
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() async => server.close(force: true));
    requests = 0;
    online = true;
    server.listen((request) async {
      requests++;
      if (online) {
        request.response.add(png);
      } else {
        request.response.statusCode = HttpStatus.serviceUnavailable;
      }
      await request.response.close();
    });
  });

  String url() => 'http://127.0.0.1:${server.port}/image.png';

  Future<void> load(PostImageProvider provider) =>
      HttpOverrides.runWithHttpOverrides(() async {
        final stream = provider.resolve(ImageConfiguration.empty);
        final result = Completer<void>();
        final listener = ImageStreamListener((info, _) {
          info.dispose();
          result.complete();
        }, onError: result.completeError);
        stream.addListener(listener);
        try {
          await result.future;
        } finally {
          stream.removeListener(listener);
        }
      }, _LoopbackHttpOverrides());

  test('同一地址并发只请求一次，清空内存缓存后可离线从磁盘加载', () async {
    final provider = PostImageProvider(url());
    await Future.wait([load(provider), load(PostImageProvider(url()))]);
    expect(requests, 1);
    expect(await getCachedImageFile(url()), isNotNull);

    await provider.evict();
    online = false;
    await load(provider);
    expect(requests, 1);
  });

  test('错误响应不缓存；网络恢复后同一地址可重试并替换损坏的缓存', () async {
    final provider = PostImageProvider(url());
    final file = File('${root.path}/cacheimage/${keyToMd5(url())}');
    await file.parent.create();
    await file.writeAsString('invalid');
    online = false;
    await expectLater(
        load(provider), throwsA(isA<NetworkImageLoadException>()));
    expect(await file.readAsString(), 'invalid');

    online = true;
    await load(provider);
    expect(requests, 2);
    expect(await file.readAsBytes(), png);
  });
}
