import 'package:camera/camera.dart';
import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:sensors_plus/sensors_plus.dart';

import '../database/database_helper.dart';
import '../navigation/app_route_observer.dart';
import '../config/camera_test_mode.dart';
import '../services/coin_scan_logic.dart';
import '../services/currency_inference_service.dart';
import '../services/currency_detection_filters.dart';
import '../services/dim_light_gate.dart';
import '../services/capture_test_filter.dart';
import '../services/scan_test_log.dart';
import '../services/tflite_currency_detector.dart';
import '../services/global_voice_router.dart';
import '../services/accessible_announce.dart';
import '../services/tts_message_helper.dart';
import '../services/tts_service.dart';
import '../services/voice_command_service.dart';
import '../services/voice_screen_guide.dart';
import '../services/camera_yuv.dart';
import '../services/voice_interaction_helper.dart';
import '../theme/app_theme.dart';
import '../utils/app_log.dart';
import '../utils/app_strings.dart';
import '../utils/app_ui_prefs.dart';
import '../widgets/app_chrome.dart';
import '../widgets/detection_box_overlay.dart';
import '../widgets/hold_to_speak_button.dart';
import 'report_screen.dart';
import 'settings_screen.dart';

enum _InferenceUiState { scanning, lowConfidence, detected }

class SonarSightCameraScreen extends StatefulWidget {
  final void Function(int amount)? onSave;
  final void Function(int amount)? onWithdraw;

  const SonarSightCameraScreen({super.key, this.onSave, this.onWithdraw});

  @override
  State<SonarSightCameraScreen> createState() => _SonarSightCameraScreenState();
}

class _SonarSightCameraScreenState extends State<SonarSightCameraScreen>
    with WidgetsBindingObserver, RouteAware {
  // Camera and detection
  CameraController? _controller;
  bool _isInitializing = false;
  bool _isLeavingScreen = false;
  String? _error;
  bool _isCameraPermissionPermanentlyDenied = false;
  bool _isCameraPermissionDeniedThisSession = false;
  bool _isMicrophonePermissionDeniedThisSession = false;
  bool _isMicrophonePermissionBlocked = false;
  bool _autoFlashEnabled = false;
  bool get _manualCaptureMode => !AppUiPrefs.autoScan.value;
  bool _isPostDetectionFlowActive = false;
  bool _isInferenceInProgress = false;
  bool _isManualScanInProgress = false;
  bool _isProcessing = false;

  /// Temporary accuracy-test controls. Exposure is a camera EV offset.
  /// Brightness and contrast are applied to the captured photo, shown on
  /// screen, and that filtered photo is what the models score.
  double _filterExposure = 0;
  double _filterBrightness = 0;
  double _filterContrast = 1;
  double _exposureMin = -2;
  double _exposureMax = 2;
  bool _testModelsLoading = false;
  bool _exposureRangeKnown = false;
  String? _modelAccuracyReport;
  Uint8List? _filterPreviewBytes;
  MemoryImage? _frozenPreviewProvider;
  Timer? _exposureApplyTimer;
  int? _lastScanLogId;
  List<String> _actualParts = [];
  /// When true, [_actualParts] is the predetermined ground truth applied to
  /// every new scan so you do not re-tap Actual chips after each capture.
  bool _actualLocked = false;
  String? _scanLogPath;

  /// Flip [kCameraAccuracyTestMode] to restore Test, filters, and scan log.
  static const bool _accuracyTestSkipsSaveFlow = kCameraAccuracyTestMode;

  /// Guards Save / Withdraw / Cancel / category taps against mash repeats.
  bool _isDecisionActionInFlight = false;
  Future<void>? _disposeControllerFuture;
  _InferenceUiState _inferenceUiState = _InferenceUiState.scanning;

  // Connectivity
  final Connectivity _connectivity = Connectivity();
  StreamSubscription<List<ConnectivityResult>>? _connectivitySubscription;

  // TTS and voice
  final VoiceCommandService _voice = VoiceCommandService();
  bool _isVoiceReady = false;
  bool _voiceCommandsEnabled = true;
  bool _heardSpeechThisPress = false;
  bool _ttsEnabled = true;
  bool _isPushToTalkActive = false;
  bool _isTtsReady = false;
  bool _hasMicrophonePermission = false;
  bool _isStoppingPushToTalk = false;
  String? _lastSpokenMessage;
  DateTime? _lastSpokenAt;
  int _speakRequestId = 0;
  String _lastSpokenForLog = '';

  // Detection loop state
  Timer? _detectionLoopTimer;
  Timer? _billProbeTimer;
  DateTime? _lastPromptTriggeredAt;
  DateTime? _lastBillProbeAnnouncedAt;
  int? _lastBillProbeAnnouncedCount;
  int? _lastCandidateDenomination;
  int _consecutiveCandidateHits = 0;
  DateTime? _lastLowConfidenceAt;

  // Inference service (initialized at runtime so .env can be used)
  late final CurrencyInferenceService _inferenceService;

  // UI overlay state
  bool _showCapturedResultCard = false;
  bool _showCategorySelectionCard = false;
  bool _showScanTipsOverlay = false;
  bool _scanTipsDontShowChecked = false;
  String? _capturedPromptStatusText;
  String? _categoryPromptStatusText;
  String? _accessSetupMessage;
  String? _pendingActionType;
  int _categoryPromptSessionId = 0;

  /// Bumped on cancel so an in-flight scan cannot re-lock the UI after dismiss.
  int _captureSessionId = 0;
  Map<int, String> _categoryLabels = const {};
  bool _isCategoryLabelsLoading = false;
  List<int> _capturedDenominations = const [];

  /// One-by-one scans accumulate here until the user says Done.
  final List<List<int>> _sessionBatches = [];

  /// Parallel to [_sessionBatches]. True when that piece came from the coin pass.
  final List<List<bool>> _sessionCoinFlags = [];

  /// False = Scan another / Done card; true = Save / Expense card.
  bool _sessionReadyToCategorize = false;

  /// After a successful save, voice "undo" works until this time.
  DateTime? _undoAvailableUntil;
  bool _showAccessSetupPanel = false;

  DateTime? _lastLowLightWarningAt;
  DateTime? _lastCoveredWarningAt;
  int _consecutiveDarkCaptures = 0;
  Timer? _viewfinderFocusRestoreTimer;

  /// Latest probe boxes for accuracy-test overlay (YOLO-style).
  List<CurrencyDetectionBox> _probeDetectionBoxes = const [];
  DateTime? _lastDimAdviceAt;
  bool _hasSpokenCameraOpening = false;

  // Motion sensor
  StreamSubscription? _motionSubscription;
  final List<({DateTime at, double magnitude})> _motionSamples = [];
  DateTime? _lastUnsteadyWarningAt;
  bool _isMotionUnsteady = false;

  // Image buffer
  bool _isBufferStreamActive = false;
  bool _isBillProbeInProgress = false;
  int _guidanceSession = 0;
  final List<DownsampledRgbFrame> _frameBuffer = [];
  DateTime? _lastBufferedFrameAt;
  Completer<DownsampledRgbFrame?>? _scanFrameRequest;
  DownsampledRgbFrame? _latestScanFrame;

  /// Keeps the medium stream (720x480) whole. At 640 the converter stepped by
  /// 2 and the 640 model only saw 360x240. Full-res (1080p+) conversions on
  /// the live stream freeze Camera2.
  /// Longest side before letterbox→640. Higher keeps more detail for YOLO.
  static const int _scanFrameMaxSide = 1280;

  final GlobalKey _previewRepaintKey = GlobalKey();

  // Accessibility focus nodes
  final FocusNode _backButtonFocusNode = FocusNode();
  final FocusNode _viewfinderFocusNode = FocusNode();

  // Constants
  static const Duration _ttsDuplicateCooldown = Duration(milliseconds: 1400);
  static const Duration _ttsMinGap = Duration(milliseconds: 250);
  static const Duration _detectionInterval = Duration(milliseconds: 1600);
  static const double _confidenceThreshold = 0.50;
  // Dim-light numbers live in [DimLightGate] so tests can lock the behavior.
  static const Duration _lowConfidenceDebounce = Duration(milliseconds: 1800);
  /// Presence cue only (not a live YOLO loop in accuracy-test — too laggy).
  static const Duration _billProbeInterval = Duration(milliseconds: 2500);
  static const double _billProbeHighConfidence = 0.85;
  static const double _billProbeLowConfidence = 0.78;
  static const Duration _billProbeAnnounceCooldown = Duration(seconds: 12);
  static const Duration _stabilitySamplingWindow = Duration(milliseconds: 1500);

  static const Duration _motionSamplingWindow = Duration(milliseconds: 1200);
  static const int _motionMinSamples = 4;
  // Only used as a soft hint for auto-probe; manual scan checks image blur instead.
  static const double _motionAverageThreshold = 1.6;
  static const double _motionPeakThreshold = 3.5;
  static const Duration _unsteadyWarningDebounce = Duration(seconds: 4);
  // Only block captures that are nearly featureless (lens pressed on the bill).
  // Arm's-length / normal hold often scores ~1.5–4 on mid-range phones — the
  // old 3.5 floor falsely said "too close" at usable distances.
  static const double _minCaptureSharpness = 1.25;

  static const Duration _lowLightWarningDebounce = Duration(seconds: 12);
  static const Duration _coveredWarningDebounce = Duration(seconds: 12);

  static const Duration _frameBufferCaptureInterval = Duration(
    milliseconds: 400,
  );
  static const int _frameBufferCapacity = 3;

  // Pixel luma sampling for [_captureLumaStats] (not the pitch-dark gate).
  static const int _captureVisiblePixelLumaThreshold = 40;
  static const int _autoScanDarkConfirmFrames = 2;
  bool get _isOverlayVisible =>
      _showCapturedResultCard ||
      _showCategorySelectionCard ||
      _showScanTipsOverlay;

  int get _capturedTotal =>
      _capturedDenominations.fold<int>(0, (sum, value) => sum + value);

  List<int> _flattenSessionBatches() {
    return _sessionBatches.expand((batch) => batch).toList(growable: false);
  }

  void _syncCapturedFromSession() {
    _capturedDenominations = List<int>.from(_flattenSessionBatches())..sort();
  }

  String _buildDetectedBreakdownText(List<int> denominations) {
    if (denominations.isEmpty) {
      return AppStrings.get('no_denomination_detected');
    }

    final counts = <int, int>{};
    for (final value in denominations) {
      counts[value] = (counts[value] ?? 0) + 1;
    }

    final sorted = counts.keys.toList()..sort();
    final parts = sorted
        .map(
          (amount) => spokenDenominationPhrase(
            amount: amount,
            count: counts[amount] ?? 0,
          ),
        )
        .toList(growable: false);

    if (parts.length == 1) {
      return parts.first;
    }

    if (parts.length == 2) {
      final andWord = AppStrings.get('word_and');
      return '${parts[0]} $andWord ${parts[1]}';
    }

    return joinSpokenList(parts);
  }

  String _buildCapturedSummarySpeech(List<int> denominations) {
    if (denominations.isEmpty) {
      return AppStrings.get('no_denomination_detected');
    }

    final sortedDenominations = List<int>.from(denominations)..sort();

    if (denominations.length == 1) {
      return '${spokenMoneyTotal(denominations.first)}. ${AppStrings.get("save_or_withdraw")}';
    }

    final breakdown = _buildDetectedBreakdownText(sortedDenominations);
    final total = sortedDenominations.fold<int>(0, (sum, value) => sum + value);
    return '$breakdown. ${AppStrings.get('amount_total_pesos', params: {'total': '$total'})} ${AppStrings.get("save_or_withdraw")}';
  }

  /// Returns a confidence-qualified speech string for a detected denomination.
  String _buildDetectionSpeechByConfidence(
    List<int> denominations,
    double confidence,
  ) {
    if (denominations.isEmpty) {
      return AppStrings.get('no_denomination_detected');
    }
    final sorted = List<int>.from(denominations)..sort();
    final total = sorted.fold<int>(0, (s, v) => s + v);
    final amountStr = spokenMoneyTotal(
      sorted.length == 1 ? sorted.first : total,
    );
    final singleSpeech = sorted.length == 1
        ? amountStr
        : '${_buildDetectedBreakdownText(sorted)}. ${AppStrings.get('amount_total_pesos', params: {'total': '$total'})}';

    if (confidence >= 0.95) {
      return '$singleSpeech. ${AppStrings.get("save_or_withdraw")}';
    } else if (confidence >= 0.85) {
      return '${AppStrings.get('confidence_high', params: {'amount': amountStr})} ${AppStrings.get('save_or_withdraw')}';
    } else {
      return '${AppStrings.get('confidence_low', params: {'amount': amountStr})} ${AppStrings.get('save_or_withdraw')}';
    }
  }

  String _buildPillSemanticsLabel(Map<int, int> counts) {
    if (counts.isEmpty) return AppStrings.get('no_bills_detected');
    final parts = _sessionDenominationPhrases();
    if (parts.isEmpty) return AppStrings.get('no_bills_detected');
    if (parts.length == 1) {
      return parts.first;
    }
    return AppStrings.get(
      'quantity_semantics',
      params: {'detail': joinSpokenList(parts)},
    );
  }

  List<String> _sessionDenominationPhrases() {
    final coinCounts = <int, int>{};
    final billCounts = <int, int>{};
    for (var batchIndex = 0; batchIndex < _sessionBatches.length; batchIndex++) {
      final batch = _sessionBatches[batchIndex];
      final flags = batchIndex < _sessionCoinFlags.length
          ? _sessionCoinFlags[batchIndex]
          : const <bool>[];
      for (var i = 0; i < batch.length; i++) {
        final amount = batch[i];
        final coin = i < flags.length
            ? flags[i]
            : CoinScanLogic.alwaysCoin.contains(amount);
        final bucket = coin ? coinCounts : billCounts;
        bucket[amount] = (bucket[amount] ?? 0) + 1;
      }
    }
    final amounts = {...coinCounts.keys, ...billCounts.keys}.toList()..sort();
    final parts = <String>[];
    for (final amount in amounts) {
      final coins = coinCounts[amount] ?? 0;
      final bills = billCounts[amount] ?? 0;
      if (coins > 0) {
        parts.add(
          spokenDenominationPhrase(amount: amount, count: coins, isCoin: true),
        );
      }
      if (bills > 0) {
        parts.add(
          spokenDenominationPhrase(
            amount: amount,
            count: bills,
            isCoin: false,
          ),
        );
      }
    }
    return parts;
  }

  bool _denominationIsAllCoins(int amount) {
    var seen = 0;
    var coins = 0;
    for (var batchIndex = 0; batchIndex < _sessionBatches.length; batchIndex++) {
      final batch = _sessionBatches[batchIndex];
      final flags = batchIndex < _sessionCoinFlags.length
          ? _sessionCoinFlags[batchIndex]
          : const <bool>[];
      for (var i = 0; i < batch.length; i++) {
        if (batch[i] != amount) continue;
        seen++;
        final coin = i < flags.length
            ? flags[i]
            : CoinScanLogic.alwaysCoin.contains(amount);
        if (coin) coins++;
      }
    }
    return seen > 0 && coins == seen;
  }

  String _sessionAmountSpeech(int total) {
    if (_sessionBatches.length == 1 && _sessionBatches.first.length == 1) {
      final amount = _sessionBatches.first.first;
      final flags = _sessionCoinFlags.isEmpty
          ? const <bool>[]
          : _sessionCoinFlags.first;
      final coin = flags.isNotEmpty
          ? flags.first
          : CoinScanLogic.alwaysCoin.contains(amount);
      if (coin) {
        return spokenDenominationPhrase(amount: amount, count: 1, isCoin: true);
      }
    }
    return spokenMoneyTotal(total);
  }

  Future<void> _showCapturedResultOverlay(
    List<int> denominations, {
    double confidence = 1.0,
    List<bool> coinFlags = const [],
  }) async {
    if (!mounted) return;
    _vibrateOnDetection();
    // When [kCameraAccuracyTestMode] is on, skip the amount card,
    // save / withdraw, and category prompts.
    if (_accuracyTestSkipsSaveFlow) return;
    final sessionId = _captureSessionId;
    if (denominations.isEmpty) return;
    final paired = <({int amount, bool coin})>[
      for (var i = 0; i < denominations.length; i++)
        (
          amount: denominations[i],
          coin: i < coinFlags.length && coinFlags[i],
        ),
    ]..sort((a, b) => a.amount.compareTo(b.amount));
    final added = [for (final piece in paired) piece.amount];
    final addedFlags = [for (final piece in paired) piece.coin];
    final addedTotal = added.fold<int>(0, (sum, value) => sum + value);

    setState(() {
      _sessionBatches.add(added);
      _sessionCoinFlags.add(addedFlags);
      _syncCapturedFromSession();
      _sessionReadyToCategorize = false;
      _showCapturedResultCard = true;
      _showCategorySelectionCard = false;
      _capturedPromptStatusText = null;
      _categoryPromptStatusText = null;
      _pendingActionType = null;
      _isPostDetectionFlowActive = true;
    });
    _stopBillProbe();
    _stopDetectionLoop();

    // User may have cancelled while flash/TTS was running.
    if (!mounted || sessionId != _captureSessionId) return;

    final speech = AppStrings.get(
      'scan_session_added',
      params: {
        'amount': '$addedTotal',
        'total': '$_capturedTotal',
      },
    );
    // TalkBack reads the card; still speak the action cue for next steps.
    _speakActionConfirmation(speech, allowDuringDecisionFlow: true);
  }

  Widget _buildCapturedResultCard() {
    final total = _capturedTotal;
    final counts = <int, int>{};
    for (final value in _capturedDenominations) {
      counts[value] = (counts[value] ?? 0) + 1;
    }
    final pillLabel = _buildPillSemanticsLabel(counts);

    return LayoutBuilder(
      builder: (context, constraints) {
        return Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: 560,
              maxHeight: constraints.maxHeight,
            ),
            child: Semantics(
              child: Material(
                color: AppColors.surface,
                elevation: 12,
                borderRadius: BorderRadius.circular(26),
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(18, 20, 18, 16),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Semantics(
                        header: true,
                        label: AppStrings.get(
                          'detected_amount_semantics',
                          params: {'amount': _sessionAmountSpeech(total)},
                        ),
                        excludeSemantics: true,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              AppStrings.get('detected'),
                              style: TextStyle(
                                color: AppColors.textMuted,
                                fontSize: 20,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.8,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              '₱${total.toStringAsFixed(2)}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: AppColors.onSurfaceBrand,
                                fontSize: 56,
                                fontWeight: FontWeight.w900,
                                height: 1,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              AppStrings.get('philippine_peso'),
                              style: TextStyle(
                                color: AppColors.textSecondary,
                                fontSize: 24,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 8),
                      counts.length == 1
                          ? ExcludeSemantics(
                              child: _buildDenominationPills(counts),
                            )
                          : Semantics(
                              label: pillLabel,
                              excludeSemantics: true,
                              child: _buildDenominationPills(counts),
                            ),
                      if (_capturedPromptStatusText != null) ...[
                        const SizedBox(height: 10),
                        Semantics(
                          liveRegion: true,
                          label: _capturedPromptStatusText!,
                          excludeSemantics: true,
                          child: Container(
                            width: double.infinity,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 10,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.iconTile,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: AppColors.cardBorder),
                            ),
                            child: Text(
                              _capturedPromptStatusText!,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: AppColors.onSurfaceBrand,
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(height: 14),
                      if (!_sessionReadyToCategorize) ...[
                        Semantics(
                          button: true,
                          label: AppStrings.get('scan_session_done'),
                          excludeSemantics: true,
                          onTap: () => unawaited(_finishScanSessionForSave()),
                          child: _buildInlineActionButton(
                            label: AppStrings.get('scan_session_done'),
                            color: AppColors.navy,
                            onTap: () =>
                                unawaited(_finishScanSessionForSave()),
                          ),
                        ),
                        const SizedBox(height: 10),
                        Semantics(
                          button: true,
                          label: AppStrings.get('scan_session_scan_another'),
                          excludeSemantics: true,
                          onTap: () =>
                              unawaited(_continueScanningSession()),
                          child: _buildInlineActionButton(
                            label: AppStrings.get('scan_session_scan_another'),
                            color: AppColors.iconTile,
                            textColor: AppColors.onSurfaceBrand,
                            onTap: () =>
                                unawaited(_continueScanningSession()),
                          ),
                        ),
                        if (_sessionBatches.length > 1) ...[
                          const SizedBox(height: 10),
                          Semantics(
                            button: true,
                            label: AppStrings.get('scan_session_remove_last'),
                            excludeSemantics: true,
                            onTap: () => unawaited(_removeLastSessionBatch()),
                            child: _buildInlineActionButton(
                              label:
                                  AppStrings.get('scan_session_remove_last'),
                              color: AppColors.iconTile,
                              textColor: AppColors.onSurfaceBrand,
                              onTap: () =>
                                  unawaited(_removeLastSessionBatch()),
                            ),
                          ),
                        ],
                      ] else ...[
                        Row(
                          children: [
                            Expanded(
                              child: Semantics(
                                button: true,
                                label: AppStrings.get('save_btn'),
                                excludeSemantics: true,
                                onTap: () => unawaited(
                                  _handleActionChoiceInline('deposit'),
                                ),
                                child: _buildInlineActionButton(
                                  label: AppStrings.get('save_btn'),
                                  color: AppColors.navy,
                                  onTap: () => unawaited(
                                    _handleActionChoiceInline('deposit'),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Semantics(
                                button: true,
                                label: AppStrings.get('withdraw_btn'),
                                excludeSemantics: true,
                                onTap: () => unawaited(
                                  _handleActionChoiceInline('withdraw'),
                                ),
                                child: _buildInlineActionButton(
                                  label: AppStrings.get('withdraw_btn'),
                                  color: AppColors.iconTile,
                                  textColor: AppColors.onSurfaceBrand,
                                  onTap: () => unawaited(
                                    _handleActionChoiceInline('withdraw'),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                      const SizedBox(height: 10),
                      Semantics(
                        button: true,
                        label: AppStrings.get('cancel'),
                        excludeSemantics: true,
                        onTap: () =>
                            unawaited(_handleActionChoiceInline('cancel')),
                        child: SizedBox(
                          width: double.infinity,
                          child: OutlinedButton(
                            onPressed: () =>
                                unawaited(_handleActionChoiceInline('cancel')),
                            style: OutlinedButton.styleFrom(
                              side: BorderSide(
                                color: AppColors.cardBorder,
                                width: 1.6,
                              ),
                              foregroundColor: AppColors.textPrimary,
                              minimumSize: const Size.fromHeight(54),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            child: Text(
                              AppStrings.get('cancel'),
                              style: const TextStyle(
                                fontSize: 20,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildCategorySelectionCard() {
    final action = _pendingActionType ?? 'deposit';
    final labels = _categoryLabels;
    final title = action == 'withdraw'
        ? AppStrings.get('withdraw_category_label')
        : AppStrings.get('save_category_label');

    return LayoutBuilder(
      builder: (context, constraints) {
        return Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: 560,
              maxHeight: constraints.maxHeight,
            ),
            child: Semantics(
              child: Material(
                color: AppColors.surface,
                elevation: 12,
                borderRadius: BorderRadius.circular(26),
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(18, 20, 18, 16),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Semantics(
                        header: true,
                        label: title,
                        excludeSemantics: true,
                        child: Text(
                          title,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: AppColors.onSurfaceBrand,
                            fontSize: 24,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      if (_categoryPromptStatusText != null)
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.iconTile,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: AppColors.cardBorder),
                          ),
                          child: Text(
                            _categoryPromptStatusText!,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: AppColors.onSurfaceBrand,
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      if (_categoryPromptStatusText != null)
                        const SizedBox(height: 10),
                      if (_isCategoryLabelsLoading)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 24),
                          child: CircularProgressIndicator(),
                        )
                      else ...[
                        Wrap(
                          spacing: 10,
                          runSpacing: 10,
                          alignment: WrapAlignment.center,
                          children: List<Widget>.generate(4, (index) {
                            final id = index + 1;
                            final label = _resolvedCategoryLabel(id, labels);
                            return Semantics(
                              button: true,
                              label: talkBackItemPosition(
                                label: label,
                                index: id,
                                count: 5,
                              ),
                              excludeSemantics: true,
                              onTap: () =>
                                  unawaited(_handleCategoryChoiceInline(id)),
                              child: SizedBox(
                                width: 140,
                                height: 64,
                                child: ElevatedButton(
                                  onPressed: () => unawaited(
                                    _handleCategoryChoiceInline(id),
                                  ),
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: AppColors.surface,
                                    foregroundColor: AppColors.onSurfaceBrand,
                                    elevation: 0,
                                    side: BorderSide(
                                      color: AppColors.cardBorder,
                                      width: 1.5,
                                    ),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(16),
                                    ),
                                  ),
                                  child: Text(
                                    '$id: $label',
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(
                                      fontSize: 19,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ),
                            );
                          }),
                        ),
                        const SizedBox(height: 10),
                        Semantics(
                          button: true,
                          label: talkBackItemPosition(
                            label: _resolvedCategoryLabel(5, labels),
                            index: 5,
                            count: 5,
                          ),
                          excludeSemantics: true,
                          onTap: () =>
                              unawaited(_handleCategoryChoiceInline(5)),
                          child: SizedBox(
                            width: double.infinity,
                            height: 56,
                            child: ElevatedButton(
                              onPressed: () =>
                                  unawaited(_handleCategoryChoiceInline(5)),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppColors.iconTile,
                                foregroundColor: AppColors.onSurfaceBrand,
                                elevation: 0,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(16),
                                ),
                              ),
                              child: Text(
                                '5: ${_resolvedCategoryLabel(5, labels)}',
                                style: const TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(height: 12),
                      Semantics(
                        button: true,
                        label: AppStrings.get('cancel'),
                        excludeSemantics: true,
                        onTap: () => unawaited(_dismissCaptureFlow()),
                        child: SizedBox(
                          width: double.infinity,
                          height: 54,
                          child: OutlinedButton(
                            onPressed: () => unawaited(_dismissCaptureFlow()),
                            style: OutlinedButton.styleFrom(
                              side: BorderSide(
                                color: AppColors.cardBorder,
                                width: 1.6,
                              ),
                              foregroundColor: AppColors.textPrimary,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            child: Text(
                              AppStrings.get('cancel'),
                              style: const TextStyle(
                                fontSize: 20,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildDenominationPills(Map<int, int> counts) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      alignment: WrapAlignment.center,
      children: counts.entries
          .map(
            (entry) => Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: AppColors.iconTile,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Text(
                _denominationPillText(entry.key, entry.value),
                style: TextStyle(
                  color: AppColors.onSurfaceBrand,
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          )
          .toList(),
    );
  }

  String _denominationPillText(int amount, int count) {
    final base = count > 1 ? '₱$amount ($count)' : '₱$amount';
    if (!_denominationIsAllCoins(amount)) return base;
    return '$base ${AppStrings.get('wallet_coin_tag')}';
  }

  Widget _buildInlineActionButton({
    required String label,
    required Color color,
    required VoidCallback onTap,
    Color textColor = AppColors.onBrandFill,
  }) {
    return SizedBox(
      height: 58,
      width: double.infinity,
      child: ElevatedButton(
        onPressed: onTap,
        style: ElevatedButton.styleFrom(
          backgroundColor: color,
          foregroundColor: textColor,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            label,
            maxLines: 1,
            softWrap: false,
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900),
          ),
        ),
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    _inferenceService = CurrencyInferenceService();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_prepareOnDeviceModel());
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _backButtonFocusNode.requestFocus();
    });
    WidgetsBinding.instance.addObserver(this);
    AppUiPrefs.autoScan.addListener(_onAutoScanPrefChanged);
    unawaited(_initializeEntryFlow());
    unawaited(_initializeVoice());
    _initializeConnectivityListener();
    _initializeMotionMonitoring();
  }

  Future<void> _prepareOnDeviceModel() async {
    await _inferenceService.ensureReady();
    if (!mounted || _isLeavingScreen) return;
    if (kDebugMode) {
      appLog(
        'Camera: on-device model ready=${_inferenceService.isOnDeviceReady} '
        'configured=${_inferenceService.isConfigured}',
      );
    }
    _syncDetectionLoopState();
  }

  Future<void> _initializeEntryFlow() async {
    // Preview first — do not wait on TTS, DNS, or the TFLite load.
    final ttsReady = _initializeTts();
    await _initializeCamera();
    if (!mounted || _isLeavingScreen) return;
    await ttsReady;
    if (!mounted || _isLeavingScreen) return;
    unawaited(_speakOpeningIfNeeded());
  }

  Future<void> _speakOpeningIfNeeded() async {
    if (_hasSpokenCameraOpening) return;
    _hasSpokenCameraOpening = true;
    // Always name the screen first unless the navigator cue is still playing.
    if (!TtsOpeningGuard.shouldSkipScreenEntry()) {
      TtsOpeningGuard.markNavigationSpoken();
      TtsOpeningGuard.protectSpeech();
      await _speakFeedback(
        AppStrings.get('open_camera'),
        interrupt: true,
        paced: false,
      );
    }
    // Optional tips after the short name cue.
    await _presentScanTipsIfNeeded();
  }

  /// Full-screen tips on first open (or when user taps Scanning tips).
  Future<bool> _presentScanTipsIfNeeded({bool force = false}) async {
    if (!mounted || _isLeavingScreen) return false;
    if (!force && AppUiPrefs.hideScanTips.value) return false;
    if (_showScanTipsOverlay) return true;
    setState(() {
      _showScanTipsOverlay = true;
      // Leave unchecked — user must opt in to hide tips next time.
      _scanTipsDontShowChecked = false;
    });
    await _speakFeedback(
      '${AppStrings.get('scan_tips_title')}. ${AppStrings.get('scan_tips_body')}',
      interrupt: true,
      paced: false,
    );
    return true;
  }

  Future<void> _dismissScanTips({required bool savePreference}) async {
    if (savePreference && _scanTipsDontShowChecked) {
      AppUiPrefs.setHideScanTips(true);
      unawaited(DatabaseHelper.instance.setHideScanTips(true));
    }
    if (!mounted) return;
    setState(() => _showScanTipsOverlay = false);
    await _speakFeedback(
      AppStrings.get('camera_opening_short'),
      interrupt: true,
      paced: false,
    );
  }

  Widget _buildScanTipsOverlay() {
    return Material(
      color: const Color(0xF2111827),
      child: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Semantics(
              scopesRoute: true,
              namesRoute: true,
              explicitChildNodes: true,
              label: AppStrings.get('scan_tips_title'),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 24, 20, 24),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Semantics(
                      header: true,
                      child: Text(
                        AppStrings.get('scan_tips_title'),
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 28,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      AppStrings.get('scan_tips_body'),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 20,
                        fontWeight: FontWeight.w600,
                        height: 1.35,
                      ),
                    ),
                    const SizedBox(height: 20),
                    Semantics(
                      checked: _scanTipsDontShowChecked,
                      label: AppStrings.get('scan_tips_dont_show'),
                      child: CheckboxListTile(
                        value: _scanTipsDontShowChecked,
                        onChanged: (value) {
                          setState(() {
                            _scanTipsDontShowChecked = value ?? false;
                          });
                        },
                        title: Text(
                          AppStrings.get('scan_tips_dont_show'),
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                            fontSize: 16,
                          ),
                        ),
                        controlAffinity: ListTileControlAffinity.leading,
                        activeColor: AppColors.navy,
                        checkColor: Colors.white,
                        side: const BorderSide(color: Colors.white70),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Semantics(
                      button: true,
                      label: AppStrings.get('scan_tips_got_it'),
                      excludeSemantics: true,
                      onTap: () => unawaited(
                        _dismissScanTips(savePreference: true),
                      ),
                      child: SizedBox(
                        width: double.infinity,
                        child: ElevatedButton(
                          onPressed: () => unawaited(
                            _dismissScanTips(savePreference: true),
                          ),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.white,
                            foregroundColor: const Color(0xFF111827),
                            minimumSize: const Size.fromHeight(56),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          child: Text(
                            AppStrings.get('scan_tips_got_it'),
                            style: const TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route is PageRoute) {
      appRouteObserver.subscribe(this, route);
    }
  }

  @override
  void dispose() {
    appRouteObserver.unsubscribe(this);
    _isLeavingScreen = true;
    _guidanceSession += 1;
    _stopDetectionLoop();
    _stopBillProbe();
    _probeDetectionBoxes = const [];
    _voice.stop();
    // Drop any in-flight camera prompts so they cannot outlive this screen.
    _speakRequestId += 1;
    unawaited(cancelAccessibleSpeech());
    _viewfinderFocusRestoreTimer?.cancel();
    _exposureApplyTimer?.cancel();
    _connectivitySubscription?.cancel();
    _motionSubscription?.cancel();
    AppUiPrefs.autoScan.removeListener(_onAutoScanPrefChanged);
    WidgetsBinding.instance.removeObserver(this);
    _backButtonFocusNode.dispose();
    _viewfinderFocusNode.dispose();
    _inferenceService.dispose();
    unawaited(_disposeController());
    super.dispose();
  }

  /// True only while this camera route is the one on screen.
  bool get _isCameraLive {
    if (!mounted || _isLeavingScreen) return false;
    return ModalRoute.of(context)?.isCurrent ?? false;
  }

  /// Another screen was pushed on top — kill torch + camera to save battery.
  @override
  void didPushNext() {
    _guidanceSession += 1;
    _stopBillProbe();
    unawaited(_cancelSpeech());
    unawaited(_pauseCameraHardware(reason: 'covered'));
  }

  /// Returned from a screen that was covering the camera.
  @override
  void didPopNext() {
    if (!mounted || _isLeavingScreen) return;
    unawaited(_restoreCameraAfterResume());
  }

  Future<void> _pauseCameraHardware({String reason = 'pause'}) async {
    appLog('Camera: pausing hardware ($reason)');
    _stopDetectionLoop();
    _stopBillProbe();
    final controller = _controller;
    if (controller != null) {
      try {
        if (controller.value.isInitialized &&
            controller.value.flashMode == FlashMode.torch) {
          await controller.setFlashMode(FlashMode.off);
        }
      } catch (_) {}
    }
    await _disposeController();
  }

  void _initializeMotionMonitoring() {
    if (!Platform.isAndroid && !Platform.isIOS) {
      return;
    }

    _motionSubscription?.cancel();
    _motionSubscription =
        userAccelerometerEventStream(
          samplingPeriod: SensorInterval.uiInterval,
        ).listen(
          (event) {
            if (!mounted) return;

            final now = DateTime.now();
            final magnitude = math.sqrt(
              (event.x * event.x) + (event.y * event.y) + (event.z * event.z),
            );
            _motionSamples.add((at: now, magnitude: magnitude));
            _trimMotionSamples(now);

            final unsteadyNow = _isDeviceCurrentlyUnsteady();
            if (unsteadyNow != _isMotionUnsteady && mounted) {
              setState(() {
                _isMotionUnsteady = unsteadyNow;
              });
            }
          },
          onError: (Object error) {
            appLog('Motion sensor unavailable: $error');
          },
          cancelOnError: false,
        );
  }

  void _trimMotionSamples(DateTime now) {
    _motionSamples.removeWhere(
      (sample) => now.difference(sample.at) > _motionSamplingWindow,
    );
  }

  bool _isDeviceCurrentlyUnsteady() {
    final now = DateTime.now();
    _trimMotionSamples(now);

    if (_motionSamples.length < _motionMinSamples) {
      return false;
    }

    var sum = 0.0;
    var peak = 0.0;
    for (final sample in _motionSamples) {
      sum += sample.magnitude;
      if (sample.magnitude > peak) {
        peak = sample.magnitude;
      }
    }

    final average = sum / _motionSamples.length;
    return average >= _motionAverageThreshold || peak >= _motionPeakThreshold;
  }

  Future<void> _notifyUnsteady({bool force = false}) async {
    if (!mounted) return;

    final now = DateTime.now();
    if (!force &&
        _lastUnsteadyWarningAt != null &&
        now.difference(_lastUnsteadyWarningAt!) < _unsteadyWarningDebounce) {
      return;
    }
    _lastUnsteadyWarningAt = now;

    final warningText = AppStrings.get('phone_moving_warning');
    showSightedSnackBar(
      context,
      warningText,
      backgroundColor: const Color(0xFFB45309),
    );

    await _speakFeedback(
      warningText,
      allowDuringDecisionFlow: true,
      interrupt: false,
      paced: false,
    );
  }

  /// Average edge strength; null if the image could not be scored.
  Future<double?> _measureCaptureSharpness(Uint8List imageBytes) async {
    if (imageBytes.isEmpty) return null;
    try {
      final codec = await ui.instantiateImageCodec(
        imageBytes,
        targetWidth: 160,
      );
      final frame = await codec.getNextFrame();
      final byteData = await frame.image.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      );
      final width = frame.image.width;
      final height = frame.image.height;
      frame.image.dispose();
      if (byteData == null || width < 8 || height < 8) return null;

      final rgba = byteData.buffer.asUint8List();
      final luma = Uint8List(width * height);
      for (var i = 0, p = 0; i < luma.length; i++, p += 4) {
        luma[i] =
            ((rgba[p] * 30) + (rgba[p + 1] * 59) + (rgba[p + 2] * 11)) ~/ 100;
      }

      final sharpness = _estimateLumaSharpness(luma, width, height, width);
      if (kDebugMode) {
        appLog('Capture sharpness=$sharpness (min=$_minCaptureSharpness)');
      }
      return sharpness;
    } catch (e) {
      appLog('Blur check failed: $e');
      return null;
    }
  }

  /// True when the captured still is too soft (motion blur or out-of-focus).
  Future<bool> _isCapturedImageTooBlurry(Uint8List imageBytes) async {
    final sharpness = await _measureCaptureSharpness(imageBytes);
    if (sharpness == null) return false;
    return sharpness < _minCaptureSharpness;
  }

  Future<bool> _shouldBlockCaptureForBlurryImage(
    Uint8List imageBytes, {
    required bool forceWarning,
  }) async {
    final sharpness = await _measureCaptureSharpness(imageBytes);
    if (sharpness == null || sharpness >= _minCaptureSharpness) return false;

    // Soft focus from holding money against the lens is far more common for
    // visually impaired users than motion blur — guide them to pull back.
    final moving = _isDeviceCurrentlyUnsteady();
    if (moving && sharpness >= _minCaptureSharpness * 0.55) {
      await _notifyUnsteady(force: forceWarning);
    } else {
      await _notifyTooCloseFocus(force: forceWarning);
    }
    return true;
  }

  Future<void> _notifyLowLight({bool force = false}) async {
    if (!mounted) return;

    final now = DateTime.now();
    if (!force &&
        _lastLowLightWarningAt != null &&
        now.difference(_lastLowLightWarningAt!) < _lowLightWarningDebounce) {
      return;
    }
    _lastLowLightWarningAt = now;

    final warningText = _autoFlashEnabled
        ? AppStrings.get('too_dark_warning')
        : AppStrings.get('too_dark_turn_on_flash');
    showSightedSnackBar(
      context,
      warningText,
      backgroundColor: const Color(0xFFB91C1C),
    );

    await _speakFeedback(
      warningText,
      allowDuringDecisionFlow: true,
      interrupt: true,
      paced: false,
    );
  }

  /// Mean / std-dev / top-quarter luma from a live RGBA preview frame.
  ({double averageLuma, double lumaStdDev, double topQuarterMean})?
  _previewLumaStats(DownsampledRgbFrame frame) {
    final rgba = frame.rgba;
    if (rgba.length < 16) return null;
    final lumas = <double>[];
    for (var i = 0; i + 2 < rgba.length; i += 64) {
      lumas.add(
        0.2126 * rgba[i] + 0.7152 * rgba[i + 1] + 0.0722 * rgba[i + 2],
      );
    }
    if (lumas.isEmpty) return null;

    var sum = 0.0;
    for (final luma in lumas) {
      sum += luma;
    }
    final averageLuma = sum / lumas.length;

    var varianceSum = 0.0;
    for (final luma in lumas) {
      final d = luma - averageLuma;
      varianceSum += d * d;
    }
    final lumaStdDev = math.sqrt(varianceSum / lumas.length);

    lumas.sort();
    final topStart = (lumas.length * 0.75).floor().clamp(0, lumas.length - 1);
    var topSum = 0.0;
    for (var i = topStart; i < lumas.length; i++) {
      topSum += lumas[i];
    }
    final topQuarterMean = topSum / (lumas.length - topStart);
    return (
      averageLuma: averageLuma,
      lumaStdDev: lumaStdDev,
      topQuarterMean: topQuarterMean,
    );
  }

  FrameLightKind _frameLightKind(DownsampledRgbFrame frame) {
    final flashIsOn = _controller?.value.flashMode == FlashMode.torch;
    final stats = _previewLumaStats(frame);
    if (stats == null) return FrameLightKind.ok;
    return DimLightGate.classifyPreview(
      averageLuma: stats.averageLuma,
      lumaStdDev: stats.lumaStdDev,
      topQuarterMean: stats.topQuarterMean,
      flashOn: flashIsOn,
    );
  }

  /// Hands over the lens, or the phone face-down: near-black and flat.
  bool _frameLooksCovered(DownsampledRgbFrame frame) =>
      _frameLightKind(frame) == FrameLightKind.covered;

  Future<void> _notifyCameraCovered() async {
    if (!mounted) return;
    final now = DateTime.now();
    if (_lastCoveredWarningAt != null &&
        now.difference(_lastCoveredWarningAt!) < _coveredWarningDebounce) {
      return;
    }
    _lastCoveredWarningAt = now;
    final message = AppStrings.get('camera_covered');
    showSightedSnackBar(
      context,
      message,
      backgroundColor: const Color(0xFFB91C1C),
    );
    await _speakFeedback(
      message,
      interrupt: true,
      paced: false,
    );
  }

  Future<void> _startImageBufferStream() async {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) {
      return;
    }
    // takePicture can kill the stream while this flag stays true.
    if (controller.value.isStreamingImages) {
      _isBufferStreamActive = true;
      return;
    }
    _isBufferStreamActive = false;

    try {
      await controller.startImageStream((image) {
        if (image.planes.isEmpty) return;
        final scanRequest = _scanFrameRequest;
        if (scanRequest != null && !scanRequest.isCompleted) {
          final scanFrame = downsampleCameraImageToRgba(
            image,
            maxSide: _scanFrameMaxSide,
          );
          _scanFrameRequest = null;
          if (scanFrame != null) _latestScanFrame = scanFrame;
          scanRequest.complete(scanFrame);
          return;
        }
        if (!_isCameraLive || _shouldPauseLiveWork) return;

        final now = DateTime.now();
        if (_lastBufferedFrameAt != null &&
            now.difference(_lastBufferedFrameAt!) <
                _frameBufferCaptureInterval) {
          return;
        }
        _lastBufferedFrameAt = now;

        final frame = downsampleCameraImageToRgba(image, maxSide: 256);
        if (frame == null) return;
        _frameBuffer.add(frame);

        if (_frameBuffer.length > _frameBufferCapacity) {
          _frameBuffer.removeRange(
            0,
            _frameBuffer.length - _frameBufferCapacity,
          );
        }
      });
      _isBufferStreamActive = true;
    } catch (_) {
      _isBufferStreamActive = false;
    }
  }

  Future<void> _stopImageBufferStream() async {
    final controller = _controller;
    if (controller == null || !controller.value.isStreamingImages) {
      _isBufferStreamActive = false;
      _frameBuffer.clear();
      _latestScanFrame = null;
      return;
    }

    try {
      await controller.stopImageStream();
    } catch (_) {
      // Keep camera usable even if stream stop fails.
    } finally {
      _isBufferStreamActive = false;
      _frameBuffer.clear();
      _latestScanFrame = null;
    }
  }

  bool get _shouldPauseLiveWork =>
      _isPostDetectionFlowActive ||
      _isOverlayVisible ||
      (kCameraAccuracyTestMode && _filterPreviewBytes != null);

  void _clearFrozenPreview() {
    _filterPreviewBytes = null;
    _frozenPreviewProvider = null;
  }

  void _setFrozenPreview(Uint8List bytes) {
    _filterPreviewBytes = bytes;
    _frozenPreviewProvider = MemoryImage(bytes);
  }

  Future<void> _pauseLiveWork() async {
    _stopBillProbe();
    _stopDetectionLoop();
    // Do not stop the image stream or pausePreview — that rebuilds Camera2
    // and freezes the viewfinder after every scan.
  }

  /// Restarts preview frames + bill-in-view after a still capture.
  ///
  /// takePicture stops the image stream and rebuilds the Camera2 session.
  /// If we do not start the stream again, R7 has no frames and goes silent.
  Future<void> _resumeLivePreview() async {
    if (!mounted || _isLeavingScreen) return;
    if (_shouldPauseLiveWork) return;

    final alreadyLive =
        _controller != null &&
        _isCameraControllerReady(_controller) &&
        _controller!.value.isStreamingImages;
    if (alreadyLive) {
      _applyScanMode();
      return;
    }

    try {
      await _controller?.resumePreview();
    } catch (_) {}

    _frameBuffer.clear();
    _latestScanFrame = null;
    _lastBufferedFrameAt = null;

    for (var attempt = 0; attempt < 5; attempt++) {
      if (!mounted || _shouldPauseLiveWork) {
        return;
      }
      final controller = _controller;
      if (!_isCameraControllerReady(controller)) return;
      if (controller!.value.isTakingPicture) {
        await Future<void>.delayed(const Duration(milliseconds: 120));
        continue;
      }
      if (!controller.value.isStreamingImages) {
        _isBufferStreamActive = false;
        await _startImageBufferStream();
      }
      if (controller.value.isStreamingImages || _isBufferStreamActive) {
        break;
      }
      await Future<void>.delayed(Duration(milliseconds: 160 * (attempt + 1)));
    }
    if (mounted && !_shouldPauseLiveWork) {
      _applyScanMode();
    }
  }

  void _onAutoScanPrefChanged() {
    if (!mounted) return;
    _applyScanMode();
    setState(() {});
  }

  void _applyScanMode() {
    _syncDetectionLoopState();
    if (_manualCaptureMode) {
      if (mounted && !_shouldPauseLiveWork) _startBillProbe();
    } else {
      _stopBillProbe();
    }
  }

  void _vibrateOnDetection() {
    HapticFeedback.heavyImpact();
    HapticFeedback.vibrate();
  }

  /// Next live frame, up to [_scanFrameMaxSide]. A 256px buffer is only for the "money in view"
  /// probe. takePicture is avoided because it blacks out the preview.
  Future<DownsampledRgbFrame?> _freshPreviewFrame() async {
    final latest = _latestScanFrame;
    if (latest != null &&
        DateTime.now().difference(latest.capturedAt) <=
            const Duration(milliseconds: 350)) {
      return latest;
    }
    final controller = _controller;
    if (controller == null || !controller.value.isStreamingImages) {
      if (latest != null &&
          DateTime.now().difference(latest.capturedAt) <=
              const Duration(seconds: 1)) {
        return latest;
      }
      return null;
    }
    final request = Completer<DownsampledRgbFrame?>();
    _scanFrameRequest = request;
    final frame = await request.future.timeout(
      const Duration(milliseconds: 450),
      onTimeout: () => null,
    );
    if (identical(_scanFrameRequest, request)) _scanFrameRequest = null;
    return frame ?? _latestScanFrame;
  }

  double _estimateLumaSharpness(
    Uint8List lumaBytes,
    int width,
    int height,
    int bytesPerRow,
  ) {
    if (width < 3 || height < 3) return 0;

    var edgeSum = 0.0;
    var samples = 0;

    for (var y = 2; y < height - 2; y += 4) {
      final row = y * bytesPerRow;
      final prevRow = (y - 1) * bytesPerRow;
      final nextRow = (y + 1) * bytesPerRow;
      for (var x = 2; x < width - 2; x += 4) {
        final center = lumaBytes[row + x];
        final left = lumaBytes[row + x - 1];
        final right = lumaBytes[row + x + 1];
        final up = lumaBytes[prevRow + x];
        final down = lumaBytes[nextRow + x];

        final gradient =
            (right - left).abs() + (down - up).abs() + (center - left).abs();
        edgeSum += gradient;
        samples += 1;
      }
    }

    if (samples == 0) return 0;
    return edgeSum / samples;
  }

  DownsampledRgbFrame? _selectBestBufferedFrame({
    required DateTime start,
    required DateTime end,
  }) {
    DownsampledRgbFrame? best;
    for (final frame in _frameBuffer) {
      if (frame.capturedAt.isBefore(start) || frame.capturedAt.isAfter(end)) {
        continue;
      }
      if (best == null || frame.sharpnessScore > best.sharpnessScore) {
        best = frame;
      }
    }
    // No out-of-window fallback: an older frame can be the previous scan's
    // scene and repeat its wrong answer.
    return best;
  }

  Future<Uint8List?> _encodeBufferedFrameToPng(
    DownsampledRgbFrame frame,
  ) async {
    try {
      final buffer = await ui.ImmutableBuffer.fromUint8List(frame.rgba);
      final descriptor = ui.ImageDescriptor.raw(
        buffer,
        width: frame.width,
        height: frame.height,
        pixelFormat: ui.PixelFormat.rgba8888,
      );
      final codec = await descriptor.instantiateCodec();
      final imageFrame = await codec.getNextFrame();
      final byteData = await imageFrame.image.toByteData(
        format: ui.ImageByteFormat.png,
      );

      imageFrame.image.dispose();
      codec.dispose();
      descriptor.dispose();
      buffer.dispose();

      return byteData?.buffer.asUint8List();
    } catch (_) {
      return null;
    }
  }

  Future<
    ({double averageLuma, double visiblePixelRatio, double topQuarterMean})?
  >
  _captureLumaStats(Uint8List imageBytes) async {
    if (imageBytes.isEmpty) return null;
    try {
      final codec = await ui.instantiateImageCodec(imageBytes, targetWidth: 96);
      final frame = await codec.getNextFrame();
      final byteData = await frame.image.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      );
      frame.image.dispose();
      if (byteData == null) return null;

      final rgbaBytes = byteData.buffer.asUint8List();
      if (rgbaBytes.isEmpty) return null;

      final lumas = <double>[];
      // Sample every fourth pixel to keep this check fast enough for capture flow.
      for (var i = 0; i + 3 < rgbaBytes.length; i += 16) {
        final r = rgbaBytes[i].toDouble();
        final g = rgbaBytes[i + 1].toDouble();
        final b = rgbaBytes[i + 2].toDouble();
        lumas.add((0.2126 * r) + (0.7152 * g) + (0.0722 * b));
      }
      if (lumas.isEmpty) return null;

      var luminanceTotal = 0.0;
      var visiblePixelCount = 0;
      for (final luma in lumas) {
        luminanceTotal += luma;
        if (luma >= _captureVisiblePixelLumaThreshold) {
          visiblePixelCount += 1;
        }
      }

      final averageLuma = luminanceTotal / lumas.length;
      final visiblePixelRatio = visiblePixelCount / lumas.length;

      lumas.sort();
      final topStart = (lumas.length * 0.75).floor().clamp(0, lumas.length - 1);
      var topSum = 0.0;
      for (var i = topStart; i < lumas.length; i++) {
        topSum += lumas[i];
      }
      final topQuarterCount = lumas.length - topStart;
      final topQuarterMean = topSum / topQuarterCount;
      return (
        averageLuma: averageLuma,
        visiblePixelRatio: visiblePixelRatio,
        topQuarterMean: topQuarterMean,
      );
    } catch (_) {
      return null;
    }
  }

  Future<bool> _isCaptureImageTooDark(Uint8List imageBytes) async {
    final stats = await _captureLumaStats(imageBytes);
    if (stats == null) return false;

    // If the brightest quarter of the frame still has usable light, allow capture
    // (covers dark table + lit bill, dim rooms, and brief underexposure).
    final tooDark = DimLightGate.isPitchDark(
      averageLuma: stats.averageLuma,
      visiblePixelRatio: stats.visiblePixelRatio,
      topQuarterMean: stats.topQuarterMean,
    );
    if (kDebugMode && tooDark) {
      appLog(
        'Brightness debug: avgLuma=${stats.averageLuma.toStringAsFixed(1)} '
        'visibleRatio=${stats.visiblePixelRatio.toStringAsFixed(3)} '
        'topQuarterMean=${stats.topQuarterMean.toStringAsFixed(1)} '
        'thresholdLuma=${DimLightGate.pitchDarkAvgLuma} '
        'thresholdVisible=${DimLightGate.pitchDarkVisibleRatio} '
        'thresholdTop=${DimLightGate.pitchDarkTopQuarter}',
      );
    }
    return tooDark;
  }

  /// Dim (not pitch-dark): prefer spoken advice; only refuse when light is
  /// clearly poor *and* confidence is weak (false ₱500→₱1000 under low light).
  Future<bool> _shouldBlockDimUncertain(
    Uint8List imageBytes,
    double confidence,
  ) async {
    final flashIsOn = _controller?.value.flashMode == FlashMode.torch;
    final stats = await _captureLumaStats(imageBytes);
    if (stats == null) return false;

    final action = DimLightGate.forScan(
      averageLuma: stats.averageLuma,
      topQuarterMean: stats.topQuarterMean,
      confidence: confidence,
      flashOn: flashIsOn,
    );
    switch (action) {
      case DimLightAction.none:
        return false;
      case DimLightAction.advise:
        await _adviseDimLight(allowAutoFlash: true);
        return false;
      case DimLightAction.refuse:
        await _speakFeedback(
          AppStrings.get('dim_light_uncertain'),
          interrupt: true,
          allowDuringDecisionFlow: true,
        );
        if (_autoFlashEnabled) {
          final controller = _controller;
          if (controller != null && _isCameraControllerReady(controller)) {
            await _tryEnableAutoFlashForDarkCapture(controller);
          }
        }
        return true;
    }
  }

  Future<void> _adviseDimLight({required bool allowAutoFlash}) async {
    final now = DateTime.now();
    if (_lastDimAdviceAt != null &&
        now.difference(_lastDimAdviceAt!) < _lowLightWarningDebounce) {
      return;
    }
    _lastDimAdviceAt = now;
    await _speakFeedback(
      AppStrings.get('dim_light_advice'),
      interrupt: false,
      allowDuringDecisionFlow: true,
      paced: false,
    );
    if (!allowAutoFlash || !_autoFlashEnabled) return;
    final controller = _controller;
    if (controller != null && _isCameraControllerReady(controller)) {
      await _tryEnableAutoFlashForDarkCapture(controller);
    }
  }

  Future<bool> _shouldBlockCaptureForLowLight(
    Uint8List captureBytes, {
    required bool forceWarning,
  }) async {
    final flashIsOn = _controller?.value.flashMode == FlashMode.torch;
    // Image analysis only — catches face-down / pitch-dark even when the ambient
    // sensor stays lit. Skip when flash/torch is already helping.
    final imageLooksDark =
        !flashIsOn && await _isCaptureImageTooDark(captureBytes);

    if (!imageLooksDark) {
      _consecutiveDarkCaptures = 0;
      return false;
    }

    _consecutiveDarkCaptures += 1;
    // Auto scans need two dark frames in a row so a single underexposed preview
    // does not block. Manual capture still warns immediately on confirmed dark.
    final confirmed =
        forceWarning || _consecutiveDarkCaptures >= _autoScanDarkConfirmFrames;
    if (!confirmed) {
      return false;
    }

    await _notifyLowLight(force: forceWarning);
    return true;
  }

  /// Turns torch on only when Auto Flash is enabled and it is not already on.
  Future<bool> _tryEnableAutoFlashForDarkCapture(
    CameraController controller,
  ) async {
    if (!_autoFlashEnabled) return false;
    if (controller.value.flashMode == FlashMode.torch) return false;
    try {
      await controller.setFlashMode(FlashMode.torch);
      if (mounted) setState(() {});
      await _speakFeedback(
        AppStrings.get('too_dark_enabling_flash'),
        interrupt: true,
        allowDuringDecisionFlow: true,
      );
      await Future<void>.delayed(const Duration(milliseconds: 280));
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> _initializeTts() async {
    try {
      await TtsService.instance.initialize();
      _ttsEnabled = TtsService.instance.isEnabled;
      _isTtsReady = TtsService.instance.isReady;
    } catch (e) {
      _isTtsReady = false;
      appLog('Camera TTS init failed: $e');
    }
  }

  Future<void> _initializeVoice() async {
    final voiceEnabled = await DatabaseHelper.instance
        .getVoiceCommandsEnabled();
    _ttsEnabled = await DatabaseHelper.instance.getTtsEnabled();
    _voiceCommandsEnabled = voiceEnabled;
    await _refreshMicrophonePermissionState();
    _isVoiceReady = false;
    if (!voiceEnabled) {
      await _voice.stop();
    }
    if (mounted) {
      setState(() {});
    }
  }

  Future<void> _refreshMicrophonePermissionState() async {
    final status = await Permission.microphone.status;
    final deniedNow =
        status == PermissionStatus.denied ||
        status == PermissionStatus.permanentlyDenied ||
        status == PermissionStatus.restricted;
    final blockedNow =
        status == PermissionStatus.permanentlyDenied ||
        status == PermissionStatus.restricted;
    if (!mounted) {
      _hasMicrophonePermission = status.isGranted;
      _isMicrophonePermissionBlocked = blockedNow;
      _isMicrophonePermissionDeniedThisSession = deniedNow;
      return;
    }

    setState(() {
      _hasMicrophonePermission = status.isGranted;
      _isMicrophonePermissionBlocked = blockedNow;
      _isMicrophonePermissionDeniedThisSession = deniedNow;
    });
  }

  String _permissionStateLabel(PermissionStatus status) {
    if (status.isGranted) return 'granted';
    if (status.isPermanentlyDenied || status.isRestricted)
      return 'permanently_denied';
    if (status.isDenied) return 'denied';
    if (status.isLimited) return 'limited';
    if (status.isProvisional) return 'provisional';
    return 'unknown';
  }

  Future<void> _logPermissionStateTransition(
    String permissionName,
    PermissionStatus status,
  ) async {
    await DatabaseHelper.instance.logPermissionStateTransition(
      permissionName,
      _permissionStateLabel(status),
    );
  }

  Future<void> _startPushToTalk() async {
    if (!_voiceCommandsEnabled) return;
    _heardSpeechThisPress = false;
    await TtsService.instance.stop();
    if (!_hasMicrophonePermission) {
      final requested = await Permission.microphone.request();
      await _handleMicrophonePermissionStatusChanged(requested);
      if (!requested.isGranted) {
        await _speakFeedback(
          requested.isPermanentlyDenied || requested.isRestricted
              ? AppStrings.get('mic_permission_blocked')
              : AppStrings.get('mic_required_hold_to_speak'),
          interrupt: true,
          allowDuringDecisionFlow: true,
        );
        return;
      }
    }
    if (_isMicrophonePermissionDeniedThisSession) {
      await _speakFeedback(
        AppStrings.get('mic_unavailable_touch'),
        interrupt: true,
        allowDuringDecisionFlow: true,
      );
      return;
    }

    final started = await VoiceInteractionHelper.runPushToTalkSession(
      voiceCommandsEnabled: _voiceCommandsEnabled,
      isPushToTalkActive: () => _isPushToTalkActive,
      setPushToTalkActive: (active) {
        if (mounted) {
          setState(() => _isPushToTalkActive = active);
        }
      },
      voice: _voice,
      stopTts: TtsService.instance.stop,
      ensureVoiceReady: () async {
        if (_isVoiceReady) return true;
        final ok = await _voice.initialize(
          onPermissionExplain: _handleMicrophonePermissionExplain,
          onPermissionRationale: _handleMicrophonePermissionRationale,
          onPermissionStatusChanged: _handleMicrophonePermissionStatusChanged,
        );
        if (mounted) {
          setState(() => _isVoiceReady = ok);
        }
        return ok;
      },
      listenOnce: _startCameraVoiceCommand,
      isMounted: () => mounted,
    );
    if (!mounted) return;
    await _stopPushToTalk();
    if (!started) {
      await _speakFeedback(
        AppStrings.get('mic_start_failed'),
        interrupt: true,
        allowDuringDecisionFlow: true,
      );
    }
  }

  Future<void> _handleMicrophonePermissionStatusChanged(
    PermissionStatus status,
  ) async {
    await _logPermissionStateTransition('microphone', status);
    final deniedNow =
        status == PermissionStatus.denied ||
        status == PermissionStatus.permanentlyDenied ||
        status == PermissionStatus.restricted;
    final blockedNow =
        status == PermissionStatus.permanentlyDenied ||
        status == PermissionStatus.restricted;

    if (mounted) {
      setState(() {
        if (status.isGranted) {
          _hasMicrophonePermission = true;
          _isMicrophonePermissionBlocked = false;
          _isMicrophonePermissionDeniedThisSession = false;
        } else if (deniedNow) {
          _hasMicrophonePermission = false;
          _isMicrophonePermissionBlocked = blockedNow;
          _isMicrophonePermissionDeniedThisSession = true;
        }
      });
    }

    if (status.isGranted) {
      await TtsService.instance.stop();
    }
  }

  Future<bool> _handleMicrophonePermissionRationale(
    PermissionStatus status,
  ) async {
    await _speakFeedback(
      AppStrings.get('mic_needed_when_prompted'),
      interrupt: true,
    );
    // Let the system permission prompt handle it - no in-app dialog needed.
    return true;
  }

  Future<void> _handleMicrophonePermissionExplain(
    PermissionStatus status,
  ) async {
    final isBlocked =
        status == PermissionStatus.permanentlyDenied ||
        status == PermissionStatus.restricted;

    await _logPermissionStateTransition('microphone', status);

    if (isBlocked) {
      await _speakFeedback(
        AppStrings.get('mic_permanently_denied_settings'),
        interrupt: true,
      );
      if (mounted) {
        setState(() {
          _isMicrophonePermissionBlocked = true;
          _isMicrophonePermissionDeniedThisSession = true;
        });
      }
      return;
    }

    await _speakFeedback(AppStrings.get('mic_needed_allow'), interrupt: true);
    if (mounted) {
      setState(() {
        _isMicrophonePermissionBlocked = false;
        _isMicrophonePermissionDeniedThisSession = true;
      });
    }
  }

  Future<void> _handleDisabledHoldToSpeakTap() async {
    if (!_voiceCommandsEnabled) {
      await _speakFeedback(
        AppStrings.get('voice_commands_off_open_settings'),
        interrupt: true,
      );
      return;
    }

    final status = await Permission.microphone.status;
    final blocked = status.isPermanentlyDenied || status.isRestricted;
    if (blocked) {
      await _speakFeedback(
        AppStrings.get('mic_permission_blocked'),
        interrupt: true,
      );
      await _openSystemAppSettings();
      return;
    }

    final requested = await Permission.microphone.request();
    await _handleMicrophonePermissionStatusChanged(requested);
    if (requested.isGranted) {
      await _speakFeedback(
        AppStrings.get('mic_granted_hold_ready'),
        interrupt: true,
      );
      return;
    }

    await _speakFeedback(
      AppStrings.get('mic_required_hold_bottom'),
      interrupt: true,
    );
  }

  Future<void> _stopPushToTalk({bool withDelay = false}) async {
    if (_isStoppingPushToTalk) return;
    _isStoppingPushToTalk = true;
    try {
      final wasActive = _isPushToTalkActive;
      await VoiceInteractionHelper.endPushToTalkSession(
        wasActive: wasActive,
        setPushToTalkActive: (active) {
          if (mounted) {
            setState(() => _isPushToTalkActive = active);
          }
        },
        stopVoice: _voice.stop,
        voice: _voice,
        heardSpeechThisPress: _heardSpeechThisPress,
        speakNoSpeech: () => _speakFeedback(
          AppStrings.get('no_speech_detected'),
          allowDuringDecisionFlow: true,
        ),
        onResetHeardSpeech: () => _heardSpeechThisPress = false,
      );
      if (wasActive) {
        HapticFeedback.mediumImpact();
      }
    } finally {
      _isStoppingPushToTalk = false;
    }
  }

  Future<void> _speakFeedback(
    String message, {
    bool allowDuringDecisionFlow = false,
    bool interrupt = false,
    bool isCritical = false,
    bool paced = true,
  }) async {
    final text = compactTtsMessage(message);
    if (text.isEmpty) return;
    if (!_isCameraLive) return;
    final effectiveInterrupt =
        interrupt || TtsOpeningGuard.consumeUserInteractionInterrupt();
    if (TtsOpeningGuard.shouldSuppress(
      text: text,
      interrupt: effectiveInterrupt,
    )) {
      return;
    }
    _lastSpokenForLog = text;
    if (_isPostDetectionFlowActive && !allowDuringDecisionFlow) return;

    if (!isScreenReaderEnabled() && (!_isTtsReady || !_ttsEnabled)) {
      return;
    }

    final now = DateTime.now();
    // Identical lines are always deduped (probe used to pass interrupt:true).
    if (_lastSpokenMessage == text &&
        _lastSpokenAt != null &&
        now.difference(_lastSpokenAt!) < _ttsDuplicateCooldown) {
      return;
    }

    if (!effectiveInterrupt &&
        _lastSpokenAt != null &&
        now.difference(_lastSpokenAt!) < _ttsMinGap) {
      return;
    }

    final requestId = ++_speakRequestId;
    try {
      if (effectiveInterrupt) {
        TtsOpeningGuard.clear();
      }
      if (!mounted || !_isCameraLive || requestId != _speakRequestId) return;
      if (_isPostDetectionFlowActive && !allowDuringDecisionFlow) return;
      TtsOpeningGuard.beginIfOpening(text);
      await speakAccessible(
        text,
        context: context,
        interrupt: effectiveInterrupt,
        paced: paced,
      );
      if (!mounted || !_isCameraLive || requestId != _speakRequestId) return;
      _lastSpokenMessage = text;
      _lastSpokenAt = DateTime.now();
    } catch (e) {
      TtsOpeningGuard.clear();
      appLog('Camera TTS speak failed: $e');
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_isLeavingScreen) return;
    if (state == AppLifecycleState.resumed) {
      unawaited(_refreshMicrophonePermissionState());
      // Always restore preview after screenshot / app switch.
      // (Screenshots briefly make the app inactive and used to leave a black
      // loading screen if re-init raced with dispose.)
      if (!_isInitializing) {
        unawaited(_restoreCameraAfterResume());
      }
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      // Do NOT dispose on `inactive` — Android screenshots use inactive and
      // that was blanking the camera preview.
      _stopDetectionLoop();
      _stopBillProbe();
      unawaited(_disposeController());
    }
  }

  Future<void> _restoreCameraAfterResume() async {
    if (!mounted || _isLeavingScreen) return;
    // Wait for any in-flight dispose from pause to finish.
    final pendingDispose = _disposeControllerFuture;
    if (pendingDispose != null) {
      try {
        await pendingDispose;
      } catch (_) {}
    }
    if (!mounted || _isLeavingScreen || _isInitializing) return;
    if (!_isCameraControllerReady(_controller)) {
      await _initializeCamera();
    }
  }

  Future<void> _initializeConnectivityListener() async {
    // Detection is on-device. Do not probe DNS or announce online/offline here.
    _connectivitySubscription = _connectivity.onConnectivityChanged.listen((
      results,
    ) {
      unawaited(_applyConnectivityState(results, showMessage: false));
    });
  }

  Future<void> _applyConnectivityState(
    List<ConnectivityResult> results, {
    required bool showMessage,
  }) async {
    // Scanning is on-device. Ignore network flaps so camera never announces
    // offline / "live detection" and never waits on DNS.
    if (results.isEmpty && showMessage) return;
  }

  Future<void> _pinFocusToCurrencyZone(CameraController? controller) async {
    if (controller == null || !controller.value.isInitialized) return;
    // Bias AF/AE to the middle of the frame — where users hold bills/coins —
    // so continuous AF is less likely to latch onto a distant wall/background.
    try {
      await controller.setFocusPoint(const Offset(0.5, 0.5));
    } catch (_) {}
    try {
      await controller.setExposurePoint(const Offset(0.5, 0.5));
    } catch (_) {}
  }

  /// Prepares focus for currency: quick center-weighted AF for shutter.
  ///
  /// Keep this short — blind users cannot wait on a long silent focus hunt.
  Future<void> _refocusOnBanknote(
    CameraController? controller, {
    bool lockForCapture = false,
  }) async {
    if (controller == null || !controller.value.isInitialized) return;

    try {
      await controller.setFocusMode(FocusMode.auto);
    } catch (_) {}

    await _pinFocusToCurrencyZone(controller);

    // Short settle only — preview already keeps center AF warm.
    await Future<void>.delayed(
      Duration(milliseconds: lockForCapture ? 180 : 80),
    );

    if (!lockForCapture || !controller.value.isInitialized) return;

    try {
      await controller.setFocusMode(FocusMode.locked);
    } catch (_) {}
  }

  Future<void> _unlockFocusAfterCapture(CameraController? controller) async {
    if (controller == null || !controller.value.isInitialized) return;
    try {
      await controller.setFocusMode(FocusMode.auto);
    } catch (_) {}
    try {
      await controller.setExposureMode(ExposureMode.auto);
    } catch (_) {}
    await _applyTestExposureOffset();
    await _pinFocusToCurrencyZone(controller);
  }

  /// Stops current/queued camera speech so a newer action can announce instead.
  Future<void> _cancelSpeech() async {
    _speakRequestId += 1;
    await cancelAccessibleSpeech();
  }

  /// UI-first confirmations: cancel any prior prompt, then announce.
  void _speakActionConfirmation(
    String message, {
    bool allowDuringDecisionFlow = false,
  }) {
    unawaited(
      _speakFeedback(
        message,
        allowDuringDecisionFlow: allowDuringDecisionFlow,
        interrupt: true,
        paced: false,
      ),
    );
  }

  Future<void> _notifyTooCloseFocus({bool force = false}) async {
    if (!mounted) return;

    final now = DateTime.now();
    if (!force &&
        _lastUnsteadyWarningAt != null &&
        now.difference(_lastUnsteadyWarningAt!) < _unsteadyWarningDebounce) {
      return;
    }
    _lastUnsteadyWarningAt = now;

    final warningText = AppStrings.get('too_close_focus_warning');
    showSightedSnackBar(
      context,
      warningText,
      backgroundColor: const Color(0xFFB45309),
      duration: const Duration(seconds: 3),
    );

    await _speakFeedback(
      warningText,
      allowDuringDecisionFlow: true,
      interrupt: true,
      paced: false,
    );
  }

  Future<void> _initializeCamera() async {
    if (_isLeavingScreen || !mounted) return;
    if (_isCameraControllerReady(_controller) &&
        (_controller!.value.isStreamingImages || _isBufferStreamActive)) {
      _applyScanMode();
      return;
    }
    if (_isInitializing) return;
    _isInitializing = true;

    try {
      if (!_isCameraControllerReady(_controller)) {
        await _disposeController();
      }
      if (mounted) {
        setState(() {
          _error = null;
          _accessSetupMessage = null;
          _showAccessSetupPanel = false;
          _isCameraPermissionPermanentlyDenied = false;
        });
      }

      final granted = await _ensureCameraPermission();
      if (!granted) return;
      if (!mounted || _isLeavingScreen) return;

      final cameras = await availableCameras();
      if (!mounted || _isLeavingScreen) return;
      if (cameras.isEmpty) {
        throw CameraException('NoCamera', AppStrings.get('no_camera_device'));
      }

      final backIndex = cameras.indexWhere(
        (camera) => camera.lensDirection == CameraLensDirection.back,
      );
      final selectedIndex = backIndex >= 0 ? backIndex : 0;

      // Prefer high so letterbox→640 keeps more detail (Roboflow-style).
      // Fall back if the device rejects high / 30 fps.
      final presets = [
        ResolutionPreset.high,
        ResolutionPreset.medium,
        ResolutionPreset.low,
      ];
      final fpsCandidates = [30, null];

      CameraController? controller;
      CameraException? lastException;

      for (final preset in presets) {
        for (final fps in fpsCandidates) {
          final candidate = CameraController(
            cameras[selectedIndex],
            preset,
            enableAudio: false,
            fps: fps,
          );

          try {
            await candidate.initialize();
            controller = candidate;
            break;
          } on CameraException catch (e) {
            lastException = e;
            await candidate.dispose();
          } catch (_) {
            await candidate.dispose();
          }
        }

        if (controller != null) {
          break;
        }
      }

      if (controller == null) {
        throw lastException ??
            CameraException(
              'CameraInitFailed',
              AppStrings.get('camera_init_failed'),
            );
      }

      if (!mounted) {
        await controller.dispose();
        return;
      }

      _autoFlashEnabled = await DatabaseHelper.instance.getAutoFlashEnabled();
      try {
        await controller.setFlashMode(
          _autoFlashEnabled ? FlashMode.torch : FlashMode.off,
        );
      } catch (_) {}

      try {
        await controller.setFocusMode(FocusMode.auto);
      } catch (_) {}

      try {
        await controller.setExposureMode(ExposureMode.auto);
      } catch (_) {}
      _exposureRangeKnown = false;
      await _applyTestExposureOffset(controller);
      await _pinFocusToCurrencyZone(controller);

      if (!mounted || _isLeavingScreen) {
        await controller.dispose();
        return;
      }

      setState(() {
        _controller = controller;
      });
      // Keep the preview stream running so tap-to-scan does not rebuild Camera2.
      await _startImageBufferStream();
      _setInferenceUiState(_InferenceUiState.scanning);
      _applyScanMode();
    } on CameraException catch (e) {
      if (!mounted) return;
      final message = e.description ?? e.code;
      setState(() {
        _error = message;
      });
      _speakFeedback(
        AppStrings.get('camera_error'),
        interrupt: true,
        paced: false,
      );
    } catch (e) {
      if (!mounted) return;
      final message = e.toString();
      setState(() {
        _error = message;
      });
      _speakFeedback(
        AppStrings.get('camera_error'),
        interrupt: true,
        paced: false,
      );
    } finally {
      _isInitializing = false;
    }
  }

  Future<bool> _ensureCameraPermission() async {
    var status = await Permission.camera.status;
    await _logPermissionStateTransition('camera', status);

    if (status.isGranted) {
      if (mounted) {
        setState(() {
          _isCameraPermissionDeniedThisSession = false;
          _showAccessSetupPanel = false;
          _accessSetupMessage = null;
          _isCameraPermissionPermanentlyDenied = false;
        });
      }
      return true;
    }

    // Already permanently blocked - show access panel, no re-prompt needed.
    if (status.isPermanentlyDenied || status.isRestricted) {
      if (mounted) {
        setState(() {
          _error = AppStrings.get('camera_access_blocked');
          _accessSetupMessage = AppStrings.get('camera_access_blocked');
          _showAccessSetupPanel = true;
          _isCameraPermissionPermanentlyDenied = true;
          _isCameraPermissionDeniedThisSession = true;
        });
      }
      await _speakFeedback(
        AppStrings.get('camera_access_blocked'),
        interrupt: true,
        paced: false,
      );
      return false;
    }

    // Previously denied this session - show panel, don't re-prompt.
    if (_isCameraPermissionDeniedThisSession) {
      if (mounted) {
        setState(() {
          _error = AppStrings.get('camera_perm_denied');
          _accessSetupMessage = AppStrings.get('camera_access_needed_retry');
          _showAccessSetupPanel = true;
          _isCameraPermissionPermanentlyDenied = false;
        });
      }
      await _speakFeedback(
        AppStrings.get('camera_perm_denied_retry_tts'),
        interrupt: true,
        paced: false,
      );
      return false;
    }

    // Not yet requested - go straight to system permission prompt.
    status = await Permission.camera.request();
    await _logPermissionStateTransition('camera', status);

    if (status.isGranted) {
      if (mounted) {
        setState(() {
          _isCameraPermissionDeniedThisSession = false;
          _showAccessSetupPanel = false;
          _accessSetupMessage = null;
          _isCameraPermissionPermanentlyDenied = false;
        });
      }
      return true;
    }

    final deniedIsBlocked = status.isPermanentlyDenied || status.isRestricted;
    _isCameraPermissionDeniedThisSession = true;

    if (!mounted) return false;
    setState(() {
      _error = deniedIsBlocked
          ? AppStrings.get('camera_access_blocked')
          : AppStrings.get('camera_perm_denied');
      _accessSetupMessage = deniedIsBlocked
          ? AppStrings.get('camera_access_blocked')
          : AppStrings.get('camera_access_needed_retry');
      _showAccessSetupPanel = true;
      _isCameraPermissionPermanentlyDenied = deniedIsBlocked;
    });

    await _speakFeedback(
      deniedIsBlocked
          ? AppStrings.get('camera_access_blocked')
          : AppStrings.get('camera_perm_denied_retry_tts'),
      interrupt: true,
      paced: false,
    );

    return false;
  }

  Future<void> _disposeController() async {
    if (_disposeControllerFuture != null) {
      return _disposeControllerFuture!;
    }

    final future = _disposeControllerInternal();
    _disposeControllerFuture = future;
    try {
      await future;
    } finally {
      _disposeControllerFuture = null;
    }
  }

  /// True only when [controller] can safely back a [CameraPreview].
  /// Accessing [CameraController.value] after dispose throws, so this must not
  /// assume the controller is still alive.
  bool _isCameraControllerReady(CameraController? controller) {
    if (controller == null) return false;
    try {
      return controller.value.isInitialized;
    } catch (_) {
      return false;
    }
  }

  Future<void> _disposeControllerInternal() async {
    _stopDetectionLoop();
    await _stopImageBufferStream();
    final controller = _controller;
    if (controller == null) return;

    // Always kill torch before dispose — otherwise it can stay on under
    // another route when the camera layer is only paused/covered.
    try {
      if (controller.value.isInitialized &&
          controller.value.flashMode == FlashMode.torch) {
        await controller.setFlashMode(FlashMode.off);
      }
    } catch (_) {}

    // Drop the reference and rebuild first so CameraPreview is unmounted
    // before buildPreview() can run on a disposed controller.
    _controller = null;
    if (mounted) {
      setState(() {});
      await WidgetsBinding.instance.endOfFrame;
    }

    try {
      await controller.dispose();
    } catch (_) {}
  }

  void _syncDetectionLoopState() {
    final controller = _controller;
    final shouldRun =
        !_manualCaptureMode &&
        _inferenceService.isConfigured &&
        !_shouldPauseLiveWork &&
        _isCameraControllerReady(controller);

    if (shouldRun) {
      _startDetectionLoop();
    } else {
      _stopDetectionLoop();
    }
  }

  void _startDetectionLoop() {
    if (_detectionLoopTimer != null) return;

    _detectionLoopTimer = Timer.periodic(_detectionInterval, (_) {
      unawaited(_runDetectionCycle());
    });
  }

  void _stopDetectionLoop() {
    _detectionLoopTimer?.cancel();
    _detectionLoopTimer = null;
  }

  // ── Bill-in-frame probe ─────────────────────────────────────────────────────

  void _startBillProbe() {
    if (!_manualCaptureMode) return;
    // Accuracy-test: continuous YOLO probe fights the preview and makes tap
    // scans hard to read. Boxes update from the tap/auto result instead.
    if (kCameraAccuracyTestMode) {
      _stopBillProbe();
      return;
    }
    _billProbeTimer?.cancel();
    _billProbeTimer = Timer.periodic(_billProbeInterval, (_) {
      unawaited(_runBillProbe());
    });
  }

  void _stopBillProbe() {
    _billProbeTimer?.cancel();
    _billProbeTimer = null;
    // Next live session can announce again even if the count matches last time.
    _lastBillProbeAnnouncedAt = null;
    _lastBillProbeAnnouncedCount = null;
  }

  Future<void> _runBillProbe() async {
    // Skip when the camera is busy or conditions aren't suitable.
    if (!_isCameraLive ||
        _isBillProbeInProgress ||
        _isInferenceInProgress ||
        _isProcessing ||
        _isManualScanInProgress ||
        _shouldPauseLiveWork) {
      return;
    }

    final controller = _controller;
    if (controller == null ||
        !controller.value.isInitialized ||
        controller.value.isTakingPicture) {
      return;
    }

    if (!_inferenceService.isConfigured) return;

    // Don't probe while the device is being held unsteadily.
    if (_isMotionUnsteady) return;

    // Grab the best recent buffered frame (no extra photo taken).
    final now = DateTime.now();
    final bufferedFrame = _selectBestBufferedFrame(
      start: now.subtract(_stabilitySamplingWindow),
      end: now,
    );
    if (bufferedFrame == null) return;
    if (_frameLooksCovered(bufferedFrame)) return;

    final session = _guidanceSession;
    _isBillProbeInProgress = true;
    try {
      if (!_isCameraLive || session != _guidanceSession) return;

      final result = await _inferenceService.sendRgba(
        bufferedFrame.rgba,
        width: bufferedFrame.width,
        height: bufferedFrame.height,
      );

      if (!_isCameraLive || session != _guidanceSession) return;
      if (_isPostDetectionFlowActive ||
          _isOverlayVisible ||
          _isProcessing ||
          _isManualScanInProgress) {
        return;
      }

      // Accuracy-test overlay: keep latest boxes even when save filters reject.
      if (kCameraAccuracyTestMode) {
        final nextBoxes = result.boxes;
        if (mounted &&
            !CurrencyDetectionFilters.boxesEqual(
              nextBoxes,
              _probeDetectionBoxes,
            )) {
          setState(() => _probeDetectionBoxes = nextBoxes);
        }
      }

      if (!result.success) return;
      if (result.denominations.isEmpty) return;

      final confidence = result.confidence;

      // Presence only — raw multi-box counts hallucinate; don't announce "N bills".
      final lastAnnounced = _lastBillProbeAnnouncedAt;
      if (lastAnnounced != null &&
          DateTime.now().difference(lastAnnounced) <
              _billProbeAnnounceCooldown) {
        return;
      }

      // Suppress bill-in-view TTS while voice command is active — it interferes
      // with the microphone and screen reader.
      if (_isPushToTalkActive) return;
      if (!_isCameraLive || session != _guidanceSession) return;
      if (confidence >= _billProbeLowConfidence) {
        _lastBillProbeAnnouncedAt = DateTime.now();
        _lastBillProbeAnnouncedCount = null;
        if (confidence >= _billProbeHighConfidence) {
          HapticFeedback.mediumImpact();
        } else {
          HapticFeedback.lightImpact();
        }
        await _speakFeedback(
          AppStrings.get('money_detected_scan'),
          interrupt: false,
          paced: false,
        );
      }
    } catch (_) {
      // Probe failures are silent — never interrupt the user flow.
    } finally {
      _isBillProbeInProgress = false;
    }
  }

  Future<void> _runDetectionCycle() async {
    if (_isInferenceInProgress ||
        _isProcessing ||
        _shouldPauseLiveWork ||
        !mounted) {
      return;
    }

    // If no inference backend is ready, skip detection cycles.
    if (!_inferenceService.isConfigured) return;

    final controller = _controller;
    if (controller == null ||
        !controller.value.isInitialized ||
        controller.value.isTakingPicture) {
      return;
    }

    final now = DateTime.now();
    if (_lastPromptTriggeredAt != null &&
        now.difference(_lastPromptTriggeredAt!) < const Duration(seconds: 4)) {
      return;
    }

    // Auto-scan: skip shaky frames quietly. Spoken "hold still" loops when
    // the phone is lying on a bed and the accelerometer jitters.
    if (_isDeviceCurrentlyUnsteady()) {
      return;
    }

    // Ensure on-device model (or cloud fallback) is ready before sending images.
    if (!_inferenceService.isConfigured) {
      if (mounted) {
        setState(() {
          _isManualScanInProgress = false;
        });
      }
      return;
    }

    _isInferenceInProgress = true;
    try {
      final frame = await _freshPreviewFrame();
      if (frame == null) {
        return;
      }

      if (_frameLooksCovered(frame)) {
        // Auto-scan stays quiet if the phone is face-down or the lens is covered.
        return;
      }

      final inferSw = Stopwatch()..start();
      final result = await _inferenceService.sendRgba(
        frame.rgba,
        width: frame.width,
        height: frame.height,
      );
      inferSw.stop();

      if (!mounted) return;

      final detectedNotes = result.denominations;
      if (!result.success || detectedNotes.isEmpty) {
        _lastCandidateDenomination = null;
        _consecutiveCandidateHits = 0;
        // Auto-scan misses stay silent so a phone left on the bed does not talk.
        return;
      }

      if (detectedNotes.any(
        (value) => !CurrencyInferenceResult.isSupportedDenomination(value),
      )) {
        _lastCandidateDenomination = null;
        _consecutiveCandidateHits = 0;
        return;
      }

      if (result.confidence < _confidenceThreshold) {
        _lastCandidateDenomination = null;
        _consecutiveCandidateHits = 0;
        return;
      }

      final primaryCandidate = detectedNotes.first;

      if (_lastCandidateDenomination == primaryCandidate) {
        _consecutiveCandidateHits += 1;
      } else {
        _lastCandidateDenomination = primaryCandidate;
        _consecutiveCandidateHits = 1;
      }

      if (_consecutiveCandidateHits < 2) {
        return;
      }

      _lastCandidateDenomination = null;
      _consecutiveCandidateHits = 0;

      _logTestScan(
        trigger: 'auto',
        frame: frame,
        result: result,
        inferMs: inferSw.elapsedMilliseconds,
        outcome: _scanOutcome(result),
      );
      if (kCameraModelDevTools) {
        final report = result.modelReport;
        if (report != null && report.isNotEmpty) {
          setState(() {
            _modelAccuracyReport = report;
            if (kCameraAccuracyTestMode) {
              _probeDetectionBoxes = result.boxes;
            }
          });
        } else if (kCameraAccuracyTestMode && result.boxes.isNotEmpty) {
          setState(() => _probeDetectionBoxes = result.boxes);
        }
      }
      _setInferenceUiState(
        _InferenceUiState.detected,
        confidence: result.confidence,
        amount: primaryCandidate,
      );
      _lastPromptTriggeredAt = DateTime.now();
      await _showCapturedResultOverlay(
        detectedNotes,
        confidence: result.confidence,
      );
    } catch (_) {
      // Keep camera preview alive if one detection cycle fails.
    } finally {
      _isInferenceInProgress = false;
    }
  }

  Future<Uint8List> _preprocessCapturedImage(Uint8List rawBytes) async {
    if (rawBytes.isEmpty) return rawBytes;
    try {
      final codec = await ui.instantiateImageCodec(rawBytes, targetWidth: 640);
      final frame = await codec.getNextFrame();
      final byteData = await frame.image.toByteData(
        format: ui.ImageByteFormat.png,
      );
      frame.image.dispose();
      if (byteData == null) {
        return rawBytes;
      }
      return byteData.buffer.asUint8List();
    } catch (_) {
      return rawBytes;
    }
  }

  bool _looksLikeNonCurrency(String? message) {
    final normalized = (message ?? '').toLowerCase();
    if (normalized.isEmpty) return false;
    // Do NOT match "no currency object detected" — that is a weak/missed
    // detection and should ask the user to reposition, not say nothing found.
    return normalized.contains('non-currency') ||
        normalized.contains('not currency') ||
        normalized.contains('not a banknote') ||
        normalized.contains('not money');
  }

  bool _isInferenceTemporarilyUnavailable(String? message) {
    final normalized = (message ?? '').toLowerCase();
    if (normalized.isEmpty) return false;
    return normalized.contains('endpoint is not configured') ||
        normalized.contains('on-device model is not ready') ||
        normalized.contains('on-device model failed to load') ||
        normalized.contains('unable to reach inference server') ||
        normalized.contains('request timed out') ||
        normalized.contains('inference timed out') ||
        normalized.contains('detection already in progress') ||
        normalized.contains('inference request failed with status') ||
        normalized.contains('inference request failed') ||
        normalized.contains('on-device inference failed') ||
        normalized.contains('empty response') ||
        normalized.contains('response format is invalid');
  }

  Future<void> _handleInferenceUnavailable() async {
    _lastCandidateDenomination = null;
    _consecutiveCandidateHits = 0;
    // A prior coin scan can leave the detector lock stuck — clear it.
    TfliteCurrencyDetector.instance.forceUnlock();
    _setInferenceUiState(
      _InferenceUiState.lowConfidence,
      confidence: null,
      amount: null,
    );
    if (!mounted) return;
    _speakActionConfirmation(AppStrings.get('reposition_note'));
  }

  String _speechForCaptureGuidance(CaptureGuidance guidance) {
    switch (guidance) {
      case CaptureGuidance.none:
        return AppStrings.get('scan_guide_no_money');
      case CaptureGuidance.unclear:
      case CaptureGuidance.tooClose:
      case CaptureGuidance.tooFar:
      case CaptureGuidance.moveLeft:
      case CaptureGuidance.moveRight:
      case CaptureGuidance.moveUp:
      case CaptureGuidance.moveDown:
        return AppStrings.get('scan_guide_retry');
    }
  }

  Future<void> _announceCaptureGuidance(
    CaptureGuidance guidance, {
    bool showSnackBar = false,
    double? confidence,
  }) async {
    _lastCandidateDenomination = null;
    _consecutiveCandidateHits = 0;
    _setInferenceUiState(
      _InferenceUiState.lowConfidence,
      confidence: confidence,
      amount: null,
    );

    final now = DateTime.now();
    if (_lastLowConfidenceAt != null &&
        now.difference(_lastLowConfidenceAt!) < _lowConfidenceDebounce) {
      return;
    }
    _lastLowConfidenceAt = now;

    if (!mounted) return;
    final message = _speechForCaptureGuidance(guidance);
    if (showSnackBar) {
      showSightedSnackBar(
        context,
        message,
        duration: const Duration(seconds: 3),
      );
    }
    _speakActionConfirmation(message);
  }

  Future<void> _handleLowConfidence(
    double confidence, {
    CaptureGuidance guidance = CaptureGuidance.none,
  }) async {
    await _announceCaptureGuidance(guidance, confidence: confidence);
  }

  Future<void> _handleUnstableDetection({
    CaptureGuidance guidance = CaptureGuidance.none,
  }) async {
    await _announceCaptureGuidance(guidance);
  }

  Future<void> _handleNonCurrencyDetection({
    CaptureGuidance guidance = CaptureGuidance.none,
  }) async {
    await _announceCaptureGuidance(guidance, showSnackBar: true);
  }

  Future<void> _handleBackPressed() async {
    await _pauseCameraHardware(reason: 'back');
    if (!mounted) return;
    final navigator = Navigator.of(context);
    await leaveThenAnnounce(
      message: AppStrings.get(
        'going_back_to',
        params: {'parent': AppStrings.get('dest_home')},
      ),
      beforeLeave: () {
        TtsOpeningGuard.markSkipNextHomeWelcome();
        TtsOpeningGuard.markNavigationSpoken();
      },
      leave: () => navigator.popUntil((route) => route.isFirst),
    );
  }

  Future<void> _handleFlashToggle() async {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;
    try {
      final current = controller.value.flashMode;
      final next = current == FlashMode.off ? FlashMode.torch : FlashMode.off;
      await controller.setFlashMode(next);
      // Persist so the next scan / dismiss does not restore the old setting.
      _autoFlashEnabled = next == FlashMode.torch;
      await DatabaseHelper.instance.setAutoFlashEnabled(_autoFlashEnabled);
      if (mounted) setState(() {});
      _speakActionConfirmation(
        next == FlashMode.off
            ? AppStrings.get('flash_off_tts')
            : AppStrings.get('flash_on_tts'),
      );
    } catch (_) {}
  }

  Future<void> _notifyCameraNotReadyForScan() async {
    if (!mounted) return;

    final message = AppStrings.get('camera_not_ready');
    showSightedSnackBar(
      context,
      message,
      backgroundColor: const Color(0xFFB91C1C),
    );
    _speakActionConfirmation(message);
  }

  Future<Uint8List?> _captureStillImageBytes({
    bool restartStream = true,
  }) async {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) {
      appLog('Capture: controller not ready');
      return null;
    }

    var shouldRestartBufferStream = false;
    if (controller.value.isStreamingImages) {
      shouldRestartBufferStream = true;
      await _stopImageBufferStream();
    }

    // Wait briefly if a previous capture is still finishing.
    for (var i = 0; i < 10 && controller.value.isTakingPicture; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    if (controller.value.isTakingPicture) {
      appLog('Capture: still busy taking picture');
      return null;
    }

    try {
      // Flash + autofocus can take >2s on mid-range phones.
      final capture = await controller.takePicture().timeout(
        const Duration(seconds: 6),
      );
      final bytes = await capture.readAsBytes();
      if (bytes.isEmpty) {
        appLog('Capture: empty image bytes');
        return null;
      }
      await HapticFeedback.lightImpact();
      appLog('Capture: ok bytes=${bytes.length}');
      return bytes;
    } catch (e) {
      appLog('Capture: takePicture failed: $e');
      return null;
    } finally {
      if (restartStream &&
          shouldRestartBufferStream &&
          mounted &&
          !_isPostDetectionFlowActive) {
        await _startImageBufferStream();
      }
    }
  }

  Future<void> _capturePhotoAndDetect() async {
    if (!mounted) return;
    // Overlay is the only hard block — stuck locks from a cancelled scan
    // must not permanently disable the scanner.
    if (_isOverlayVisible || _isPostDetectionFlowActive) {
      // If flags say "busy" but there is no overlay, recover and continue.
      if (!_isOverlayVisible) {
        appLog('Capture: clearing stuck post-detection gates');
        _resetScanSessionGates(updateUi: true);
      } else {
        return;
      }
    }

    // New tap always wins: stop TTS and invalidate any in-flight scan.
    // Helps visually impaired users re-align action with a fresh scan cue.
    await _cancelSpeech();
    if (_isProcessing || _isManualScanInProgress) {
      appLog('Capture: interrupting in-flight scan for new tap');
      _resetScanSessionGates(updateUi: true);
    }
    final sessionId = ++_captureSessionId;
    _guidanceSession += 1;
    _stopBillProbe();
    TfliteCurrencyDetector.instance.forceUnlock();
    _isProcessing = true;
    if (mounted && _filterPreviewBytes != null) {
      setState(_clearFrozenPreview);
    }
    // Safety timeout: clear lock even if native camera crash bypasses Dart finally.
    // Several models in one scan need longer than a single invoke.
    final modelCount = TfliteCurrencyDetector.instance.enabledModels.length;
    Future.delayed(Duration(seconds: modelCount > 1 ? 20 : 8), () {
      if (!mounted || sessionId != _captureSessionId) return;
      if (_isProcessing || _isManualScanInProgress) {
        appLog('Capture: safety unlock after timeout');
        _resetScanSessionGates(updateUi: true);
      }
    });

    try {
      var controller = _controller;
      // Recover if a prior takePicture left the camera permanently busy.
      if (controller != null &&
          controller.value.isInitialized &&
          controller.value.isTakingPicture) {
        appLog('Capture: camera stuck taking picture — reinitializing');
        await _initializeCamera();
        if (sessionId != _captureSessionId) return;
        controller = _controller;
      }
      if (controller == null || !controller.value.isInitialized) {
        await _notifyCameraNotReadyForScan();
        return;
      }
      if (sessionId != _captureSessionId) return;

      setState(() {
        _isManualScanInProgress = true;
      });
      _setInferenceUiState(_InferenceUiState.scanning);

      // Do not lock AF or call takePicture — both rebuild Camera2 and freeze
      // the preview after the scan.

      final captureSw = kDebugMode ? (Stopwatch()..start()) : null;

      DownsampledRgbFrame? scanFrame = await _freshPreviewFrame();
      if (scanFrame == null) {
        final now = DateTime.now();
        scanFrame = _selectBestBufferedFrame(
          start: now.subtract(_stabilitySamplingWindow),
          end: now,
        );
      }

      if (scanFrame == null) {
        if (sessionId != _captureSessionId) return;
        if (mounted) {
          setState(() {
            _isManualScanInProgress = false;
          });
        }
        final message = AppStrings.get('capture_failed');
        await _speakFeedback(message, interrupt: true, paced: false);
        if (mounted) {
          showSightedSnackBar(
            context,
            message,
            backgroundColor: const Color(0xFFB91C1C),
          );
        }
        return;
      }

      if (sessionId != _captureSessionId) return;

      final lightKind = _frameLightKind(scanFrame);
      if (lightKind == FrameLightKind.covered) {
        await _notifyCameraCovered();
        if (mounted && sessionId == _captureSessionId) {
          setState(() {
            _isManualScanInProgress = false;
          });
        }
        return;
      }
      if (lightKind == FrameLightKind.tooDark) {
        // Prefer flash / brighter light — do not mislabel dark as "too close".
        final controller = _controller;
        if (_autoFlashEnabled &&
            controller != null &&
            _isCameraControllerReady(controller) &&
            controller.value.flashMode != FlashMode.torch) {
          await _tryEnableAutoFlashForDarkCapture(controller);
        } else {
          await _notifyLowLight(force: true);
        }
        if (mounted && sessionId == _captureSessionId) {
          setState(() {
            _isManualScanInProgress = false;
          });
        }
        return;
      }

      // Focus check only when there is enough light for edges to mean something.
      if (scanFrame.sharpnessScore < _minCaptureSharpness) {
        final moving = _isDeviceCurrentlyUnsteady();
        if (moving && scanFrame.sharpnessScore >= _minCaptureSharpness * 0.55) {
          await _notifyUnsteady(force: true);
        } else {
          await _notifyTooCloseFocus(force: true);
        }
        if (mounted && sessionId == _captureSessionId) {
          setState(() {
            _isManualScanInProgress = false;
          });
        }
        return;
      }

      _isInferenceInProgress = true;
      try {
        if (kDebugMode) {
          captureSw?.stop();
          appLog(
            'Camera capture+prep ms=${captureSw?.elapsedMilliseconds} '
            'rgba=${scanFrame.width}x${scanFrame.height} '
            'onDevice=${_inferenceService.isOnDeviceReady}',
          );
        }
        final inferTimeout = Duration(seconds: modelCount > 1 ? 14 : 6);
        final inferSw = Stopwatch()..start();
        final result = await _inferenceService
            .sendRgba(
              scanFrame.rgba,
              width: scanFrame.width,
              height: scanFrame.height,
            )
            .timeout(
              inferTimeout,
              onTimeout: () => const CurrencyInferenceResult.failure(
                'On-device inference timed out.',
              ),
            );
        inferSw.stop();
        if (kCameraModelDevTools) {
          debugPrint(
            '[SCAN] ${inferSw.elapsedMilliseconds}ms '
            'models=${TfliteCurrencyDetector.instance.enabledModels.map((m) => m.label).join('+')} '
            'filtersOff=${TfliteCurrencyDetector.instance.bypassFilters} '
            'success=${result.success} notes=${result.denominations} '
            'msg="${result.message ?? ''}"\n'
            '${result.modelReport ?? '(no model report)'}',
          );
        }
        _logTestScan(
          trigger: 'tap',
          frame: scanFrame,
          result: result,
          inferMs: inferSw.elapsedMilliseconds,
          outcome: sessionId != _captureSessionId
              ? 'interrupted by new tap'
              : _scanOutcome(result),
        );
        if (!mounted || sessionId != _captureSessionId) return;
        if (kCameraModelDevTools) {
          final report = result.modelReport;
          if (report != null && report.isNotEmpty) {
            setState(() {
              _modelAccuracyReport = report;
              if (kCameraAccuracyTestMode) {
                _probeDetectionBoxes = result.boxes;
              }
            });
          } else if (kCameraAccuracyTestMode && result.boxes.isNotEmpty) {
            setState(() => _probeDetectionBoxes = result.boxes);
          }
        }

        final detectedNotes = result.denominations;
        if (!result.success || detectedNotes.isEmpty) {
          if (_isInferenceTemporarilyUnavailable(result.message)) {
            await _handleInferenceUnavailable();
            return;
          }
          if (_looksLikeNonCurrency(result.message)) {
            await _handleNonCurrencyDetection(guidance: result.guidance);
          } else {
            await _handleUnstableDetection(guidance: result.guidance);
          }
          return;
        }

        if (result.confidence < _confidenceThreshold) {
          await _handleLowConfidence(
            result.confidence,
            guidance: result.guidance,
          );
          return;
        }

        if (sessionId != _captureSessionId) return;

        _lastCandidateDenomination = null;
        _consecutiveCandidateHits = 0;
        _setInferenceUiState(
          _InferenceUiState.detected,
          confidence: result.confidence,
          amount: detectedNotes.first,
        );
        _lastPromptTriggeredAt = DateTime.now();
        await _showCapturedResultOverlay(
          detectedNotes,
          confidence: result.confidence,
          coinFlags: CoinScanLogic.flagsFor(
            denominations: detectedNotes,
            boxes: result.boxes,
          ),
        );
      } finally {
        if (sessionId == _captureSessionId) {
          _isInferenceInProgress = false;
        }
        if (mounted &&
            sessionId == _captureSessionId &&
            !_isPostDetectionFlowActive) {
          _applyScanMode();
        }
      }
      if (mounted && sessionId == _captureSessionId) {
        setState(() {
          _isManualScanInProgress = false;
        });
      }
    } catch (e) {
      appLog('Capture/detect error: $e');
    } finally {
      // Never clear a newer scan's locks.
      if (sessionId != _captureSessionId) return;
      _isProcessing = false;
      _isManualScanInProgress = false;
      if (mounted) setState(() {});
    }
  }

  String? _parseActionAlias(String heard) {
    if (RegExp(r'\b(save|deposit|add)\b').hasMatch(heard)) {
      return 'deposit';
    }
    if (RegExp(r'\b(withdraw|expense|subtract|deduct)\b').hasMatch(heard)) {
      return 'withdraw';
    }
    if (RegExp(r'\b(cancel|stop|dismiss|close)\b').hasMatch(heard)) {
      return 'cancel';
    }
    return null;
  }

  int? _extractUnknownCategoryNumber(String heard) {
    final normalized = VoiceCommandParser.normalize(heard);
    final digit = RegExp(
      r'\b(?:category|kategorya)\s*(?:number\s+)?(\d{1,2})\b',
    ).firstMatch(normalized);
    if (digit != null) {
      final n = int.tryParse(digit.group(1) ?? '');
      if (n != null && (n < 1 || n > 5)) return n;
    }
    const named = <String, int>{
      'six': 6,
      'anim': 6,
      'seven': 7,
      'pito': 7,
      'eight': 8,
      'walo': 8,
      'nine': 9,
      'siyam': 9,
      'ten': 10,
      'sampu': 10,
    };
    for (final entry in named.entries) {
      if (RegExp('\\b${entry.key}\\b').hasMatch(normalized) &&
          RegExp(r'\b(category|kategorya)\b').hasMatch(normalized)) {
        return entry.value;
      }
    }
    return null;
  }

  String? _extractUnknownCategoryName(String heard) {
    final normalized = VoiceCommandParser.normalize(heard);
    if (normalized.isEmpty) return null;

    final match = RegExp(
      r'\b(?:save|deposit|withdraw|to\s+category|category)\s+(?:to\s+)?([a-z][a-z0-9\s]{1,24})$',
    ).firstMatch(normalized);
    if (match == null) return null;

    final candidate = (match.group(1) ?? '').trim();
    if (candidate.isEmpty) return null;
    if (RegExp(r'^(?:\d|one|two|three|four|five)\b').hasMatch(candidate)) {
      return null;
    }
    return candidate;
  }

  Future<void> _repeatCurrentDecisionPrompt() async {
    if (_showCapturedResultCard && _capturedDenominations.isNotEmpty) {
      await _speakFeedback(
        _buildCapturedSummarySpeech(_capturedDenominations),
        allowDuringDecisionFlow: true,
        interrupt: true,
      );
      return;
    }

    if (_showCategorySelectionCard) {
      final labels = _categoryLabels.isEmpty
          ? await DatabaseHelper.instance.getCategoryLabels()
          : _categoryLabels;
      if (mounted && _categoryLabels.isEmpty) {
        setState(() {
          _categoryLabels = labels;
        });
      }
      await _speakFeedback(
        _buildCategoryListSpeech(_pendingActionType ?? 'deposit', labels),
        allowDuringDecisionFlow: true,
        interrupt: true,
      );
    }
  }

  Future<void> _announceActionConfirmation(
    String action,
    int amount, {
    bool awaitSpeech = false,
  }) async {
    if (!mounted) return;

    final message = switch (action) {
      'deposit' => AppStrings.get(
        'saving_amount',
        params: {'amount': '$amount'},
      ),
      'withdraw' => AppStrings.get(
        'withdrawing_amount',
        params: {'amount': '$amount'},
      ),
      _ => AppStrings.get('cancel_selected_camera'),
    };

    _showFlowSnackBar(message);
    if (awaitSpeech) {
      await _speakFeedback(
        message,
        allowDuringDecisionFlow: true,
        interrupt: true,
      );
    } else {
      _speakActionConfirmation(message, allowDuringDecisionFlow: true);
    }
  }

  void _showFlowSnackBar(String message, {Color? backgroundColor}) {
    if (!mounted) return;
    showSightedSnackBar(context, message, backgroundColor: backgroundColor);
  }

  Future<void> _openCategoryCard(String action) async {
    if (!mounted) return;
    final sessionId = _categoryPromptSessionId + 1;
    setState(() {
      _categoryPromptSessionId = sessionId;
      _isCategoryLabelsLoading = true;
      _capturedPromptStatusText = null;
      _categoryPromptStatusText = null;
      _pendingActionType = action;
      _showCapturedResultCard = false;
      _showCategorySelectionCard = true;
    });

    final labels = await DatabaseHelper.instance.getCategoryLabels();
    if (!mounted) return;
    setState(() {
      _categoryLabels = labels;
      _isCategoryLabelsLoading = false;
      _showCategorySelectionCard = true;
    });
    _speakActionConfirmation(
      _buildCategoryListSpeech(action, labels),
      allowDuringDecisionFlow: true,
    );
  }

  void _restoreFocusToViewfinder() {
    if (isScreenReaderEnabled()) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _viewfinderFocusNode.requestFocus();
    });
  }

  Future<void> _focusCameraTop() async {
    _viewfinderFocusNode.requestFocus();
    if (!mounted) return;
    await speakAccessible(
      AppStrings.get('nav_back_to_top_done'),
      context: context,
      interrupt: true,
    );
  }

  Duration _estimatedAnnouncementDuration(String message) {
    final words = compactTtsMessage(
      message,
    ).split(RegExp(r'\s+')).where((word) => word.isNotEmpty).length;
    return Duration(milliseconds: (words * 320).clamp(2800, 8000));
  }

  void _scheduleViewfinderFocusRestore({required Duration delay}) {
    if (isScreenReaderEnabled()) return;
    _viewfinderFocusRestoreTimer?.cancel();
    if (delay <= Duration.zero) {
      _restoreFocusToViewfinder();
      return;
    }
    _viewfinderFocusRestoreTimer = Timer(delay, () {
      if (!mounted || _isOverlayVisible || _isPostDetectionFlowActive) return;
      if (PlatformDispatcher
          .instance
          .accessibilityFeatures
          .accessibleNavigation) {
        _viewfinderFocusNode.requestFocus();
      } else {
        _restoreFocusToViewfinder();
      }
    });
  }

  void _announceThenRestoreViewfinder(String message) {
    _speakActionConfirmation(message, allowDuringDecisionFlow: true);
    final delay = isScreenReaderEnabled()
        ? _estimatedAnnouncementDuration(message)
        : Duration.zero;
    _scheduleViewfinderFocusRestore(delay: delay);
  }

  Future<void> _finishCaptureWithAnnouncement(String? message) async {
    await _dismissCaptureFlow(announce: false, restoreFocus: false);
    if (message != null && message.trim().isNotEmpty) {
      // Await confirmation so one-go Tagalog/English saves are not silent.
      await _speakFeedback(
        message,
        allowDuringDecisionFlow: true,
        interrupt: true,
        paced: false,
      );
      final delay = isScreenReaderEnabled()
          ? _estimatedAnnouncementDuration(message)
          : Duration.zero;
      _scheduleViewfinderFocusRestore(delay: delay);
      return;
    }
    _scheduleViewfinderFocusRestore(
      delay: isScreenReaderEnabled()
          ? const Duration(milliseconds: 300)
          : Duration.zero,
    );
  }

  /// Clears every gate that can permanently disable scanning after rapid
  /// scan → cancel cycles (manual-scan lock, detected UI state, overlays).
  void _resetScanSessionGates({bool updateUi = true}) {
    _isProcessing = false;
    _isManualScanInProgress = false;
    _isInferenceInProgress = false;
    _isBillProbeInProgress = false;
    _isPostDetectionFlowActive = false;
    _isDecisionActionInFlight = false;
    _pendingActionType = null;
    _inferenceUiState = _InferenceUiState.scanning;
    TfliteCurrencyDetector.instance.forceUnlock();
    if (!updateUi || !mounted) return;
    setState(() {
      _showCapturedResultCard = false;
      _showCategorySelectionCard = false;
      _capturedPromptStatusText = null;
      _categoryPromptStatusText = null;
      _inferenceUiState = _InferenceUiState.scanning;
    });
  }

  Future<void> _dismissCaptureFlow({
    bool announce = true,
    bool restoreFocus = true,
  }) async {
    // Ignore mash taps after the dialog is already closing / closed.
    if (!_isPostDetectionFlowActive &&
        !_showCapturedResultCard &&
        !_showCategorySelectionCard) {
      return;
    }

    // Invalidate any in-flight scan/overlay so its completion cannot re-lock UI.
    _captureSessionId += 1;
    _guidanceSession += 1;
    _categoryPromptSessionId += 1;
    _resetScanSessionGates(updateUi: true);
    setState(() {
      _sessionBatches.clear();
      _sessionCoinFlags.clear();
      _sessionReadyToCategorize = false;
      _capturedDenominations = const [];
      _categoryLabels = const {};
      _isCategoryLabelsLoading = false;
    });
    _setInferenceUiState(_InferenceUiState.scanning);
    // Restore auto-flash torch when returning to camera scanning.
    if (_autoFlashEnabled &&
        _controller != null &&
        _controller!.value.isInitialized) {
      try {
        await _controller!.setFlashMode(FlashMode.torch);
      } catch (_) {}
    }
    _applyScanMode();
    if (announce) {
      // Don't wait on TTS — the dialog should already be gone.
      _speakActionConfirmation(AppStrings.get('capture_canceled'));
    }
    if (!restoreFocus) return;
    // When a screen reader is active, delay the focus restoration slightly so
    // TalkBack can process the semantic tree change (overlay removal) before
    // we request focus. Without this pause the request is often silently
    // dropped while TalkBack is still synchronising its node cache.
    _scheduleViewfinderFocusRestore(
      delay:
          PlatformDispatcher.instance.accessibilityFeatures.accessibleNavigation
          ? const Duration(milliseconds: 300)
          : Duration.zero,
    );
  }

  Future<void> _continueScanningSession() async {
    if (!_showCapturedResultCard || _sessionReadyToCategorize) return;
    _captureSessionId += 1;
    _guidanceSession += 1;
    _resetScanSessionGates(updateUi: true);
    if (!mounted) return;
    setState(() {
      // Keep _sessionBatches; only hide the card so the user can tap again.
      _showCapturedResultCard = false;
      _showCategorySelectionCard = false;
      _pendingActionType = null;
    });
    _speakActionConfirmation(
      AppStrings.get('scan_another_cue'),
      allowDuringDecisionFlow: true,
    );
    if (_autoFlashEnabled &&
        _controller != null &&
        _controller!.value.isInitialized) {
      try {
        await _controller!.setFlashMode(FlashMode.torch);
      } catch (_) {}
    }
    _applyScanMode();
    _scheduleViewfinderFocusRestore(
      delay:
          PlatformDispatcher.instance.accessibilityFeatures.accessibleNavigation
          ? const Duration(milliseconds: 300)
          : Duration.zero,
    );
  }

  Future<void> _finishScanSessionForSave() async {
    if (!_showCapturedResultCard || _sessionBatches.isEmpty) {
      await _speakFeedback(
        AppStrings.get('scan_session_empty'),
        allowDuringDecisionFlow: true,
      );
      return;
    }
    if (!mounted) return;
    setState(() => _sessionReadyToCategorize = true);
    final speech =
        '${AppStrings.get('amount_total_pesos', params: {'total': '$_capturedTotal'})} ${AppStrings.get('save_or_withdraw')}';
    _speakActionConfirmation(speech, allowDuringDecisionFlow: true);
  }

  Future<void> _removeLastSessionBatch() async {
    if (_sessionBatches.isEmpty) return;
    setState(() {
      _sessionBatches.removeLast();
      if (_sessionCoinFlags.isNotEmpty) {
        _sessionCoinFlags.removeLast();
      }
      _syncCapturedFromSession();
      if (_sessionBatches.isEmpty) {
        _sessionReadyToCategorize = false;
      }
    });
    if (_sessionBatches.isEmpty) {
      await _dismissCaptureFlow(announce: false);
      _speakActionConfirmation(
        AppStrings.get('scan_session_cleared'),
        allowDuringDecisionFlow: true,
      );
      return;
    }
    _speakActionConfirmation(
      AppStrings.get(
        'scan_session_removed_last',
        params: {'total': '$_capturedTotal'},
      ),
      allowDuringDecisionFlow: true,
    );
  }

  Future<void> _undoLastSavedTransaction() async {
    final until = _undoAvailableUntil;
    if (until == null || DateTime.now().isAfter(until)) {
      _undoAvailableUntil = null;
      await _speakFeedback(AppStrings.get('tx_undo_expired'));
      return;
    }
    final message = await DatabaseHelper.instance.undoLatestTransaction();
    _undoAvailableUntil = null;
    if (message == null) {
      await _speakFeedback(AppStrings.get('tx_undo_none'));
      return;
    }
    if (!mounted) return;
    showSightedSnackBar(context, message);
    await _speakFeedback(message, interrupt: true);
  }

  bool _isScanSessionDoneCommand(String heard) {
    return RegExp(
      r'\b('
      r'done|finish|finished|tapos|tapos na|okay done|ok done|'
      r'finish scan|finished scan|finish scanning|done scanning|'
      r'done with(?: this| the)? scan|im done|i am done|i m done|'
      r'thats all|that is all|thats it|that is it|sapat na'
      r')\b',
      caseSensitive: false,
    ).hasMatch(heard);
  }

  bool _isScanAnotherCommand(String heard) {
    return RegExp(
      r'\b('
      r'scan another(?: one| bill| note)?|'
      r'another(?: one| scan| bill| note)?|'
      r'mag-?scan pa(?: nga)?|scan pa(?: nga)?|'
      r'scan more|one more|isa pa(?: nga)?|'
      r'next bill|ulit|again|isa pang (?:scan|bill|pera)'
      r')\b',
      caseSensitive: false,
    ).hasMatch(heard);
  }

  bool _isRemoveLastCommand(String heard) {
    return RegExp(
      r'\b(remove last|undo last|alisin ang huli|tanggalin ang huli|remove)\b',
      caseSensitive: false,
    ).hasMatch(heard);
  }

  bool _isUndoTransactionCommand(String heard) {
    return RegExp(
      r'^(undo|i-?undo|burahin ang huli|undo last|undo that)$',
      caseSensitive: false,
    ).hasMatch(heard.trim());
  }

  Future<void> _handleActionChoiceInline(String action) async {
    // First press wins — spam must not re-queue TTS or stack screens.
    if (_isDecisionActionInFlight) return;
    _isDecisionActionInFlight = true;

    try {
      final amount = _capturedTotal;

      if (action == 'cancel') {
        // Close the dialog immediately; speech confirms after the UI responds.
        await _dismissCaptureFlow(announce: false);
        _announceActionConfirmation('cancel', amount);
        return;
      }

      if (action == 'withdraw') {
        final canProceed = await _ensureWithdrawHasBalance(
          _capturedTotal,
          allowDuringDecisionFlow: true,
        );
        if (!canProceed) {
          return;
        }
      }

      // Show the next UI first so the button feels instant; category prompt TTS
      // (from _openCategoryCard) is the spoken confirmation for VI users.
      await _openCategoryCard(action);
    } finally {
      if (mounted && _isPostDetectionFlowActive) {
        _isDecisionActionInFlight = false;
      }
    }
  }

  Future<void> _handleActionChoiceWithCategoryInline(
    String action,
    int categoryId,
  ) async {
    if (_isDecisionActionInFlight) return;
    _isDecisionActionInFlight = true;

    try {
      final amount = _capturedTotal;

      if (action == 'withdraw') {
        final canProceed = await _ensureWithdrawHasBalance(
          amount,
          allowDuringDecisionFlow: true,
        );
        if (!canProceed) {
          return;
        }
      }

      // Skip interim "Sini-save..." — final success TTS already has amount + category.
      final confirmation = await _selectCategoryAndRecord(
        action,
        amount,
        preselectedCategoryId: categoryId,
      );
      await _finishCaptureWithAnnouncement(confirmation);
    } finally {
      if (mounted && _isPostDetectionFlowActive) {
        _isDecisionActionInFlight = false;
      }
    }
  }

  Future<bool> _ensureWithdrawHasBalance(
    int amount, {
    required bool allowDuringDecisionFlow,
  }) async {
    final currentBalance = await DatabaseHelper.instance.getCurrentBalance();
    if (currentBalance <= 0 || currentBalance < amount) {
      final roundedBalance = currentBalance.toStringAsFixed(0);
      final String message;
      if (currentBalance <= 0) {
        message = AppStrings.get('cannot_withdraw_empty');
      } else {
        message = AppStrings.get(
          'cannot_withdraw_insufficient',
          params: {'amount': '$amount', 'balance': roundedBalance},
        );
      }
      if (!mounted) return false;
      showSightedSnackBar(context, message);
      await _finishCaptureWithAnnouncement(message);
      return false;
    }
    return true;
  }

  Future<void> _handleCategoryChoiceInline(int categoryId) async {
    if (_isDecisionActionInFlight) return;
    _isDecisionActionInFlight = true;

    try {
      final action = _pendingActionType;
      if (action == null) {
        await _dismissCaptureFlow(announce: false);
        return;
      }

      if (mounted && _categoryPromptStatusText != null) {
        setState(() {
          _categoryPromptStatusText = null;
        });
      }

      final amount = _capturedTotal;
      final confirmation = await _selectCategoryAndRecord(
        action,
        amount,
        preselectedCategoryId: categoryId,
      );
      await _finishCaptureWithAnnouncement(confirmation);
    } finally {
      if (mounted && _isPostDetectionFlowActive) {
        _isDecisionActionInFlight = false;
      }
    }
  }

  String _resolvedCategoryLabel(int id, Map<int, String> labels) {
    return labels[id] ??
        (id == 5
            ? AppStrings.get('category_general')
            : AppStrings.get('category_fallback', params: {'id': '$id'}));
  }

  String _buildCategoryListSpeech(String action, Map<int, String> labels) {
    final parts = List<String>.generate(
      5,
      (index) => '${index + 1} ${_resolvedCategoryLabel(index + 1, labels)}',
      growable: false,
    );
    return '${AppStrings.get('category_prompt')} ${joinSpokenList(parts)}.';
  }

  Future<void> _applySystemControlCommand(
    String command, {
    bool allowDuringDecisionFlow = false,
  }) async {
    if (command == 'reset') {
      _lastCandidateDenomination = null;
      _consecutiveCandidateHits = 0;
      _setInferenceUiState(_InferenceUiState.scanning);
      final resetMsg = AppStrings.get('detection_reset');
      showSightedSnackBar(context, resetMsg);
      _speakActionConfirmation(
        resetMsg,
        allowDuringDecisionFlow: allowDuringDecisionFlow,
      );
      return;
    }

    if (command == 'tts_off') {
      await DatabaseHelper.instance.setTtsEnabled(false);
      _ttsEnabled = false;
      _isTtsReady = false;
      await TtsService.instance.stop();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(AppStrings.get('tts_turned_off_snackbar'))),
      );
      return;
    }

    if (command == 'tts_on') {
      await DatabaseHelper.instance.setTtsEnabled(true);
      await TtsService.instance.reloadSettings();
      _ttsEnabled = TtsService.instance.isEnabled;
      _isTtsReady = TtsService.instance.isReady;
      if (!mounted) return;
      if (mounted) setState(() {});
      _speakActionConfirmation(
        AppStrings.get('tts_on'),
        allowDuringDecisionFlow: allowDuringDecisionFlow,
      );
      return;
    }

    if (command == 'voice_off') {
      await DatabaseHelper.instance.setVoiceCommandsEnabled(false);
      _voiceCommandsEnabled = false;
      _isVoiceReady = false;
      _isPushToTalkActive = false;
      await _voice.stop();
      if (mounted) {
        setState(() {});
      }
      if (_ttsEnabled && _isTtsReady) {
        _speakActionConfirmation(
          AppStrings.get('voice_commands_off_short'),
          allowDuringDecisionFlow: allowDuringDecisionFlow,
        );
      }
    }
  }

  void _logLocalVoiceSummary(
    String input,
    String action, {
    String routeType = 'LOCAL_REGEX',
  }) {
    VoiceCommandLog.summary(
      input: input,
      routeType: routeType,
      action: action,
      response: _lastSpokenForLog.isNotEmpty
          ? _lastSpokenForLog
          : '(no TTS reply)',
    );
  }

  Future<void> _finishCameraLocalVoiceCommand(
    String heard,
    String action,
    Future<void> Function() work, {
    String routeType = 'LOCAL_REGEX',
  }) async {
    if (_isPushToTalkActive || _voice.isListening) {
      await _stopPushToTalk();
    }
    if (!mounted) return;
    _lastSpokenForLog = '';
    await work();
    _logLocalVoiceSummary(heard, action, routeType: routeType);
  }

  Future<bool> _startCameraVoiceCommand() async {
    if (!_isVoiceReady) return false;
    var handled = false;
    final didStart = await _voice.listenOnce(
      listenFor: VoiceInteractionHelper.tapListenFor,
      pauseFor: VoiceInteractionHelper.singleShotPauseFor,
      onResult: (result) async {
        if (handled) return;

        final heard = VoiceCommandParser.normalize(result.recognizedWords);

        Future<void> finishLocal(
          String action,
          Future<void> Function() work, {
          String routeType = 'LOCAL_REGEX',
        }) async {
          handled = true;
          await _finishCameraLocalVoiceCommand(
            heard,
            action,
            work,
            routeType: routeType,
          );
        }

        if (heard.isNotEmpty) {
          _heardSpeechThisPress = true;
        }
        if (heard.isEmpty) {
          return;
        }
        if (_isPushToTalkActive) {
          return;
        }

        if (RegExp(r'^(listening )?(now )?tap to stop$').hasMatch(heard)) {
          return;
        }

        if (VoiceCommandParser.isHelpCommand(heard) ||
            VoiceScreenGuide.isOrientationAsk(heard)) {
          await finishLocal('help', () async {
            if (_showCategorySelectionCard) {
              await _speakFeedback(
                AppStrings.get('camera_help_category'),
                allowDuringDecisionFlow: true,
                interrupt: true,
              );
              return;
            }

            if (_showCapturedResultCard) {
              await _speakFeedback(
                AppStrings.get('camera_help_detected'),
                allowDuringDecisionFlow: true,
                interrupt: true,
              );
              return;
            }

            await _speakFeedback(
              VoiceScreenGuide.help('camera'),
              interrupt: true,
            );
          });
          return;
        }

        if (!result.finalResult) return;

        // After a detection, session verbs win before bare "scan" / global nav.
        // Otherwise "scan another" and "finish scan" become a new capture.
        if (_showCapturedResultCard && !_sessionReadyToCategorize) {
          if (_isScanSessionDoneCommand(heard)) {
            await finishLocal('session_done', () => _finishScanSessionForSave());
            return;
          }
          if (_isRemoveLastCommand(heard) && _sessionBatches.isNotEmpty) {
            await finishLocal(
              'session_remove_last',
              () => _removeLastSessionBatch(),
            );
            return;
          }
          if (_isScanAnotherCommand(heard)) {
            await finishLocal(
              'session_scan_another',
              () => _continueScanningSession(),
            );
            return;
          }
          // Bare "scan" while the session card is up = scan another, then shoot.
          if (VoiceCommandParser.parseCameraCommand(heard) == 'capture') {
            await finishLocal('session_scan_another', () async {
              await _continueScanningSession();
              await _capturePhotoAndDetect();
            });
            return;
          }
        }

        // Prefer local capture for "scan" while already on this screen —
        // before global nav can remap it to open Camera again.
        final cameraCommand = VoiceCommandParser.parseCameraCommand(heard);
        if (cameraCommand == 'capture') {
          await finishLocal('capture', () => _capturePhotoAndDetect());
          return;
        }

        if (VoiceCommandParser.parseGlobalNavIntent(heard) != null) {
          handled = true;
          final navigated = await handleGlobalVoiceCommand(
            context,
            heard,
            isFinalResult: true,
          );
          if (!navigated) {
            handled = false;
          } else if (mounted && (_isPushToTalkActive || _voice.isListening)) {
            await _stopPushToTalk();
          }
          if (navigated) return;
        }

        final systemControl = VoiceCommandParser.parseSystemControlCommand(
          heard,
        );
        if (systemControl != null) {
          await finishLocal(
            'system_control',
            () => _applySystemControlCommand(
              systemControl,
              allowDuringDecisionFlow: true,
            ),
          );
          return;
        }

        if (VoiceCommandParser.parseReportCommand(heard)) {
          await finishLocal('report', () => _openReportScreen(heard));
          return;
        }

        if (_isUndoTransactionCommand(heard)) {
          await finishLocal('undo_tx', () => _undoLastSavedTransaction());
          return;
        }

        final command = cameraCommand;

        if (command == 'back') {
          await finishLocal('back', () => _handleBackPressed());
          return;
        }

        if (command == 'flash_on' ||
            command == 'flash_off' ||
            command == 'flash_toggle') {
          await finishLocal(command!, () async {
            final controller = _controller;
            if (controller != null && controller.value.isInitialized) {
              try {
                FlashMode nextMode;
                if (command == 'flash_on') {
                  nextMode = FlashMode.torch;
                } else if (command == 'flash_off') {
                  nextMode = FlashMode.off;
                } else {
                  nextMode = controller.value.flashMode == FlashMode.torch
                      ? FlashMode.off
                      : FlashMode.torch;
                }
                await controller.setFlashMode(nextMode);
                _autoFlashEnabled = nextMode == FlashMode.torch;
                await DatabaseHelper.instance.setAutoFlashEnabled(
                  _autoFlashEnabled,
                );
                if (mounted) setState(() {});
                await _speakFeedback(
                  nextMode == FlashMode.torch
                      ? AppStrings.get('flash_on_tts')
                      : AppStrings.get('flash_off_tts'),
                  allowDuringDecisionFlow: true,
                );
              } catch (_) {}
            }
          });
          return;
        }

        final parsedAction = VoiceCommandParser.parseActionCommand(heard);
        if (parsedAction != null) {
          await finishLocal(parsedAction.action, () async {
            final labels = _categoryLabels.isEmpty
                ? await DatabaseHelper.instance.getCategoryLabels()
                : _categoryLabels;
            if (mounted && _categoryLabels.isEmpty) {
              setState(() {
                _categoryLabels = labels;
              });
            }

            final directCategoryId =
                parsedAction.categoryId ??
                VoiceCommandParser.parseCategoryChoiceWithLabels(heard, labels);

            if (parsedAction.action == 'cancel') {
              await _dismissCaptureFlow();
              return;
            }

            if (!_showCapturedResultCard && !_showCategorySelectionCard) {
              await _speakFeedback(
                AppStrings.get('no_detected_amount_scan'),
                allowDuringDecisionFlow: true,
              );
              return;
            }

            // Save / expense only after the user finishes the running total.
            if (_showCapturedResultCard && !_sessionReadyToCategorize) {
              await _finishScanSessionForSave();
              if (!_sessionReadyToCategorize) return;
            }

            if (directCategoryId != null) {
              await _handleActionChoiceWithCategoryInline(
                parsedAction.action,
                directCategoryId,
              );
              return;
            }

            await _handleActionChoiceInline(parsedAction.action);
          });
          return;
        }

        if (VoiceCommandParser.isRepeatCommand(heard)) {
          await finishLocal('repeat', () => _repeatCurrentDecisionPrompt());
          return;
        }

        final labels = _categoryLabels.isEmpty
            ? await DatabaseHelper.instance.getCategoryLabels()
            : _categoryLabels;
        if (mounted && _categoryLabels.isEmpty) {
          setState(() {
            _categoryLabels = labels;
          });
        }

        if (RegExp(
          r'\b(list|read)\s+(categories|category)\b',
        ).hasMatch(heard)) {
          final listText = List<String>.generate(
            5,
            (index) =>
                '${index + 1}, ${_resolvedCategoryLabel(index + 1, labels)}',
          ).join('. ');
          await finishLocal(
            'list_categories',
            () => _speakFeedback(
              AppStrings.get('categories_are_list', params: {'list': listText}),
              allowDuringDecisionFlow: true,
              interrupt: true,
            ),
          );
          return;
        }

        final categoryId = VoiceCommandParser.parseCategoryChoiceWithLabels(
          heard,
          labels,
        );
        if (categoryId != null) {
          await finishLocal(
            'category_choice',
            () => _handleCategoryChoiceInline(categoryId),
          );
          return;
        }

        final unknownNumber = _extractUnknownCategoryNumber(heard);
        if (unknownNumber != null) {
          await finishLocal('unknown_category', () async {
            await _speakFeedback(
              AppStrings.get(
                'unknown_category_number',
                params: {'number': '$unknownNumber'},
              ),
              allowDuringDecisionFlow: true,
              interrupt: true,
            );
          }, routeType: 'UNKNOWN');
          return;
        }

        final unknownCategory = _extractUnknownCategoryName(heard);
        if (unknownCategory != null) {
          await finishLocal('unknown_category', () async {
            await _speakFeedback(
              AppStrings.get(
                'unknown_category_name',
                params: {'name': unknownCategory},
              ),
              allowDuringDecisionFlow: true,
              interrupt: true,
            );
          }, routeType: 'UNKNOWN');
          return;
        }

        if (_showCategorySelectionCard) {
          final spoken = VoiceCommandParser.normalize(heard);
          if (spoken.isNotEmpty) {
            await finishLocal('unknown_category', () async {
              await _speakFeedback(
                AppStrings.get(
                  'unknown_category_name',
                  params: {'name': spoken},
                ),
                allowDuringDecisionFlow: true,
                interrupt: true,
              );
            }, routeType: 'UNKNOWN');
            return;
          }
        }

        if (result.finalResult) {
          final navigated = await handleCloudNavFallback(context, heard);
          if (navigated) {
            handled = true;
            if (mounted && (_isPushToTalkActive || _voice.isListening)) {
              await _stopPushToTalk();
            }
            return;
          }
        }

        await finishLocal('unknown', () async {
          await _speakFeedback(
            AppStrings.get('command_not_recognized'),
            allowDuringDecisionFlow: true,
            interrupt: true,
          );
          await Future<void>.delayed(const Duration(milliseconds: 700));
        }, routeType: 'UNKNOWN');
      },
    );
    return didStart;
  }

  Future<void> _openSettingsScreen() async {
    await _pauseCameraHardware(reason: 'settings');
    await _cancelSpeech();
    if (!mounted) return;
    final message = AppStrings.get(
      'opening_screen',
      params: {'screen': AppStrings.get('settings')},
    );
    // Mark opening so SettingsScreen does not speak the same line again.
    TtsOpeningGuard.beginIfOpening(message);
    TtsOpeningGuard.protectSpeech();
    Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => const SettingsScreen()));
    // Navigate first; confirm after so covering-route cancel cannot eat this.
    unawaited(speakAccessible(message, interrupt: true, paced: false));
  }

  Future<void> _openReportScreen([String? heard]) async {
    await _pauseCameraHardware(reason: 'report');
    await _cancelSpeech();
    if (!mounted) return;
    await ReportScreen.openFromVoice(
      context,
      sourceScreen: 'Camera',
      utterance: heard,
    );
  }

  void _setInferenceUiState(
    _InferenceUiState state, {
    double? confidence,
    int? amount,
  }) {
    if (!mounted) return;
    setState(() {
      _inferenceUiState = state;
    });
  }

  /// Records the wallet change and shows a snackbar.
  /// Returns the confirmation message for the caller to speak *after* UI updates.
  Future<String?> _selectCategoryAndRecord(
    String type,
    int amount, {
    int? preselectedCategoryId,
  }) async {
    try {
      if (type == 'withdraw') {
        final currentBalance = await DatabaseHelper.instance
            .getCurrentBalance();
        if (currentBalance <= 0 || currentBalance < amount) {
          final roundedBalance = currentBalance.toStringAsFixed(0);
          final message = AppStrings.get(
            'insufficient_balance_withdraw',
            params: {'amount': '$amount', 'balance': roundedBalance},
          );
          if (!mounted) return null;
          _showFlowSnackBar(message);
          return message;
        }
      }

      final labels = await DatabaseHelper.instance.getCategoryLabels();

      if (!mounted) return null;

      var categoryId = preselectedCategoryId;

      // Removed unreachable category prompt fallback (handled by overlay flow)

      if (categoryId == null) {
        categoryId = 5;
        final defaultLabel = _resolvedCategoryLabel(5, labels);
        if (!mounted) return null;
        final noSelectionMsg = AppStrings.get(
          'no_selection_save_general',
          params: {'label': defaultLabel},
        );
        _showFlowSnackBar(noSelectionMsg);
        // Keep going with General; still return success speech after record.
      }

      final selectedCategoryLabel = _resolvedCategoryLabel(categoryId, labels);

      final recorded = await DatabaseHelper.instance.recordWalletChange(
        amount: amount.toDouble(),
        type: type,
        categoryId: categoryId,
      );
      if (recorded < 0) {
        if (!mounted) return null;
        final failType = type == 'withdraw'
            ? AppStrings.get('withdraw_btn')
            : AppStrings.get('save_btn');
        final failMessage = AppStrings.get(
          'tx_balance_not_enough',
          params: {'type': failType},
        );
        _showFlowSnackBar(
          AppStrings.get('tx_cannot_complete', params: {'type': failType}),
        );
        return failMessage;
      }

      if (type == 'deposit') {
        widget.onSave?.call(amount);
      } else if (type == 'withdraw') {
        widget.onWithdraw?.call(amount);
      }

      final updatedBalance = await DatabaseHelper.instance.getCurrentBalance();
      final categoryNumber = categoryId;
      final unifiedMessage = type == 'deposit'
          ? AppStrings.get(
              'tx_saved_success',
              params: {
                'amount': '$amount',
                'number': '$categoryNumber',
                'label': selectedCategoryLabel,
                'balance': updatedBalance.toStringAsFixed(0),
              },
            )
          : AppStrings.get(
              'tx_withdrew_success',
              params: {
                'amount': '$amount',
                'number': '$categoryNumber',
                'label': selectedCategoryLabel,
                'balance': updatedBalance.toStringAsFixed(0),
              },
            );

      if (!mounted) return null;
      _undoAvailableUntil = DateTime.now().add(const Duration(seconds: 45));
      final withUndo = '$unifiedMessage${AppStrings.get('tx_undo_hint')}';
      _showFlowSnackBar(withUndo);
      return withUndo;
    } catch (_) {
      if (!mounted) return null;
      final failMessage = AppStrings.get('tx_save_failed');
      _showFlowSnackBar(AppStrings.get('unable_save_transaction'));
      return failMessage;
    }
  }

  Widget _buildCameraPreview() {
    final controller = _controller;
    if (!_isCameraControllerReady(controller)) {
      return _buildCameraLoadingIndicator();
    }

    // Promoted after the ready check; still catch races if dispose wins mid-build.
    final activeController = controller!;
    final Size? previewSize;
    try {
      previewSize = activeController.value.previewSize;
    } catch (_) {
      return _buildCameraLoadingIndicator();
    }

    if (previewSize == null) {
      return _buildCameraLoadingIndicator();
    }

    final showingModelInput =
        kCameraAccuracyTestMode && _filterPreviewBytes != null;
    final freezeLive = showingModelInput;
    final softwareFilterOn =
        kCameraAccuracyTestMode &&
        !freezeLive &&
        !CaptureTestFilter.isSoftwareNeutral(
          brightness: _filterBrightness,
          contrast: _filterContrast,
        );
    final exposureOn = kCameraAccuracyTestMode && _filterExposure.abs() > 0.05;

    Widget preview;
    if (freezeLive) {
      final still = _frozenPreviewProvider;
      preview = ColoredBox(
        color: Colors.black,
        child: showingModelInput && still != null
            ? RepaintBoundary(
                child: Image(
                  image: still,
                  fit: BoxFit.contain,
                  gaplessPlayback: true,
                  filterQuality: FilterQuality.low,
                ),
              )
            : const SizedBox.expand(),
      );
    } else {
      // contain = full sensor FOV (same frame letterboxed into YOLO). cover
      // was cropping edges and looked more zoomed than the phone camera.
      preview = ColoredBox(
        color: Colors.black,
        child: FittedBox(
          fit: BoxFit.contain,
          child: SizedBox(
            width: previewSize.height,
            height: previewSize.width,
            child: CameraPreview(activeController),
          ),
        ),
      );
      if (softwareFilterOn) {
        preview = ColorFiltered(
          colorFilter: ColorFilter.matrix(
            CaptureTestFilter.colorMatrix(
              brightness: _filterBrightness,
              contrast: _filterContrast,
            ),
          ),
          child: preview,
        );
      }
    }

    final showDetectionBoxes =
        kCameraAccuracyTestMode &&
        _probeDetectionBoxes.isNotEmpty &&
        !_isOverlayVisible &&
        !_showCapturedResultCard &&
        !_showCategorySelectionCard &&
        !showingModelInput &&
        !freezeLive;
    return Stack(
      fit: StackFit.expand,
      children: [
        preview,
        if (showDetectionBoxes)
          IgnorePointer(
            child: CustomPaint(
              painter: DetectionBoxPainter(
                boxes: _probeDetectionBoxes,
                previewContentSize: Size(previewSize.height, previewSize.width),
                previewFit: BoxFit.contain,
              ),
              child: const SizedBox.expand(),
            ),
          ),
        if (softwareFilterOn || exposureOn || showingModelInput)
          Positioned(
            left: 10,
            bottom: 10,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: const Color(0xCC111827),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                child: Text(
                  showingModelInput ? 'Model input' : 'Filter preview',
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                    fontSize: 13,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildCameraLoadingIndicator() {
    return const ColoredBox(color: Colors.black);
  }

  Widget _buildAccessSetupPanel() {
    final blocked = _isCameraPermissionPermanentlyDenied;
    final title = blocked
        ? AppStrings.get('camera_access_blocked_title')
        : AppStrings.get('camera_access_required_title');
    final message =
        _accessSetupMessage ?? AppStrings.get('camera_access_required_desc');

    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 500),
          child: Container(
            padding: const EdgeInsets.all(28),
            decoration: BoxDecoration(
              color: AppColors.logoPlate,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: blocked ? const Color(0xFFF87171) : AppColors.blue,
                width: 2,
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // No liveRegion: access text is announced once via speakAccessible.
                Semantics(
                  label: '$title. $message',
                  excludeSemantics: true,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        blocked
                            ? Icons.no_photography_outlined
                            : Icons.camera_alt_outlined,
                        color: blocked
                            ? const Color(0xFFF87171)
                            : AppColors.blueLight,
                        size: 52,
                      ),
                      const SizedBox(height: 16),
                      Text(
                        title,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 24,
                          fontWeight: FontWeight.w900,
                          height: 1.2,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        message,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: AppColors.onHeroMuted,
                          fontSize: 17,
                          fontWeight: FontWeight.w600,
                          height: 1.45,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 28),
                if (blocked) ...[
                  Semantics(
                    button: true,
                    label: AppStrings.get('open_settings_btn'),
                    excludeSemantics: true,
                    onTap: _openSystemAppSettings,
                    child: SizedBox(
                      height: 54,
                      child: FilledButton.icon(
                        onPressed: _openSystemAppSettings,
                        icon: const Icon(Icons.settings_outlined),
                        label: Text(
                          AppStrings.get('open_settings_btn'),
                          style: const TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        style: FilledButton.styleFrom(
                          backgroundColor: AppColors.blue,
                          foregroundColor: Colors.white,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
                Semantics(
                  button: true,
                  label: AppStrings.get('continue'),
                  excludeSemantics: true,
                  onTap: _isInitializing ? null : _initializeCamera,
                  child: SizedBox(
                    height: 54,
                    child: OutlinedButton.icon(
                      onPressed: _isInitializing ? null : _initializeCamera,
                      icon: const Icon(Icons.refresh_rounded),
                      label: Text(
                        AppStrings.get('continue'),
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.onBrandFill,
                        side: BorderSide(
                          color: AppColors.onHeroMuted,
                          width: 1.5,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final mediaQuery = MediaQuery.of(context);
    final size = mediaQuery.size;
    final topInset = mediaQuery.viewPadding.top;
    final bottomInset = mediaQuery.viewPadding.bottom;
    final isCompactWidth = size.width < 360;
    final sideInset = isCompactWidth ? 12.0 : 16.0;
    final controlsBottom = bottomInset;
    final headerHeight = topInset + 68;
    final usingLabel = TfliteCurrencyDetector.instance.enabledModels
        .map((model) => model.label)
        .join(' + ');
    final modelBanner = _modelAccuracyReport == null
        ? 'Using: $usingLabel'
        : 'Using: $usingLabel\n$_modelAccuracyReport';
    final accuracyBannerHeight = !kCameraModelDevTools
        ? 0.0
        : 20.0 + '\n'.allMatches(modelBanner).length * 18.0 + 18.0;
    final bottomChromeHeight = AppBottomChrome.reserved(
      includeMic: _voiceCommandsEnabled,
      context: context,
    );
    final bottomWhiteSectionHeight = bottomChromeHeight + bottomInset;
    final overlayBottom = bottomWhiteSectionHeight + 10;
    final testControlsInset = !kCameraAccuracyTestMode
        ? 0.0
        : (132.0 + (_filterPreviewBytes == null ? 0.0 : 58.0));
    // Only block tap-to-scan while a result overlay is up. During TTS / an
    // in-flight scan, a new tap may interrupt and start a fresh capture.
    // While the captured model-input still is up, taps must not start another
    // scan. The Live camera button is the way back to the preview.
    final canTapToScan =
        !_isOverlayVisible &&
        !_isPostDetectionFlowActive &&
        (!kCameraAccuracyTestMode || _filterPreviewBytes == null);

    // Push SnackBars to the top so they don't block the Hold to Speak button.
    final snackBarBottomMargin = size.height - headerHeight - 80;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        unawaited(_handleBackPressed());
      },
      child: Theme(
        data: Theme.of(context).copyWith(
          snackBarTheme: Theme.of(context).snackBarTheme.copyWith(
            behavior: SnackBarBehavior.floating,
            insetPadding: EdgeInsets.only(
              left: sideInset,
              right: sideInset,
              bottom: snackBarBottomMargin,
            ),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
        ),
        child: Scaffold(
          backgroundColor: Colors.black,
          body: Semantics(
            explicitChildNodes: true,
            child: Stack(
              children: [
                Positioned(
                  top: headerHeight,
                  left: 0,
                  right: 0,
                  bottom: bottomWhiteSectionHeight,
                  child: Focus(
                    focusNode: _viewfinderFocusNode,
                    child: Semantics(
                      sortKey: const OrdinalSortKey(2),
                      button: true,
                      excludeSemantics: true,
                      label: talkBackText(
                        AppStrings.get('scan_money_label'),
                        hint: AppStrings.get('scan_money_hint'),
                      ),
                      onTap: canTapToScan
                          ? () => unawaited(_capturePhotoAndDetect())
                          : null,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: (canTapToScan && !_isPushToTalkActive)
                            ? () => unawaited(_capturePhotoAndDetect())
                            : null,
                        child: ColoredBox(
                          color: Colors.black,
                          child: RepaintBoundary(
                            key: _previewRepaintKey,
                            child: _buildCameraPreview(),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  height: bottomWhiteSectionHeight,
                  child: ColoredBox(color: AppColors.pageBackground),
                ),
                if (canTapToScan && _error == null && !_showAccessSetupPanel)
                  Positioned(
                    left: sideInset + 24,
                    right: sideInset + 24,
                    bottom: bottomWhiteSectionHeight + 16,
                    child: IgnorePointer(
                      child: ExcludeSemantics(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: const Color(0xE60A3268),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(color: Colors.white, width: 1.5),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 10,
                            ),
                            child: Text(
                              AppStrings.get(
                                _manualCaptureMode
                                    ? 'scan_tap_onscreen'
                                    : 'scan_auto_onscreen',
                              ),
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 16,
                                fontWeight: FontWeight.w800,
                                height: 1.2,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),

                // Only show when TTS is off AND screen reader is NOT active.
                // With screen reader on, TTS being off is expected and normal.
                if ((!_ttsEnabled || !_isTtsReady) &&
                    !PlatformDispatcher
                        .instance
                        .accessibilityFeatures
                        .accessibleNavigation)
                  Positioned(
                    top: headerHeight + 58,
                    left: sideInset,
                    right: sideInset,
                    child: Semantics(
                      liveRegion: true,
                      label: AppStrings.get('audio_guidance_unavailable'),
                      excludeSemantics: true,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFF92400E),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          AppStrings.get('audio_guidance_unavailable'),
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ),
                if (_showAccessSetupPanel) _buildAccessSetupPanel(),
                if (_error != null && !_showAccessSetupPanel)
                  Center(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          // No liveRegion: error is announced once via speakAccessible.
                          Semantics(
                            label: AppStrings.get(
                              'camera_error_semantics',
                              params: {'error': _error ?? ''},
                            ),
                            excludeSemantics: true,
                            child: Text(
                              AppStrings.get(
                                'camera_error_semantics',
                                params: {'error': _error ?? ''},
                              ),
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 18,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),
                          if (!_showAccessSetupPanel)
                            Semantics(
                              button: true,
                              label: talkBackText(
                                AppStrings.get('retry_camera'),
                                hint: AppStrings.get('retry_camera_hint'),
                              ),
                              excludeSemantics: true,
                              onTap: _isInitializing ? null : _initializeCamera,
                              child: ElevatedButton(
                                onPressed: _isInitializing
                                    ? null
                                    : _initializeCamera,
                                child: Text(AppStrings.get('retry_btn')),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                if (_isOverlayVisible)
                  Positioned.fill(
                    child: BlockSemantics(
                      blocking: true,
                      child: IgnorePointer(
                        child: Container(color: const Color(0x55000000)),
                      ),
                    ),
                  ),
                if (_showCapturedResultCard)
                  Positioned(
                    left: sideInset,
                    right: sideInset,
                    top: headerHeight + 24 + accuracyBannerHeight,
                    bottom: overlayBottom + testControlsInset,
                    child: _buildCapturedResultCard(),
                  ),
                if (_showCategorySelectionCard)
                  Positioned(
                    left: sideInset,
                    right: sideInset,
                    top: headerHeight + 24 + accuracyBannerHeight,
                    bottom: overlayBottom + testControlsInset,
                    child: _buildCategorySelectionCard(),
                  ),
                if (_showScanTipsOverlay)
                  Positioned.fill(child: _buildScanTipsOverlay()),
                // Old HoldToSpeakButton position removed (moved to bottom of stack)
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: ExcludeSemantics(
                    excluding: _isOverlayVisible,
                    child: Semantics(
                      sortKey: const OrdinalSortKey(1),
                      explicitChildNodes: true,
                      child: _buildGradientHeader(context),
                    ),
                  ),
                ),
                // HoldToSpeakButton is LAST so it renders on top of all overlays
                if (kCameraModelDevTools)
                  Positioned(
                    top: headerHeight + 8,
                    left: sideInset,
                    right: sideInset,
                    child: RepaintBoundary(
                      child: IgnorePointer(
                        child: Material(
                          color: const Color(0xE6111827),
                          borderRadius: BorderRadius.circular(12),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                            child: Text(
                              modelBanner,
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w800,
                                fontSize: 13,
                                height: 1.35,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                if (kCameraAccuracyTestMode)
                  Positioned(
                    left: sideInset,
                    right: sideInset,
                    bottom: bottomWhiteSectionHeight + 8,
                    child: RepaintBoundary(
                      child: Material(
                        color: _actualLocked
                            ? const Color(0xE8145A32)
                            : const Color(0xE6111827),
                        borderRadius: BorderRadius.circular(12),
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(10, 6, 6, 6),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      _actualParts.isEmpty
                                          ? (_actualLocked
                                                ? 'LOCKED empty — tap denoms first'
                                                : 'Expected: tap denoms, then Lock')
                                          : '${_actualLocked ? 'LOCKED' : 'Expected'}: ${_actualParts.map(ScanTestLog.actualLabel).join('+')}',
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                  TextButton(
                                    onPressed: () {
                                      setState(() {
                                        _actualLocked = !_actualLocked;
                                      });
                                    },
                                    child: Text(
                                      _actualLocked ? 'Unlock' : 'Lock',
                                    ),
                                  ),
                                  TextButton(
                                    onPressed: _actualParts.isEmpty
                                        ? null
                                        : () => unawaited(_undoScanActual()),
                                    child: const Text('Undo'),
                                  ),
                                  TextButton(
                                    onPressed: () =>
                                        unawaited(_markScanActual(const [])),
                                    child: const Text('Clear'),
                                  ),
                                  TextButton(
                                    onPressed: () => unawaited(
                                      _markScanActual(const ['none']),
                                    ),
                                    child: const Text('None'),
                                  ),
                                ],
                              ),
                              SizedBox(
                                height: 40,
                                child: RepaintBoundary(
                                  child: ListView.separated(
                                    scrollDirection: Axis.horizontal,
                                    itemCount: ScanTestLog.actualChoices
                                        .where((item) => item != 'none')
                                        .length,
                                    separatorBuilder: (_, _) =>
                                        const SizedBox(width: 6),
                                    itemBuilder: (context, index) {
                                      final choice = ScanTestLog.actualChoices
                                          .where((item) => item != 'none')
                                          .elementAt(index);
                                      return ActionChip(
                                        label: Text(
                                          ScanTestLog.actualLabel(choice),
                                        ),
                                        onPressed: () {
                                          final base =
                                              _actualParts.length == 1 &&
                                                  _actualParts.first == 'none'
                                              ? const <String>[]
                                              : _actualParts;
                                          unawaited(
                                            _markScanActual([...base, choice]),
                                          );
                                        },
                                      );
                                    },
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                if (kCameraAccuracyTestMode && _filterPreviewBytes != null)
                  Positioned(
                    right: sideInset,
                    bottom: bottomWhiteSectionHeight + 14 + 128,
                    child: FilledButton.icon(
                      onPressed: () {
                        setState(_clearFrozenPreview);
                        unawaited(_resumeLivePreview());
                      },
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.surface,
                        foregroundColor: AppColors.onSurfaceBrand,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 12,
                        ),
                      ),
                      icon: const Icon(Icons.videocam_outlined),
                      label: const Text(
                        'Live camera',
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 16,
                        ),
                      ),
                    ),
                  ),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: controlsBottom,
                  child: Semantics(
                    sortKey: const OrdinalSortKey(3),
                    container: true,
                    child: AppBottomChrome(
                      onBack: () => unawaited(_handleBackPressed()),
                      onHome: () => unawaited(_handleBackPressed()),
                      onBackToTop: () => unawaited(_focusCameraTop()),
                      mic: _voiceCommandsEnabled
                          ? HoldToSpeakButton(
                              isActive: _isPushToTalkActive,
                              isEnabled:
                                  _voiceCommandsEnabled &&
                                  _hasMicrophonePermission,
                              width: double.infinity,
                              disabledLabel: _voiceCommandsEnabled
                                  ? AppStrings.get(
                                      'voice_permission_required_label',
                                    )
                                  : AppStrings.get('voice_commands_off_label'),
                              disabledHint: _isMicrophonePermissionBlocked
                                  ? AppStrings.get(
                                      'voice_permission_blocked_hint',
                                    )
                                  : AppStrings.get(
                                      'voice_permission_required_hint',
                                    ),
                              onDisabledTap: _handleDisabledHoldToSpeakTap,
                              onLongPressStart: (_) =>
                                  unawaited(_startPushToTalk()),
                              onLongPressEnd: (_) =>
                                  unawaited(_stopPushToTalk()),
                              onLongPressCancel: () =>
                                  unawaited(_stopPushToTalk()),
                            )
                          : null,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _openSystemAppSettings() async {
    final opened = await openAppSettings();
    if (!mounted) return;
    final message = opened
        ? AppStrings.get('opened_app_settings')
        : AppStrings.get('unable_open_settings');
    showSightedSnackBar(context, message);
    await _speakFeedback(message, interrupt: true, paced: false);
  }

  bool get _exposureSupported => (_exposureMax - _exposureMin).abs() >= 0.05;

  Future<void> _applyTestExposureOffset([CameraController? controller]) async {
    if (!kCameraAccuracyTestMode) return;
    final active = controller ?? _controller;
    if (!_isCameraControllerReady(active)) return;
    try {
      if (!_exposureRangeKnown) {
        final min = await active!.getMinExposureOffset();
        final max = await active.getMaxExposureOffset();
        _exposureRangeKnown = true;
        if (mounted) {
          setState(() {
            _exposureMin = min;
            _exposureMax = max;
          });
        }
      }
      if (!_exposureSupported) return;
      final clamped = _filterExposure
          .clamp(_exposureMin, _exposureMax)
          .toDouble();
      await active!.setExposureOffset(clamped);
    } catch (e) {
      appLog('Test exposure offset failed: $e');
    }
  }

  void _queueExposureOffset(double value) {
    _filterExposure = value;
    _exposureApplyTimer?.cancel();
    _exposureApplyTimer = Timer(const Duration(milliseconds: 80), () {
      unawaited(_applyTestExposureOffset());
    });
  }

  /// Mirrors the branches in [_capturePhotoAndDetect] after inference.
  String _scanOutcome(CurrencyInferenceResult result) {
    if (!result.success || result.denominations.isEmpty) {
      if (_isInferenceTemporarilyUnavailable(result.message)) {
        return 'model unavailable';
      }
      if (_looksLikeNonCurrency(result.message)) return 'not money';
      return 'nothing detected';
    }
    if (result.confidence < _confidenceThreshold) return 'low confidence';
    return 'result shown';
  }

  /// Formats [_actualParts] the same way the CSV `expected` column stores it.
  String _storedExpectedFromParts(List<String> parts) {
    if (parts.isEmpty) return '';
    if (parts.length == 1 && parts.first == 'none') return 'none';
    return parts.join('+');
  }

  /// Dev scan log: every scan while the Test button is visible.
  void _logTestScan({
    required String trigger,
    required DownsampledRgbFrame frame,
    required CurrencyInferenceResult result,
    required int inferMs,
    required String outcome,
  }) {
    if (!kCameraModelDevTools) return;
    final detector = TfliteCurrencyDetector.instance;
    final models = detector.enabledModels;
    final using = models.map((model) => model.label).join(' + ');
    final report = result.modelReport;
    final controller = _controller;
    final stickyExpected =
        _actualLocked ? _storedExpectedFromParts(_actualParts) : '';
    final stickyParts = List<String>.from(_actualParts);
    unawaited(() async {
      try {
        final id = await ScanTestLog.instance.record(
          trigger: trigger,
          rgba: frame.rgba,
          width: frame.width,
          height: frame.height,
          rotation: controller?.description.sensorOrientation ?? 90,
          models: models,
          filtersOff: detector.bypassFilters,
          exposure: _filterExposure,
          brightness: _filterBrightness,
          contrast: _filterContrast,
          flashOn:
              _isCameraControllerReady(controller) &&
              controller!.value.flashMode == FlashMode.torch,
          outcome: outcome,
          result: result,
          inferMs: inferMs,
          modelReport: report == null || report.isEmpty
              ? 'Using: $using'
              : 'Using: $using\n$report',
          expected: stickyExpected,
        );
        if (!mounted || id <= 0) return;
        setState(() {
          _lastScanLogId = id;
          // Keep predetermined labels when locked; otherwise reset for
          // per-scan labeling (old behavior).
          _actualParts = _actualLocked ? stickyParts : <String>[];
          _scanLogPath = ScanTestLog.instance.csvPath;
        });
      } catch (e) {
        appLog('ScanTestLog failed: $e');
      }
    }());
  }

  Future<void> _clearScanLog() async {
    try {
      await ScanTestLog.instance.clear();
    } catch (e) {
      appLog('ScanTestLog clear failed: $e');
    }
    if (!mounted) return;
    setState(() {
      _lastScanLogId = null;
      if (!_actualLocked) {
        _actualParts = [];
      }
    });
  }

  Future<void> _markScanActual(List<String> parts) async {
    final stored = _storedExpectedFromParts(parts);
    setState(() => _actualParts = List<String>.from(parts));
    final id = _lastScanLogId;
    if (id == null) return;
    try {
      await ScanTestLog.instance.setExpected(id, stored);
    } catch (e) {
      appLog('ScanTestLog expected failed: $e');
    }
  }

  Future<void> _undoScanActual() async {
    if (_actualParts.isEmpty) return;
    await _markScanActual(_actualParts.sublist(0, _actualParts.length - 1));
  }

  Future<void> _resetTestFilter() async {
    _exposureApplyTimer?.cancel();
    setState(() {
      _filterExposure = 0;
      _filterBrightness = 0;
      _filterContrast = 1;
      _clearFrozenPreview();
    });
    await _applyTestExposureOffset();
  }

  Future<void> _applyTestModels(Set<CurrencyTestModel> models) async {
    if (models.isEmpty) return;
    setState(() => _testModelsLoading = true);
    try {
      await TfliteCurrencyDetector.instance.setEnabledModels(models);
    } catch (e) {
      appLog('Test model switch failed: $e');
    }
    if (!mounted) return;
    setState(() => _testModelsLoading = false);
  }

  Future<void> _openModelTestSheet() async {
    if (kCameraAccuracyTestMode) {
      await _applyTestExposureOffset();
    }
    ({int count, int bytes})? logStats;
    try {
      final path = await ScanTestLog.instance.prepare();
      logStats = await ScanTestLog.instance.stats();
      if (mounted && path != null) {
        setState(() => _scanLogPath = path);
      }
    } catch (e) {
      appLog('ScanTestLog prepare failed: $e');
    }
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      barrierColor: const Color(0x33000000),
      backgroundColor: AppColors.pageBackground,
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (sheetContext, setSheetState) {
            void refreshSheet() {
              if (mounted) setState(() {});
              setSheetState(() {});
            }

            Future<void> useModels(Set<CurrencyTestModel> models) async {
              await _applyTestModels(models);
              if (sheetContext.mounted) setSheetState(() {});
            }

            final detector = TfliteCurrencyDetector.instance;
            final enabled = detector.enabledModels;
            final loading = _testModelsLoading;

            return SafeArea(
              child: SizedBox(
                height: MediaQuery.sizeOf(sheetContext).height * 0.62,
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
                  children: [
                    Center(
                      child: Container(
                        width: 42,
                        height: 4,
                        margin: const EdgeInsets.only(bottom: 14),
                        decoration: BoxDecoration(
                          color: AppColors.hairline,
                          borderRadius: BorderRadius.circular(99),
                        ),
                      ),
                    ),
                    Text(
                      'Test models',
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w900,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Dev only. Default is Bills final + Coin. "Compare bills" runs Bills final and Bills v2 on the same photo: final gives the result, v2 is shown in the banner for comparison.',
                      style: TextStyle(
                        fontSize: 15,
                        height: 1.35,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      [
                        'Every scan is saved with its photo and boxes.',
                        if (logStats != null)
                          '${logStats!.count} scans, '
                              '${(logStats!.bytes / (1024 * 1024)).toStringAsFixed(1)} MB on this phone.',
                        if (_scanLogPath != null) 'Scan log: $_scanLogPath',
                      ].join('\n'),
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.35,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      onPressed: (logStats?.count ?? 0) == 0
                          ? null
                          : () async {
                              final confirmed = await showDialog<bool>(
                                context: sheetContext,
                                builder: (dialogContext) => AlertDialog(
                                  title: const Text('Clear scan logs?'),
                                  content: Text(
                                    'Deletes all ${logStats!.count} logged scans and their photos from this phone. Pull them to your PC first if you still need them.',
                                  ),
                                  actions: [
                                    TextButton(
                                      onPressed: () =>
                                          Navigator.pop(dialogContext, false),
                                      child: const Text('Cancel'),
                                    ),
                                    TextButton(
                                      onPressed: () =>
                                          Navigator.pop(dialogContext, true),
                                      child: const Text('Delete'),
                                    ),
                                  ],
                                ),
                              );
                              if (confirmed != true) return;
                              await _clearScanLog();
                              logStats = await ScanTestLog.instance.stats();
                              if (sheetContext.mounted) setSheetState(() {});
                            },
                      icon: const Icon(Icons.delete_outline_rounded),
                      label: const Text(
                        'Clear scan logs',
                        style: TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        _testShortcut(
                          label: 'Bills final + Coin',
                          onPressed: loading
                              ? null
                              : () => useModels({
                                  CurrencyTestModel.main,
                                  CurrencyTestModel.coin,
                                }),
                        ),
                        _testShortcut(
                          label: 'Bills v2 + Coin',
                          onPressed: loading
                              ? null
                              : () => useModels({
                                  CurrencyTestModel.billOld,
                                  CurrencyTestModel.coin,
                                }),
                        ),
                        _testShortcut(
                          label: 'Bills final only',
                          onPressed: loading
                              ? null
                              : () => useModels({CurrencyTestModel.main}),
                        ),
                        _testShortcut(
                          label: 'Bills v2 only',
                          onPressed: loading
                              ? null
                              : () => useModels({CurrencyTestModel.billOld}),
                        ),
                        _testShortcut(
                          label: 'Compare bills',
                          onPressed: loading
                              ? null
                              : () => useModels({
                                  CurrencyTestModel.main,
                                  CurrencyTestModel.billOld,
                                }),
                        ),
                        _testShortcut(
                          label: 'Coin only',
                          onPressed: loading
                              ? null
                              : () => useModels({CurrencyTestModel.coin}),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final model in CurrencyTestModel.values)
                          FilterChip(
                            label: Text(model.label),
                            selected: enabled.contains(model),
                            onSelected: loading
                                ? null
                                : (selected) {
                                    final next = Set<CurrencyTestModel>.of(
                                      detector.enabledModels,
                                    );
                                    if (selected) {
                                      next.add(model);
                                    } else if (next.length > 1) {
                                      next.remove(model);
                                    }
                                    unawaited(useModels(next));
                                  },
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text(
                        'Filters off (raw model output)',
                        style: TextStyle(fontWeight: FontWeight.w800),
                      ),
                      subtitle: const Text(
                        'Keeps every box at 50%+. Skips shape, crowd, and different-class overlap merges — NMS only.',
                      ),
                      value: detector.bypassFilters,
                      onChanged: (value) {
                        detector.bypassFilters = value;
                        refreshSheet();
                      },
                    ),
                    if (loading)
                      const Padding(
                        padding: EdgeInsets.only(top: 12),
                        child: LinearProgressIndicator(),
                      ),
                    if (detector.loadError != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                          'Model load error: ${detector.loadError}',
                          style: const TextStyle(
                            color: AppColors.danger,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    if (kCameraAccuracyTestMode) ...[
                      const SizedBox(height: 20),
                      Text(
                        'Filter',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w900,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        _exposureSupported
                            ? 'Exposure changes the live camera. Brightness and contrast tint the preview and the photo sent to the model.'
                            : 'This phone has no exposure control. Use brightness and contrast — the preview matches the photo sent to the model.',
                        style: TextStyle(
                          fontSize: 14,
                          height: 1.35,
                          fontWeight: FontWeight.w600,
                          color: AppColors.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 8),
                      _testSlider(
                        label: 'Exposure',
                        valueLabel: _filterExposure.toStringAsFixed(1),
                        value: _filterExposure
                            .clamp(_exposureMin, _exposureMax)
                            .toDouble(),
                        min: _exposureMin,
                        max: _exposureMax,
                        enabled: _exposureSupported,
                        onChanged: (value) {
                          _clearFrozenPreview();
                          _queueExposureOffset(value);
                          refreshSheet();
                        },
                      ),
                      _testSlider(
                        label: 'Brightness',
                        valueLabel: _filterBrightness.toStringAsFixed(2),
                        value: _filterBrightness,
                        min: -0.8,
                        max: 0.8,
                        onChanged: (value) {
                          _filterBrightness = value;
                          _clearFrozenPreview();
                          refreshSheet();
                        },
                      ),
                      _testSlider(
                        label: 'Contrast',
                        valueLabel: _filterContrast.toStringAsFixed(2),
                        value: _filterContrast,
                        min: 0.5,
                        max: 2,
                        onChanged: (value) {
                          _filterContrast = value;
                          _clearFrozenPreview();
                          refreshSheet();
                        },
                      ),
                      const SizedBox(height: 8),
                      OutlinedButton.icon(
                        onPressed: () async {
                          await _resetTestFilter();
                          if (sheetContext.mounted) setSheetState(() {});
                        },
                        icon: const Icon(Icons.restart_alt_rounded),
                        label: const Text(
                          'Reset filter',
                          style: TextStyle(fontWeight: FontWeight.w800),
                        ),
                      ),
                    ],
                    if (_modelAccuracyReport != null) ...[
                      const SizedBox(height: 16),
                      Text(
                        _modelAccuracyReport!,
                        style: TextStyle(
                          fontSize: 15,
                          height: 1.4,
                          fontWeight: FontWeight.w800,
                          color: AppColors.textPrimary,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _testShortcut({
    required String label,
    required VoidCallback? onPressed,
  }) {
    return FilledButton(
      onPressed: onPressed,
      style: FilledButton.styleFrom(
        backgroundColor: AppColors.navy,
        foregroundColor: Colors.white,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      ),
      child: Text(label, style: const TextStyle(fontWeight: FontWeight.w800)),
    );
  }

  Widget _testSlider({
    required String label,
    required String valueLabel,
    required double value,
    required double min,
    required double max,
    required ValueChanged<double> onChanged,
    bool enabled = true,
  }) {
    final safeMax = max <= min ? min + 0.01 : max;
    final safeValue = value.clamp(min, safeMax).toDouble();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  color: AppColors.textPrimary,
                ),
              ),
            ),
            Text(
              valueLabel,
              style: TextStyle(
                fontWeight: FontWeight.w800,
                color: AppColors.textSecondary,
              ),
            ),
          ],
        ),
        Slider(
          value: safeValue,
          min: min,
          max: safeMax,
          onChanged: enabled ? onChanged : null,
        ),
      ],
    );
  }

  Widget _buildGradientHeader(BuildContext context) {
    final topInset = MediaQuery.of(context).viewPadding.top;
    final isFlashOn = _controller?.value.flashMode == FlashMode.torch;

    return AnnotatedRegion(
      value: AppColors.statusBarLightIcons,
      child: Container(
        height: topInset + 68,
        padding: EdgeInsets.only(left: 4, right: 8, top: topInset),
        decoration: AppColors.headerDecoration,
        child: Semantics(
          container: true,
          explicitChildNodes: true,
          child: Row(
            children: [
              Expanded(
                child: Focus(
                  focusNode: _backButtonFocusNode,
                  child: Semantics(
                    sortKey: const OrdinalSortKey(1),
                    button: true,
                    header: true,
                    excludeSemantics: true,
                    label: talkBackText(
                      '${AppStrings.get('sonarsight_label')}. ${AppStrings.get('go_back_semantics')}',
                    ),
                    onTap: _handleBackPressed,
                    child: Row(
                      children: [
                        IconButton(
                          key: const Key('app_header_back'),
                          onPressed: _handleBackPressed,
                          icon: const Icon(
                            Icons.chevron_left_rounded,
                            color: Colors.white,
                            size: 34,
                          ),
                        ),
                        const SizedBox(width: 4),
                        const Flexible(
                          child: Text(
                            'SonarSight',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 22,
                              fontWeight: FontWeight.w900,
                              height: 1.1,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              if (kCameraModelDevTools)
                TextButton(
                  onPressed: _openModelTestSheet,
                  style: TextButton.styleFrom(
                    foregroundColor: const Color(0xFFFDE68A),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                  child: const Text(
                    'Test',
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
                  ),
                ),
              AppHeaderIconButton(
                sortKey: const OrdinalSortKey(2),
                icon: Icons.help_outline_rounded,
                semanticsLabel: AppStrings.get('scan_tips_button_a11y'),
                onTap: () {
                  unawaited(_presentScanTipsIfNeeded(force: true));
                },
              ),
              AppHeaderIconButton(
                sortKey: const OrdinalSortKey(3),
                icon: isFlashOn
                    ? Icons.flash_on_rounded
                    : Icons.flash_off_rounded,
                semanticsLabel: isFlashOn
                    ? AppStrings.get('flash_turn_off_a11y')
                    : AppStrings.get('flash_turn_on_a11y'),
                onTap: () {
                  unawaited(_handleFlashToggle());
                },
              ),
              AppHeaderIconButton(
                sortKey: const OrdinalSortKey(4),
                icon: Icons.flag_outlined,
                semanticsLabel: AppStrings.get('report_issue_semantics'),
                onTap: () {
                  unawaited(_openReportScreen());
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}
