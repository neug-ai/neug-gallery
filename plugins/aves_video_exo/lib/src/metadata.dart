import 'dart:ui' as ui;

import 'package:aves_video/aves_video.dart';

/// Lightweight metadata fallback for the photo-focused China build.
///
/// Android's existing MediaStore/metadata pipeline remains authoritative for
/// catalog data and thumbnails. The video backend is retained primarily for
/// motion-photo playback, without pulling in MPV merely for optional probing.
class ExoVideoMetadataFetcher extends AvesVideoMetadataFetcher {
  @override
  void init() {}

  @override
  Future<Map<String, Object?>> getMetadata({
    required String uri,
    required String mimeType,
  }) async => const {};

  @override
  Future<(int, int?)> computeSlowMotionFactorAndDuration({
    required String uri,
    required String mimeType,
  }) async => (1, null);

  @override
  Future<ui.ImageDescriptor?> getThumbnailDescriptor({
    required String uri,
    required String mimeType,
    required double targetExtentDip,
  }) async => null;
}
