import 'package:PiliPlus/models_new/live/live_room_play_info/stream.dart';
import 'package:dlna_dart/dlna.dart';
import 'package:dlna_dart/xmlParser.dart' show VideoMime;

/// Treat legacy Lebo control URLs as relative paths, not URI schemes.
void normalizeLegacyDlnaControlUrls(DLNADevice device) {
  for (final service in device.info.serviceList) {
    final path = service['controlURL'];
    if (path is String && path.startsWith('_urn:schemas-upnp-org:service:')) {
      service['controlURL'] = './$path';
    }
  }
}

class LiveDlnaSource {
  const LiveDlnaSource({required this.url, required this.type});

  final String url;
  final VideoMime type;
}

VideoMime? liveDlnaMimeType(String? formatName) =>
    switch (formatName?.toLowerCase()) {
      'flv' => VideoMime.flv,
      'ts' => VideoMime.ts,
      'fmp4' => VideoMime.mp4,
      _ => null,
    };

LiveDlnaSource? findLiveDlnaSource(List<Stream> streams) {
  for (final stream in streams) {
    if (stream.protocolName?.toLowerCase() != 'http_hls') continue;

    final formats = [...stream.format]
      ..sort((a, b) {
        final aIsTs = a.formatName?.toLowerCase() == 'ts';
        final bIsTs = b.formatName?.toLowerCase() == 'ts';
        return (bIsTs ? 1 : 0).compareTo(aIsTs ? 1 : 0);
      });

    for (final format in formats) {
      if (format.codec.isEmpty) continue;
      final codec = format.codec.firstWhere(
        (codec) => codec.codecName?.toLowerCase() == 'avc',
        orElse: () => format.codec.first,
      );
      if (codec.urlInfo.isNotEmpty) {
        final urlInfo = codec.urlInfo.first;
        return LiveDlnaSource(
          url: '${urlInfo.host}${codec.baseUrl}${urlInfo.extra}',
          type: VideoMime.hls,
        );
      }
    }
  }
  return null;
}

void throwIfDlnaFault(String response) {
  if (RegExp(
    r'<(?:[a-z][\w.-]*:)?fault(?:\s|>)',
    caseSensitive: false,
  ).hasMatch(response)) {
    throw const FormatException('设备拒绝了播放地址');
  }
}

String describeDlnaError(Object error) {
  if (error is FormatException) return error.message;
  final statusCode = RegExp(
    r'status\s+(\d+)',
    caseSensitive: false,
  ).firstMatch(error.toString())?.group(1);
  return statusCode == null ? error.runtimeType.toString() : 'HTTP $statusCode';
}
