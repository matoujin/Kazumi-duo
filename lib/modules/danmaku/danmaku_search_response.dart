import 'package:kazumi/modules/danmaku/danmaku_episode_response.dart';

/// Response of `/api/v2/search/episodes`.
///
/// Entries carry no cover, rating or air date, unlike `/api/v2/search/anime`.
class DanmakuSearchAnime {
  final int animeId;
  final String animeTitle;
  final String typeDescription;
  final List<DanmakuEpisode> episodes;

  const DanmakuSearchAnime({
    required this.animeId,
    required this.animeTitle,
    required this.typeDescription,
    this.episodes = const [],
  });

  factory DanmakuSearchAnime.fromJson(Map<String, dynamic> json) {
    final rawEpisodes = json['episodes'];
    final episodes = rawEpisodes is List
        ? rawEpisodes
            .whereType<Map>()
            .map((e) => DanmakuEpisode.fromJson(Map<String, dynamic>.from(e)))
            .toList()
        : const <DanmakuEpisode>[];
    return DanmakuSearchAnime(
      animeId: (json['animeId'] as num).toInt(),
      animeTitle: json['animeTitle']?.toString() ?? '',
      typeDescription: json['typeDescription']?.toString() ?? '',
      episodes: episodes,
    );
  }
}

class DanmakuSearchResponse {
  final List<DanmakuSearchAnime> animes;

  /// Result set was truncated; the user should narrow the keyword.
  final bool hasMore;

  const DanmakuSearchResponse({
    required this.animes,
    required this.hasMore,
  });

  factory DanmakuSearchResponse.fromJson(Map<String, dynamic> json) {
    final list = json['animes'];
    final animes = list is List
        ? list
            .whereType<Map>()
            .map((i) => DanmakuSearchAnime.fromJson(Map<String, dynamic>.from(i)))
            .toList()
        : const <DanmakuSearchAnime>[];
    return DanmakuSearchResponse(
      animes: animes,
      hasMore: json['hasMore'] == true,
    );
  }
}
