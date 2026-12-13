import 'package:dio/dio.dart';
import 'package:kazumi/request/config/danmaku_server_config.dart';
import 'package:kazumi/request/core/dio_factory.dart';
import 'package:kazumi/request/core/network_error_mapper.dart';
import 'package:kazumi/utils/crypto.dart';
import 'package:kazumi/utils/http_headers.dart';

class DanmakuClient {
  DanmakuClient._();

  static final DanmakuClient instance = DanmakuClient._();

  Future<dynamic> get(
    String url, {
    Map<String, dynamic>? queryParameters,
    Map<String, dynamic> headers = const {},
    CancelToken? cancelToken,
    DanmakuServerSettings? serverSettings,
  }) async {
    final resolved = serverSettings ?? DanmakuServerConfig.current();
    final uri = Uri.parse(url);
    final requestHeaders = <String, dynamic>{
      'user-agent': getRandomUA(),
      'referer': '',
    };
    if (resolved.hasCredentials) {
      final timestamp = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      final signaturePath = DanmakuServerConfig.signaturePathForUri(uri);
      requestHeaders.addAll({
        'X-Auth': 1,
        'X-AppId': resolved.effectiveAppId,
        'X-Timestamp': timestamp,
        'X-Signature': generateDandanSignature(
          signaturePath,
          timestamp,
          appId: resolved.effectiveAppId,
          appSecret: resolved.effectiveAppSecret,
        ),
      });
    }
    requestHeaders.addAll(headers);

    try {
      final response = await DioFactory.apiDio.get(
        url,
        queryParameters: queryParameters,
        options: Options(headers: requestHeaders),
        cancelToken: cancelToken,
      );
      return response.data;
    } on DioException catch (e) {
      throw await NetworkErrorMapper.mapException(e);
    }
  }
}
