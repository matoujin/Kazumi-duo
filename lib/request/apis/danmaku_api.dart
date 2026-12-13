import 'package:kazumi/modules/danmaku/danmaku_ch_convert.dart';
import 'package:kazumi/modules/danmaku/danmaku_episode_response.dart';
import 'package:kazumi/modules/danmaku/danmaku_module.dart';
import 'package:kazumi/modules/danmaku/danmaku_search_response.dart';
import 'package:kazumi/request/clients/danmaku_client.dart';
import 'package:kazumi/request/config/api_endpoints.dart';
import 'package:kazumi/request/config/danmaku_server_config.dart';
import 'package:kazumi/services/logging/logger.dart';
import 'package:kazumi/services/storage/storage.dart';

class DanmakuApi {
  static final DanmakuClient _client = DanmakuClient.instance;

  static Future<int> getDanDanBangumiIDByBgmBangumiID(
    int bgmBangumiID, {
    DanmakuServerSettings? serverSettings,
  }) async {
    final path = ApiEndpoints.formatUrl(
      ApiEndpoints.dandanAPIInfoByBgmBangumiId,
      [bgmBangumiID],
    );
    final endPoint = DanmakuServerConfig.resolveEndpoint(
      path,
      settings: serverSettings,
    );
    final jsonData = await _client.get(
      endPoint,
      serverSettings: serverSettings,
    );
    if (jsonData is! Map) {
      return 0;
    }
    return DanmakuEpisodeResponse.fromJson(
      Map<String, dynamic>.from(jsonData),
    ).bangumiId;
  }

  static Future<DanmakuEpisodeResponse> getDanDanEpisodesByDanDanBangumiID(
    int bangumiID, {
    DanmakuServerSettings? serverSettings,
  }) async {
    final path = ApiEndpoints.dandanAPIInfo + bangumiID.toString();
    final endPoint = DanmakuServerConfig.resolveEndpoint(
      path,
      settings: serverSettings,
    );
    final jsonData = await _client.get(
      endPoint,
      serverSettings: serverSettings,
    );
    if (jsonData is! Map) {
      return DanmakuEpisodeResponse.fromTemplate();
    }
    return DanmakuEpisodeResponse.fromJson(
      Map<String, dynamic>.from(jsonData),
    );
  }

  // v2 episode search avoids the anime search's 25-result cap.
  // Fetch full episode lists separately; search results can truncate them.
  static Future<DanmakuSearchResponse> searchAnimes(
    String title, {
    DanmakuServerSettings? serverSettings,
  }) async {
    final endPoint = DanmakuServerConfig.resolveEndpoint(
      ApiEndpoints.dandanAPISearchEpisodes,
      settings: serverSettings,
    );
    final jsonData = await _client.get(
      endPoint,
      queryParameters: {'anime': title, 'v2': 'true'},
      serverSettings: serverSettings,
    );
    if (jsonData is! Map) {
      return const DanmakuSearchResponse(animes: [], hasMore: false);
    }
    return DanmakuSearchResponse.fromJson(
      Map<String, dynamic>.from(jsonData),
    );
  }

  /// Fallback auto-match for custom DanDanPlay-compatible servers (such as
  /// `danmu_api`) that do not implement `/api/v2/bangumi/bgmtv/{id}`.
  static Future<({int bangumiId, List<DanmakuEntry> danmakus})>
      findDanmakuByTitle(
    String title,
    int episode, {
    DanmakuServerSettings? serverSettings,
  }) async {
    final keyword = title.trim();
    if (keyword.isEmpty || episode < 1) {
      return (bangumiId: 0, danmakus: const <DanmakuEntry>[]);
    }

    final searchResult = await searchAnimes(
      keyword,
      serverSettings: serverSettings,
    );
    if (searchResult.animes.isEmpty) {
      return (bangumiId: 0, danmakus: const <DanmakuEntry>[]);
    }

    final normalizedKeyword = keyword.toLowerCase();
    final anime = searchResult.animes.firstWhere(
      (item) => item.animeTitle.trim().toLowerCase() == normalizedKeyword,
      orElse: () => searchResult.animes.first,
    );

    List<DanmakuEpisode> episodes = const [];
    try {
      final response = await getDanDanEpisodesByDanDanBangumiID(
        anime.animeId,
        serverSettings: serverSettings,
      );
      episodes = response.episodes;
    } catch (_) {
      episodes = const [];
    }
    if (episodes.isEmpty) {
      episodes = anime.episodes;
    }
    if (episode > episodes.length) {
      return (bangumiId: anime.animeId, danmakus: const <DanmakuEntry>[]);
    }

    final targetEpisode = episodes[episode - 1];
    final danmakus = await getDanDanmakuByEpisodeID(
      targetEpisode.episodeId,
      serverSettings: serverSettings,
    );
    return (bangumiId: anime.animeId, danmakus: danmakus);
  }

  static Future<List<DanmakuEntry>> getDanDanmaku(
    int bangumiID,
    int episode, {
    DanmakuServerSettings? serverSettings,
  }) async {
    if (bangumiID == 0) {
      return [];
    }
    // Automatic matching relies on an undocumented episode ID convention.
    return _getComments(
      '$bangumiID${episode.toString().padLeft(4, '0')}',
      serverSettings: serverSettings,
    );
  }

  static Future<List<DanmakuEntry>> getDanDanmakuByEpisodeID(
    int episodeID, {
    DanmakuServerSettings? serverSettings,
  }) =>
      _getComments(
        episodeID.toString(),
        serverSettings: serverSettings,
      );

  static Future<List<DanmakuEntry>> _getComments(
    String episodeID, {
    DanmakuServerSettings? serverSettings,
  }) async {
    final endPoint = DanmakuServerConfig.resolveEndpoint(
      '${ApiEndpoints.dandanAPIComment}$episodeID',
      settings: serverSettings,
    );
    final conversion = DanmakuChConvert.fromValue(
      GStorage.getSetting(SettingsKeys.danmakuChConvert),
    );
    KazumiLogger().i('Danmaku: final request URL $endPoint');
    final jsonData = await _client.get(
      endPoint,
      queryParameters: {
        'withRelated': 'true',
        'chConvert': conversion.value.toString(),
      },
      serverSettings: serverSettings,
    );
    final rawComments =
        jsonData is Map ? jsonData['comments'] as List? : null;
    if (rawComments == null) {
      return const [];
    }
    return [
      for (final comment in rawComments)
        if (comment is Map)
          DanmakuEntry.fromJson(Map<String, dynamic>.from(comment)),
    ];
  }
}
