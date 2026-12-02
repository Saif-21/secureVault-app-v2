import 'dart:convert';
import 'dart:io';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// Shared audio note helpers for formatting, persistent file storage, and playback sources.
class AudioNoteHelper {
  AudioNoteHelper._();

  /// Formats [totalSeconds] as `m:ss` (e.g., `0:08`, `1:24`).
  static String formatDuration(int totalSeconds) {
    final safeSeconds = totalSeconds < 0 ? 0 : totalSeconds;
    final mins = safeSeconds ~/ 60;
    final secs = safeSeconds % 60;
    return '$mins:${secs.toString().padLeft(2, '0')}';
  }

  /// Normalizes a recorder amplitude reading in dBFS (`-60..0`) into `0.0..1.0`.
  static double normalizeDbAmplitude(double currentDb) {
    if (!currentDb.isFinite) return 0.15;
    final clamped = currentDb.clamp(-55.0, 0.0);
    return ((clamped + 55.0) / 55.0).clamp(0.08, 1.0);
  }

  /// Builds a persistent `.m4a` output path inside the app's documents directory.
  static Future<String> createRecordingFilePath() async {
    final timestamp = DateTime.now().millisecondsSinceEpoch;
    final fileName = 'audio_memo_$timestamp.m4a';
    if (kIsWeb) {
      return fileName;
    }

    final docsDir = await getApplicationDocumentsDirectory();
    final audioDir = Directory('${docsDir.path}${Platform.pathSeparator}audio_notes');
    if (!audioDir.existsSync()) {
      audioDir.createSync(recursive: true);
    }
    return '${audioDir.path}${Platform.pathSeparator}$fileName';
  }

  /// Resolves an audio URI/path into an [audioplayers] [Source], or `null` if unavailable.
  static Source? resolvePlaybackSource(String? audioUri) {
    final trimmed = audioUri?.trim();
    if (trimmed == null || trimmed.isEmpty) {
      return null;
    }

    if (trimmed.startsWith('data:audio') && trimmed.contains('base64,')) {
      try {
        final b64 = trimmed.split('base64,').last;
        final bytes = base64Decode(b64);
        if (bytes.isEmpty) return null;
        return BytesSource(bytes);
      } catch (_) {
        return null;
      }
    }

    if (trimmed.startsWith('http://') ||
        trimmed.startsWith('https://') ||
        trimmed.startsWith('blob:')) {
      return UrlSource(trimmed);
    }

    if (kIsWeb) {
      return UrlSource(trimmed);
    }

    try {
      final file = File(trimmed);
      if (file.existsSync() && file.lengthSync() > 0) {
        return DeviceFileSource(trimmed);
      }
    } catch (_) {
      return null;
    }
    return null;
  }

  /// Whether [audioUri] currently resolves to a playable audio source on this device.
  static bool isPlayable(String? audioUri) {
    return resolvePlaybackSource(audioUri) != null;
  }

  /// Removes a locally saved voice memo file inside `audio_notes` when replaced or discarded.
  static Future<void> deleteTemporaryLocalFile(String? audioUri) async {
    final trimmed = audioUri?.trim();
    if (kIsWeb || trimmed == null || trimmed.isEmpty) return;
    if (!trimmed.contains('audio_notes')) return;

    try {
      final file = File(trimmed);
      if (await file.exists()) {
        await file.delete();
      }
    } catch (_) {
      // Ignore file cleanup failures.
    }
  }
}
