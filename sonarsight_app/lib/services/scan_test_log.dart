import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'currency_inference_service.dart';
import 'tflite_currency_detector.dart';

/// One box a model produced, in the upright saved photo (0–1).
class ScanTestBox {
  final String model;
  final int denomination;
  final double confidence;
  final bool isFinal;
  final String reason;
  final double left;
  final double top;
  final double right;
  final double bottom;

  const ScanTestBox({
    required this.model,
    required this.denomination,
    required this.confidence,
    required this.isFinal,
    required this.reason,
    required this.left,
    required this.top,
    required this.right,
    required this.bottom,
  });

  String get summary {
    final pct = (confidence * 100).toStringAsFixed(0);
    final status = isFinal ? 'FINAL' : 'dropped: $reason';
    return '$model ₱$denomination $pct% ($status)';
  }

  String get coords =>
      '[${left.toStringAsFixed(3)},${top.toStringAsFixed(3)},'
      '${right.toStringAsFixed(3)},${bottom.toStringAsFixed(3)}]';

  Map<String, Object?> toJson() => {
    'model': model,
    'denomination': denomination,
    'confidence': confidence,
    'final': isFinal,
    'reason': reason,
    'left': left,
    'top': top,
    'right': right,
    'bottom': bottom,
  };

  factory ScanTestBox.fromJson(Map<String, dynamic> json) => ScanTestBox(
    model: json['model'] as String? ?? '',
    denomination: (json['denomination'] as num?)?.toInt() ?? 0,
    confidence: (json['confidence'] as num?)?.toDouble() ?? 0,
    isFinal: json['final'] as bool? ?? false,
    reason: json['reason'] as String? ?? '',
    left: (json['left'] as num?)?.toDouble() ?? 0,
    top: (json['top'] as num?)?.toDouble() ?? 0,
    right: (json['right'] as num?)?.toDouble() ?? 0,
    bottom: (json['bottom'] as num?)?.toDouble() ?? 0,
  );

  /// Model boxes are in sensor orientation; the saved photo is upright.
  factory ScanTestBox.fromTestBox(CurrencyTestBox source, int rotation) {
    final b = source.box;
    final (l, t, r, bt) = switch (rotation % 360) {
      90 => (1 - b.bottom, b.left, 1 - b.top, b.right),
      180 => (1 - b.right, 1 - b.bottom, 1 - b.left, 1 - b.top),
      270 => (b.top, 1 - b.right, b.bottom, 1 - b.left),
      _ => (b.left, b.top, b.right, b.bottom),
    };
    return ScanTestBox(
      model: source.model,
      denomination: b.denomination,
      confidence: b.confidence,
      isFinal: source.isFinal,
      reason: source.droppedBecause ?? '',
      left: l,
      top: t,
      right: r,
      bottom: bt,
    );
  }
}

/// One camera test scan, written to scan_log.csv plus the photo that was scored.
class ScanTestRecord {
  final int id;
  final DateTime time;

  /// `tap` (manual scan) or `auto` (auto-capture). Empty on old records.
  final String trigger;
  final String models;
  final bool filtersOff;
  final double exposure;
  final double brightness;
  final double contrast;
  final bool flashOn;

  /// What the app did with the scan (spoke a result, low confidence, ...).
  final String outcome;
  final String detected;
  final double confidence;
  final int inferMs;

  /// The dev banner text at the top of the camera screen.
  final String modelReport;
  final List<ScanTestBox> boxes;
  final String message;
  String expected;
  final String photoFile;
  final String boxesPhotoFile;

  ScanTestRecord({
    required this.id,
    required this.time,
    required this.trigger,
    required this.models,
    required this.filtersOff,
    required this.exposure,
    required this.brightness,
    required this.contrast,
    required this.flashOn,
    required this.outcome,
    required this.detected,
    required this.confidence,
    required this.inferMs,
    required this.modelReport,
    required this.boxes,
    required this.message,
    required this.expected,
    required this.photoFile,
    required this.boxesPhotoFile,
  });

  Map<String, Object?> toJson() => {
    'id': id,
    'time': time.toIso8601String(),
    'trigger': trigger,
    'models': models,
    'filtersOff': filtersOff,
    'exposure': exposure,
    'brightness': brightness,
    'contrast': contrast,
    'flashOn': flashOn,
    'outcome': outcome,
    'detected': detected,
    'confidence': confidence,
    'inferMs': inferMs,
    'modelReport': modelReport,
    'boxes': boxes.map((box) => box.toJson()).toList(),
    'message': message,
    'expected': expected,
    'photoFile': photoFile,
    'boxesPhotoFile': boxesPhotoFile,
  };

  factory ScanTestRecord.fromJson(Map<String, dynamic> json) {
    return ScanTestRecord(
      id: json['id'] as int,
      time: DateTime.parse(json['time'] as String),
      trigger: json['trigger'] as String? ?? '',
      models: json['models'] as String? ?? '',
      filtersOff: json['filtersOff'] as bool? ?? false,
      exposure: (json['exposure'] as num?)?.toDouble() ?? 0,
      brightness: (json['brightness'] as num?)?.toDouble() ?? 0,
      contrast: (json['contrast'] as num?)?.toDouble() ?? 1,
      flashOn: json['flashOn'] as bool? ?? false,
      outcome: json['outcome'] as String? ?? '',
      detected: json['detected'] as String? ?? '',
      confidence: (json['confidence'] as num?)?.toDouble() ?? 0,
      inferMs: (json['inferMs'] as num?)?.toInt() ?? 0,
      modelReport: json['modelReport'] as String? ?? '',
      boxes: (json['boxes'] as List? ?? const [])
          .map(
            (item) =>
                ScanTestBox.fromJson(Map<String, dynamic>.from(item as Map)),
          )
          .toList(),
      message: json['message'] as String? ?? '',
      expected: json['expected'] as String? ?? '',
      photoFile: json['photoFile'] as String? ?? '',
      boxesPhotoFile: json['boxesPhotoFile'] as String? ?? '',
    );
  }
}

/// Dev accuracy log. Photos are the exact frame sent to the model, rotated
/// upright, plus a copy with every model box drawn on it.
class ScanTestLog {
  ScanTestLog._();

  static final ScanTestLog instance = ScanTestLog._();

  static const List<String> actualChoices = [
    '1',
    '5-old',
    '5-new',
    '10-old',
    '10-new',
    '20',
    '50',
    '100',
    '200',
    '500',
    '1000',
    'none',
  ];

  static String actualLabel(String choice) {
    switch (choice) {
      case 'none':
        return 'None';
      case '5-old':
        return '₱5 old';
      case '5-new':
        return '₱5 new';
      case '10-old':
        return '₱10 old';
      case '10-new':
        return '₱10 new';
      default:
        return '₱$choice';
    }
  }

  final List<ScanTestRecord> _records = [];
  Directory? _directory;
  Future<void> _chain = Future<void>.value();
  bool _loaded = false;

  String? get folderPath => _directory?.path;

  String? get csvPath =>
      _directory == null ? null : p.join(_directory!.path, 'scan_log.csv');

  int get count => _records.length;

  Future<String?> prepare() {
    return _enqueue(() async {
      await _ensureReady();
      return csvPath;
    });
  }

  /// [rgba] is the frame the model scored, in sensor orientation.
  /// [rotation] is the clockwise turn (degrees) that makes it upright.
  Future<int> record({
    required String trigger,
    required Uint8List rgba,
    required int width,
    required int height,
    required int rotation,
    required Set<CurrencyTestModel> models,
    required bool filtersOff,
    required double exposure,
    required double brightness,
    required double contrast,
    required bool flashOn,
    required String outcome,
    required CurrencyInferenceResult result,
    required int inferMs,
    required String? modelReport,
    String expected = '',
  }) {
    final time = DateTime.now();
    final boxes = result.testBoxes
        .map((box) => ScanTestBox.fromTestBox(box, rotation))
        .toList(growable: false);
    final detected = result.success ? result.denominations.join('+') : '';
    return _enqueue(() async {
      await _ensureReady();
      final dir = _directory;
      if (dir == null) return -1;

      final id = _records.isEmpty ? 1 : _records.last.id + 1;
      final stem = id.toString().padLeft(4, '0');
      final photoFile = 'photos/$stem.jpg';
      final boxesPhotoFile = 'photos/${stem}_boxes.jpg';
      final header =
          '#$id $trigger | flash ${flashOn ? 'on' : 'off'} | '
          'filters ${filtersOff ? 'off' : 'on'} | '
          'final ${detected.isEmpty ? 'nothing' : detected}';
      final jpgs = await _renderPhotosInBackground(
        rgba: rgba,
        width: width,
        height: height,
        rotation: rotation,
        boxes: boxes,
        header: header,
      );
      await File(p.join(dir.path, photoFile)).writeAsBytes(jpgs.$1, flush: true);
      await File(
        p.join(dir.path, boxesPhotoFile),
      ).writeAsBytes(jpgs.$2, flush: true);

      _records.add(
        ScanTestRecord(
          id: id,
          time: time,
          trigger: trigger,
          models: (models.toList()..sort((a, b) => a.index.compareTo(b.index)))
              .map((model) => model.label)
              .join(' + '),
          filtersOff: filtersOff,
          exposure: exposure,
          brightness: brightness,
          contrast: contrast,
          flashOn: flashOn,
          outcome: outcome,
          detected: detected,
          confidence: result.confidence,
          inferMs: inferMs,
          modelReport: modelReport ?? '',
          boxes: boxes,
          message: result.message ?? '',
          expected: expected,
          photoFile: photoFile,
          boxesPhotoFile: boxesPhotoFile,
        ),
      );
      await _flush();
      debugPrint('ScanTestLog: saved #$id ($trigger) at ${dir.path}');
      return id;
    });
  }

  Future<void> setExpected(int id, String expected) {
    return _enqueue(() async {
      await _ensureReady();
      for (final record in _records) {
        if (record.id != id) continue;
        record.expected = expected;
        await _flush();
        debugPrint('ScanTestLog: #$id expected=$expected');
        return;
      }
    });
  }

  /// Scan count and total size of the log folder (photos included).
  Future<({int count, int bytes})> stats() {
    return _enqueue(() async {
      await _ensureReady();
      final dir = _directory;
      var bytes = 0;
      if (dir != null && await dir.exists()) {
        await for (final entity in dir.list(recursive: true)) {
          if (entity is File) bytes += await entity.length();
        }
      }
      return (count: _records.length, bytes: bytes);
    });
  }

  /// Deletes every logged scan and photo. Numbering restarts at #1.
  Future<void> clear() {
    return _enqueue(() async {
      await _ensureReady();
      final dir = _directory;
      _records.clear();
      if (dir == null) return;
      if (await dir.exists()) await dir.delete(recursive: true);
      await Directory(p.join(dir.path, 'photos')).create(recursive: true);
      debugPrint('ScanTestLog: cleared ${dir.path}');
    });
  }

  Future<T> _enqueue<T>(Future<T> Function() action) {
    final run = _chain.then((_) => action());
    _chain = run.then<void>((_) {}, onError: (Object _) {});
    return run;
  }

  Future<void> _ensureReady() async {
    if (_directory == null) {
      final base =
          await getExternalStorageDirectory() ??
          await getApplicationDocumentsDirectory();
      final dir = Directory(p.join(base.path, 'scan_tests'));
      await dir.create(recursive: true);
      await Directory(p.join(dir.path, 'photos')).create(recursive: true);
      _directory = dir;
    }
    if (_loaded) return;
    final jsonFile = File(p.join(_directory!.path, 'scan_log.json'));
    if (await jsonFile.exists()) {
      try {
        final decoded = jsonDecode(await jsonFile.readAsString());
        if (decoded is List) {
          _records
            ..clear()
            ..addAll(
              decoded.map(
                (item) => ScanTestRecord.fromJson(
                  Map<String, dynamic>.from(item as Map),
                ),
              ),
            );
        }
      } catch (e) {
        debugPrint('ScanTestLog: could not read existing log: $e');
      }
    }
    _loaded = true;
  }

  Future<void> _flush() async {
    final dir = _directory;
    if (dir == null) return;
    final jsonFile = File(p.join(dir.path, 'scan_log.json'));
    await jsonFile.writeAsString(
      const JsonEncoder.withIndent('  ').convert(
        _records.map((record) => record.toJson()).toList(),
      ),
      flush: true,
    );

    final csv = StringBuffer(
      'id,time,trigger,models,filters,flash,exposure,brightness,contrast,'
      'outcome,final_result,final_confidence,infer_ms,model_output,'
      'screen_banner,boxes,message,expected,photo,photo_boxes\n',
    );
    for (final record in _records) {
      csv.writeln(
        [
          record.id.toString(),
          record.time.toIso8601String(),
          record.trigger,
          record.models,
          record.filtersOff ? 'off' : 'on',
          record.flashOn ? 'on' : 'off',
          record.exposure.toStringAsFixed(2),
          record.brightness.toStringAsFixed(2),
          record.contrast.toStringAsFixed(2),
          record.outcome,
          record.detected,
          record.confidence.toStringAsFixed(3),
          record.inferMs.toString(),
          record.boxes.map((box) => box.summary).join(' | '),
          record.modelReport.replaceAll('\n', ' | '),
          record.boxes
              .map((box) => '₱${box.denomination} ${box.coords}')
              .join(' | '),
          record.message,
          record.expected,
          record.photoFile,
          record.boxesPhotoFile,
        ].map(_csv).join(','),
      );
    }
    await File(p.join(dir.path, 'scan_log.csv')).writeAsString(
      csv.toString(),
      flush: true,
    );
  }

  static String _csv(String value) {
    final escaped = value.replaceAll('"', '""');
    return '"$escaped"';
  }
}

/// Top-level so the isolate closure only captures these arguments.
Future<(Uint8List, Uint8List)> _renderPhotosInBackground({
  required Uint8List rgba,
  required int width,
  required int height,
  required int rotation,
  required List<ScanTestBox> boxes,
  required String header,
}) {
  return Isolate.run(
    () => _renderPhotos(
      rgba: rgba,
      width: width,
      height: height,
      rotation: rotation,
      boxes: boxes,
      header: header,
    ),
  );
}

/// Upright photo, and a copy with boxes + labels.
(Uint8List, Uint8List) _renderPhotos({
  required Uint8List rgba,
  required int width,
  required int height,
  required int rotation,
  required List<ScanTestBox> boxes,
  required String header,
}) {
  var photo = img.Image.fromBytes(
    width: width,
    height: height,
    bytes: rgba.buffer,
    bytesOffset: rgba.offsetInBytes,
    numChannels: 4,
  );
  if (rotation % 360 != 0) {
    photo = img.copyRotate(photo, angle: rotation);
  }
  final clean = img.encodeJpg(photo, quality: 90);

  final annotated = img.Image.from(photo);
  final w = annotated.width;
  final h = annotated.height;
  final finalColor = img.ColorRgb8(34, 197, 94);
  final droppedColor = img.ColorRgb8(239, 68, 68);
  final black = img.ColorRgb8(0, 0, 0);
  final white = img.ColorRgb8(255, 255, 255);
  // Dropped first so final boxes paint on top.
  final ordered = [
    ...boxes.where((box) => !box.isFinal),
    ...boxes.where((box) => box.isFinal),
  ];
  for (final box in ordered) {
    final color = box.isFinal ? finalColor : droppedColor;
    final x1 = (box.left.clamp(0.0, 1.0) * (w - 1)).round();
    final y1 = (box.top.clamp(0.0, 1.0) * (h - 1)).round();
    final x2 = (box.right.clamp(0.0, 1.0) * (w - 1)).round();
    final y2 = (box.bottom.clamp(0.0, 1.0) * (h - 1)).round();
    img.drawRect(
      annotated,
      x1: x1,
      y1: y1,
      x2: x2,
      y2: y2,
      color: color,
      thickness: box.isFinal ? 3 : 2,
    );
    // Bitmap font has no ₱ glyph.
    final label =
        '${box.isFinal ? '' : 'x '}P${box.denomination} '
        '${(box.confidence * 100).toStringAsFixed(0)}%';
    final labelW = label.length * 8 + 6;
    final ly = (y1 - 18).clamp(0, h - 18);
    final lx = x1.clamp(0, (w - labelW).clamp(0, w));
    img.fillRect(
      annotated,
      x1: lx,
      y1: ly,
      x2: lx + labelW,
      y2: ly + 17,
      color: color,
    );
    img.drawString(
      annotated,
      label,
      font: img.arial14,
      x: lx + 3,
      y: ly + 1,
      color: white,
    );
  }
  img.fillRect(annotated, x1: 0, y1: h - 20, x2: w - 1, y2: h - 1, color: black);
  img.drawString(
    annotated,
    header,
    font: img.arial14,
    x: 4,
    y: h - 18,
    color: white,
  );
  return (clean, img.encodeJpg(annotated, quality: 90));
}
