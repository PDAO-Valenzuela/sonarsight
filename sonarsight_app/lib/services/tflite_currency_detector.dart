import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:tflite_flutter/tflite_flutter.dart';

import 'currency_detection_filters.dart';
import 'currency_inference_service.dart';
import '../utils/app_log.dart';

class _ModelRun {
  final CurrencyTestModel model;
  final List<DetectionCandidate> accepted;

  /// Post-NMS candidates (including weak ones) for test-mode overlays.
  final List<DetectionCandidate> candidates;

  /// Per-class NMS output before duplicate / overlap merging (scan log).
  final List<DetectionCandidate> raw;
  final DetectionCandidate? rejectedTop;
  final String? loadNote;

  /// Candidates the per-model guards dropped, with the reason (dev banner).
  final List<String> rejectedNotes;

  /// Scored and reported, but kept out of the final result (bill A/B compare).
  final bool reportOnly;

  const _ModelRun({
    required this.model,
    required this.accepted,
    this.candidates = const [],
    this.raw = const [],
    this.rejectedTop,
    this.loadNote,
    this.rejectedNotes = const [],
    this.reportOnly = false,
  });
}

/// On-device models the camera model dev tool can turn on or off.
enum CurrencyTestModel {
  /// Latest bills model (`best_final.tflite`) with hand / not-bill classes.
  main('Bills final'),

  /// Previous 6-class bills model (`best_billver2.tflite`) for A/B compare.
  billOld('Bills v2'),

  /// Dedicated coins model (`best_coin.tflite`).
  coin('Coin');

  bool get isBillModel => this != CurrencyTestModel.coin;

  final String label;
  const CurrencyTestModel(this.label);
}

/// On-device YOLO11 currency detector (Ultralytics TFLite export).
///
/// Bills and coins use separate models so each specializes on its shape.
/// Model input: float32 NCHW [1, 3, 640, 640]
/// Model output: float32 [1, 4 + numClasses, 8400]
class TfliteCurrencyDetector {
  /// Shared instance so Home can preload the model before Camera opens.
  /// Loading TFLite + Camera at the same time often kills wireless ADB.
  static final TfliteCurrencyDetector instance = TfliteCurrencyDetector._();

  factory TfliteCurrencyDetector() => instance;

  TfliteCurrencyDetector._();

  /// Keep the current bills model — it is the most accurate path.
  static const String modelAssetPath = 'assets/models/best_final.tflite';
  static const String labelsAssetPath = 'assets/models/bill_final_labels.txt';
  static const String coinModelAssetPath = 'assets/models/best_coin.tflite';
  static const String coinLabelsAssetPath = 'assets/models/coin_labels.txt';
  static const String oldBillModelAssetPath = 'assets/models/best_billver2.tflite';
  static const String oldBillLabelsAssetPath = 'assets/models/bill_v2_labels.txt';

  /// Bills stay on `best_final.tflite`. Coins use `best_coin.tflite`.
  /// Coin recognition remains weaker than bills; include it so scans can
  /// still name ₱1, ₱5, ₱10, and ₱20 coins.
  final Set<CurrencyTestModel> _enabledModels = {
    CurrencyTestModel.main,
    CurrencyTestModel.coin,
  };

  static const int inputSize = 640;
  static const double scoreThreshold = 0.25;
  static const double iouThreshold = 0.50;
  static const int _planeSize = inputSize * inputSize;
  static const int _inputFloatCount = 3 * _planeSize;

  Interpreter? _interpreter;
  List<String> _labels = const [];
  List<int?> _denominationByClass = const [];

  Interpreter? _coinInterpreter;
  List<String> _coinLabels = const [];
  List<int?> _coinDenominationByClass = const [];

  Interpreter? _oldBillInterpreter;
  List<String> _oldBillLabels = const [];
  List<int?> _oldBillDenominationByClass = const [];

  bool _isLoading = false;
  bool _isDetecting = false;
  DateTime? _detectStartedAt;
  String? _loadError;
  Future<void> _loadChain = Future<void>.value();

  /// Reused every inference to avoid GC churn.
  final Float32List _inputFloats = Float32List(_inputFloatCount);
  late final Uint8List _inputBytes = _inputFloats.buffer.asUint8List();

  Set<CurrencyTestModel> get enabledModels => Set.unmodifiable(_enabledModels);

  /// Dev tool: when true, NMS + 50% only (no shape/crowd/overlap merges).
  /// Production keeps this false so normal guards run.
  bool bypassFilters = false;
  static const double rawMinConfidence = 0.50;

  bool get isLoading => _isLoading;

  bool get isReady => _enabledModels.any(_isModelLoaded);

  String? get loadError => _loadError;

  bool _isModelLoaded(CurrencyTestModel model) {
    switch (model) {
      case CurrencyTestModel.main:
        return _interpreter != null && _labels.isNotEmpty;
      case CurrencyTestModel.billOld:
        return _oldBillInterpreter != null && _oldBillLabels.isNotEmpty;
      case CurrencyTestModel.coin:
        return _coinInterpreter != null && _coinLabels.isNotEmpty;
    }
  }

  /// Clears a stuck busy flag after a native hang / aborted scan.
  void forceUnlock() {
    if (_isDetecting) {
      appLog('TfliteCurrencyDetector: forceUnlock()');
    }
    _isDetecting = false;
    _detectStartedAt = null;
  }

  Future<void> ensureLoaded() {
    final run = _loadChain.then((_) => _ensureLoadedBody());
    _loadChain = run.catchError((Object _) {});
    return run;
  }

  /// Loads the selected models and unloads the ones that were turned off.
  /// An empty selection is ignored so a scan always has a model.
  Future<void> setEnabledModels(Set<CurrencyTestModel> models) {
    final run = _loadChain.then((_) async {
      while (_isDetecting) {
        await Future<void>.delayed(const Duration(milliseconds: 40));
      }
      if (models.isEmpty) return;
      _enabledModels
        ..clear()
        ..addAll(models);
      _releaseDisabledModels();
      await _ensureLoadedBody();
    });
    _loadChain = run.catchError((Object _) {});
    return run;
  }

  Future<void> _ensureLoadedBody() async {
    if (_enabledModels.every(_isModelLoaded)) return;
    _isLoading = true;
    Object? firstError;
    try {
      for (final model in List<CurrencyTestModel>.of(_enabledModels)) {
        if (_isModelLoaded(model)) continue;
        try {
          await _loadModel(model);
        } catch (e, st) {
          firstError ??= e;
          if (kDebugMode) {
            appLog('TfliteCurrencyDetector: failed to load $model: $e');
            appLog('$st');
          }
        }
      }
      _loadError = firstError?.toString();
      if (kDebugMode) {
        appLog(
          'TfliteCurrencyDetector: enabled=$_enabledModels '
          'main=${_labels.length}labels '
          'billOld=${_oldBillLabels.length}labels '
          'coin=${_coinLabels.length}labels '
          'error=$_loadError',
        );
      }
    } finally {
      _isLoading = false;
    }
  }

  Future<void> _loadModel(CurrencyTestModel model) async {
    switch (model) {
      case CurrencyTestModel.main:
        final loaded = await _loadModelBundle(
          modelPath: modelAssetPath,
          labelsPath: labelsAssetPath,
        );
        _labels = loaded.labels;
        _denominationByClass = loaded.denominations;
        _interpreter = loaded.interpreter;
      case CurrencyTestModel.billOld:
        final loaded = await _loadModelBundle(
          modelPath: oldBillModelAssetPath,
          labelsPath: oldBillLabelsAssetPath,
        );
        _oldBillLabels = loaded.labels;
        _oldBillDenominationByClass = loaded.denominations;
        _oldBillInterpreter = loaded.interpreter;
      case CurrencyTestModel.coin:
        final loaded = await _loadModelBundle(
          modelPath: coinModelAssetPath,
          labelsPath: coinLabelsAssetPath,
        );
        _coinLabels = loaded.labels;
        _coinDenominationByClass = loaded.denominations;
        _coinInterpreter = loaded.interpreter;
    }
  }

  void _releaseDisabledModels() {
    if (!_enabledModels.contains(CurrencyTestModel.main)) {
      _interpreter?.close();
      _interpreter = null;
      _labels = const [];
      _denominationByClass = const [];
    }
    if (!_enabledModels.contains(CurrencyTestModel.billOld)) {
      _oldBillInterpreter?.close();
      _oldBillInterpreter = null;
      _oldBillLabels = const [];
      _oldBillDenominationByClass = const [];
    }
    if (!_enabledModels.contains(CurrencyTestModel.coin)) {
      _coinInterpreter?.close();
      _coinInterpreter = null;
      _coinLabels = const [];
      _coinDenominationByClass = const [];
    }
  }

  static Future<
    ({Interpreter interpreter, List<String> labels, List<int?> denominations})
  >
  _loadModelBundle({
    required String modelPath,
    required String labelsPath,
  }) async {
    final labelsData = await rootBundle.loadString(labelsPath);
    final labels = labelsData
        .split(RegExp(r'\r?\n'))
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .toList(growable: false);
    final denominations = labels
        .map(denominationFromLabel)
        .toList(growable: false);

    final modelBuffer = await rootBundle.load(modelPath);
    final bytes = modelBuffer.buffer.asUint8List(
      modelBuffer.offsetInBytes,
      modelBuffer.lengthInBytes,
    );
    return (
      interpreter: _createInterpreter(bytes),
      labels: labels,
      denominations: denominations,
    );
  }

  static Interpreter _createInterpreter(Uint8List bytes) {
    // XNNPACK delegate SIGSEGV'd on Samsung A71 with this YOLO model.
    // Multi-thread CPU interpreter is stable enough for on-device detection.
    final options = InterpreterOptions()..threads = 4;
    return Interpreter.fromBuffer(bytes, options: options);
  }

  Future<CurrencyInferenceResult> detect(Uint8List imageBytes) async {
    final gate = _beginDetect();
    if (gate != null) return gate;
    try {
      final prepared = await _prepareInputRgbaAsync(imageBytes);
      if (prepared == null) {
        return const CurrencyInferenceResult.failure(
          'Could not decode camera image for on-device detection.',
        );
      }
      return _inferPrepared(prepared);
    } catch (e) {
      if (kDebugMode) {
        appLog('TfliteCurrencyDetector: inference failed: $e');
      }
      return const CurrencyInferenceResult.failure(
        'On-device inference failed.',
      );
    } finally {
      _isDetecting = false;
      _detectStartedAt = null;
    }
  }

  /// Skip PNG encode/decode when the camera already has an RGBA frame.
  Future<CurrencyInferenceResult> detectRgba(
    Uint8List rgba, {
    required int width,
    required int height,
  }) async {
    final gate = _beginDetect();
    if (gate != null) return gate;
    try {
      return _inferPrepared(
        _RgbaImage(rgba: rgba, width: width, height: height),
      );
    } catch (e) {
      if (kDebugMode) {
        appLog('TfliteCurrencyDetector: inference failed: $e');
      }
      return const CurrencyInferenceResult.failure(
        'On-device inference failed.',
      );
    } finally {
      _isDetecting = false;
      _detectStartedAt = null;
    }
  }

  CurrencyInferenceResult? _beginDetect() {
    if (!isReady) {
      return CurrencyInferenceResult.failure(
        _loadError == null
            ? 'On-device model is not ready.'
            : 'On-device model failed to load: $_loadError',
      );
    }
    if (_isDetecting) {
      final started = _detectStartedAt;
      final stuck =
          started == null ||
          DateTime.now().difference(started) > const Duration(seconds: 16);
      if (stuck) {
        appLog('TfliteCurrencyDetector: clearing stale detect lock');
        forceUnlock();
      } else {
        return const CurrencyInferenceResult.failure(
          'Detection already in progress.',
        );
      }
    }
    _isDetecting = true;
    _detectStartedAt = DateTime.now();
    return null;
  }

  Future<CurrencyInferenceResult> _inferPrepared(_RgbaImage prepared) async {
    try {
      final totalSw = kDebugMode ? Stopwatch() : null;
      totalSw?.start();
      final prepSw = kDebugMode ? Stopwatch() : null;
      prepSw?.start();

      final letterbox = _fillInputFromRgba(
        prepared.rgba,
        prepared.width,
        prepared.height,
        _inputFloats,
      );
      CurrencyDetectionFilters.contentArea =
          letterbox.contentW * letterbox.contentH;
      List<CurrencyDetectionBox> overlayFor(List<DetectionCandidate> dets) =>
          CurrencyDetectionFilters.toPublicBoxes(
            dets.map((det) => _toImageSpace(det, letterbox)).toList(),
          );
      // Yield after the heavy pixel copy so the UI can process input.
      await Future<void>.delayed(Duration.zero);
      prepSw?.stop();

      // Let the scanning TTS / UI breathe before the native invoke.
      await Future<void>.delayed(Duration.zero);

      final inferSw = kDebugMode ? Stopwatch() : null;
      inferSw?.start();

      final enabled = List<CurrencyTestModel>.of(_enabledModels)
        ..sort((a, b) => a.index.compareTo(b.index));
      final comparingBills =
          enabled.contains(CurrencyTestModel.main) &&
          enabled.contains(CurrencyTestModel.billOld);
      final runs = <_ModelRun>[];
      final dropReasons = Map<DetectionCandidate, String>.identity();
      for (final model in enabled) {
        final reportOnly = comparingBills && model == CurrencyTestModel.billOld;
        final interpreter = _interpreterFor(model);
        if (interpreter == null) {
          runs.add(
            _ModelRun(
              model: model,
              accepted: const [],
              loadNote: 'not loaded',
              reportOnly: reportOnly,
            ),
          );
          continue;
        }
        final scoped = _tagSource(
          model,
          _scopeDetections(
            model,
            _runInterpreter(interpreter, _denominationsFor(model)),
            enabled,
          ),
        );
        final rejectedNotes = <String>[];
        final raw = _nmsPerClass(scoped, iouThreshold);
        // Filters on: collapse different-class boxes on the same object.
        // Filters off: keep post-NMS boxes as-is (raw model for accuracy).
        final unique = bypassFilters
            ? raw
            : CurrencyDetectionFilters.suppressOverlappingClasses(
                raw,
                notes: rejectedNotes,
                reasons: dropReasons,
              );
        final accepted = <DetectionCandidate>[];
        for (final det in unique) {
          final reason = bypassFilters
              ? (det.hasValidBox && det.confidence >= rawMinConfidence
                    ? null
                    : 'below ${(rawMinConfidence * 100).round()}%')
              : CurrencyDetectionFilters.guardRejectReason(det);
          if (reason == null) {
            accepted.add(det);
          } else {
            rejectedNotes.add(
              '${CurrencyDetectionFilters.describe(det)} $reason',
            );
            dropReasons[det] = reason;
          }
        }
        DetectionCandidate? rejectedTop;
        if (accepted.isEmpty && unique.isNotEmpty) {
          rejectedTop = unique.reduce(
            (a, b) => a.confidence >= b.confidence ? a : b,
          );
        }
        runs.add(
          _ModelRun(
            model: model,
            accepted: accepted,
            candidates: unique,
            raw: raw,
            rejectedTop: rejectedTop,
            rejectedNotes: rejectedNotes,
            reportOnly: reportOnly,
          ),
        );
      }
      inferSw?.stop();
      final postSw = kDebugMode ? Stopwatch() : null;
      postSw?.start();
      final sourceTag = enabled.map((model) => model.name).join('+');
      final resultRuns = runs.where((run) => !run.reportOnly).toList();
      final pool = resultRuns
          .expand((run) => run.accepted)
          .toList(growable: false);
      final finalNotes = <String>[];
      // Filters off: no cross-class merge / crowd cleanup — accepted boxes win.
      final filtered = bypassFilters
          ? (List<DetectionCandidate>.of(pool)
              ..sort((a, b) => b.confidence.compareTo(a.confidence)))
          : CurrencyDetectionFilters.finalizeAccepted(
              pool,
              notes: finalNotes,
              reasons: dropReasons,
            );
      final modelReport = _formatModelReport(
        runs,
        filtered: filtered,
        finalNotes: finalNotes,
        filtersOff: bypassFilters,
      );
      // Overlay the saveable boxes only. Drawing every coin candidate made
      // ₱5/₱10 boxes appear on a bill even when those guesses were rejected.
      final overlayBoxes = overlayFor(filtered);
      final testBoxes = _testBoxes(
        runs,
        filtered: filtered,
        reasons: dropReasons,
        letterbox: letterbox,
      );

      if (filtered.isEmpty) {
        if (kVerboseAppLogs) {
          appLog(modelReport);
          _debugPrintCoinGuessReport(
            sourceTag: sourceTag,
            accepted: const [],
            reason: 'no accepted guess',
          );
        }
        final sawAnything = resultRuns.any(
          (run) =>
              run.accepted.isNotEmpty ||
              run.rejectedTop != null ||
              run.candidates.isNotEmpty,
        );
        return CurrencyInferenceResult.failure(
          sawAnything
              ? 'All detected items were below confidence threshold.'
              : 'No currency object detected.',
          guidance: _guidanceFromDetections(
            resultRuns
                .map((run) => run.rejectedTop)
                .whereType<DetectionCandidate>()
                .toList(growable: false),
          ),
          modelReport: modelReport,
          boxes: overlayBoxes,
          testBoxes: testBoxes,
        );
      }

      final denominations = filtered
          .map((det) => det.denomination)
          .toList(growable: false);
      final bestConfidence = filtered.first.confidence;
      postSw?.stop();
      totalSw?.stop();

      if (kVerboseAppLogs) {
        appLog(modelReport);
        _debugPrintCoinGuessReport(sourceTag: sourceTag, accepted: filtered);
        appLog(
          'TfliteCurrencyDetector timings ms: '
          'prep=${prepSw?.elapsedMilliseconds} '
          'infer=${inferSw?.elapsedMilliseconds} '
          'post=${postSw?.elapsedMilliseconds} '
          'total=${totalSw?.elapsedMilliseconds}',
        );
      }

      return CurrencyInferenceResult(
        denomination: denominations.first,
        denominations: List<int>.unmodifiable(denominations),
        confidence: bestConfidence,
        success: true,
        message: 'on-device:$sourceTag',
        guidance: _guidanceFromDetections(filtered),
        modelReport: modelReport,
        boxes: overlayBoxes,
        testBoxes: testBoxes,
      );
    } catch (e) {
      if (kDebugMode) {
        appLog('TfliteCurrencyDetector: inference failed: $e');
      }
      return const CurrencyInferenceResult.failure(
        'On-device inference failed.',
      );
    }
  }

  List<DetectionCandidate> _runInterpreter(
    Interpreter interpreter,
    List<int?> denominations,
  ) {
    interpreter.getInputTensor(0).data = _inputBytes;
    interpreter.invoke();
    final outputTensor = interpreter.getOutputTensor(0);
    final outputBytes = outputTensor.data;
    final output = Float32List.view(
      outputBytes.buffer,
      outputBytes.offsetInBytes,
      outputBytes.lengthInBytes ~/ Float32List.bytesPerElement,
    );
    return _parseYoloOutputFlat(
      output,
      shape: outputTensor.shape,
      denominations: denominations,
    );
  }

  Interpreter? _interpreterFor(CurrencyTestModel model) {
    switch (model) {
      case CurrencyTestModel.main:
        return _interpreter;
      case CurrencyTestModel.billOld:
        return _oldBillInterpreter;
      case CurrencyTestModel.coin:
        return _coinInterpreter;
    }
  }

  List<int?> _denominationsFor(CurrencyTestModel model) {
    switch (model) {
      case CurrencyTestModel.main:
        return _denominationByClass;
      case CurrencyTestModel.billOld:
        return _oldBillDenominationByClass;
      case CurrencyTestModel.coin:
        return _coinDenominationByClass;
    }
  }

  /// Coin model only returns peso coins. When the coin model is also on, the
  /// bills model contributes bill denominations so the same object is not
  /// counted twice. Bills-only keeps every class that model knows.
  List<DetectionCandidate> _scopeDetections(
    CurrencyTestModel model,
    List<DetectionCandidate> raw,
    List<CurrencyTestModel> enabled,
  ) {
    switch (model) {
      case CurrencyTestModel.coin:
        return raw
            .where(
              (det) => CurrencyDetectionFilters.isCoinDenom(det.denomination),
            )
            .toList(growable: false);
      case CurrencyTestModel.main:
      case CurrencyTestModel.billOld:
        final coinsAlsoOn = enabled.contains(CurrencyTestModel.coin);
        if (!coinsAlsoOn) return raw;
        return raw
            .where(
              (det) => CurrencyDetectionFilters.isBillDenom(det.denomination),
            )
            .toList(growable: false);
    }
  }

  static List<DetectionCandidate> _tagSource(
    CurrencyTestModel model,
    List<DetectionCandidate> dets,
  ) {
    final source = model == CurrencyTestModel.coin
        ? CurrencyDetectionSource.coin
        : CurrencyDetectionSource.bill;
    return dets.map((det) => det.withSource(source)).toList(growable: false);
  }

  static const int _maxReportNotes = 3;

  /// One line per model (passed boxes, then why others were dropped), then
  /// the final spoken result and why passed boxes were still dropped.
  static String _formatModelReport(
    List<_ModelRun> runs, {
    required List<DetectionCandidate> filtered,
    required List<String> finalNotes,
    required bool filtersOff,
  }) {
    final lines = <String>[];
    if (filtersOff) lines.add('[Filters off]');
    for (final run in runs) {
      final name = run.reportOnly
          ? '${run.model.label} (compare)'
          : run.model.label;
      if (run.loadNote != null) {
        lines.add('$name: ${run.loadNote}');
        continue;
      }
      final passed = run.accepted.isEmpty
          ? (run.candidates.isEmpty ? 'no detection' : 'none passed')
          : run.accepted.map(CurrencyDetectionFilters.describe).join(', ');
      lines.add('$name: $passed');
      for (final note in run.rejectedNotes.take(_maxReportNotes)) {
        lines.add('  ✗ $note');
      }
    }
    lines.add(
      filtered.isEmpty
          ? 'Final: nothing'
          : 'Final: ${filtered.map(CurrencyDetectionFilters.describe).join(' + ')}',
    );
    for (final note in finalNotes.take(_maxReportNotes)) {
      lines.add('  ✗ $note');
    }
    return lines.join('\n');
  }

  static List<CurrencyTestBox> _testBoxes(
    List<_ModelRun> runs, {
    required List<DetectionCandidate> filtered,
    required Map<DetectionCandidate, String> reasons,
    required _Letterbox letterbox,
  }) {
    const size = inputSize * 1.0;
    final out = <CurrencyTestBox>[];
    for (final run in runs) {
      for (final det in run.raw) {
        final isFinal = filtered.any((kept) => identical(kept, det));
        final image = _toImageSpace(det, letterbox);
        out.add(
          CurrencyTestBox(
            model: run.model.label,
            box: CurrencyDetectionBox(
              left: image.left / size,
              top: image.top / size,
              right: image.right / size,
              bottom: image.bottom / size,
              denomination: det.denomination,
              confidence: det.confidence,
              source: det.source,
            ),
            droppedBecause: isFinal
                ? null
                : reasons[det] ??
                      (run.reportOnly ? 'compare only' : 'not in final'),
          ),
        );
      }
    }
    return List<CurrencyTestBox>.unmodifiable(out);
  }

  void dispose() {
    _interpreter?.close();
    _interpreter = null;
    _oldBillInterpreter?.close();
    _oldBillInterpreter = null;
    _coinInterpreter?.close();
    _coinInterpreter = null;
  }

  static int? denominationFromLabel(String label) {
    final text = label.trim().toLowerCase();
    if (text.isEmpty || text == '_' || text == 'ignore' || text == '-') {
      return null;
    }

    // Negative / distractor classes from best_final — never spoken as money.
    if (text == 'hand' ||
        text == 'not bill' ||
        text == 'not_bill' ||
        text == 'notbill') {
      return null;
    }

    // Centavo classes (0_01, 0_05, 0_10, 0_25) — never returned as results.
    if (text.startsWith('0_') ||
        text.startsWith('0-') ||
        text.startsWith('0.')) {
      return null;
    }

    return CurrencyInferenceResult.normalizeDenomination(text);
  }

  static Future<_RgbaImage?> _prepareInputRgbaAsync(Uint8List bytes) async {
    try {
      final codec = await ui.instantiateImageCodec(
        bytes,
        targetWidth: inputSize,
      );
      final frame = await codec.getNextFrame();
      final image = frame.image;
      final byteData = await image.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      );
      final width = image.width;
      final height = image.height;
      image.dispose();
      if (byteData == null) return null;
      return _RgbaImage(
        rgba: byteData.buffer.asUint8List(),
        width: width,
        height: height,
      );
    } catch (_) {
      return null;
    }
  }

  /// Letterbox RGBA into NCHW float32 RGB / 255 with grey (114) padding, the
  /// way Ultralytics trains. Stretching squashed notes into coin-like boxes.
  static _Letterbox _fillInputFromRgba(
    Uint8List rgba,
    int srcW,
    int srcH,
    Float32List out,
  ) {
    const size = inputSize;
    final scale = size / math.max(srcW, srcH);
    final contentW = math.max(1, math.min(size, (srcW * scale).round()));
    final contentH = math.max(1, math.min(size, (srcH * scale).round()));
    final padX = (size - contentW) ~/ 2;
    final padY = (size - contentH) ~/ 2;

    out.fillRange(0, out.length, 114 / 255.0);
    for (var y = 0; y < contentH; y++) {
      final srcY = math.min(srcH - 1, (y * srcH) ~/ contentH);
      final row = (y + padY) * size + padX;
      for (var x = 0; x < contentW; x++) {
        final srcX = math.min(srcW - 1, (x * srcW) ~/ contentW);
        final p = (srcY * srcW + srcX) * 4;
        final offset = row + x;
        out[offset] = rgba[p] / 255.0;
        out[_planeSize + offset] = rgba[p + 1] / 255.0;
        out[2 * _planeSize + offset] = rgba[p + 2] / 255.0;
      }
    }
    return _Letterbox(
      padX: padX.toDouble(),
      padY: padY.toDouble(),
      contentW: contentW.toDouble(),
      contentH: contentH.toDouble(),
    );
  }

  /// Letterboxed model box → full-frame 640 space the overlay expects.
  static DetectionCandidate _toImageSpace(
    DetectionCandidate det,
    _Letterbox lb,
  ) {
    final sx = inputSize / lb.contentW;
    final sy = inputSize / lb.contentH;
    return DetectionCandidate(
      denomination: det.denomination,
      confidence: det.confidence,
      left: (det.left - lb.padX) * sx,
      top: (det.top - lb.padY) * sy,
      right: (det.right - lb.padX) * sx,
      bottom: (det.bottom - lb.padY) * sy,
      source: det.source,
    );
  }

  static List<DetectionCandidate> _parseYoloOutputFlat(
    Float32List output, {
    required List<int> shape,
    required List<int?> denominations,
  }) {
    // Expected [1, channels, preds] or [channels, preds]
    late final int channels;
    late final int numPreds;
    late final int channelStride;
    late final int baseOffset;

    if (shape.length == 3) {
      channels = shape[1];
      numPreds = shape[2];
      channelStride = numPreds;
      baseOffset = 0;
    } else if (shape.length == 2) {
      channels = shape[0];
      numPreds = shape[1];
      channelStride = numPreds;
      baseOffset = 0;
    } else {
      return const [];
    }

    if (channels < 5) return const [];
    final numClasses = channels - 4;
    final detections = <DetectionCandidate>[];

    for (var i = 0; i < numPreds; i++) {
      var bestClass = 0;
      var bestScore = output[baseOffset + (4 * channelStride) + i];
      for (var c = 1; c < numClasses; c++) {
        final score = output[baseOffset + ((4 + c) * channelStride) + i];
        if (score > bestScore) {
          bestScore = score;
          bestClass = c;
        }
      }
      if (bestScore < scoreThreshold) continue;

      final denomination = bestClass < denominations.length
          ? denominations[bestClass]
          : null;
      if (denomination == null) continue;

      var cx = output[baseOffset + i];
      var cy = output[baseOffset + channelStride + i];
      var w = output[baseOffset + (2 * channelStride) + i];
      var h = output[baseOffset + (3 * channelStride) + i];

      if (cx <= 1.5 && cy <= 1.5 && w <= 1.5 && h <= 1.5) {
        cx *= inputSize;
        cy *= inputSize;
        w *= inputSize;
        h *= inputSize;
      }

      // Keep boxes in 640 model space for NMS (denomination does not need
      // original-image coordinates).
      final left = cx - w / 2;
      final top = cy - h / 2;
      final right = cx + w / 2;
      final bottom = cy + h / 2;

      detections.add(
        DetectionCandidate(
          denomination: denomination,
          confidence: bestScore,
          left: left,
          top: top,
          right: right,
          bottom: bottom,
        ),
      );
    }

    return detections;
  }

  static void _debugPrintCoinGuessReport({
    required String sourceTag,
    required List<DetectionCandidate> accepted,
    List<DetectionCandidate> rejected = const [],
    String? reason,
  }) {
    if (!kVerboseAppLogs) return;
    appLog('╔══════════════════════════════════════════════╗');
    if (accepted.isEmpty) {
      appLog('║  COIN MODEL [$sourceTag] — NO ACCEPTED GUESS');
      if (reason != null) {
        appLog('║  reason: $reason');
      }
    } else {
      final best = accepted.first;
      final pct = (best.confidence * 100).toStringAsFixed(1);
      appLog('║  GUESS: ₱${best.denomination} coin');
      appLog('║  CONFIDENCE: $pct%');
      if (accepted.length > 1) {
        final others = accepted
            .skip(1)
            .map(
              (d) =>
                  '₱${d.denomination} ${(d.confidence * 100).toStringAsFixed(1)}%',
            )
            .join(', ');
        appLog('║  also: $others');
      }
      final total = accepted.fold<int>(0, (s, d) => s + d.denomination);
      appLog('║  count=${accepted.length}  sum=₱$total');
    }
    if (rejected.isNotEmpty) {
      final rejectedLine = rejected
          .map(
            (d) =>
                '₱${d.denomination} ${(d.confidence * 100).toStringAsFixed(1)}%',
          )
          .join(', ');
      appLog('║  raw/rejected: $rejectedLine');
    }
    appLog('╚══════════════════════════════════════════════╝');
  }

  static CaptureGuidance _guidanceFromDetections(
    List<DetectionCandidate> detections,
  ) {
    if (detections.isEmpty) return CaptureGuidance.none;
    return CaptureGuidance.unclear;
  }

  /// Keep overlapping same-value bills (e.g. two 1000s) when centers differ.
  static List<DetectionCandidate> _nmsPerClass(
    List<DetectionCandidate> detections,
    double iouThresh,
  ) {
    final byDenom = <int, List<DetectionCandidate>>{};
    for (final det in detections) {
      byDenom
          .putIfAbsent(det.denomination, () => <DetectionCandidate>[])
          .add(det);
    }

    final selected = <DetectionCandidate>[];
    for (final group in byDenom.values) {
      selected.addAll(_nmsSameClass(group, iouThresh));
    }
    selected.sort((a, b) => b.confidence.compareTo(a.confidence));
    return selected;
  }

  static List<DetectionCandidate> _nmsSameClass(
    List<DetectionCandidate> detections,
    double iouThresh,
  ) {
    final sorted = [...detections]
      ..sort((a, b) => b.confidence.compareTo(a.confidence));
    final selected = <DetectionCandidate>[];

    // In 640x640 model space: centers at least ~12% apart count as separate bills.
    const minCenterDistance = 640 * 0.12;

    while (sorted.isNotEmpty) {
      final best = sorted.removeAt(0);
      selected.add(best);
      sorted.removeWhere((det) {
        final centerDist = CurrencyDetectionFilters.centerDistance(best, det);
        // Far-apart boxes of the same value are different physical bills —
        // do not suppress them even if IoU is high from overlap.
        if (centerDist >= minCenterDistance) return false;
        return CurrencyDetectionFilters.iou(best, det) > iouThresh;
      });
    }
    return selected;
  }
}

class _Letterbox {
  final double padX;
  final double padY;
  final double contentW;
  final double contentH;

  const _Letterbox({
    required this.padX,
    required this.padY,
    required this.contentW,
    required this.contentH,
  });
}

class _RgbaImage {
  final Uint8List rgba;
  final int width;
  final int height;

  const _RgbaImage({
    required this.rgba,
    required this.width,
    required this.height,
  });
}
