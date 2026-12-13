import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:kazumi/modules/danmaku/danmaku_episode_response.dart';
import 'package:kazumi/modules/danmaku/danmaku_module.dart';
import 'package:kazumi/request/apis/danmaku_api.dart';
import 'package:kazumi/request/config/api_endpoints.dart';
import 'package:kazumi/request/config/danmaku_server_config.dart';
import 'package:kazumi/request/core/dio_factory.dart';
import 'package:kazumi/services/storage/storage.dart';
import 'package:kazumi/utils/crypto.dart';
import 'package:logger/logger.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

void main() {
  group('DanmakuServerConfig URL & credential validation', () {
    test('normalizes blank and official DanDanPlay URLs back to default', () {
      expect(DanmakuServerConfig.normalizeApiUrlForStorage('   '), isEmpty);
      expect(
        DanmakuServerConfig.normalizeApiUrlForStorage(
          ApiEndpoints.dandanAPIDomain,
        ),
        isEmpty,
      );
      expect(
        DanmakuServerConfig.normalizeApiUrlForStorage(
          'https://API.DANDANPLAY.NET/api/v2/',
        ),
        isEmpty,
      );
    });

    test('preserves custom host, port, and token path prefix', () {
      expect(
        DanmakuServerConfig.normalizeApiUrlForStorage(
          'https://danmu.example.com/87654321/',
        ),
        'https://danmu.example.com/87654321',
      );
      expect(
        DanmakuServerConfig.normalizeApiUrlForStorage(
          'https://danmu.example.com/87654321/api/v2/',
        ),
        'https://danmu.example.com/87654321',
      );
      expect(
        DanmakuServerConfig.normalizeApiUrlForStorage(
          'http://192.168.1.10:9321/mytoken',
        ),
        'http://192.168.1.10:9321/mytoken',
      );
    });

    test('rejects invalid URLs and mismatched credentials', () {
      expect(
        () => DanmakuServerConfig.normalizeApiUrlForStorage('ftp://example.com'),
        throwsFormatException,
      );
      expect(
        () => DanmakuServerConfig.normalizeApiUrlForStorage(
          'https://user:pass@example.com',
        ),
        throwsFormatException,
      );
      expect(
        () => DanmakuServerConfig.normalizeApiUrlForStorage(
          'https://example.com/?k=v',
        ),
        throwsFormatException,
      );
      expect(
        () => DanmakuServerConfig.validate(
          apiUrl: '',
          appId: 'only-id',
          appSecret: '',
        ),
        throwsFormatException,
      );
      expect(
        () => DanmakuServerConfig.validate(
          apiUrl: '',
          appId: '',
          appSecret: 'only-secret',
        ),
        throwsFormatException,
      );
    });

    test('extracts /api/v2 path for signature behind reverse proxy prefix', () {
      expect(
        DanmakuServerConfig.signaturePathForUri(
          Uri.parse('https://api.dandanplay.net/api/v2/search/episodes'),
        ),
        '/api/v2/search/episodes',
      );
      expect(
        DanmakuServerConfig.signaturePathForUri(
          Uri.parse('https://proxy.example.com/dandan/api/v2/comment/1001'),
        ),
        '/api/v2/comment/1001',
      );
    });
  });

  group('Danmaku response parsing tolerance', () {
    test('DanmakuEntry.fromJson tolerates omitted source field', () {
      final entry = DanmakuEntry.fromJson({
        'm': 'hello',
        'p': '12.5,1,16777215',
      });
      expect(entry.message, 'hello');
      expect(entry.time, 12.5);
      expect(entry.type, 1);
      expect(entry.source, isEmpty);
    });

    test('DanmakuEpisodeResponse.fromJson tolerates null bangumi', () {
      final response = DanmakuEpisodeResponse.fromJson({
        'bangumi': null,
        'success': true,
      });
      expect(response.bangumiId, 0);
      expect(response.episodes, isEmpty);
    });
  });

  group('DanmakuApi integration with custom server and runtime credentials', () {
    late Directory directory;
    late PathProviderPlatform originalPathProvider;
    late _FakeApiAdapter adapter;

    setUpAll(() async {
      Logger.level = Level.off;
      directory = await Directory.systemTemp.createTemp('kazumi_danmaku_test_');
      originalPathProvider = PathProviderPlatform.instance;
      PathProviderPlatform.instance = _TestPaths(directory.path);
      Hive.init(directory.path);
      await GStorage.init();
    });

    setUp(() async {
      await DanmakuServerConfig.save(apiUrl: '', appId: '', appSecret: '');
      DioFactory.reset();
      adapter = _FakeApiAdapter();
      DioFactory.apiDio.httpClientAdapter.close();
      DioFactory.apiDio.httpClientAdapter = adapter;
    });

    tearDownAll(() async {
      DioFactory.apiDio.close(force: true);
      DioFactory.reset();
      await Hive.close();
      PathProviderPlatform.instance = originalPathProvider;
      await directory.delete(recursive: true);
    });

    test('custom server omits auth headers when credentials are empty',
        () async {
      await DanmakuServerConfig.save(
        apiUrl: 'https://danmu.example.com/token123/api/v2/',
        appId: '',
        appSecret: '',
      );

      adapter.respond = (request) async => _jsonResponse({
            'hasMore': false,
            'animes': [
              {
                'animeId': 42,
                'animeTitle': '孤独摇滚！',
                'typeDescription': 'TV动画',
              },
            ],
          });

      final result = await DanmakuApi.searchAnimes('孤独摇滚');
      expect(result.animes.single.animeId, 42);

      final request = adapter.requests.single;
      expect(
        request.uri.toString(),
        startsWith(
          'https://danmu.example.com/token123/api/v2/search/episodes',
        ),
      );
      expect(_header(request, 'x-auth'), isNull);
      expect(_header(request, 'x-appid'), isNull);
      expect(_header(request, 'x-signature'), isNull);
    });

    test('runtime credentials sign official DanDanPlay requests', () async {
      await DanmakuServerConfig.save(
        apiUrl: '',
        appId: 'my-app-id',
        appSecret: 'my-app-secret',
      );

      adapter.respond = (request) async => _jsonResponse({
            'hasMore': false,
            'animes': const <Object>[],
          });

      await DanmakuApi.searchAnimes('测试');
      final request = adapter.requests.single;
      expect(request.uri.host, 'api.dandanplay.net');
      expect(_header(request, 'x-auth'), '1');
      expect(_header(request, 'x-appid'), 'my-app-id');
      final timestamp = int.parse(_header(request, 'x-timestamp')!);
      expect(
        _header(request, 'x-signature'),
        generateDandanSignature(
          '/api/v2/search/episodes',
          timestamp,
          appId: 'my-app-id',
          appSecret: 'my-app-secret',
        ),
      );
    });

    test(
      'findDanmakuByTitle falls back to inline search episodes when /bangumi/{id} fails',
      () async {
        await DanmakuServerConfig.save(
          apiUrl: 'https://danmu.example.com/secret',
          appId: '',
          appSecret: '',
        );

        adapter.respond = (request) async {
          if (request.uri.path.endsWith('/api/v2/search/episodes')) {
            return _jsonResponse({
              'hasMore': false,
              'animes': [
                {
                  'animeId': 99,
                  'animeTitle': '葬送的芙莉莲',
                  'typeDescription': 'TV动画',
                  'episodes': [
                    {'episodeId': 9901, 'episodeTitle': '第1集'},
                    {'episodeId': 9902, 'episodeTitle': '第2集'},
                  ],
                },
              ],
            });
          }
          if (request.uri.path.endsWith('/api/v2/bangumi/99')) {
            return _jsonResponse({'error': 'not found'}, statusCode: 404);
          }
          if (request.uri.path.endsWith('/api/v2/comment/9902')) {
            return _jsonResponse({
              'comments': [
                {'m': '前排', 'p': '3.5,1,16777215,[BiliBili]'},
              ],
            });
          }
          return _jsonResponse({'error': 'unexpected'}, statusCode: 500);
        };

        final found = await DanmakuApi.findDanmakuByTitle('葬送的芙莉莲', 2);
        expect(found.bangumiId, 99);
        expect(found.danmakus.length, 1);
        expect(found.danmakus.single.message, '前排');
      },
    );

    test('resetDanmakuSettings preserves custom danmaku server & credentials',
        () async {
      await DanmakuServerConfig.save(
        apiUrl: 'https://danmu.example.com/token',
        appId: 'app-id',
        appSecret: 'app-secret',
      );
      await GStorage.resetDanmakuSettings();

      final current = DanmakuServerConfig.current();
      expect(current.apiUrl, 'https://danmu.example.com/token');
      expect(current.appId, 'app-id');
      expect(current.appSecret, 'app-secret');
    });
  });
}

String? _header(RequestOptions request, String name) {
  for (final entry in request.headers.entries) {
    if (entry.key.toLowerCase() == name.toLowerCase()) {
      return entry.value?.toString();
    }
  }
  return null;
}

ResponseBody _jsonResponse(Object payload, {int statusCode = 200}) {
  return ResponseBody.fromString(
    jsonEncode(payload),
    statusCode,
    headers: {
      Headers.contentTypeHeader: ['application/json; charset=utf-8'],
    },
  );
}

class _FakeApiAdapter implements HttpClientAdapter {
  final List<RequestOptions> requests = [];
  Future<ResponseBody> Function(RequestOptions options)? respond;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    final handler = respond;
    if (handler != null) {
      return handler(options);
    }
    return _jsonResponse({});
  }

  @override
  void close({bool force = false}) {}
}

class _TestPaths extends PathProviderPlatform {
  _TestPaths(this.path);

  final String path;

  @override
  Future<String?> getApplicationSupportPath() async => path;

  @override
  Future<String?> getApplicationDocumentsPath() async => path;
}
