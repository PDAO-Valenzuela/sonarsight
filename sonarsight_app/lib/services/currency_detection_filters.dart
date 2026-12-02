import 'dart:math' as math;

import 'currency_inference_service.dart';

/// One YOLO box in 640×640 model space, after NMS.
class DetectionCandidate {
  final int denomination;
  final double confidence;
  final double left;
  final double top;
  final double right;
  final double bottom;
  final CurrencyDetectionSource source;

  const DetectionCandidate({
    required this.denomination,
    required this.confidence,
    required this.left,
    required this.top,
    required this.right,
    required this.bottom,
    this.source = CurrencyDetectionSource.bill,
  });

  double get width => right - left;
  double get height => bottom - top;
  double get area => math.max(0, width) * math.max(0, height);

  bool get hasValidBox =>
      left.isFinite &&
      top.isFinite &&
      right.isFinite &&
      bottom.isFinite &&
      confidence.isFinite &&
      width > 1 &&
      height > 1;

  DetectionCandidate withSource(CurrencyDetectionSource next) {
    if (source == next) return this;
    return DetectionCandidate(
      denomination: denomination,
      confidence: confidence,
      left: left,
      top: top,
      right: right,
      bottom: bottom,
      source: next,
    );
  }
}

/// Post-process YOLO output: empty scenes, clutter, multi-note, ₱20 bill/coin.
class CurrencyDetectionFilters {
  CurrencyDetectionFilters._();

  static const int modelInputSize = 640;
  static const int _frameArea = modelInputSize * modelInputSize;

  /// Area of the photo inside the letterboxed 640×640 input. The detector sets
  /// it per frame so size checks ignore the grey padding.
  static double contentArea = _frameArea.toDouble();

  static const Set<int> coinDenoms = {1, 5, 10, 20};
  static const Set<int> billDenoms = {20, 50, 100, 200, 500, 1000};

  /// Extra floor when several notes are in frame. Not how the count is
  /// decided — YOLO already emits one box per note. 0.85 used to drop the
  /// overlapped second ₱100 (often 62–84%); 0.60 dropped side-by-side second
  /// ₱100s at 58% (Oct 15). Ghost extra boxes sat at 52–54%.
  static const double multiItemBillMinConfidence = 0.55;
  static const double multiItemCoinMinConfidence = 0.55;
  static const double coinShapeAsBillMinConfidence = 0.92;

  /// Different labels on the same object (weak / bag / coin confusion).
  /// 0.65 missed a ₱500 bag box that only overlapped a real ₱100 at ~0.21 IoU
  /// (Oct 14 held-bills tests). Kept low only for weak pairs — strong bill+bill
  /// uses [strongBillDifferentClassIou] so multi-note scans survive.
  static const double differentClassIou = 0.20;

  /// Two confident bill boxes must overlap heavily before one is dropped.
  /// At 0.20, side-by-side / lightly overlapping ₱50+₱100 pairs were merged
  /// even at 90%+ confidence (Nov 3 live phone tests).
  static const double strongBillDifferentClassIou = 0.48;

  /// Both boxes at/above this conf are treated as real notes, not bag noise.
  /// 0.70 kept a 73% ₱500 bag overlapping a ₱100; 0.78 still covers live
  /// multi-note pairs the user saw at 90%+.
  static const double strongBillMinConfidence = 0.78;

  /// Same-value box counted as a duplicate when this much of the smaller box
  /// sits inside the larger one (second guess on the same note).
  static const double nestedDuplicateCoverage = 0.72;

  /// A coin at the closest focus distance still covers under ~10% of the
  /// frame. Coin-model boxes at 27–34% were folded ₱100s read as ₱20 (Oct 15).
  static const double maxCoinAreaFrac = 0.15;

  static bool isCoinDenom(int value) => coinDenoms.contains(value);
  static bool isBillDenom(int value) => billDenoms.contains(value);

  static double areaFrac(DetectionCandidate det) => det.area / contentArea;

  static bool looksLikeCoin(DetectionCandidate det) {
    if (!det.hasValidBox) return false;
    final aspect = det.width / det.height;
    final square = aspect >= 0.68 && aspect <= 1.45;
    if (!square) return false;
    if (det.source == CurrencyDetectionSource.coin) {
      return areaFrac(det) <= maxCoinAreaFrac;
    }
    // Held or tilted bills give squarish boxes from ~7% of the frame up;
    // coins in a scan stay under ~2% (still-image eval, Oct 14).
    return areaFrac(det) < 0.06;
  }

  static bool looksLikeBill(DetectionCandidate det) {
    if (!det.hasValidBox) return false;
    final aspect = det.width / det.height;
    return aspect >= 1.55 || aspect <= 0.64;
  }

  /// Tiny / extreme-aspect blobs that look like crowded-background color patches.
  static bool looksLikeBackgroundPatch(DetectionCandidate det) {
    if (!det.hasValidBox) return true;
    final aspect = det.width / det.height;
    final frac = areaFrac(det);
    if (frac < 0.008) return true;
    if (aspect > 4.5 || aspect < 0.22) return true;
    if (frac < 0.025 && det.confidence < 0.55) return true;
    return false;
  }

  static bool shapeConsistent(DetectionCandidate det) {
    final coinShape = looksLikeCoin(det);
    final billShape = looksLikeBill(det);
    if (isCoinDenom(det.denomination) && det.denomination != 20) {
      return coinShape || !billShape;
    }
    if (isBillDenom(det.denomination) && det.denomination != 20) {
      return billShape || !coinShape;
    }
    if (det.denomination == 20) {
      if (det.source == CurrencyDetectionSource.coin) {
        return coinShape || !billShape;
      }
      return billShape || !coinShape;
    }
    return true;
  }

  static double minConfidenceFor(DetectionCandidate det) {
    switch (det.denomination) {
      // Over-reading a note costs the user most, so ₱1000 keeps the higher bar.
      case 1000:
        return 0.80;
      // ₱500 was 0.65 and false-fired on yellow / signage patches in real tests.
      case 500:
        return 0.78;
      case 50:
      case 100:
      case 200:
        return 0.55;
      case 20:
      case 1:
      case 5:
      case 10:
        return 0.48;
      default:
        return 0.52;
    }
  }

  /// Floor used when deciding whether a second box is a real note vs noise.
  /// At/above this, prefer keeping the detection even if geometry looks nested,
  /// merged, thin, or small (multi-bill handheld / tilted cases).
  static double keepAsRealNoteFloor(DetectionCandidate det) {
    final classFloor = minConfidenceFor(det);
    final multiFloor = isCoinDenom(det.denomination) &&
            (det.denomination != 20 ||
                det.source == CurrencyDetectionSource.coin)
        ? multiItemCoinMinConfidence
        : multiItemBillMinConfidence;
    return math.max(classFloor, multiFloor);
  }

  static bool clearsRealNoteFloor(DetectionCandidate det) =>
      det.confidence >= keepAsRealNoteFloor(det);

  static bool passesLoneDetectionBar(DetectionCandidate det) {
    final frac = areaFrac(det);
    if (looksLikeBackgroundPatch(det)) return false;
    if (isBillDenom(det.denomination) && frac < 0.05 && det.confidence < 0.65) {
      return false;
    }
    if (frac < 0.02 && det.confidence < minConfidenceFor(det) + 0.06) {
      return false;
    }
    return true;
  }

  static bool passesMultiItemFilter(DetectionCandidate det) {
    final floor = det.denomination == 20
        ? (det.source == CurrencyDetectionSource.coin
              ? multiItemCoinMinConfidence
              : multiItemBillMinConfidence)
        : (isCoinDenom(det.denomination)
              ? multiItemCoinMinConfidence
              : multiItemBillMinConfidence);
    if (det.confidence < floor) return false;
    if (shapeConsistent(det)) return true;
    // Tilted notes foreshorten into squarish boxes; trust a very sure note
    // the same way [guardRejectReason] does.
    return isBillDenom(det.denomination) &&
        det.denomination != 20 &&
        det.confidence >= coinShapeAsBillMinConfidence;
  }

  static bool passesConfidenceAndShapeGuards(DetectionCandidate det) =>
      guardRejectReason(det) == null;

  /// Why [passesConfidenceAndShapeGuards] drops [det], or null when it passes.
  static String? guardRejectReason(DetectionCandidate det) {
    if (!det.hasValidBox) return 'bad box';
    final min = minConfidenceFor(det);
    if (det.confidence < min) return 'below ${(min * 100).round()}%';
    // Thin / tiny boxes: drop weak ghosts, but keep a high-confidence note that
    // only looks thin because it is tilted, foreshortened, or partly covered.
    if (looksLikeBackgroundPatch(det)) {
      final frac = areaFrac(det);
      final strongEnough = clearsRealNoteFloor(det) && frac >= 0.012;
      if (!strongEnough) return 'too small/thin';
    }

    final coinShape = looksLikeCoin(det);
    final billShape = looksLikeBill(det);

    if (det.denomination != 20 &&
        isBillDenom(det.denomination) &&
        coinShape &&
        !billShape) {
      if (det.confidence < coinShapeAsBillMinConfidence) {
        return 'squarish box <${(coinShapeAsBillMinConfidence * 100).round()}%';
      }
    }
    // Coin model on a rectangular note: always drop, even at high confidence.
    if (det.source == CurrencyDetectionSource.coin && billShape && !coinShape) {
      return 'coin model on a note';
    }
    if (det.source == CurrencyDetectionSource.coin) {
      if (areaFrac(det) > maxCoinAreaFrac) return 'too big for a coin';
      final aspect = det.width / det.height;
      if (aspect < 0.78 || aspect > 1.28) return 'coin box not round';
    }
    if (det.denomination != 20 &&
        isCoinDenom(det.denomination) &&
        billShape &&
        !coinShape) {
      return 'coin value on note shape';
    }

    if (det.denomination == 20) {
      if (det.source == CurrencyDetectionSource.coin) {
        if (billShape && !coinShape && det.confidence < 0.90) {
          return '₱20 coin on note shape';
        }
      } else {
        if (coinShape && !billShape && det.confidence < 0.92) {
          return '₱20 bill on coin shape';
        }
      }
    }
    return null;
  }

  static String describe(DetectionCandidate det) =>
      '₱${det.denomination} ${(det.confidence * 100).toStringAsFixed(0)}%';

  static double crowdedScore(DetectionCandidate d) {
    final frac = areaFrac(d);
    final cx = (d.left + d.right) / 2;
    final cy = (d.top + d.bottom) / 2;
    final dx = (cx - modelInputSize / 2) / modelInputSize;
    final dy = (cy - modelInputSize / 2) / modelInputSize;
    final centerDist = math.sqrt(dx * dx + dy * dy);
    final shapeBonus = shapeConsistent(d) ? 0.15 : 0.0;
    return d.confidence * 0.45 +
        frac * 0.30 +
        (1.0 - centerDist).clamp(0.0, 1.0) * 0.20 +
        shapeBonus;
  }

  static List<DetectionCandidate> rankForCrowdedScene(
    List<DetectionCandidate> dets,
  ) {
    if (dets.length <= 1) return List<DetectionCandidate>.of(dets);
    final ranked = [...dets]
      ..sort((a, b) => crowdedScore(b).compareTo(crowdedScore(a)));
    return ranked;
  }

  /// Keep extra notes only when they look like real money, not background color.
  static List<DetectionCandidate> dropWeakBackgroundVsPrimary(
    List<DetectionCandidate> dets,
  ) {
    if (dets.length <= 1) return dets;
    final primary = dets.first;
    final primaryArea = math.max(primary.area, 1.0);
    final kept = <DetectionCandidate>[primary];
    for (final d in dets.skip(1)) {
      if (!passesMultiItemFilter(d)) continue;
      if (kept.any((k) => isNestedDuplicate(k, d))) continue;
      // Same value as an already-kept note, sitting elsewhere → another bill.
      if (kept.any((k) => k.denomination == d.denomination)) {
        kept.add(d);
        continue;
      }
      final areaRatio = d.area / primaryArea;
      // Small relative to the main object → background color patch, not a 2nd note.
      // Keep if the secondary box already clears its real-note confidence floor.
      if (areaRatio < 0.30 &&
          d.confidence < 0.80 &&
          !clearsRealNoteFloor(d)) {
        continue;
      }
      kept.add(d);
    }
    return kept;
  }

  /// Final accept list used for a save / spoken total.
  ///
  /// When [notes] is given, each dropped item is described there (dev banner).
  /// [reasons] (identity map) gets the same reason keyed by the dropped box.
  static List<DetectionCandidate> finalizeAccepted(
    List<DetectionCandidate> accepted, {
    List<String>? notes,
    Map<DetectionCandidate, String>? reasons,
  }) {
    void noteDropped(
      List<DetectionCandidate> before,
      List<DetectionCandidate> after,
      String why,
    ) {
      for (final det in before) {
        if (!after.any((kept) => identical(kept, det))) {
          _drop(det, why, notes, reasons);
        }
      }
    }

    final guarded = <DetectionCandidate>[];
    for (final det in accepted) {
      final why = guardRejectReason(det);
      if (why == null) {
        guarded.add(det);
      } else {
        _drop(det, why, notes, reasons);
      }
    }

    var merged = suppressOverlappingClasses(
      guarded,
      notes: notes,
      reasons: reasons,
    );
    final beforeCoinDrop = merged;
    merged = dropCoinsOverlappingBills(merged);
    noteDropped(beforeCoinDrop, merged, 'coin under a bill');
    merged = rankForCrowdedScene(merged);
    if (merged.isEmpty) return const [];
    if (merged.length == 1) {
      if (passesLoneDetectionBar(merged.first)) return merged;
      _drop(merged.first, 'failed lone-item size bar', notes, reasons);
      return const [];
    }
    final strong = merged.where(passesMultiItemFilter).toList(growable: false);
    for (final det in merged) {
      if (strong.any((kept) => identical(kept, det))) continue;
      final floor =
          isCoinDenom(det.denomination) &&
              (det.denomination != 20 ||
                  det.source == CurrencyDetectionSource.coin)
          ? multiItemCoinMinConfidence
          : multiItemBillMinConfidence;
      _drop(
        det,
        det.confidence < floor
            ? 'below ${(floor * 100).round()}% multi-item floor'
            : 'shape mismatch (multi-item)',
        notes,
        reasons,
      );
    }
    if (strong.isEmpty) return const [];
    final kept = dropWeakBackgroundVsPrimary(strong);
    noteDropped(strong, kept, 'too small vs main note');
    return dropMinorityBillGuesses(kept, notes: notes, reasons: reasons);
  }

  static void _drop(
    DetectionCandidate det,
    String why,
    List<String>? notes,
    Map<DetectionCandidate, String>? reasons,
  ) {
    notes?.add('${describe(det)} $why');
    reasons?[det] = why;
  }

  /// True when two different bill labels are both strong enough to keep as
  /// separate notes unless they heavily overlap / nest.
  static bool bothStrongBillDetections(
    DetectionCandidate a,
    DetectionCandidate b,
  ) {
    if (a.denomination == b.denomination) return false;
    if (!isBillDenom(a.denomination) || !isBillDenom(b.denomination)) {
      return false;
    }
    // ₱20 coin-model boxes stay on the weak path; bill-model ₱20 can pair
    // with ₱50/₱100 in multi-note scans (tilted NGC pairs were over-merged).
    if ((a.denomination == 20 && a.source == CurrencyDetectionSource.coin) ||
        (b.denomination == 20 && b.source == CurrencyDetectionSource.coin)) {
      return false;
    }
    return a.confidence >= strongBillMinConfidence &&
        b.confidence >= strongBillMinConfidence;
  }

  /// Whether different-class boxes are the same physical object.
  static bool isSameObjectDifferentClass(
    DetectionCandidate a,
    DetectionCandidate b, {
    double weakIouThresh = differentClassIou,
    double strongBillIouThresh = strongBillDifferentClassIou,
  }) {
    final iouVal = iou(a, b);
    final smaller = math.min(a.area, b.area);
    final coverage = smaller > 1 ? intersectionArea(a, b) / smaller : 0.0;

    final bothClearBar =
        isBillDenom(a.denomination) &&
        isBillDenom(b.denomination) &&
        clearsRealNoteFloor(a) &&
        clearsRealNoteFloor(b);

    // Nested second guess: only force-merge when the weaker box is too soft
    // to count as its own note, or coverage is nearly total.
    if (coverage >= nestedDuplicateCoverage) {
      if (!bothClearBar || coverage >= 0.92) return true;
      // Two strong labels with only partial nesting → likely two bills.
      return false;
    }

    if (bothStrongBillDetections(a, b) || bothClearBar) {
      return iouVal > strongBillIouThresh;
    }
    return iouVal > weakIouThresh;
  }

  static List<DetectionCandidate> suppressOverlappingClasses(
    List<DetectionCandidate> detections, {
    double iouThresh = 0.65,
    double differentClassIouThresh = differentClassIou,
    List<String>? notes,
    Map<DetectionCandidate, String>? reasons,
  }) {
    final sorted = [...detections]
      ..sort((a, b) => b.confidence.compareTo(a.confidence));
    final selected = <DetectionCandidate>[];

    for (final candidate in sorted) {
      var dominated = false;
      for (var i = 0; i < selected.length; i++) {
        final kept = selected[i];
        if (kept.denomination == candidate.denomination) {
          if (!isNestedDuplicate(kept, candidate)) continue;
          dominated = true;
          _drop(candidate, 'duplicate of ${describe(kept)}', notes, reasons);
          break;
        }
        // Different labels: only collapse when they are the same object.
        // Strong bill+bill pairs need heavy overlap (multi-note scans).
        final sameObject = isSameObjectDifferentClass(
          candidate,
          kept,
          weakIouThresh: math.min(iouThresh, differentClassIouThresh),
        );
        if (!sameObject) continue;
        dominated = true;
        final preferred = preferConsistentDetection(kept, candidate);
        if (!identical(preferred, kept)) {
          _drop(
            kept,
            'merged with overlapping ${describe(candidate)}',
            notes,
            reasons,
          );
          selected[i] = preferred;
        } else {
          _drop(
            candidate,
            'merged with overlapping ${describe(kept)}',
            notes,
            reasons,
          );
        }
        break;
      }
      if (!dominated) selected.add(candidate);
    }

    selected.sort((a, b) => b.confidence.compareTo(a.confidence));
    return selected;
  }

  /// True when most of the smaller box sits inside the larger one — a second
  /// guess on the same note, not a second physical bill.
  ///
  /// If the weaker box still clears its real-note floor and the centers are
  /// apart, keep both (overlapping multi-bill / too-close handheld pairs).
  static bool isNestedDuplicate(DetectionCandidate a, DetectionCandidate b) {
    if (a.denomination != b.denomination) return false;
    final smaller = math.min(a.area, b.area);
    if (smaller <= 1) return false;
    final coverage = intersectionArea(a, b) / smaller;
    if (coverage < nestedDuplicateCoverage) return false;

    final weaker = a.confidence <= b.confidence ? a : b;
    if (!clearsRealNoteFloor(weaker)) return true;
    if (coverage >= 0.92) return true;
    // Distinct centers → two notes of the same value, not one double box.
    if (centerDistance(a, b) >= modelInputSize * 0.08) return false;
    return true;
  }

  static double intersectionArea(DetectionCandidate a, DetectionCandidate b) {
    final interLeft = math.max(a.left, b.left);
    final interTop = math.max(a.top, b.top);
    final interRight = math.min(a.right, b.right);
    final interBottom = math.min(a.bottom, b.bottom);
    final interW = math.max(0.0, interRight - interLeft);
    final interH = math.max(0.0, interBottom - interTop);
    return interW * interH;
  }

  /// When several notes share a denomination, drop a weaker different bill
  /// guess — usually colorful fabric / a bag read as ₱200/₱500/₱1000.
  static List<DetectionCandidate> dropMinorityBillGuesses(
    List<DetectionCandidate> dets, {
    List<String>? notes,
    Map<DetectionCandidate, String>? reasons,
  }) {
    if (dets.length < 2) return dets;
    final bills = dets
        .where(
          (d) =>
              d.source != CurrencyDetectionSource.coin &&
              isBillDenom(d.denomination),
        )
        .toList(growable: false);
    if (bills.length < 2) return dets;

    final byDenom = <int, List<DetectionCandidate>>{};
    for (final bill in bills) {
      byDenom.putIfAbsent(bill.denomination, () => []).add(bill);
    }
    var majorityDenom = -1;
    var majorityCount = 0;
    for (final entry in byDenom.entries) {
      if (entry.value.length > majorityCount) {
        majorityDenom = entry.key;
        majorityCount = entry.value.length;
      }
    }
    if (majorityCount < 2) return dets;
    final runnerUp = byDenom.entries
        .where((entry) => entry.key != majorityDenom)
        .fold<int>(0, (best, entry) => math.max(best, entry.value.length));
    if (majorityCount <= runnerUp) return dets;

    final majority = byDenom[majorityDenom]!;
    final majorityConf = majority
        .map((d) => d.confidence)
        .reduce(math.max);
    final majorityArea = majority.map((d) => d.area).reduce(math.max);

    return dets.where((d) {
      if (d.source == CurrencyDetectionSource.coin) return true;
      if (!isBillDenom(d.denomination) || d.denomination == majorityDenom) {
        return true;
      }
      final onAMajorityNote = majority.any(
        (kept) =>
            iou(d, kept) > differentClassIou ||
            centerDistance(d, kept) < modelInputSize * 0.14,
      );
      if (onAMajorityNote) {
        _drop(
          d,
          '₱${d.denomination} on a ₱$majorityDenom',
          notes,
          reasons,
        );
        return false;
      }
      // Distinct object: only keep if it is almost as sure and as big.
      if (d.confidence < 0.82 || d.confidence < majorityConf - 0.12) {
        _drop(
          d,
          'weaker ₱${d.denomination} vs ₱$majorityDenom',
          notes,
          reasons,
        );
        return false;
      }
      // A sure note half under others (cut-off ₱1000 in a pile) stays.
      if (d.area < majorityArea * 0.45 && d.confidence < 0.85) {
        _drop(
          d,
          'small ₱${d.denomination} vs ₱$majorityDenom',
          notes,
          reasons,
        );
        return false;
      }
      return true;
    }).toList();
  }

  /// When a bill box and a coin box cover the same object, keep the bill.
  static List<DetectionCandidate> dropCoinsOverlappingBills(
    List<DetectionCandidate> detections, {
    double iouThresh = 0.18,
  }) {
    if (detections.length <= 1) return detections;
    final bills = detections
        .where(
          (d) =>
              d.source == CurrencyDetectionSource.bill ||
              (isBillDenom(d.denomination) && !isCoinDenom(d.denomination)),
        )
        .toList(growable: false);
    if (bills.isEmpty) return detections;
    return detections
        .where((d) {
          if (d.source != CurrencyDetectionSource.coin) return true;
          for (final bill in bills) {
            if (identical(d, bill)) continue;
            if (iou(d, bill) > iouThresh ||
                centerDistance(d, bill) < modelInputSize * 0.12) {
              return false;
            }
          }
          return true;
        })
        .toList(growable: false);
  }

  static DetectionCandidate preferConsistentDetection(
    DetectionCandidate a,
    DetectionCandidate b,
  ) {
    if (a.source != b.source) {
      final billFirst = a.source == CurrencyDetectionSource.bill ? a : b;
      final coinFirst = a.source == CurrencyDetectionSource.coin ? a : b;
      if (billFirst.source == CurrencyDetectionSource.bill &&
          coinFirst.source == CurrencyDetectionSource.coin) {
        if (looksLikeBill(billFirst) || !looksLikeCoin(coinFirst)) {
          return billFirst;
        }
      }
    }

    if (a.denomination == 20 && b.denomination == 20 && a.source != b.source) {
      final aFit = shapeConsistent(a);
      final bFit = shapeConsistent(b);
      if (aFit != bFit) return aFit ? a : b;
    }

    if ((a.confidence - b.confidence).abs() >= 0.12) {
      return a.confidence >= b.confidence ? a : b;
    }

    // Two bill labels on one object: trust the higher score. Shape preference
    // previously kept a lower-conf ₱100 over a 97% ₱50 (Nov 3 multi-bill).
    if (isBillDenom(a.denomination) &&
        isBillDenom(b.denomination) &&
        a.denomination != 20 &&
        b.denomination != 20) {
      return a.confidence >= b.confidence ? a : b;
    }

    final aCoin = looksLikeCoin(a);
    final bCoin = looksLikeCoin(b);
    final aBillShape = looksLikeBill(a);
    final bBillShape = looksLikeBill(b);

    final aFits =
        (isCoinDenom(a.denomination) && aCoin) ||
        (isBillDenom(a.denomination) && aBillShape);
    final bFits =
        (isCoinDenom(b.denomination) && bCoin) ||
        (isBillDenom(b.denomination) && bBillShape);
    if (aFits != bFits) return aFits ? a : b;

    // Prefer the bill denomination when both overlap the same object.
    if (isBillDenom(a.denomination) &&
        !isCoinDenom(a.denomination) &&
        isCoinDenom(b.denomination)) {
      return a;
    }
    if (isBillDenom(b.denomination) &&
        !isCoinDenom(b.denomination) &&
        isCoinDenom(a.denomination)) {
      return b;
    }
    return a.confidence >= b.confidence ? a : b;
  }

  static double centerDistance(DetectionCandidate a, DetectionCandidate b) {
    final ax = (a.left + a.right) / 2;
    final ay = (a.top + a.bottom) / 2;
    final bx = (b.left + b.right) / 2;
    final by = (b.top + b.bottom) / 2;
    final dx = ax - bx;
    final dy = ay - by;
    return math.sqrt(dx * dx + dy * dy);
  }

  static double iou(DetectionCandidate a, DetectionCandidate b) {
    final interLeft = math.max(a.left, b.left);
    final interTop = math.max(a.top, b.top);
    final interRight = math.min(a.right, b.right);
    final interBottom = math.min(a.bottom, b.bottom);
    final interW = math.max(0, interRight - interLeft);
    final interH = math.max(0, interBottom - interTop);
    final interArea = interW * interH;
    final union = a.area + b.area - interArea;
    if (union <= 0) return 0;
    return interArea / union;
  }

  static List<CurrencyDetectionBox> toPublicBoxes(
    List<DetectionCandidate> dets,
  ) {
    if (dets.isEmpty) return const [];
    final size = modelInputSize.toDouble();
    final out = <CurrencyDetectionBox>[];
    for (final det in dets) {
      if (!det.hasValidBox) continue;
      final box = CurrencyDetectionBox(
        left: det.left / size,
        top: det.top / size,
        right: det.right / size,
        bottom: det.bottom / size,
        denomination: det.denomination,
        confidence: det.confidence.clamp(0.0, 1.0),
        source: det.source,
      ).sanitized();
      if (box != null) out.add(box);
    }
    return List<CurrencyDetectionBox>.unmodifiable(out);
  }

  static bool boxesEqual(
    List<CurrencyDetectionBox> a,
    List<CurrencyDetectionBox> b,
  ) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!a[i].sameGeometry(b[i])) return false;
    }
    return true;
  }
}
