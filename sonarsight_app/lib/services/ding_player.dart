import 'dart:math' as math;
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/services.dart';

/// Plays a short start/stop chime with haptic feedback for mic state.
class DingPlayer {
  static final AudioPlayer _player = AudioPlayer();
  static Uint8List? _cachedWav;

  /// Rising two-tone start chime: 440 Hz then 880 Hz, about 100 ms.
  static Uint8List _buildDingWav() {
    const int sampleRate = 44100;
    const double lowFreq = 440.0;
    const double highFreq = 880.0;
    const int toneMs = 50;
    final int toneSamples = (sampleRate * toneMs) ~/ 1000;
    final int numSamples = toneSamples * 2;
    final int dataBytes = numSamples * 2;

    final buf = ByteData(44 + dataBytes);

    buf.setUint8(0, 0x52); buf.setUint8(1, 0x49);
    buf.setUint8(2, 0x46); buf.setUint8(3, 0x46);
    buf.setUint32(4, 36 + dataBytes, Endian.little);
    buf.setUint8(8, 0x57); buf.setUint8(9, 0x41);
    buf.setUint8(10, 0x56); buf.setUint8(11, 0x45);

    buf.setUint8(12, 0x66); buf.setUint8(13, 0x6D);
    buf.setUint8(14, 0x74); buf.setUint8(15, 0x20);
    buf.setUint32(16, 16, Endian.little);
    buf.setUint16(20, 1, Endian.little);
    buf.setUint16(22, 1, Endian.little);
    buf.setUint32(24, sampleRate, Endian.little);
    buf.setUint32(28, sampleRate * 2, Endian.little);
    buf.setUint16(32, 2, Endian.little);
    buf.setUint16(34, 16, Endian.little);

    buf.setUint8(36, 0x64); buf.setUint8(37, 0x61);
    buf.setUint8(38, 0x74); buf.setUint8(39, 0x61);
    buf.setUint32(40, dataBytes, Endian.little);

    for (int i = 0; i < numSamples; i++) {
      final bool secondTone = i >= toneSamples;
      final int toneIndex = secondTone ? i - toneSamples : i;
      final double freq = secondTone ? highFreq : lowFreq;
      final double pos = toneIndex / toneSamples;
      final double env = math.sin(math.pi * pos);
      final double sample =
          math.sin(2 * math.pi * freq * (toneIndex / sampleRate)) * 0.60 * env;
      final int pcm = (sample * 32767).round().clamp(-32768, 32767);
      buf.setInt16(44 + i * 2, pcm, Endian.little);
    }
    return buf.buffer.asUint8List();
  }

  static DateTime? _lastDingAt;

  /// Fires haptic feedback and plays the ding tone.
  /// Safe to call without await -- errors are swallowed so the mic still opens.
  /// Debounced to 800 ms to prevent double-dings on devices that fire multiple gesture events.
  static Future<void> playDing() async {
    final now = DateTime.now();
    if (_lastDingAt != null && now.difference(_lastDingAt!) < const Duration(milliseconds: 800)) return;
    _lastDingAt = now;
    await HapticFeedback.lightImpact();
    try {
      _cachedWav ??= _buildDingWav();
      await _player.stop();
      await _player.play(BytesSource(_cachedWav!));
    } catch (_) {
      // Audio failure is non-fatal -- haptic already fired
    }
  }

  /// Releases audio focus so SpeechRecognizer can open the microphone.
  static Future<void> stopAll() async {
    try {
      await _player.stop();
    } catch (_) {}
    try {
      await _stopPlayer.stop();
    } catch (_) {}
    try {
      await _processingPlayer.stop();
    } catch (_) {}
  }

  static void dispose() => _player.dispose();

  // ── Stop ding ────────────────────────────────────────────────────────────────

  static Uint8List? _cachedStopWav;
  static final AudioPlayer _stopPlayer = AudioPlayer();

  /// Generates a 140ms descending 440 Hz sine-wave WAV for the "stop" cue.
  static Uint8List _buildStopDingWav() {
    const int sampleRate = 44100;
    const double startFreq = 660.0; // descends from 660 → 440 Hz
    const double endFreq = 440.0;
    const int durationMs = 140;
    final int numSamples = (sampleRate * durationMs) ~/ 1000;
    final int dataBytes = numSamples * 2;

    final buf = ByteData(44 + dataBytes);
    // RIFF header
    buf.setUint8(0, 0x52); buf.setUint8(1, 0x49);
    buf.setUint8(2, 0x46); buf.setUint8(3, 0x46);
    buf.setUint32(4, 36 + dataBytes, Endian.little);
    buf.setUint8(8, 0x57); buf.setUint8(9, 0x41);
    buf.setUint8(10, 0x56); buf.setUint8(11, 0x45);
    // fmt chunk
    buf.setUint8(12, 0x66); buf.setUint8(13, 0x6D);
    buf.setUint8(14, 0x74); buf.setUint8(15, 0x20);
    buf.setUint32(16, 16, Endian.little);
    buf.setUint16(20, 1, Endian.little);
    buf.setUint16(22, 1, Endian.little);
    buf.setUint32(24, sampleRate, Endian.little);
    buf.setUint32(28, sampleRate * 2, Endian.little);
    buf.setUint16(32, 2, Endian.little);
    buf.setUint16(34, 16, Endian.little);
    // data chunk
    buf.setUint8(36, 0x64); buf.setUint8(37, 0x61);
    buf.setUint8(38, 0x74); buf.setUint8(39, 0x61);
    buf.setUint32(40, dataBytes, Endian.little);

    double phase = 0.0;
    for (int i = 0; i < numSamples; i++) {
      final double pos = i / numSamples;
      final double freq = startFreq + (endFreq - startFreq) * pos;
      phase += 2 * math.pi * freq / sampleRate;
      // Envelope: slight fade-out from the start
      final double env = math.pow(1.0 - pos, 0.5).toDouble();
      final double sample = math.sin(phase) * 0.55 * env;
      final int pcm = (sample * 32767).round().clamp(-32768, 32767);
      buf.setInt16(44 + i * 2, pcm, Endian.little);
    }
    return buf.buffer.asUint8List();
  }

  /// Plays the "stop" ding tone with a lighter haptic for clear state change.
  static Future<void> playStopDing() async {
    await HapticFeedback.mediumImpact();
    try {
      _cachedStopWav ??= _buildStopDingWav();
      await _stopPlayer.stop();
      await _stopPlayer.play(BytesSource(_cachedStopWav!));
    } catch (_) {
      // Audio failure is non-fatal
    }
  }

  // ── Processing tone ──────────────────────────────────────────────────────────

  static Uint8List? _cachedProcessingWav;
  static final AudioPlayer _processingPlayer = AudioPlayer();

  /// Generates two soft 520 Hz blips separated by silence: a "thinking" cue.
  static Uint8List _buildProcessingWav() {
    const int sampleRate = 44100;
    const double frequency = 520.0;
    const int blipMs = 70;
    const int gapMs = 70;
    final int blipSamples = (sampleRate * blipMs) ~/ 1000;
    final int gapSamples = (sampleRate * gapMs) ~/ 1000;
    final int numSamples = blipSamples * 2 + gapSamples;
    final int dataBytes = numSamples * 2;

    final buf = ByteData(44 + dataBytes);
    // RIFF header
    buf.setUint8(0, 0x52); buf.setUint8(1, 0x49);
    buf.setUint8(2, 0x46); buf.setUint8(3, 0x46);
    buf.setUint32(4, 36 + dataBytes, Endian.little);
    buf.setUint8(8, 0x57); buf.setUint8(9, 0x41);
    buf.setUint8(10, 0x56); buf.setUint8(11, 0x45);
    // fmt chunk
    buf.setUint8(12, 0x66); buf.setUint8(13, 0x6D);
    buf.setUint8(14, 0x74); buf.setUint8(15, 0x20);
    buf.setUint32(16, 16, Endian.little);
    buf.setUint16(20, 1, Endian.little);
    buf.setUint16(22, 1, Endian.little);
    buf.setUint32(24, sampleRate, Endian.little);
    buf.setUint32(28, sampleRate * 2, Endian.little);
    buf.setUint16(32, 2, Endian.little);
    buf.setUint16(34, 16, Endian.little);
    // data chunk
    buf.setUint8(36, 0x64); buf.setUint8(37, 0x61);
    buf.setUint8(38, 0x74); buf.setUint8(39, 0x61);
    buf.setUint32(40, dataBytes, Endian.little);

    for (int i = 0; i < numSamples; i++) {
      double sample = 0;
      final int blipIndex = i < blipSamples
          ? i
          : (i >= blipSamples + gapSamples ? i - blipSamples - gapSamples : -1);
      if (blipIndex >= 0) {
        final double pos = blipIndex / blipSamples;
        // Symmetric fade so short blips do not click.
        final double env = math.sin(math.pi * pos);
        sample = math.sin(2 * math.pi * frequency * (i / sampleRate)) * 0.35 * env;
      }
      final int pcm = (sample * 32767).round().clamp(-32768, 32767);
      buf.setInt16(44 + i * 2, pcm, Endian.little);
    }
    return buf.buffer.asUint8List();
  }

  /// Plays a soft double-blip while a cloud AI request runs, so the user is
  /// not left in silence. Safe to fire without await.
  static Future<void> playProcessingTone() async {
    await HapticFeedback.selectionClick();
    try {
      _cachedProcessingWav ??= _buildProcessingWav();
      await _processingPlayer.stop();
      await _processingPlayer.play(BytesSource(_cachedProcessingWav!));
    } catch (_) {
      // Audio failure is non-fatal
    }
  }
}
