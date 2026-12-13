import 'package:kazumi/request/config/api_endpoints.dart';
import 'package:kazumi/services/storage/storage.dart';
import 'package:kazumi/utils/dandan_credentials.dart';

class DanmakuServerSettings {
  const DanmakuServerSettings({
    this.apiUrl = '',
    this.appId = '',
    this.appSecret = '',
  });

  /// Normalized base URL without a trailing slash; empty means official server.
  final String apiUrl;
  final String appId;
  final String appSecret;

  bool get isCustomServer => apiUrl.isNotEmpty;

  String get effectiveBaseUrl =>
      apiUrl.isEmpty ? ApiEndpoints.dandanAPIDomain : apiUrl;

  String get effectiveAppId =>
      appId.isNotEmpty ? appId : (dandanCredentials['id'] ?? '');

  String get effectiveAppSecret =>
      appSecret.isNotEmpty ? appSecret : (dandanCredentials['value'] ?? '');

  bool get hasCredentials =>
      effectiveAppId.isNotEmpty && effectiveAppSecret.isNotEmpty;

  bool get hasRuntimeCredentials => appId.isNotEmpty && appSecret.isNotEmpty;

  /// True when targeting the official DanDanPlay API with no signing
  /// credentials available (neither runtime nor compile-time).
  bool get isMissingDefaultCredentials => !isCustomServer && !hasCredentials;
}

class DanmakuServerConfig {
  const DanmakuServerConfig._();

  static String normalizeApiUrlForStorage(String input) {
    final value = input.trim();
    if (value.isEmpty) {
      return '';
    }

    final uri = Uri.tryParse(value);
    if (uri == null ||
        (uri.scheme != 'http' && uri.scheme != 'https') ||
        !uri.hasAuthority ||
        uri.host.isEmpty) {
      throw const FormatException('弹幕服务器地址必须是有效的 HTTP 或 HTTPS URL');
    }
    if (uri.userInfo.isNotEmpty) {
      throw const FormatException('弹幕服务器地址不能包含用户名或密码');
    }
    if (uri.hasQuery || uri.hasFragment) {
      throw const FormatException('弹幕服务器地址不能包含查询参数或片段');
    }

    final segments = [...uri.pathSegments];
    while (segments.isNotEmpty && segments.last.isEmpty) {
      segments.removeLast();
    }
    if (segments.length >= 2 &&
        segments[segments.length - 2].toLowerCase() == 'api' &&
        segments.last.toLowerCase() == 'v2') {
      segments.removeRange(segments.length - 2, segments.length);
    }

    final normalized = Uri(
      scheme: uri.scheme.toLowerCase(),
      host: uri.host.toLowerCase(),
      port: uri.hasPort ? uri.port : null,
      pathSegments: segments,
    ).toString();
    return normalized == ApiEndpoints.dandanAPIDomain ? '' : normalized;
  }

  static DanmakuServerSettings validate({
    required String apiUrl,
    required String appId,
    required String appSecret,
  }) {
    final normalizedUrl = normalizeApiUrlForStorage(apiUrl);
    final trimmedId = appId.trim();
    final trimmedSecret = appSecret.trim();
    if (trimmedId.isEmpty != trimmedSecret.isEmpty) {
      throw const FormatException('AppId 和 AppSecret 需要同时填写，或同时留空');
    }
    return DanmakuServerSettings(
      apiUrl: normalizedUrl,
      appId: trimmedId,
      appSecret: trimmedSecret,
    );
  }

  static DanmakuServerSettings current() {
    String storedUrl = '';
    try {
      storedUrl = normalizeApiUrlForStorage(
        GStorage.getSetting(SettingsKeys.danmakuApiUrl),
      );
    } catch (_) {
      storedUrl = '';
    }
    final storedId = GStorage.getSetting(SettingsKeys.dandanApiAppId).trim();
    final storedSecret =
        GStorage.getSetting(SettingsKeys.dandanApiAppSecret).trim();
    final hasPair = storedId.isNotEmpty && storedSecret.isNotEmpty;
    return DanmakuServerSettings(
      apiUrl: storedUrl,
      appId: hasPair ? storedId : '',
      appSecret: hasPair ? storedSecret : '',
    );
  }

  static Future<DanmakuServerSettings> save({
    required String apiUrl,
    required String appId,
    required String appSecret,
  }) async {
    final validated = validate(
      apiUrl: apiUrl,
      appId: appId,
      appSecret: appSecret,
    );
    await GStorage.putSetting(SettingsKeys.danmakuApiUrl, validated.apiUrl);
    await GStorage.putSetting(SettingsKeys.dandanApiAppId, validated.appId);
    await GStorage.putSetting(
      SettingsKeys.dandanApiAppSecret,
      validated.appSecret,
    );
    return validated;
  }

  static String resolveEndpoint(
    String apiPath, {
    DanmakuServerSettings? settings,
  }) {
    final resolved = settings ?? current();
    final normalizedPath = apiPath.startsWith('/') ? apiPath : '/$apiPath';
    return '${resolved.effectiveBaseUrl}$normalizedPath';
  }

  /// Extracts the DanDanPlay API path (starting at `/api/v2`) for signature
  /// calculation so reverse proxies with a path prefix still sign properly.
  static String signaturePathForUri(Uri uri) {
    final path = uri.path;
    final lower = path.toLowerCase();
    final apiIndex = lower.indexOf('/api/v2/');
    if (apiIndex > 0) {
      return path.substring(apiIndex);
    }
    return path;
  }
}
