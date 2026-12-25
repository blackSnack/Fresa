import 'dart:typed_data';

/// Single subtitle search candidate returned by a subtitle search provider.
final class OnlineSubtitleCandidate {
  const OnlineSubtitleCandidate({
    required this.id,
    required this.provider,
    required this.title,
    required this.language,
    required this.format,
    required this.downloadCount,
    required this.releaseName,
    required this.downloadToken,
    this.instanceId = '',
    this.providerLabel = '',
    this.downloadUrl,
    this.matchHint,
    this.hearingImpaired = false,
  });

  final String id;
  final String provider;
  final String title;
  final String language;
  final String format;
  final int downloadCount;
  final String releaseName;
  final String downloadToken;
  final String instanceId;
  final String providerLabel;
  final String? downloadUrl;
  final String? matchHint;
  final bool hearingImpaired;

  OnlineSubtitleCandidate copyWith({
    String? id,
    String? provider,
    String? title,
    String? language,
    String? format,
    int? downloadCount,
    String? releaseName,
    String? downloadToken,
    String? instanceId,
    String? providerLabel,
    String? downloadUrl,
    String? matchHint,
    bool? hearingImpaired,
  }) {
    return OnlineSubtitleCandidate(
      id: id ?? this.id,
      provider: provider ?? this.provider,
      title: title ?? this.title,
      language: language ?? this.language,
      format: format ?? this.format,
      downloadCount: downloadCount ?? this.downloadCount,
      releaseName: releaseName ?? this.releaseName,
      downloadToken: downloadToken ?? this.downloadToken,
      instanceId: instanceId ?? this.instanceId,
      providerLabel: providerLabel ?? this.providerLabel,
      downloadUrl: downloadUrl ?? this.downloadUrl,
      matchHint: matchHint ?? this.matchHint,
      hearingImpaired: hearingImpaired ?? this.hearingImpaired,
    );
  }

  factory OnlineSubtitleCandidate.fromJson(Map<String, dynamic> json) {
    return OnlineSubtitleCandidate(
      id: json['id'] as String? ?? '',
      provider: json['provider'] as String? ?? '',
      title: json['title'] as String? ?? '',
      language: json['language'] as String? ?? '',
      format: json['format'] as String? ?? 'srt',
      downloadCount: (json['downloadCount'] as num?)?.toInt() ?? 0,
      releaseName: json['releaseName'] as String? ?? '',
      downloadToken: json['downloadToken'] as String? ?? '',
      instanceId: json['instanceId'] as String? ?? '',
      providerLabel: json['providerLabel'] as String? ?? '',
      downloadUrl: json['downloadUrl'] as String?,
      matchHint: json['matchHint'] as String?,
      hearingImpaired: json['hearingImpaired'] == true,
    );
  }
}

/// Aggregated search response payload shared across subtitle search providers.
final class OnlineSubtitleSearchResponse {
  const OnlineSubtitleSearchResponse({
    required this.items,
    required this.cached,
    this.warnings = const <String>[],
  });

  final List<OnlineSubtitleCandidate> items;
  final bool cached;
  final List<String> warnings;
}

/// Downloaded subtitle bytes & filename returned by a subtitle search provider.
final class OnlineSubtitleDownloadResponse {
  const OnlineSubtitleDownloadResponse({
    required this.fileName,
    required this.format,
    required this.bytes,
    required this.cached,
    this.quotaRemaining,
    this.quotaLimit,
    this.quotaResetAtMs,
  });

  final String fileName;
  final String format;
  final Uint8List bytes;
  final bool cached;
  final int? quotaRemaining;
  final int? quotaLimit;
  final int? quotaResetAtMs;
}

/// Single cue item exchanged during batch Smart Translation.
final class GatewayTranslationCue {
  const GatewayTranslationCue({
    required this.index,
    required this.text,
  });

  final int index;
  final String text;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'index': index,
        'text': text,
      };
}

/// Batch translation response returned by a [SubtitleTranslationProvider].
final class GatewayTranslationResponse {
  const GatewayTranslationResponse({
    required this.translations,
    required this.cachedCount,
    required this.translatedCount,
  });

  final List<GatewayTranslationCue> translations;
  final int cachedCount;
  final int translatedCount;
}
