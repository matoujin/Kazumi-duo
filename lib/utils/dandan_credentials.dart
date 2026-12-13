// DanDanPlay API credentials for the client signature flow.
// Release/PR CI injects them via --dart-define=DANDANAPI_APPID / DANDANAPI_KEY.
const Map<String, String> dandanCredentials = {
  'id': String.fromEnvironment('DANDANAPI_APPID'),
  'value': String.fromEnvironment('DANDANAPI_KEY'),
};

/// Duo CI builds often omit both defines. Empty strings must not be treated
/// as a usable signing identity.
bool get hasBuiltInDandanCredentials {
  final id = dandanCredentials['id'] ?? '';
  final value = dandanCredentials['value'] ?? '';
  return id.isNotEmpty && value.isNotEmpty;
}
