import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../database/database_helper.dart';
import '../services/global_voice_router.dart';
import '../services/report_service.dart';
import '../services/accessible_announce.dart';
import '../services/tts_message_helper.dart';
import '../services/tts_service.dart';
import '../services/voice_command_service.dart';
import '../services/voice_interaction_helper.dart';
import '../services/voice_screen_guide.dart';
import '../theme/app_theme.dart';
import '../utils/app_strings.dart';
import '../widgets/app_chrome.dart';
import '../widgets/hold_to_speak_button.dart';
import '../widgets/rear_camera_capture.dart';
import '../widgets/responsive_content.dart';

enum _ReportMode { chooser, feedback, counterfeit }

/// Visible outcome of a submit attempt. Every state here is rendered as
/// on-screen text as well as spoken, so users with TTS off still get the
/// result (WCAG 1.2.x, 4.1.3 / REQ-82).
enum _SubmitOutcome { sending, sent, queued, failed, rateLimited }

/// Which required control failed validation, so the error can be shown next
/// to that control instead of only being spoken (WCAG 3.3.1).
enum _ReportField { category, details, denomination, barangay, contact }

enum _StoryEditIntent { none, append, replace }

enum _ReportOverlay { none, barangay, money }

enum _CounterfeitAsk {
  denom,
  barangay,
  venue,
  extrasOffer,
  extrasWhich,
  story,
  phone,
  send,
}

/// Stored when the user skips barangay. Never substitute a real barangay
/// such as Poblacion — that would skew PDAO hotspot counts.
const String kUnknownBarangayStored = 'Hindi alam';
const String _unknownBarangayStored = kUnknownBarangayStored;

const List<String> _valenzuelaBarangays = [
  'Arkong Bato',
  'Bagbaguin',
  'Balangkas',
  'Bignay',
  'Bisig',
  'Canumay East',
  'Canumay West',
  'Coloong',
  'Dalandanan',
  'Gen. T. de Leon',
  'Isla',
  'Karuhatan',
  'Lawang Bato',
  'Lingunan',
  'Mabolo',
  'Malanday',
  'Malinta',
  'Mapulang Lupa',
  'Marulas',
  'Maysan',
  'Palasan',
  'Parada',
  'Pariancillo Villa',
  'Paso de Blas',
  'Pasolo',
  'Poblacion',
  'Polo',
  'Punturin',
  'Rincon',
  'Tagalag',
  'Ugong',
  'Veinte Reales',
  'Wawang Pulo',
];

class _DenomOption {
  const _DenomOption({required this.value, required this.kind});

  final int value;
  final String kind;

  String get key => '$value|$kind';
  String get displayLabel => localizedLabel(false);
  String get speechLabel => '$value Pesos';

  String localizedLabel(bool isTl) {
    if (kind == 'coin' && value == 20) {
      return isTl ? '₱20 Coin' : '₱20 Coin';
    }
    return '₱$value';
  }

  /// Spoken / TalkBack name without currency symbols (WCAG 1.1.1 / 4.1.2).
  String get accessibleLabel {
    if (kind == 'coin' && value == 20) {
      return AppStrings.get('report_denom_coin_20_a11y');
    }
    return AppStrings.get(
      'report_denom_pesos_a11y',
      params: {'value': '$value'},
    );
  }

  String headerLabel(bool isTl) => localizedLabel(isTl);
}

class _ReportItem {
  _ReportItem({
    required this.denomination,
    required this.kind,
    required this.quantity,
  });

  final int denomination;
  final String kind;
  int quantity;

  String get key => '$denomination|$kind';

  Map<String, dynamic> toPayload() => {
    'denomination': denomination,
    'instrument_type': kind,
    'quantity': quantity,
  };
}

/// Matches web admin `user_reports.category`.
class _FeedbackCategoryOption {
  const _FeedbackCategoryOption({
    required this.slug,
    required this.labelKey,
    required this.hintKey,
    required this.voiceNumber,
  });

  final String slug;
  final String labelKey;
  final String hintKey;
  final int voiceNumber;
}

const List<_FeedbackCategoryOption> _feedbackCategoryOptions = [
  _FeedbackCategoryOption(
    slug: 'bug',
    labelKey: 'report_cat_bug',
    hintKey: 'report_cat_bug_hint',
    voiceNumber: 1,
  ),
  _FeedbackCategoryOption(
    slug: 'suggestion',
    labelKey: 'report_cat_suggestion',
    hintKey: 'report_cat_suggestion_hint',
    voiceNumber: 2,
  ),
  _FeedbackCategoryOption(
    slug: 'usability',
    labelKey: 'report_cat_usability',
    hintKey: 'report_cat_usability_hint',
    voiceNumber: 3,
  ),
  _FeedbackCategoryOption(
    slug: 'general',
    labelKey: 'report_cat_general',
    hintKey: 'report_cat_general_hint',
    voiceNumber: 4,
  ),
];

class ReportScreen extends StatefulWidget {
  final String? initialCategory;
  final String? sourceScreen;
  final String? initialDenomination;
  final String? initialUtterance;

  /// False when the opener already spoke the entry line, so the screen does not
  /// repeat it. Keeping this to a single utterance is the whole point.
  final bool announceOnOpen;

  const ReportScreen({
    super.key,
    this.initialCategory,
    this.sourceScreen,
    this.initialDenomination,
    this.initialUtterance,
    this.announceOnOpen = true,
  });

  /// Opens report and skips the chooser when [utterance] is fake money / scam.
  static Future<void> openFromVoice(
    BuildContext context, {
    required String sourceScreen,
    String? utterance,
    String? initialDenomination,
    bool announceOnOpen = true,
  }) async {
    final category = (utterance == null || utterance.trim().isEmpty)
        ? null
        : VoiceCommandParser.reportScreenCategoryForUtterance(utterance);
    final seededItems = (utterance == null || utterance.trim().isEmpty)
        ? const <_ReportItem>[]
        : _CounterfeitNlu.parse(utterance, extractItems: true).items;
    final goToFakeMoney =
        category == VoiceCommandParser.counterfeitCategoryLabel ||
        (initialDenomination ?? '').trim().isNotEmpty ||
        seededItems.isNotEmpty;
    final goToAppFeedback = !goToFakeMoney &&
        category != null &&
        category != VoiceCommandParser.counterfeitCategoryLabel;
    final prompt = goToFakeMoney
        ? (seededItems.isNotEmpty
            ? '${spokenReportQty(value: seededItems.first.denomination, count: seededItems.first.quantity)}. ${AppStrings.get('report_ask_barangay')}'
            : AppStrings.get('report_entry_counterfeit'))
        : (goToAppFeedback
            ? '${AppStrings.get('report_feedback_label')}. ${AppStrings.get('report_entry_feedback')}'
            : AppStrings.get('report_entry_chooser'));
    if (announceOnOpen) {
      try {
        unawaited(speakAccessible(prompt, context: context, interrupt: true));
      } catch (_) {}
    }
    if (!context.mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ReportScreen(
          sourceScreen: sourceScreen,
          initialCategory: category,
          initialDenomination: initialDenomination,
          initialUtterance: utterance,
          announceOnOpen: false,
        ),
      ),
    );
  }

  @override
  State<ReportScreen> createState() => _ReportScreenState();
}

class _ReportScreenState extends State<ReportScreen> {
  static const List<_DenomOption> _billOptions = [
    _DenomOption(value: 1000, kind: 'note'),
    _DenomOption(value: 500, kind: 'note'),
    _DenomOption(value: 200, kind: 'note'),
    _DenomOption(value: 100, kind: 'note'),
    _DenomOption(value: 50, kind: 'note'),
    _DenomOption(value: 20, kind: 'note'),
  ];
  static const List<_DenomOption> _coinOptions = [
    _DenomOption(value: 20, kind: 'coin'),
    _DenomOption(value: 10, kind: 'coin'),
    _DenomOption(value: 5, kind: 'coin'),
    _DenomOption(value: 1, kind: 'coin'),
  ];
  static const String _otherVenue = 'Iba pa';
  static const List<String> _locationTypes = [
    'Palengke',
    'Tindahan',
    'Mall',
    'Transport',
    'Bahay',
    _otherVenue,
  ];
  static const List<String> _whenKeys = [
    'today',
    'yesterday',
    'this_week',
    'not_sure',
  ];

  final VoiceCommandService _voice = VoiceCommandService();
  final TextEditingController _feedbackDetailsController =
      TextEditingController();
  final TextEditingController _incidentNotesController =
      TextEditingController();
  final TextEditingController _reporterNameController = TextEditingController();
  final TextEditingController _contactPhoneController = TextEditingController();

  /// Free text for the "Iba pa" venue, so places outside the four presets can
  /// still be reported.
  final TextEditingController _venueOtherController = TextEditingController();
  final TextEditingController _placeDetailController = TextEditingController();
  final Map<String, _ReportItem> _items = {};

  bool _isVoiceReady = false;
  bool _voiceCommandsEnabled = true;
  bool _isPushToTalkActive = false;
  final ValueNotifier<bool> _pttActive = ValueNotifier<bool>(false);
  _ReportOverlay _activeOverlay = _ReportOverlay.none;
  bool _heardSpeechThisPress = false;
  bool _isSubmitting = false;
  bool _isDictating = false;
  bool _openedIntakeThisListen = false;
  bool _extrasOfferResolved = false;
  bool _extrasWhichPending = false;
  bool _acceptingStory = false;
  bool _whenResolved = false;
  bool _venueResolved = false;
  bool _placeResolved = false;
  bool _photoResolved = false;
  bool _privacyResolved = false;
  bool _ttsEnabled = true;
  bool _isTtsReady = false;
  bool _isLoading = true;
  bool _isAnonymous = true;
  bool _pendingSubmitConfirm = false;
  String _userName = 'User';
  String _venueType = '';
  String _barangay = '';
  String _whenHappened = '';
  Uint8List? _evidenceJpeg;
  String? _statusMessage;
  String? _lastSpokenMessage;
  DateTime? _lastSpokenAt;
  int _speakRequestId = 0;
  String _lastSpokenForLog = '';
  _ReportMode _mode = _ReportMode.chooser;
  _StoryEditIntent _pendingStoryEdit = _StoryEditIntent.none;
  String? _pendingLeaveDest;
  String _voiceTranscript = '';
  String _pttSessionBuffer = '';
  String? _feedbackCategorySlug;
  bool _feedbackUsedVoice = false;
  bool _feedbackUsedTyped = false;
  _SubmitOutcome? _submitOutcome;
  String? _submittedCaseNumber;
  String? _correctingCaseNumber;

  /// Overrides the failure banner body so the visible text matches what was
  /// spoken (e.g. a network error vs a generic send failure).
  String? _submitFailureBody;
  final Set<_ReportField> _fieldErrors = <_ReportField>{};

  /// Focus lands here whenever the mode changes, so TalkBack starts at the
  /// current question instead of an arbitrary node (WCAG 2.4.3).
  final FocusNode _askCardFocusNode = FocusNode(debugLabel: 'reportAskCard');
  final FocusNode _venueHeaderFocusNode = FocusNode(
    debugLabel: 'reportVenueHeader',
  );
  final ScrollController _formScrollController = ScrollController();
  final FocusNode _headerFocusNode = FocusNode(debugLabel: 'reportHeader');
  final GlobalKey _venueSectionKey = GlobalKey();

  static const Duration _ttsDuplicateCooldown = Duration(milliseconds: 1200);

  bool get _opensCounterfeitFirst =>
      widget.initialCategory == VoiceCommandParser.counterfeitCategoryLabel ||
      (widget.initialDenomination ?? '').trim().isNotEmpty ||
      ((widget.initialUtterance ?? '').trim().isNotEmpty &&
          VoiceCommandParser.isFakeMoneyReportIntent(
            widget.initialUtterance ?? '',
          ));

  List<_ReportItem> get _selectedItems {
    final list = _items.values.where((item) => item.quantity > 0).toList()
      ..sort((a, b) => b.denomination.compareTo(a.denomination));
    return list;
  }

  String get _feedbackLabel => AppStrings.get('report_feedback_label');

  String get _counterfeitLabel => AppStrings.get('report_counterfeit_label');

  String get _selectDenomMessage =>
      AppStrings.get('report_select_denom_barangay');

  @override
  void initState() {
    super.initState();
    unawaited(_bootstrap());
  }

  @override
  void dispose() {
    _feedbackDetailsController.dispose();
    _incidentNotesController.dispose();
    _reporterNameController.dispose();
    _contactPhoneController.dispose();
    _venueOtherController.dispose();
    _placeDetailController.dispose();
    _askCardFocusNode.dispose();
    _venueHeaderFocusNode.dispose();
    _formScrollController.dispose();
    _headerFocusNode.dispose();
    _pttActive.dispose();
    unawaited(cancelAccessibleSpeech());
    _voice.stop();
    super.dispose();
  }

  Future<void> _bootstrap() async {
    // Show the chooser from local profile. Do not wait on STT/TTS — those
    // engines can hang with no timeout on some phones.
    await _loadUserProfile();
    if (!mounted) return;
    setState(() => _isLoading = false);

    unawaited(_initializeVoice());
    await _initializeTts();
    if (!mounted) return;

    if (_opensCounterfeitFirst) {
      await _openCounterfeitIntake(announce: widget.announceOnOpen);
      return;
    }
    final initialFeedbackSlug = _slugFromCategoryLabel(widget.initialCategory);
    if (initialFeedbackSlug != null) {
      await _openFeedback(
        preselectedSlug: initialFeedbackSlug,
        announce: widget.announceOnOpen,
      );
      return;
    }
    if (widget.announceOnOpen) {
      await _announceAccessible(
        '${AppStrings.get('open_report')} ${AppStrings.get('report_entry_chooser')}',
        interrupt: true,
      );
    }
  }

  Future<void> _initializeTts() async {
    try {
      await TtsService.instance.initialize().timeout(
        const Duration(seconds: 5),
      );
      _ttsEnabled = TtsService.instance.isEnabled;
      _isTtsReady = TtsService.instance.isReady;
    } catch (_) {
      _isTtsReady = false;
    }
  }

  Future<void> _initializeVoice() async {
    _voiceCommandsEnabled = await DatabaseHelper.instance
        .getVoiceCommandsEnabled();
    if (!_voiceCommandsEnabled) {
      _isVoiceReady = false;
      await _voice.stop();
      if (mounted) setState(() {});
      return;
    }
    _isVoiceReady = await _voice.initialize();
    if (mounted) setState(() {});
  }

  Future<void> _loadUserProfile() async {
    try {
      final profile = await DatabaseHelper.instance.getFirstUser();
      final phone = await DatabaseHelper.instance.getContactPhone();
      if (!mounted) return;
      final name = profile?.name.trim().isNotEmpty == true
          ? profile!.name.trim()
          : AppStrings.get('report_default_reporter');
      setState(() {
        _userName = name;
        _reporterNameController.text = name;
        if (phone.isNotEmpty) {
          _contactPhoneController.text = phone;
        }
      });
    } catch (_) {}
  }

  Future<void> _speakFeedback(String message, {bool interrupt = true}) async {
    final text = compactTtsMessage(message);
    final effectiveInterrupt =
        interrupt || TtsOpeningGuard.consumeUserInteractionInterrupt();
    if (TtsOpeningGuard.shouldSuppress(
      text: text,
      interrupt: effectiveInterrupt,
    )) {
      return;
    }
    if (text.isEmpty) return;
    _lastSpokenForLog = text;
    if (!isScreenReaderEnabled() && (!_isTtsReady || !_ttsEnabled)) return;
    debugPrint('[VOICE][Report] app responds="$text"');
    final now = DateTime.now();
    if (!effectiveInterrupt &&
        _lastSpokenMessage == text &&
        _lastSpokenAt != null &&
        now.difference(_lastSpokenAt!) < _ttsDuplicateCooldown) {
      return;
    }
    final requestId = ++_speakRequestId;
    try {
      if (effectiveInterrupt) TtsOpeningGuard.clear();
      if (!mounted || requestId != _speakRequestId) return;
      if (!isScreenReaderEnabled() && !_isTtsReady) return;
      TtsOpeningGuard.beginIfOpening(text);
      if (effectiveInterrupt) {
        await TtsService.instance.stop();
        if (!mounted || requestId != _speakRequestId) return;
      }
      await speakAccessible(
        text,
        context: context,
        interrupt: effectiveInterrupt,
      );
      if (requestId != _speakRequestId) return;
      _lastSpokenMessage = text;
      _lastSpokenAt = DateTime.now();
    } catch (_) {
      TtsOpeningGuard.clear();
    }
  }

  Future<void> _announceAccessible(
    String message, {
    bool interrupt = true,
  }) async {
    _lastSpokenForLog = compactTtsMessage(message);
    await speakAccessible(message, context: context, interrupt: interrupt);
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

  Future<void> _finishLocalVoiceCommand(
    String heard,
    String action,
    Future<void> Function() work, {
    String routeType = 'LOCAL_REGEX',
  }) async {
    await _stopPushToTalk();
    if (!mounted) return;
    _lastSpokenForLog = '';
    await work();
    _logLocalVoiceSummary(heard, action, routeType: routeType);
  }

  /// Always announces submit outcomes via the unified speech router.
  Future<void> _announceSubmitCritical(String message) async {
    if (!mounted) return;
    await speakAccessible(message, context: context, interrupt: true);
  }

  String get _networkFailureSpeech => AppStrings.get('report_network_failure');

  /// Moves TalkBack to the current question after the body swaps out.
  void _focusAskCard() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _askCardFocusNode.requestFocus();
    });
  }

  /// Records a validation failure so it renders as visible text on the
  /// offending control, then speaks the same message (WCAG 3.3.1 + 1.2.x).
  Future<void> _failValidation(
    Set<_ReportField> fields,
    String spokenMessage,
  ) async {
    setState(() {
      _pendingSubmitConfirm = false;
      _fieldErrors
        ..clear()
        ..addAll(fields);
    });
    await _announceAccessible(spokenMessage, interrupt: true);
  }

  String? _errorTextFor(_ReportField field) {
    if (!_fieldErrors.contains(field)) return null;
    switch (field) {
      case _ReportField.category:
        return AppStrings.get('report_error_no_category');
      case _ReportField.details:
        return AppStrings.get('report_error_no_details');
      case _ReportField.denomination:
        return AppStrings.get('report_error_no_denom');
      case _ReportField.barangay:
        return AppStrings.get('report_error_no_barangay');
      case _ReportField.contact:
        return AppStrings.get('report_error_no_phone');
    }
  }

  String? _slugFromCategoryLabel(String? label) {
    if (label == null || label.trim().isEmpty) return null;
    if (label == VoiceCommandParser.counterfeitCategoryLabel) return null;
    final lower = label.trim().toLowerCase();
    if (lower.contains('bug') || lower.contains('error')) return 'bug';
    if (lower.contains('suggest')) return 'suggestion';
    if (lower.contains('usabil') || lower.contains('access')) {
      return 'usability';
    }
    if (lower.contains('general') ||
        lower.contains('other') ||
        lower.contains('performance')) {
      return 'general';
    }
    return null;
  }

  /// App-problem / feedback form (not fake-money). Works from chooser or
  /// while already on the Report screen.
  bool _isAppFeedbackChoice(String heard) {
    if (VoiceCommandParser.isFakeMoneyReportIntent(heard)) return false;
    return RegExp(
      r'\b('
      r'feedback|bug|app|application|suggestion|feature|'
      r'usability|accessibility|crash|layout'
      r')\b',
      caseSensitive: false,
    ).hasMatch(heard);
  }

  _FeedbackCategoryOption? _feedbackCategoryOptionForSlug(String? slug) {
    if (slug == null) return null;
    for (final option in _feedbackCategoryOptions) {
      if (option.slug == slug) return option;
    }
    return null;
  }

  String _localizedFeedbackCategoryLabel(String slug) {
    final option = _feedbackCategoryOptionForSlug(slug);
    if (option == null) return slug;
    return AppStrings.get(option.labelKey);
  }

  String _feedbackScreenLabel() {
    final raw = (widget.sourceScreen ?? '').trim();
    return raw.isEmpty ? 'App' : raw;
  }

  Future<void> _selectFeedbackCategory(
    String slug, {
    bool announce = true,
  }) async {
    if (_feedbackCategorySlug == slug) return;
    setState(() {
      _feedbackCategorySlug = slug;
      _pendingSubmitConfirm = false;
      _fieldErrors.remove(_ReportField.category);
      _isDictating = _feedbackDetailsController.text.trim().isEmpty;
    });
    if (!announce) return;
    await _announceAccessible(
      AppStrings.get(
        'report_cat_selected_next',
        params: {'category': _localizedFeedbackCategoryLabel(slug)},
      ),
      interrupt: true,
    );
  }

  bool _isExplicitFeedbackCategoryUtterance(String text) {
    if (RegExp(
      r'^(?:category\s+)?([1-4]|one|two|three|four)\b',
    ).hasMatch(text)) {
      return true;
    }
    if (RegExp(
      r'^(bug|suggestion|usability|general|suhestiyon|mungkahi|ideya)\b',
    ).hasMatch(text)) {
      return true;
    }
    final words = text.split(RegExp(r'\s+')).where((word) => word.isNotEmpty);
    return words.length <= 4 &&
        VoiceCommandParser.parseReportCategory(text) != null;
  }

  Future<bool> _trySelectFeedbackCategoryFromVoice(String utterance) async {
    final text = VoiceCommandParser.normalize(utterance);
    if (text.isEmpty) return false;
    if (_feedbackCategorySlug != null &&
        !_isExplicitFeedbackCategoryUtterance(text)) {
      return false;
    }

    final parsed = VoiceCommandParser.parseReportCategory(text);
    if (parsed != null &&
        parsed != VoiceCommandParser.counterfeitCategoryLabel) {
      final slug = _slugFromCategoryLabel(parsed);
      if (slug != null) {
        await _selectFeedbackCategory(slug);
        return true;
      }
    }

    for (final option in _feedbackCategoryOptions) {
      if (RegExp('\\b${option.slug}\\b').hasMatch(text)) {
        await _selectFeedbackCategory(option.slug);
        return true;
      }
    }
    return false;
  }

  String _feedbackContentForSubmit() {
    return _feedbackDetailsController.text.trim();
  }

  String _feedbackUserContext() {
    if (_feedbackUsedVoice && _feedbackUsedTyped) return 'Voice and typed';
    if (_feedbackUsedVoice) return 'Voice dictation';
    if (_feedbackUsedTyped) return 'Typed';
    return 'Category only';
  }

  Future<void> _openFeedback({
    String? preselectedSlug,
    bool announce = true,
  }) async {
    setState(() {
      _mode = _ReportMode.feedback;
      _isDictating = preselectedSlug != null;
      _statusMessage = null;
      _feedbackUsedVoice = false;
      _feedbackUsedTyped = false;
      _pendingSubmitConfirm = false;
      _feedbackCategorySlug = preselectedSlug;
      _pendingStoryEdit = _StoryEditIntent.none;
      _submitOutcome = null;
      _submitFailureBody = null;
      _fieldErrors.clear();
      _feedbackDetailsController.clear();
      // Keep fake-money notes off the app-feedback form.
      _incidentNotesController.clear();
    });
    if (!announce) {
      _focusAskCard();
      return;
    }
    // Screen reader: announce once, then focus without a second reading.
    // Sighted TTS: announce, then move focus for consistency.
    if (preselectedSlug != null) {
      await _announceAccessible(
        AppStrings.get(
          'report_cat_selected_next',
          params: {
            'category': _localizedFeedbackCategoryLabel(preselectedSlug),
          },
        ),
        interrupt: true,
      );
    } else {
      await _announceAccessible(
        '$_feedbackLabel. ${AppStrings.get('report_entry_feedback')}',
        interrupt: true,
      );
    }
    if (!isScreenReaderEnabled()) {
      _focusAskCard();
    }
  }

  Future<void> _openCounterfeitIntake({bool announce = true}) async {
    _openedIntakeThisListen = true;
    setState(() {
      _mode = _ReportMode.counterfeit;
      _isDictating = false;
      _extrasOfferResolved = false;
      _extrasWhichPending = false;
      _acceptingStory = false;
      _whenResolved = false;
      _venueResolved = false;
      _placeResolved = false;
      _photoResolved = false;
      _privacyResolved = false;
      _isAnonymous = true;
      _statusMessage = null;
      _venueType = '';
      _barangay = '';
      _whenHappened = '';
      _evidenceJpeg = null;
      _voiceTranscript = '';
      _pttSessionBuffer = '';
      _isAnonymous = true;
      _incidentNotesController.clear();
      _feedbackDetailsController.clear();
      _venueOtherController.clear();
      _placeDetailController.clear();
      _submittedCaseNumber = null;
      _correctingCaseNumber = null;
      _items.clear();
      _pendingSubmitConfirm = false;
      _pendingStoryEdit = _StoryEditIntent.none;
      _submitOutcome = null;
      _submitFailureBody = null;
      _fieldErrors.clear();
    });
    _seedInitialDenomination();
    if (mounted) setState(() {});
    if (!announce) {
      _focusAskCard();
      return;
    }
    // Announce first. Focusing under TalkBack would re-read the ask card.
    await _announceAccessible(
      _items.isEmpty
          ? '$_counterfeitLabel. ${AppStrings.get('report_entry_counterfeit')}'
          : '${AppStrings.get('report_heard_ok')} ${_nextAsk()}',
      interrupt: true,
    );
    if (!isScreenReaderEnabled()) {
      _focusAskCard();
    }
  }

  void _seedInitialDenomination() {
    final seed = [
      widget.initialDenomination ?? '',
      widget.initialUtterance ?? '',
    ].where((part) => part.trim().isNotEmpty).join(' ');
    if (seed.isEmpty) return;
    final parsed = _CounterfeitNlu.parse(seed, extractItems: true);
    if (parsed.items.isEmpty && parsed.barangay == null) return;
    for (final item in parsed.items) {
      _items[item.key] = item;
    }
    if (parsed.barangay != null) {
      _barangay = _canonicalBarangay(parsed.barangay!);
    }
    if (parsed.venue != null) {
      _venueType = parsed.venue!;
      _venueResolved = true;
    }
    final whenKey = VoiceCommandParser.parseReportWhenKey(seed);
    if (whenKey != null) {
      _whenHappened = whenKey;
      _whenResolved = true;
    }
  }

  Future<void> _goBack() async {
    if (!mounted) return;
    if (_activeOverlay != _ReportOverlay.none) {
      Navigator.of(context).pop();
      unawaited(
        _announceAccessible(
          AppStrings.get('sheet_closed'),
          interrupt: true,
        ),
      );
      return;
    }
    if (_pendingLeaveDest == 'back') {
      await _leaveNow();
      return;
    }
    if (_hasUnsavedWork) {
      await _requestLeaveConfirm('back');
      return;
    }
    await _leaveNow();
  }

  bool get _hasUnsavedWork {
    if (_mode == _ReportMode.chooser) return false;
    if (_submitOutcome == _SubmitOutcome.sent ||
        _submitOutcome == _SubmitOutcome.queued) {
      return false;
    }
    if (_mode == _ReportMode.feedback) {
      return _feedbackCategorySlug != null ||
          _feedbackDetailsController.text.trim().isNotEmpty;
    }
    return _items.isNotEmpty ||
        _barangay.trim().isNotEmpty ||
        _incidentNotesController.text.trim().isNotEmpty ||
        _venueType.isNotEmpty ||
        _placeDetailController.text.trim().isNotEmpty ||
        _evidenceJpeg != null ||
        _whenResolved ||
        _venueResolved ||
        _placeResolved ||
        _photoResolved ||
        _privacyResolved ||
        !_isAnonymous;
  }

  bool _navWouldAbandon(String dest) {
    return dest == 'home' || dest == 'exit' || dest == 'back';
  }

  Future<void> _requestLeaveConfirm(String dest) async {
    setState(() => _pendingLeaveDest = dest);
    unawaited(
      _announceAccessible(
        confirmDialogSpeech(
          title: AppStrings.get('report_leave_title'),
          message: AppStrings.get('report_leave_body'),
          cancelLabel: AppStrings.get('report_leave_stay'),
          confirmLabel: AppStrings.get('report_leave_confirm'),
        ),
        interrupt: true,
      ),
    );
  }

  Future<void> _leaveNow() async {
    final dest = _pendingLeaveDest;
    if (mounted) {
      setState(() => _pendingLeaveDest = null);
    }
    if (dest != null && dest != 'back') {
      await handleGlobalNavDestination(context, dest);
      return;
    }
    if (!mounted) return;
    if (_mode != _ReportMode.chooser) {
      setState(() {
        _mode = _ReportMode.chooser;
        _isDictating = false;
        _statusMessage = null;
        _pendingSubmitConfirm = false;
        _pendingStoryEdit = _StoryEditIntent.none;
        _feedbackCategorySlug = null;
        _feedbackUsedVoice = false;
        _feedbackUsedTyped = false;
        _feedbackDetailsController.clear();
        _incidentNotesController.clear();
        _submitOutcome = null;
        _submitFailureBody = null;
        _fieldErrors.clear();
      });
      speakActionConfirmation(
        '${AppStrings.get('report_entry_chooser')} ${AppStrings.get('back_button')}',
      );
      return;
    }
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
      leave: navigator.pop,
    );
  }

  String _mergeTranscript(String existing, String incoming) {
    final next = incoming.trim();
    if (next.isEmpty) return existing.trim();
    final prev = existing.trim();
    if (prev.isEmpty) return next;
    if (next.startsWith(prev) || next.contains(prev)) return next;
    if (prev.contains(next)) return prev;
    return '$prev $next';
  }

  Future<void> _startPushToTalk() async {
    _heardSpeechThisPress = false;
    _pttSessionBuffer = '';
    _openedIntakeThisListen = false;
    final started = await VoiceInteractionHelper.runPushToTalkSession(
      voiceCommandsEnabled: _voiceCommandsEnabled,
      isPushToTalkActive: () => _isPushToTalkActive,
      setPushToTalkActive: (active) {
        _pttActive.value = active;
        if (mounted) setState(() => _isPushToTalkActive = active);
      },
      voice: _voice,
      stopTts: TtsService.instance.stop,
      ensureVoiceReady: () async {
        if (_isVoiceReady) return true;
        final ok = await _voice.initialize(
          onPermissionExplain: (_) async {
            await _announceAccessible(
              AppStrings.get('mic_required_msg'),
              interrupt: true,
            );
          },
        );
        if (mounted) setState(() => _isVoiceReady = ok);
        return ok;
      },
      listenOnce: _startVoiceCommand,
      isMounted: () => mounted,
    );
    if (!mounted) return;
    await _stopPushToTalk();
    if (!started) {
      await _announceAccessible(
        AppStrings.get('mic_start_failed'),
        interrupt: true,
      );
    }
  }

  Future<void> _stopPushToTalk() async {
    final wasActive =
        _isPushToTalkActive || _voice.isListening || _heardSpeechThisPress;
    await VoiceInteractionHelper.endPushToTalkSession(
      wasActive: wasActive,
      setPushToTalkActive: (active) {
        _pttActive.value = active;
        if (mounted) setState(() => _isPushToTalkActive = active);
      },
      stopVoice: _voice.stop,
      voice: _voice,
      heardSpeechThisPress: _heardSpeechThisPress,
      speakNoSpeech: () =>
          _announceAccessible(AppStrings.get('no_speech_detected')),
      onResetHeardSpeech: () => _heardSpeechThisPress = false,
    );
  }

  bool _isWholeUtteranceExitCommand(String utterance) {
    final heard = VoiceCommandParser.normalize(utterance).trim();
    return VoiceCommandParser.isExitAppCommand(heard) ||
        RegExp(
          r'^(go back|back|balik|cancel|kansela|home|go home|main menu)$',
          caseSensitive: false,
        ).hasMatch(heard);
  }

  bool _isHomeExitCommand(String utterance) {
    final heard = VoiceCommandParser.normalize(utterance).trim();
    return RegExp(
      r'^(home|go home|main menu)$',
      caseSensitive: false,
    ).hasMatch(heard);
  }

  bool _isAnonymousCommand(String utterance) {
    final heard = VoiceCommandParser.normalize(utterance).trim();
    return RegExp(
      r'^(anonymous|anonymously|itago(\s+ang)?\s+pangalan|'
      r'hide(\s+my)?\s+name|walang\s+pangalan|walang\s+numero|'
      r'huwag(\s+nang)?(\s+iwan)?(\s+ang)?(\s+numero)?)$',
    ).hasMatch(heard);
  }

  bool _isAssistanceCommand(String utterance) {
    final heard = VoiceCommandParser.normalize(utterance).trim();
    return RegExp(
      r'^(pdao|humingi(\s+ng)?\s+tulong|hingi(\s+ng)?\s+tulong|'
      r'need\s+assistance|seek\s+help|assistance|help\s+me|'
      r'iwan(\s+ang)?\s+(numero|contact|telepono)|'
      r'leave(\s+my)?\s+(number|contact)|contact\s+me)$',
    ).hasMatch(heard);
  }

  bool _isNextStepCommand(String utterance) {
    final heard = VoiceCommandParser.normalize(utterance).trim();
    return RegExp(
      r'^(next|next step|continue|sunod|susunod|continue po|'
      r'done|i am done|im done|i m done|tapos|tapos na|tapos na po)$',
    ).hasMatch(heard);
  }

  /// Opens the denomination sheet by voice, e.g. "pumili ng pera", "money".
  bool _isMoneyPickerCommand(String utterance) {
    final heard = VoiceCommandParser.normalize(utterance).trim();
    return RegExp(
      r'^((pumili|pili)(\s+ng)?\s+(pera|barya)|pera|money|barya|'
      r'(select|choose|pick)\s+(money|bill|bills)|denomination)$',
    ).hasMatch(heard);
  }

  /// Opens the barangay sheet by voice, e.g. "barangay", "saang barangay".
  bool _isBarangayPickerCommand(String utterance) {
    final heard = VoiceCommandParser.normalize(utterance).trim();
    return RegExp(
      r'^((saang|saan|pumili|pili)(\s+ng)?\s+barangay|barangay|brgy|'
      r'(select|choose|pick)\s+barangay|lugar)$',
    ).hasMatch(heard);
  }

  bool _isConfirmSendCommand(String utterance) {
    final heard = VoiceCommandParser.normalize(utterance).trim();
    return RegExp(
      r'^(confirm|confirmed|yes|oo|sige|go|ipadala|submit|isumite|isubmit|send)'
      r'(\s+mo)?(\s+na)?(\s+po)?(\s+(ang\s+)?(report|ulat|feedback))?'
      r'(\s+na)?(\s+po)?$',
      caseSensitive: false,
    ).hasMatch(heard);
  }

  bool _isReportSubmitCommand(String utterance) {
    final heard = VoiceCommandParser.normalize(utterance).trim();
    if (heard.isEmpty) return false;

    // Dictation: whole-utterance send/submit/ipadala commits. Longer lines
    // like "I send it to Karuhatan" stay as story text.
    if (_isDictating) {
      return VoiceCommandParser.isExplicitDictationCommitCommand(heard);
    }

    final words = heard.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).length;
    // Do not treat story dictation ("I send it to Karuhatan") as submit.
    if (words > 8) return false;
    if (RegExp(
      r'^(please\s+)?(submit|submits|summit|isubmit|isumite|ipadala|ipasa|send)'
      r'(\s+mo)?(\s+na)?(\s+po)?(\s+(the\s+)?(report|feedback|ulat))?'
      r'(\s+na)?(\s+po)?$',
    ).hasMatch(heard)) {
      return true;
    }
    if (RegExp(
      r'\b(ipadala|padala|padalasan|isend|i send|submit|isumite)\b',
    ).hasMatch(heard) &&
        !RegExp(r'\b(settings|kategor|categor|wallet|camera|scan)\b')
            .hasMatch(heard)) {
      return true;
    }
    return VoiceCommandParser.isSubmitCommand(heard) && words <= 4;
  }

  Future<void> _handleExitCommand(String utterance) async {
    await _stopPushToTalk();
    if (!mounted) return;
    _lastSpokenForLog = '';
    if (VoiceCommandParser.isExitAppCommand(utterance)) {
      await handleGlobalNavDestination(
        context,
        'exit',
        utterance: utterance,
      );
      _logLocalVoiceSummary(utterance, 'exit_app');
      return;
    }
    if (_isHomeExitCommand(utterance)) {
      await handleGlobalNavDestination(context, 'home');
      return;
    }
    await _goBack();
    _logLocalVoiceSummary(utterance, 'exit');
  }

  Future<bool> _startVoiceCommand() async {
    if (!_isVoiceReady) return false;
    var handled = false;
    var accumulated = '';
    final didStart = await _voice.listenOnce(
      listenFor: VoiceInteractionHelper.tapListenFor,
      pauseFor: const Duration(seconds: 90),
      onResult: (result) async {
        if (handled) return;
        final raw = result.recognizedWords.trim();
        final stitched = _voice.lastRecognizedWords;
        final chunk = stitched.isNotEmpty ? stitched : raw;
        _pttSessionBuffer = _mergeTranscript(_pttSessionBuffer, chunk);
        accumulated = _mergeTranscript(accumulated, chunk);
        final heard = VoiceCommandParser.normalize(
          accumulated.isNotEmpty ? accumulated : chunk,
        );
        if (raw.isNotEmpty || stitched.isNotEmpty) {
          _heardSpeechThisPress = true;
        }
        if (heard.isEmpty) return;
        if (_isPushToTalkActive) return;
        if (!result.finalResult) return;

        // Submit must win over dictation, especially during confirm.
        if (_isReportSubmitCommand(heard) ||
            (_pendingSubmitConfirm && _isConfirmSendCommand(heard))) {
          handled = true;
          final confirming = _pendingSubmitConfirm;
          await _finishLocalVoiceCommand(
            heard,
            'submit',
            () => _submitCurrent(skipConfirm: confirming),
          );
          return;
        }

        // Chooser → counterfeit is a navigation command. Mark handled before
        // any await so leftover dictation cannot treat this sentence as the
        // incident story (that was the TTS fight).
        if (_mode == _ReportMode.chooser &&
            VoiceCommandParser.isFakeMoneyReportIntent(heard)) {
          handled = true;
          await _finishLocalVoiceCommand(
            heard,
            'counterfeit',
            () => _openCounterfeitIntake(),
          );
          return;
        }

        if (VoiceCommandParser.isExitAppCommand(heard) ||
            _isWholeUtteranceExitCommand(heard)) {
          handled = true;
          await _handleExitCommand(heard);
          return;
        }

        // Android STT emits several "final" chunks while the user is still
        // telling a story. Handling the first one used to stop the mic and
        // drop everything after. Dictation waits until the session ends.
        if (_isDictating && !_isDictationSafeCommand(heard)) {
          return;
        }

        if (await _tryHandleVoiceActionCommand(heard)) {
          handled = true;
          unawaited(_stopPushToTalk());
          return;
        }
        if (_isWholeUtteranceExitCommand(heard)) {
          handled = true;
          await _handleExitCommand(heard);
          return;
        }
        if (VoiceCommandParser.isHelpCommand(heard) ||
            VoiceScreenGuide.isOrientationAsk(heard)) {
          handled = true;
          await _finishLocalVoiceCommand(heard, 'help', () => _speakHelp());
          return;
        }
        // Mode switches before global "report" nav — else "application
        // feedback" becomes already_on_report and never opens the form.
        if (_isAppFeedbackChoice(heard)) {
          handled = true;
          final parsedCategory = VoiceCommandParser.parseReportCategory(heard);
          final slug = _slugFromCategoryLabel(parsedCategory);
          await _finishLocalVoiceCommand(
            heard,
            'feedback',
            () => _openFeedback(preselectedSlug: slug),
          );
          return;
        }
        if (_mode == _ReportMode.chooser &&
            (VoiceCommandParser.isFakeMoneyReportIntent(heard) ||
                RegExp(
                  r'\b(fake|counterfeit|questioned|scam|pe[kc][ei](?:ng?)?)\b',
                ).hasMatch(heard))) {
          handled = true;
          await _finishLocalVoiceCommand(
            heard,
            'counterfeit',
            () => _openCounterfeitIntake(),
          );
          return;
        }
        if (!_isDictating &&
            mounted &&
            await handleGlobalVoiceCommand(
              context,
              heard,
              isFinalResult: result.finalResult,
              allowCloud: false,
            )) {
          handled = true;
          unawaited(_stopPushToTalk());
          return;
        }
        if (_isReportSubmitCommand(heard) ||
            (_pendingSubmitConfirm && _isConfirmSendCommand(heard))) {
          handled = true;
          final confirming = _pendingSubmitConfirm;
          await _finishLocalVoiceCommand(
            heard,
            'submit',
            () => _submitCurrent(skipConfirm: confirming),
          );
          return;
        }
      },
    );

    final last = _mergeTranscript(
      _mergeTranscript(_pttSessionBuffer, accumulated),
      _voice.lastRecognizedWords,
    ).trim();
    if (!handled && last.isNotEmpty) {
      if (_openedIntakeThisListen &&
          _isNavOnlyCounterfeitUtterance(last)) {
        // Opening prompt is already the reply for this listen.
      } else if (_isReportSubmitCommand(last) ||
          (_pendingSubmitConfirm && _isConfirmSendCommand(last))) {
        // Submit before dictation write — bare "send" must not overwrite details.
        handled = true;
        final confirming = _pendingSubmitConfirm;
        await _finishLocalVoiceCommand(
          last,
          'submit',
          () => _submitCurrent(skipConfirm: confirming),
        );
      } else if (_isDictating && !_isDictationSafeCommand(last)) {
        handled = true;
        await _finishLocalVoiceCommand(
          last,
          'dictation',
          () => _applySpokenDetails(last, allowCommands: false),
        );
      } else if (await _tryHandleVoiceActionCommand(last)) {
        handled = true;
      } else if (_isWholeUtteranceExitCommand(last)) {
        handled = true;
        await _handleExitCommand(last);
      } else if (!_isDictating && _mode == _ReportMode.counterfeit) {
        handled = true;
        await _finishLocalVoiceCommand(
          last,
          'counterfeit_fill',
          () => _applyCounterfeitSpeech(last, allowCommands: false),
        );
      } else if (_mode == _ReportMode.feedback &&
          await _trySelectFeedbackCategoryFromVoice(last)) {
        handled = true;
      } else if (_isDictating) {
        handled = true;
        await _finishLocalVoiceCommand(
          last,
          'dictation',
          () => _applySpokenDetails(last, allowCommands: false),
        );
      } else if (_mode == _ReportMode.feedback) {
        handled = true;
        await _announceAccessible(_nextAsk(), interrupt: true);
      }
    }
    return didStart;
  }

  bool _isStatusCommand(String utterance, {bool wholeUtteranceOnly = false}) {
    final heard = VoiceCommandParser.normalize(utterance).trim();
    if (RegExp(
      r'^(ulit|ulitin|repeat|status|summary|recap|buod|narrate)$',
    ).hasMatch(heard)) {
      return true;
    }
    if (wholeUtteranceOnly) return false;
    return RegExp(
      r'\b('
      r'narrate|recap|summary|status|'
      r'what happened|what happen|what did i say|'
      r'ano na|anong nangyari|ano ang nangyari|'
      r'read report|read summary|sabihin mo|basahin mo'
      r')\b',
    ).hasMatch(heard);
  }

  /// During dictation, only escape/help or an explicit commit may interrupt
  /// free-form Taglish text fill. Bare yes/no/send/done/status stay as text.
  bool _isDictationSafeCommand(String utterance) {
    if (VoiceCommandParser.isDictationEscapeCommand(utterance) ||
        _isWholeUtteranceExitCommand(utterance)) {
      return true;
    }
    // Navigation commands are whole-utterance only, so they cannot be
    // swallowed by a longer sentence of dictated Taglish.
    if (_isNextStepCommand(utterance) ||
        _isMoneyPickerCommand(utterance) ||
        _isBarangayPickerCommand(utterance) ||
        _isAnonymousCommand(utterance) ||
        _isAssistanceCommand(utterance) ||
        VoiceCommandParser.isReportStoryEditCommand(utterance) ||
        VoiceCommandParser.parseStrictGlobalNavIntent(utterance) != null) {
      return true;
    }
    if (_pendingLeaveDest != null) {
      return _isConfirmSendCommand(utterance) ||
          VoiceCommandParser.isConfirmNoUtterance(utterance) ||
          VoiceCommandParser.isConfirmYesUtterance(utterance);
    }
    if (_pendingSubmitConfirm) {
      return _isConfirmSendCommand(utterance) ||
          _isReportSubmitCommand(utterance) ||
          VoiceCommandParser.isConfirmNoUtterance(utterance);
    }
    return VoiceCommandParser.isExplicitDictationCommitCommand(utterance);
  }

  /// The single shortest thing still needed. Keeps replies to one question
  /// instead of reciting the whole form back at the user.
  String _nextAsk() {
    if (_pendingSubmitConfirm) {
      return AppStrings.get('report_confirm_send_hint');
    }
    if (_mode == _ReportMode.chooser) {
      return AppStrings.get('report_entry_chooser');
    }
    if (_mode == _ReportMode.feedback) {
      if (_feedbackCategorySlug == null) {
        return AppStrings.get('report_ask_feedback_category');
      }
      if (_feedbackDetailsController.text.trim().isEmpty) {
        return AppStrings.get('report_ask_feedback_details_optional');
      }
      return AppStrings.get('report_ready_send');
    }
    switch (_currentCounterfeitAsk()) {
      case _CounterfeitAsk.denom:
        return AppStrings.get('report_ask_denom');
      case _CounterfeitAsk.barangay:
        return AppStrings.get('report_ask_barangay');
      case _CounterfeitAsk.venue:
        return AppStrings.get('report_ask_venue');
      case _CounterfeitAsk.extrasOffer:
        return _extrasAsk();
      case _CounterfeitAsk.extrasWhich:
        return AppStrings.get('report_ask_extras_which');
      case _CounterfeitAsk.story:
        return AppStrings.get('report_ask_story_now');
      case _CounterfeitAsk.phone:
        return AppStrings.get('report_ask_phone');
      case _CounterfeitAsk.send:
        return AppStrings.get('report_ready_send');
    }
  }

  String _extrasAsk() {
    final addedSomething =
        _evidenceJpeg != null ||
        _incidentNotesController.text.trim().isNotEmpty ||
        !_isAnonymous;
    if (addedSomething) return AppStrings.get('report_ask_extras_more');
    return AppStrings.get('report_ask_extras');
  }

  _CounterfeitAsk _currentCounterfeitAsk() {
    if (_selectedItems.isEmpty) return _CounterfeitAsk.denom;
    if (_barangay.trim().isEmpty) return _CounterfeitAsk.barangay;
    if (!_venueResolved) return _CounterfeitAsk.venue;
    if (_acceptingStory && _incidentNotesController.text.trim().isEmpty) {
      return _CounterfeitAsk.story;
    }
    if (!_isAnonymous && !_hasContactPhone()) return _CounterfeitAsk.phone;
    if (_extrasWhichPending) return _CounterfeitAsk.extrasWhich;
    if (!_extrasOfferResolved) return _CounterfeitAsk.extrasOffer;
    return _CounterfeitAsk.send;
  }

  String _spokenQtyCue(_ReportItem item) {
    return spokenReportQty(value: item.denomination, count: item.quantity);
  }

  Future<void> _announceAnswerThenAsk(String heard) async {
    final ask = _nextAsk();
    final text = heard.trim();
    if (text.isEmpty) {
      await _announceAccessible(ask, interrupt: true);
      return;
    }
    await _announceAccessible('$text. $ask', interrupt: true);
  }

  bool _hasContactPhone() {
    final digits = _contactPhoneController.text.replaceAll(RegExp(r'\D'), '');
    return digits.length >= 7;
  }

  String _canonicalBarangay(String name) {
    final n = name.trim();
    final lower = n.toLowerCase();
    final localizedUnknown = AppStrings.get(
      'report_barangay_unknown',
    ).trim().toLowerCase();
    if (lower == _unknownBarangayStored.toLowerCase() ||
        lower == localizedUnknown ||
        lower == 'i do not know' ||
        lower == "i don't know" ||
        lower == 'unknown') {
      return _unknownBarangayStored;
    }
    return n;
  }

  String _displayBarangay(String stored) {
    if (stored == _unknownBarangayStored) {
      return AppStrings.get('report_barangay_unknown');
    }
    return stored;
  }

  bool _isExtrasPhotoCommand(String text) {
    return RegExp(
      r'\b(larawan|litrato|photo|picture|camera|kunan|'
      r'take\s+a\s+photo|take\s+photo|mag\s*picture)\b',
    ).hasMatch(text);
  }

  /// "the name of the place is 7/11" → free-text venue under Iba pa.
  String? _extractNamedPlace(String utterance) {
    final text = VoiceCommandParser.normalize(utterance).trim();
    if (text.isEmpty) return null;
    final match = RegExp(
      r'(?:'
      r'(?:name of (?:the )?place|place(?:\s+name)?|'
      r'pangalan(?:\s+ng)?(?:\s+(?:lugar|tindahan|place))?|'
      r'lugar|tindahan|place)'
      r'\s+(?:is|ay|=|:)\s*'
      r'|'
      r'(?:add|ilagay|isulat|sabihin)(?:\s+\w+){0,4}\s+'
      r'(?:name|pangalan|lugar|place)\s+(?:is|ay|=|:)?\s*'
      r')'
      r'(.+)$',
      caseSensitive: false,
    ).firstMatch(text);
    if (match == null) return null;
    var place = (match.group(1) ?? '').trim();
    place = place
        .replaceAll(RegExp(r'^(the|ang|ung|yung)\s+', caseSensitive: false), '')
        .replaceAll(RegExp(r'[.!?]+$'), '')
        .trim();
    if (place.length < 2) return null;
    if (RegExp(
      r'^(mall|bahay|palengke|tindahan|transport|iba pa|other)$',
      caseSensitive: false,
    ).hasMatch(place)) {
      return null;
    }
    return place;
  }

  bool _isExtrasStoryCommand(String text) {
    return RegExp(
      r'\b(ikuwento|kuwento|kwento|story|detalye)\b',
    ).hasMatch(text);
  }

  bool _isExtrasPdaoHelpCommand(String text) {
    if (_isAssistanceCommand(text)) return true;
    return RegExp(
      r'\b(tulong(\s+ng)?\s+pdao|pdao|need\s+ko\s+ng\s+assistance|'
      r'need\s+assistance|humingi\s+ng\s+tulong)\b',
    ).hasMatch(text);
  }

  /// Opens the picker for whatever is still missing, so "next" always lands
  /// the user on the one control they need.
  Future<void> _goToNextMissingField() async {
    if (_mode != _ReportMode.counterfeit) {
      await _announceAccessible(_nextAsk(), interrupt: true);
      return;
    }
    final ask = _currentCounterfeitAsk();
    if (ask == _CounterfeitAsk.denom) {
      await _openMoneyPickerSheet();
      return;
    }
    if (ask == _CounterfeitAsk.barangay) {
      await _openAllBarangaysSheet();
      return;
    }
    await _skipCurrentInterviewStep();
  }

  Future<void> _skipCurrentInterviewStep() async {
    if (_mode != _ReportMode.counterfeit) {
      await _announceAccessible(_nextAsk(), interrupt: true);
      return;
    }
    switch (_currentCounterfeitAsk()) {
      case _CounterfeitAsk.barangay:
        setState(() {
          _barangay = _unknownBarangayStored;
          _fieldErrors.remove(_ReportField.barangay);
        });
        break;
      case _CounterfeitAsk.venue:
        setState(() => _venueResolved = true);
        break;
      case _CounterfeitAsk.extrasOffer:
      case _CounterfeitAsk.extrasWhich:
        setState(() {
          _extrasOfferResolved = true;
          _extrasWhichPending = false;
          _acceptingStory = false;
          _isDictating = false;
        });
        break;
      case _CounterfeitAsk.story:
        setState(() {
          _acceptingStory = false;
          _isDictating = false;
        });
        break;
      case _CounterfeitAsk.phone:
        setState(() {
          _privacyResolved = true;
          _isAnonymous = true;
        });
        break;
      case _CounterfeitAsk.denom:
      case _CounterfeitAsk.send:
        break;
    }
    await _announceAccessible(_nextAsk(), interrupt: true);
  }

  Future<void> _declineExtrasAndConfirmSend() async {
    setState(() {
      _extrasOfferResolved = true;
      _extrasWhichPending = false;
      _acceptingStory = false;
      _isDictating = false;
    });
    await _submitCounterfeit();
  }

  Future<void> _beginExtrasWhich() async {
    setState(() {
      _extrasWhichPending = true;
      _extrasOfferResolved = false;
    });
    await _announceAccessible(
      AppStrings.get('report_ask_extras_which'),
      interrupt: true,
    );
  }

  Future<void> _startPhotoExtra() async {
    setState(() {
      _extrasWhichPending = false;
    });
    await _pickEvidencePhoto();
  }

  Future<void> _startStoryExtra() async {
    setState(() {
      _extrasWhichPending = false;
      _acceptingStory = true;
      _isDictating = true;
    });
    await _announceAccessible(
      AppStrings.get('report_ask_story_now'),
      interrupt: true,
    );
  }

  Future<void> _startAssistanceExtra() async {
    setState(() => _extrasWhichPending = false);
    await _setAnonymousMode(false);
  }

  /// Spoken only when the user explicitly asks ("ulitin", "status", "buod").
  Future<void> _speakCurrentStatus() async {
    if (_submitOutcome == _SubmitOutcome.sent ||
        _submitOutcome == _SubmitOutcome.queued ||
        _submitOutcome == _SubmitOutcome.rateLimited) {
      await _announceAccessible(
        _outcomeSpeech(_submitOutcome!, caseNumber: _submittedCaseNumber),
        interrupt: true,
      );
      return;
    }
    if (_mode == _ReportMode.chooser) {
      await _announceAccessible(
        AppStrings.get('report_entry_chooser'),
        interrupt: true,
      );
      return;
    }
    if (_mode == _ReportMode.feedback) {
      await _announceAccessible(
        '${_reportRecapText()} ${_nextAsk()}',
        interrupt: true,
      );
      return;
    }
    await _announceAccessible(
      '${_reportRecapText()} ${_nextAsk()}',
      interrupt: true,
    );
  }

  Future<void> _speakHelp() async {
    if (_mode == _ReportMode.chooser) {
      await _announceAccessible(AppStrings.get('guide_report'));
      return;
    }
    if (_mode == _ReportMode.feedback) {
      await _announceAccessible(AppStrings.get('report_help_feedback'));
      return;
    }
    final ask = _currentCounterfeitAsk();
    final explain = _explainCurrentAsk(ask);
    await _announceAccessible(
      AppStrings.get(
        'report_help_step',
        params: {'explain': explain, 'ask': _nextAsk()},
      ),
    );
  }

  String _explainCurrentAsk(_CounterfeitAsk ask) {
    return switch (ask) {
      _CounterfeitAsk.denom => AppStrings.get('report_explain_denom'),
      _CounterfeitAsk.barangay => AppStrings.get('report_explain_barangay'),
      _CounterfeitAsk.venue => AppStrings.get('report_explain_venue'),
      _CounterfeitAsk.extrasOffer ||
      _CounterfeitAsk.extrasWhich => AppStrings.get('report_explain_extras'),
      _CounterfeitAsk.story => AppStrings.get('report_explain_story'),
      _CounterfeitAsk.phone => AppStrings.get('report_explain_phone'),
      _CounterfeitAsk.send => AppStrings.get('report_explain_send'),
    };
  }

  bool _isPreviousQuestionCommand(String text) {
    return RegExp(
      r'^(bumalik|previous|undo|nakaraang tanong|previous question|'
      r'previous step|last question|ulit yung dati|go back|'
      r'back to (the )?previous|yung (nakaraan|dati))$',
    ).hasMatch(text);
  }

  bool _isAskAboutCurrentQuestion(String text) {
    return VoiceScreenGuide.isOrientationAsk(text) ||
        RegExp(
          r'\b(ano (ba|bang)? (yung|ang) (tanong|barangay|pera|lugar|venue)|'
          r'what (is|does) (that|this|barangay|venue) mean|'
          r'ano yung (ibaray|barangay|tanong)|anong ibig sabihin)\b',
        ).hasMatch(text);
  }

  Future<void> _goBackInterviewStep() async {
    if (_pendingSubmitConfirm) {
      setState(() => _pendingSubmitConfirm = false);
      await _announceAccessible(
        '${AppStrings.get('report_went_back')} ${_nextAsk()}',
        interrupt: true,
      );
      return;
    }
    final ask = _currentCounterfeitAsk();
    switch (ask) {
      case _CounterfeitAsk.denom:
        await _announceAccessible(
          AppStrings.get('report_first_question'),
          interrupt: true,
        );
        return;
      case _CounterfeitAsk.barangay:
        setState(() {
          _items.clear();
          _fieldErrors.remove(_ReportField.denomination);
        });
        break;
      case _CounterfeitAsk.venue:
        setState(() {
          _barangay = '';
          _fieldErrors.remove(_ReportField.barangay);
        });
        break;
      case _CounterfeitAsk.extrasOffer:
        setState(() => _venueResolved = false);
        break;
      case _CounterfeitAsk.extrasWhich:
        setState(() {
          _extrasWhichPending = false;
          _extrasOfferResolved = false;
        });
        break;
      case _CounterfeitAsk.story:
        setState(() {
          _acceptingStory = false;
          _isDictating = false;
          _extrasOfferResolved = false;
        });
        break;
      case _CounterfeitAsk.phone:
        setState(() {
          _privacyResolved = false;
          _isAnonymous = true;
          _contactPhoneController.clear();
        });
        break;
      case _CounterfeitAsk.send:
        setState(() {
          _extrasOfferResolved = false;
          _extrasWhichPending = false;
          _pendingSubmitConfirm = false;
        });
        break;
    }
    await _announceAccessible(
      '${AppStrings.get('report_went_back')} ${_nextAsk()}',
      interrupt: true,
    );
  }

  Future<bool> _tryHandleVoiceActionCommand(
    String utterance, {
    bool fromDictation = false,
  }) async {
    final text = VoiceCommandParser.normalize(utterance).trim().toLowerCase();
    if (text.isEmpty) return false;

    if (_pendingLeaveDest != null) {
      if (VoiceCommandParser.isConfirmYesUtterance(text) ||
          _isConfirmSendCommand(text)) {
        await _voice.stop();
        _lastSpokenForLog = '';
        await _leaveNow();
        _logLocalVoiceSummary(utterance, 'leave_confirm');
        return true;
      }
      if (VoiceCommandParser.isConfirmNoUtterance(text)) {
        await _voice.stop();
        if (mounted) setState(() => _pendingLeaveDest = null);
        _lastSpokenForLog = '';
        await _announceAccessible(
          AppStrings.get('action_cancelled'),
          interrupt: true,
        );
        _logLocalVoiceSummary(utterance, 'leave_cancel');
        return true;
      }
    }

    if (VoiceCommandParser.isExitAppCommand(text)) {
      await _voice.stop();
      _lastSpokenForLog = '';
      if (!mounted) return true;
      await handleGlobalNavDestination(
        context,
        'exit',
        utterance: utterance,
      );
      _logLocalVoiceSummary(utterance, 'exit_app');
      return true;
    }

    if (_mode == _ReportMode.feedback &&
        _feedbackCategorySlug == null &&
        await _trySelectFeedbackCategoryFromVoice(utterance)) {
      _logLocalVoiceSummary(utterance, 'feedback_category');
      return true;
    }

    if (_mode == _ReportMode.counterfeit &&
        !_acceptingStory &&
        await _tryHandleCounterfeitInterview(text, utterance)) {
      return true;
    }

    final dictationMode = fromDictation || _isDictating;
    if (dictationMode && !_isDictationSafeCommand(text)) {
      return false;
    }

    debugPrint('[VOICE][Report] checking must-command="$text"');

    final strictNav = VoiceCommandParser.parseStrictGlobalNavIntent(text);
    if (strictNav != null) {
      await _voice.stop();
      _lastSpokenForLog = '';
      if (_hasUnsavedWork && _navWouldAbandon(strictNav)) {
        await _requestLeaveConfirm(strictNav);
      } else {
        await handleGlobalNavDestination(
          context,
          strictNav,
          utterance: utterance,
        );
      }
      _logLocalVoiceSummary(utterance, 'nav_$strictNav');
      return true;
    }

    if (_isReportSubmitCommand(text) ||
        (_pendingSubmitConfirm && _isConfirmSendCommand(text))) {
      await _voice.stop();
      _lastSpokenForLog = '';
      final confirming = _pendingSubmitConfirm;
      await _submitCurrent(skipConfirm: confirming);
      _logLocalVoiceSummary(utterance, 'submit');
      return true;
    }

    if (_pendingSubmitConfirm &&
        VoiceCommandParser.isConfirmNoUtterance(text)) {
      await _voice.stop();
      if (mounted) setState(() => _pendingSubmitConfirm = false);
      _lastSpokenForLog = '';
      await _announceAccessible(
        AppStrings.get('action_cancelled'),
        interrupt: true,
      );
      _logLocalVoiceSummary(utterance, 'submit_cancel');
      return true;
    }

    if (_isStatusCommand(text, wholeUtteranceOnly: dictationMode)) {
      await _voice.stop();
      _lastSpokenForLog = '';
      await _speakCurrentStatus();
      _logLocalVoiceSummary(utterance, 'status');
      return true;
    }

    if (_isNextStepCommand(text)) {
      await _voice.stop();
      _lastSpokenForLog = '';
      if (_activeOverlay == _ReportOverlay.money ||
          _activeOverlay == _ReportOverlay.barangay) {
        if (mounted) Navigator.of(context).maybePop();
        await _announceAccessible(_nextAsk(), interrupt: true);
      } else if (_currentCounterfeitAsk() == _CounterfeitAsk.extrasOffer ||
          _currentCounterfeitAsk() == _CounterfeitAsk.extrasWhich) {
        await _declineExtrasAndConfirmSend();
      } else {
        await _goToNextMissingField();
      }
      _logLocalVoiceSummary(utterance, 'next');
      return true;
    }

    if (_activeOverlay != _ReportOverlay.none || !dictationMode) {
      if (await _tryApplySpokenCounterfeitFill(text)) {
        return true;
      }
    }

    if (_mode == _ReportMode.counterfeit && _isMoneyPickerCommand(text)) {
      await _voice.stop();
      _lastSpokenForLog = '';
      if (_activeOverlay != _ReportOverlay.money) {
        await _openMoneyPickerSheet();
      }
      _logLocalVoiceSummary(utterance, 'money_picker');
      return true;
    }

    if (_mode == _ReportMode.counterfeit && _isBarangayPickerCommand(text)) {
      await _voice.stop();
      _lastSpokenForLog = '';
      if (_activeOverlay != _ReportOverlay.barangay) {
        await _openAllBarangaysSheet();
      }
      _logLocalVoiceSummary(utterance, 'barangay_picker');
      return true;
    }

    if (_isAnonymousCommand(text)) {
      await _voice.stop();
      _lastSpokenForLog = '';
      await _setAnonymousMode(true);
      _logLocalVoiceSummary(utterance, 'anonymous');
      return true;
    }
    if (_isAssistanceCommand(text)) {
      await _voice.stop();
      _lastSpokenForLog = '';
      await _setAnonymousMode(false);
      _logLocalVoiceSummary(utterance, 'assistance');
      return true;
    }

    final storyEdit = VoiceCommandParser.parseReportStoryEdit(text);
    if (storyEdit != null && _mode != _ReportMode.chooser) {
      await _voice.stop();
      _lastSpokenForLog = '';
      await _applyStoryEdit(storyEdit.op, storyEdit.rest);
      _logLocalVoiceSummary(utterance, 'story_${storyEdit.op}');
      return true;
    }

    if (dictationMode) {
      if (_isWholeUtteranceExitCommand(text)) {
        await _handleExitCommand(utterance);
        return true;
      }
      if (VoiceCommandParser.isHelpCommand(text)) {
        await _voice.stop();
        _lastSpokenForLog = '';
        await _speakHelp();
        _logLocalVoiceSummary(utterance, 'help');
        return true;
      }
      return false;
    }

    if (VoiceCommandParser.isFakeMoneyReportIntent(text) &&
        _mode != _ReportMode.counterfeit) {
      await _voice.stop();
      _lastSpokenForLog = '';
      await _openCounterfeitIntake();
      _logLocalVoiceSummary(utterance, 'counterfeit');
      return true;
    }
    if (VoiceCommandParser.isFakeMoneyReportIntent(text) &&
        _mode == _ReportMode.counterfeit) {
      final wordCount = text
          .split(RegExp(r'\s+'))
          .where((w) => w.isNotEmpty)
          .length;
      final looksLikeNavOnly =
          wordCount <= 6 &&
          matchBarangayFromVoice(text) == null &&
          !_isReportSubmitCommand(text);
      if (looksLikeNavOnly) {
        await _voice.stop();
        _lastSpokenForLog = '';
        await _announceAccessible(
          AppStrings.get(
            'report_already_on_counterfeit',
            params: {'hint': _nextAsk()},
          ),
          interrupt: true,
        );
        _logLocalVoiceSummary(utterance, 'counterfeit_nav');
        return true;
      }
    }

    if (RegExp(
      r'^(bumalik|ibalik|pabalik|go back|back|exit|isara|nakaraang screen)$',
    ).hasMatch(text)) {
      await _voice.stop();
      await TtsService.instance.stop();
      _lastSpokenForLog = '';
      if (!mounted) return true;
      if (_isHomeExitCommand(utterance)) {
        await handleGlobalNavDestination(context, 'home');
      } else {
        await _goBack();
        _logLocalVoiceSummary(utterance, 'back');
      }
      return true;
    }
    return false;
  }

  String _appendDictation(String existing, String incoming) {
    final newTranscript = incoming.trim();
    if (newTranscript.isEmpty) return existing.trim();
    final prev = existing.trim();
    if (prev.isEmpty) return newTranscript;
    return '$prev $newTranscript';
  }

  TextEditingController get _activeStoryController {
    return _mode == _ReportMode.feedback
        ? _feedbackDetailsController
        : _incidentNotesController;
  }

  Future<void> _applyStoryEdit(String op, String rest) async {
    if (op == 'read') {
      final text = _activeStoryController.text.trim();
      await _announceAccessible(
        text.isEmpty
            ? AppStrings.get('report_story_empty')
            : AppStrings.get('report_you_said', params: {'details': text}),
        interrupt: true,
      );
      return;
    }
    if (op == 'clear') {
      setState(() {
        _activeStoryController.clear();
        _voiceTranscript = '';
        _pendingStoryEdit = _StoryEditIntent.none;
        _fieldErrors.remove(_ReportField.details);
      });
      await _announceAccessible(
        AppStrings.get('report_story_cleared'),
        interrupt: true,
      );
      return;
    }
    if (rest.trim().isEmpty) {
      setState(() {
        _pendingStoryEdit = op == 'replace'
            ? _StoryEditIntent.replace
            : _StoryEditIntent.append;
      });
      await _announceAccessible(
        op == 'replace'
            ? AppStrings.get('report_story_replace_prompt')
            : AppStrings.get('report_story_append_prompt'),
        interrupt: true,
      );
      return;
    }
    setState(() {
      _pendingStoryEdit = op == 'replace'
          ? _StoryEditIntent.replace
          : _StoryEditIntent.append;
    });
    if (_mode == _ReportMode.counterfeit) {
      await _applyCounterfeitSpeech(rest, allowCommands: false);
      return;
    }
    await _tryWriteStoryFromSpeech(rest);
  }

  Future<void> _writeStoryText(String incoming, {required bool replace}) async {
    final wasEmpty = _activeStoryController.text.trim().isEmpty;
    final combined = replace || wasEmpty
        ? incoming.trim()
        : _appendDictation(_activeStoryController.text, incoming);
    setState(() {
      _activeStoryController.text = combined;
      _voiceTranscript = combined;
      if (_mode == _ReportMode.feedback) {
        _feedbackUsedVoice = true;
        _fieldErrors.remove(_ReportField.details);
      }
      _pendingStoryEdit = _StoryEditIntent.none;
      _pendingSubmitConfirm = false;
      if (_mode == _ReportMode.counterfeit) {
        _acceptingStory = false;
        _isDictating = false;
        _extrasWhichPending = false;
      }
      _statusMessage = AppStrings.get(
        'report_heard',
        params: {'utterance': incoming.trim()},
      );
    });
    final cue = wasEmpty
        ? AppStrings.get('report_heard_ok')
        : (replace
              ? AppStrings.get('report_story_replaced')
              : AppStrings.get('report_story_added'));
    await _announceAccessible('$cue ${_nextAsk()}');
  }

  Future<void> _tryWriteStoryFromSpeech(String incoming) async {
    final text = incoming.trim();
    if (text.isEmpty) return;
    final existing = _activeStoryController.text.trim();
    if (_pendingStoryEdit == _StoryEditIntent.replace) {
      await _writeStoryText(text, replace: true);
      return;
    }
    if (_pendingStoryEdit == _StoryEditIntent.append || existing.isEmpty) {
      await _writeStoryText(text, replace: existing.isEmpty);
      return;
    }
    await _announceAccessible(
      AppStrings.get('report_story_already_filled'),
      interrupt: true,
    );
  }

  Future<void> _applySpokenDetails(
    String utterance, {
    bool allowCommands = true,
  }) async {
    if (allowCommands &&
        await _tryHandleVoiceActionCommand(utterance, fromDictation: true)) {
      return;
    }
    if (allowCommands && _isWholeUtteranceExitCommand(utterance)) {
      await _handleExitCommand(utterance);
      return;
    }
    if (_mode == _ReportMode.chooser) return;

    final cleaned = await ReportService.instance.cleanupDictationTranscript(
      utterance,
    );
    if (allowCommands &&
        await _tryHandleVoiceActionCommand(cleaned, fromDictation: true)) {
      return;
    }

    if (_mode == _ReportMode.feedback) {
      final storyEdit = VoiceCommandParser.parseReportStoryEdit(cleaned);
      if (storyEdit != null) {
        await _applyStoryEdit(storyEdit.op, storyEdit.rest);
        return;
      }
      if (await _trySelectFeedbackCategoryFromVoice(cleaned)) {
        return;
      }
      if (_feedbackCategorySlug == null || !_isDictating) {
        await _announceAccessible(_nextAsk(), interrupt: true);
        return;
      }
      await _tryWriteStoryFromSpeech(cleaned);
      return;
    }
    await _applyCounterfeitSpeech(cleaned, allowCommands: allowCommands);
  }

  Future<void> _applyCounterfeitSpeech(
    String utterance, {
    bool allowCommands = true,
  }) async {
    if (allowCommands &&
        await _tryHandleVoiceActionCommand(utterance, fromDictation: true)) {
      return;
    }

    var working = utterance.trim();
    final storyEdit = VoiceCommandParser.parseReportStoryEdit(working);
    if (storyEdit != null) {
      if (storyEdit.op == 'clear' ||
          storyEdit.op == 'read' ||
          storyEdit.rest.isEmpty) {
        await _applyStoryEdit(storyEdit.op, storyEdit.rest);
        return;
      }
      working = storyEdit.rest;
    }

    final newTranscript = working.trim();
    final parsed = _CounterfeitNlu.parse(
      newTranscript,
      defaultVenue: _venueType.isEmpty ? null : _venueType,
      defaultBarangay: _barangay.isEmpty ? null : _barangay,
      extractItems: true,
    );
    final currentAsk = _currentCounterfeitAsk();
    final isAmount = parsed.items.isNotEmpty &&
        !_acceptingStory &&
        currentAsk == _CounterfeitAsk.denom;

    final primaryItem = parsed.items.isEmpty
        ? null
        : (parsed.items.toList()
                ..sort((a, b) => b.denomination.compareTo(a.denomination)))
              .first;
    debugPrint(
      '[REPORT-PARSED] Denom=${primaryItem?.denomination ?? ''} | Qty=${primaryItem?.quantity ?? ''} | Brgy=${parsed.barangay ?? ''} | Venue=${parsed.venue ?? ''}',
    );

    setState(() {
      if (currentAsk == _CounterfeitAsk.venue && parsed.venue != null) {
        _venueType = parsed.venue!;
        _venueResolved = true;
      }
      if (currentAsk == _CounterfeitAsk.barangay && parsed.barangay != null) {
        _barangay = _canonicalBarangay(parsed.barangay!);
        _fieldErrors.remove(_ReportField.barangay);
      }
      final whenKey = VoiceCommandParser.parseReportWhenKey(newTranscript);
      if (whenKey != null) {
        _whenHappened = whenKey;
        _whenResolved = true;
      }
      if (parsed.items.isNotEmpty && isAmount) {
        _items
          ..clear()
          ..addEntries(parsed.items.map((item) => MapEntry(item.key, item)));
        _fieldErrors.remove(_ReportField.denomination);
      }
      if (!_pendingSubmitConfirm) {
        _pendingSubmitConfirm = false;
      }
    });

    if (!isAmount) {
      if (_isNavOnlyCounterfeitUtterance(newTranscript)) {
        if (!_openedIntakeThisListen) {
          await _announceAccessible(
            AppStrings.get('report_entry_counterfeit'),
            interrupt: true,
          );
        }
        return;
      }
      if (_acceptingStory) {
        if (storyEdit?.op == 'replace') {
          await _writeStoryText(newTranscript, replace: true);
        } else {
          await _tryWriteStoryFromSpeech(newTranscript);
        }
        return;
      }
      await _announceAccessible(_nextAsk(), interrupt: true);
      return;
    }

    final cues = <String>[];
    if (parsed.items.isNotEmpty) {
      final item =
          (parsed.items.toList()
                ..sort((a, b) => b.denomination.compareTo(a.denomination)))
              .first;
      cues.add(_spokenQtyCue(item));
    }
    if (parsed.barangay != null) cues.add(parsed.barangay!);
    if (parsed.venue != null) cues.add(parsed.venue!);
    final cue = cues.isEmpty
        ? AppStrings.get('report_heard_ok')
        : cues.join('. ');
    final ask = _items.isEmpty
        ? AppStrings.get('report_ask_denom_only')
        : _nextAsk();
    await _announceAccessible('$cue $ask');
  }

  bool _looksLikeAmountAnswer(String utterance) {
    if (_acceptingStory) {
      final words = VoiceCommandParser.normalize(utterance)
          .split(RegExp(r'\s+'))
          .where((w) => w.isNotEmpty)
          .length;
      if (words > 10) return false;
    }
    final text = VoiceCommandParser.normalize(utterance);
    final items = _CounterfeitNlu.parse(text, extractItems: true).items;
    return items.isNotEmpty;
  }

  /// True when the user is opening the fake-money form, not narrating an
  /// incident. Those sentences must not be saved as "what happened" or they
  /// trigger a second TTS ("Narinig kita. Anong pera ang peke?").
  bool _isNavOnlyCounterfeitUtterance(String utterance) {
    if (!VoiceCommandParser.isFakeMoneyReportIntent(utterance)) return false;
    final parsed = _CounterfeitNlu.parse(utterance, extractItems: true);
    if (parsed.items.isNotEmpty) return false;
    if ((parsed.barangay ?? '').trim().isNotEmpty) return false;
    if (VoiceCommandParser.parseReportCommand(utterance)) return true;
    final leftover = VoiceCommandParser.normalize(utterance)
        .replaceAll(
          RegExp(
            r'\b('
            r'peke(?:ng)?|fake|counterfeit|questioned|forged|estafa|'
            r'money|pera|perang|bill|peso|pesos|piso|barya|'
            r'mayroon|meron|may|akong|ako|nang|ng|ang|sa|na|about|'
            r'report|ulat|reklamo|irereport|magreport|mag-report'
            r')\b',
          ),
          ' ',
        )
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    return leftover.isEmpty;
  }

  Future<void> _fillAssistanceIdentity() async {
    try {
      final profile = await DatabaseHelper.instance.getFirstUser();
      final phone = await DatabaseHelper.instance.getContactPhone();
      if (!mounted) return;
      final name = profile?.name.trim();
      setState(() {
        _userName = (name != null && name.isNotEmpty)
            ? name
            : AppStrings.get('report_default_reporter');
        if (_reporterNameController.text.trim().isEmpty) {
          _reporterNameController.text = _userName;
        }
        if (_contactPhoneController.text.trim().isEmpty && phone.isNotEmpty) {
          _contactPhoneController.text = phone;
        }
      });
    } catch (_) {}
  }

  Future<void> _setAnonymousMode(bool anonymous) async {
    debugPrint(
      '[REPORT-TOUCH] Selected ${anonymous ? 'Anonymous' : 'PDAO Assistance'} | Count=1',
    );
    setState(() {
      _isAnonymous = anonymous;
      _privacyResolved = true;
      _pendingSubmitConfirm = false;
    });
    if (!anonymous) {
      await _fillAssistanceIdentity();
      await _announceAnswerThenAsk(AppStrings.get('report_set_assistance'));
    } else {
      await _announceAnswerThenAsk(AppStrings.get('report_set_anonymous'));
    }
  }

  String get _effectiveVenue {
    if (_venueType != _otherVenue) return _venueType;
    final custom = _venueOtherController.text.trim().isNotEmpty
        ? _venueOtherController.text.trim()
        : _placeDetailController.text.trim();
    return custom.isEmpty ? _venueType : '$_otherVenue: $custom';
  }

  Widget _holdToSpeakBar() {
    return ValueListenableBuilder<bool>(
      valueListenable: _pttActive,
      builder: (context, active, _) {
        return HoldToSpeakButton(
          isActive: active,
          isEnabled: _voiceCommandsEnabled,
          width: double.infinity,
          onLongPressStart: (_) => unawaited(_startPushToTalk()),
          onLongPressEnd: (_) => unawaited(_stopPushToTalk()),
          onLongPressCancel: () => unawaited(_stopPushToTalk()),
        );
      },
    );
  }

  Future<void> _scrollFormToTop() async {
    await scrollToTopThenFocus(
      controller: _formScrollController,
      headerFocus: _headerFocusNode,
      context: context,
    );
  }

  Future<void> _leaveToHomeFromChrome() async {
    if (_hasUnsavedWork) {
      await _requestLeaveConfirm('home');
      return;
    }
    if (!mounted) return;
    setState(() => _pendingLeaveDest = 'home');
    await _leaveNow();
  }

  Future<bool> _tryHandleCounterfeitInterview(
    String text,
    String utterance,
  ) async {
    if (_isPreviousQuestionCommand(text)) {
      await _voice.stop();
      _lastSpokenForLog = '';
      await _goBackInterviewStep();
      _logLocalVoiceSummary(utterance, 'interview_back');
      return true;
    }
    if (_isAskAboutCurrentQuestion(text)) {
      await _voice.stop();
      _lastSpokenForLog = '';
      await _speakHelp();
      _logLocalVoiceSummary(utterance, 'interview_explain');
      return true;
    }
    if (_isReportSubmitCommand(text) ||
        _isNextStepCommand(text) ||
        _isStatusCommand(text, wholeUtteranceOnly: true) ||
        VoiceCommandParser.isHelpCommand(text) ||
        VoiceCommandParser.parseStrictGlobalNavIntent(text) != null) {
      return false;
    }
    final ask = _currentCounterfeitAsk();
    final yes =
        VoiceCommandParser.isConfirmYesUtterance(text) ||
        VoiceCommandParser.isYesCommand(text);
    final no =
        VoiceCommandParser.isConfirmNoUtterance(text) ||
        VoiceCommandParser.isNoCommand(text);
    final dontKnow = VoiceCommandParser.isDontKnowUtterance(text);

    if (ask == _CounterfeitAsk.barangay && (dontKnow || no)) {
      await _voice.stop();
      _lastSpokenForLog = '';
      await _skipCurrentInterviewStep();
      _logLocalVoiceSummary(utterance, 'barangay_unknown');
      return true;
    }

    if (dontKnow &&
        ask != _CounterfeitAsk.denom &&
        ask != _CounterfeitAsk.send &&
        ask != _CounterfeitAsk.story) {
      await _voice.stop();
      _lastSpokenForLog = '';
      await _skipCurrentInterviewStep();
      _logLocalVoiceSummary(utterance, 'interview_skip');
      return true;
    }

    if (ask == _CounterfeitAsk.venue) {
      final customPlace = _extractNamedPlace(utterance);
      if (customPlace != null) {
        await _voice.stop();
        _lastSpokenForLog = '';
        setState(() {
          _venueType = _otherVenue;
          _venueResolved = true;
          _venueOtherController.text = customPlace;
          _placeDetailController.text = customPlace;
          _placeResolved = true;
          _pendingSubmitConfirm = false;
        });
        await _announceAnswerThenAsk(customPlace);
        _logLocalVoiceSummary(utterance, 'venue_custom_place');
        return true;
      }
      final venue = _CounterfeitNlu.parse(text, extractItems: false).venue;
      if (venue != null) {
        await _voice.stop();
        _lastSpokenForLog = '';
        await _selectLocationType(venue);
        _logLocalVoiceSummary(utterance, 'venue_voice');
        return true;
      }
      if (yes || no) {
        await _voice.stop();
        _lastSpokenForLog = '';
        await _skipCurrentInterviewStep();
        _logLocalVoiceSummary(utterance, 'venue_skip');
        return true;
      }
    }

    if (ask == _CounterfeitAsk.extrasOffer ||
        ask == _CounterfeitAsk.extrasWhich) {
      if (_isExtrasPhotoCommand(text)) {
        await _voice.stop();
        _lastSpokenForLog = '';
        await _startPhotoExtra();
        _logLocalVoiceSummary(utterance, 'extras_photo');
        return true;
      }
      if (_isExtrasStoryCommand(text)) {
        await _voice.stop();
        _lastSpokenForLog = '';
        await _startStoryExtra();
        _logLocalVoiceSummary(utterance, 'extras_story');
        return true;
      }
      if (_isExtrasPdaoHelpCommand(text)) {
        await _voice.stop();
        _lastSpokenForLog = '';
        await _startAssistanceExtra();
        _logLocalVoiceSummary(utterance, 'extras_assistance');
        return true;
      }
      if (no) {
        await _voice.stop();
        _lastSpokenForLog = '';
        await _declineExtrasAndConfirmSend();
        _logLocalVoiceSummary(utterance, 'extras_no');
        return true;
      }
      if (yes) {
        await _voice.stop();
        _lastSpokenForLog = '';
        await _beginExtrasWhich();
        _logLocalVoiceSummary(utterance, 'extras_yes');
        return true;
      }
    }

    if (ask == _CounterfeitAsk.phone) {
      final phone = VoiceCommandParser.parseSpokenPhoneNumber(text);
      if (phone != null) {
        await _voice.stop();
        _lastSpokenForLog = '';
        await _applySpokenPhone(phone);
        _logLocalVoiceSummary(utterance, 'phone_voice');
        return true;
      }
    }

    return false;
  }

  Future<void> _applySpokenPhone(String digits) async {
    if (!mounted) return;
    setState(() {
      _contactPhoneController.text = digits;
      _isAnonymous = false;
      _privacyResolved = true;
      _fieldErrors.remove(_ReportField.contact);
    });
    await _fillAssistanceIdentity();
    await _announceAnswerThenAsk(AppStrings.get('report_set_assistance'));
  }

  Future<bool> _tryApplySpokenCounterfeitFill(String text) async {
    if (_mode != _ReportMode.counterfeit) return false;
    final ask = _currentCounterfeitAsk();

    if (ask == _CounterfeitAsk.barangay) {
      final spokenBarangay = matchBarangayFromVoice(text);
      if (spokenBarangay != null) {
        await _voice.stop();
        _lastSpokenForLog = '';
        if (!mounted) return true;
        if (_activeOverlay == _ReportOverlay.barangay) {
          Navigator.of(context).pop(spokenBarangay);
        } else {
          await _selectBarangay(spokenBarangay);
        }
        _logLocalVoiceSummary(text, 'barangay_voice');
        return true;
      }
      return false;
    }

    if (ask != _CounterfeitAsk.denom) return false;
    final parsed = _CounterfeitNlu.parse(
      text,
      extractItems: true,
      defaultVenue: _venueType.isEmpty ? null : _venueType,
      defaultBarangay: _barangay.isEmpty ? null : _barangay,
    );
    if (parsed.items.isEmpty) return false;

    await _voice.stop();
    _lastSpokenForLog = '';
    if (!mounted) return true;
    final quantities = <String, int>{
      for (final item in parsed.items) item.key: item.quantity,
    };
    if (_activeOverlay == _ReportOverlay.money) {
      Navigator.of(context).pop(quantities);
    } else {
      setState(() {
        _items
          ..clear()
          ..addEntries(
            parsed.items.map((item) => MapEntry(item.key, item)),
          );
        _fieldErrors.remove(_ReportField.denomination);
      });
      final item = parsed.items.first;
      await _announceAccessible(
        '${_spokenQtyCue(item)} ${_nextAsk()}',
      );
    }
    _logLocalVoiceSummary(text, 'money_voice');
    return true;
  }

  Future<void> _selectLocationType(String location) async {
    debugPrint('[REPORT-TOUCH] Selected $location | Count=1');
    setState(() {
      _venueType = location;
      _venueResolved = true;
      _pendingSubmitConfirm = false;
    });
    await _announceAnswerThenAsk(location);
  }

  Future<void> _selectBarangay(String name) async {
    debugPrint('[REPORT-TOUCH] Selected $name | Count=1');
    setState(() {
      _barangay = _canonicalBarangay(name);
      _pendingSubmitConfirm = false;
      _fieldErrors.remove(_ReportField.barangay);
    });
    await _announceAnswerThenAsk(_displayBarangay(_barangay));
  }

  Future<void> _openAllBarangaysSheet() async {
    if (_activeOverlay != _ReportOverlay.none) return;
    setState(() => _activeOverlay = _ReportOverlay.barangay);
    unawaited(
      _speakFeedback(
        '${AppStrings.get('open_barangay')} ${AppStrings.get('report_barangay_picker_hint')}',
        interrupt: true,
      ),
    );
    String? selected;
    try {
      selected = await showAppPopupSheet<String>(
        context: context,
        isScrollControlled: true,
        semanticLabel: AppStrings.get('report_all_barangays'),
        persistentFooter: _voiceCommandsEnabled ? _holdToSpeakBar() : null,
        builder: (sheetContext) {
          return _BarangayPickerSheet(
            barangays: [
              AppStrings.get('report_barangay_unknown'),
              ..._valenzuelaBarangays,
            ],
            selectedBarangay: _barangay,
            title: AppStrings.get('report_all_barangays'),
            closeLabel: AppStrings.get('report_close_button_semantics'),
            searchLabel: AppStrings.get('report_search_barangay'),
          );
        },
      );
    } finally {
      if (mounted) setState(() => _activeOverlay = _ReportOverlay.none);
    }
    if (!mounted) return;
    if (selected == null) {
      if (_barangay.trim().isEmpty) {
        await _speakFeedback(
          AppStrings.get('no_barangay_selected'),
          interrupt: true,
        );
      }
      return;
    }
    await _selectBarangay(selected);
  }

  Future<void> _submitCurrent({
    bool fromTouchButton = false,
    bool skipConfirm = false,
  }) async {
    debugPrint(
      '[REPORT-SUBMIT-START] mode=$_mode items=${_selectedItems.map((e) => '${e.denomination}x${e.quantity}').toList()} brgy: $_barangay venue: $_venueType fromTouch=$fromTouchButton skipConfirm=$skipConfirm',
    );
    if (_isSubmitting) {
      debugPrint('[REPORT-SUBMIT-BLOCKED] already submitting');
      return;
    }
    if (_mode == _ReportMode.chooser) {
      await _announceAccessible(
        AppStrings.get('report_choose_mode_first'),
        interrupt: true,
      );
      return;
    }
    if (_mode == _ReportMode.counterfeit) {
      await _submitCounterfeit(skipConfirm: fromTouchButton || skipConfirm);
      return;
    }
    await _submitFeedback(skipConfirm: fromTouchButton || skipConfirm);
  }

  Future<void> _submitFeedback({bool skipConfirm = false}) async {
    if (_feedbackCategorySlug == null) {
      await _failValidation({
        _ReportField.category,
      }, AppStrings.get('report_pick_category_first'));
      return;
    }
    final content = _feedbackContentForSubmit();
    if (content.isEmpty) {
      await _failValidation({
        _ReportField.details,
      }, AppStrings.get('report_describe_first'));
      return;
    }
    if (!skipConfirm && !_pendingSubmitConfirm) {
      setState(() => _pendingSubmitConfirm = true);
      await _announceAccessible(
        AppStrings.get('report_feedback_confirm', params: {'details': content}),
        interrupt: true,
      );
      return;
    }
    if (!ReportService.instance.isConfigured) {
      await _failUnconfiguredSubmit();
      return;
    }
    setState(() {
      _isSubmitting = true;
      _isDictating = false;
      _pendingSubmitConfirm = false;
      _fieldErrors.clear();
      _submitOutcome = _SubmitOutcome.sending;
      _submitFailureBody = null;
    });
    await _announceAccessible(
      AppStrings.get('report_sending'),
      interrupt: true,
    );
    final result = await ReportService.instance.submitOrQueue(
      userName: _userName,
      category: _feedbackCategorySlug!,
      content: content,
      screen: _feedbackScreenLabel(),
      userContext: _feedbackUserContext(),
    );
    if (!mounted) return;
    await _finishSubmit(result);
  }

  /// Single exit path for both report types: render the outcome on screen,
  /// speak the same words, and only auto-close when the report actually left
  /// the device or was safely queued.
  Future<void> _finishSubmit(ReportSubmitResult result) async {
    final outcome = switch (result.kind) {
      ReportSubmitKind.submitted => _SubmitOutcome.sent,
      ReportSubmitKind.queued => _SubmitOutcome.queued,
      ReportSubmitKind.failed => _SubmitOutcome.failed,
      ReportSubmitKind.rateLimited => _SubmitOutcome.rateLimited,
    };
    final stayOpen =
        outcome == _SubmitOutcome.failed ||
        outcome == _SubmitOutcome.rateLimited;
    setState(() {
      _isSubmitting = false;
      _submitOutcome = outcome;
      _isDictating = stayOpen;
      _submittedCaseNumber = result.caseNumber;
      if (outcome == _SubmitOutcome.rateLimited) {
        _submitFailureBody = AppStrings.get('report_rate_limited');
      }
      if (!stayOpen) {
        _correctingCaseNumber = null;
      }
    });
    if (_formScrollController.hasClients) {
      _formScrollController.jumpTo(0);
    }
    debugPrint(
      '[REPORT-SUBMIT-FINISH] outcome=$outcome case=${result.caseNumber}',
    );
    await _announceSubmitCritical(
      _outcomeSpeech(outcome, caseNumber: result.caseNumber),
    );
    if (stayOpen) return;
    // Keep the screen open when a case number was issued so the user can
    // hear it, copy it, or send a correction.
    if ((result.caseNumber ?? '').trim().isNotEmpty) return;
    await Future<void>.delayed(const Duration(milliseconds: 4500));
    if (mounted) Navigator.of(context).pop();
  }

  String _outcomeSpeech(_SubmitOutcome outcome, {String? caseNumber}) {
    switch (outcome) {
      case _SubmitOutcome.sending:
        return AppStrings.get('report_sending');
      case _SubmitOutcome.sent:
        final caseId = (caseNumber ?? _submittedCaseNumber ?? '').trim();
        if (caseId.isNotEmpty) {
          return AppStrings.get(
            'report_sent_with_case',
            params: {'caseNumber': spokenCaseNumber(caseId)},
          );
        }
        return AppStrings.get('report_sent_ok');
      case _SubmitOutcome.queued:
        return AppStrings.get('report_queued_ok');
      case _SubmitOutcome.failed:
        return AppStrings.get('report_submit_failed');
      case _SubmitOutcome.rateLimited:
        return AppStrings.get('report_rate_limited');
    }
  }

  Future<void> _correctSubmittedReport() async {
    final previous = (_submittedCaseNumber ?? '').trim();
    setState(() {
      _submitOutcome = null;
      _submitFailureBody = null;
      _isDictating = true;
      _correctingCaseNumber = previous.isEmpty ? null : previous;
      _submittedCaseNumber = null;
      _pendingSubmitConfirm = false;
    });
    _focusAskCard();
    await _announceAccessible(
      AppStrings.get(
        'report_correcting',
        params: {'caseNumber': previous.replaceAll('-', ' ')},
      ),
      interrupt: true,
    );
  }

  Future<void> _closeAfterSuccess() async {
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
      leave: navigator.pop,
    );
  }

  /// Clears the failure banner so the user can edit and resubmit.
  Future<void> _retryAfterFailure() async {
    setState(() {
      _submitOutcome = null;
      _submitFailureBody = null;
      _isDictating = true;
    });
    // TalkBack: focus alone reads the ask card. Extra announce would double it.
    if (isScreenReaderEnabled()) {
      _focusAskCard();
      return;
    }
    await _announceAccessible(_nextAsk(), interrupt: true);
    _focusAskCard();
  }

  Future<void> _submitCounterfeit({bool skipConfirm = false}) async {
    debugPrint(
      '[REPORT-SUBMIT-START] Submitting denominations: ${_selectedItems.map((e) => {e.denomination: e.quantity}).toList()}, brgy: $_barangay, venue: $_venueType',
    );
    if (_selectedItems.isEmpty || _barangay.trim().isEmpty) {
      debugPrint(
        '[REPORT-SUBMIT-BLOCKED] missing denom or barangay items=${_selectedItems.length} brgy="$_barangay"',
      );
      final missingFields = <_ReportField>{
        if (_selectedItems.isEmpty) _ReportField.denomination,
        if (_barangay.trim().isEmpty) _ReportField.barangay,
      };
      final missing = _selectedItems.isEmpty
          ? _selectDenomMessage
          : AppStrings.get('report_need_barangay_then_submit');
      await _failValidation(missingFields, missing);
      return;
    }
    setState(() {
      _extrasOfferResolved = true;
      _extrasWhichPending = false;
      _venueResolved = true;
    });
    if (!_isAnonymous && !_hasContactPhone()) {
      await _failValidation({
        _ReportField.contact,
      }, AppStrings.get('report_error_no_phone'));
      return;
    }
    if (!skipConfirm && !_pendingSubmitConfirm) {
      debugPrint('[REPORT-SUBMIT-CONFIRM] waiting for confirm / second tap');
      setState(() => _pendingSubmitConfirm = true);
      await _announceAccessible(
        '${_reportRecapText()} ${AppStrings.get('report_confirm_send_hint')}',
        interrupt: true,
      );
      return;
    }
    if (!ReportService.instance.isConfigured) {
      await _failUnconfiguredSubmit();
      return;
    }
    setState(() {
      _isSubmitting = true;
      _isDictating = false;
      _pendingSubmitConfirm = false;
      _fieldErrors.clear();
      _submitOutcome = _SubmitOutcome.sending;
      _submitFailureBody = null;
    });
    await _announceSubmitCritical(AppStrings.get('report_submitting'));
    final typedNotes = _incidentNotesController.text.trim();
    final spoken = typedNotes.isNotEmpty
        ? typedNotes
        : (_voiceTranscript.trim().isNotEmpty
              ? _voiceTranscript.trim()
              : _pttSessionBuffer.trim());
    final typedName = _reporterNameController.text.trim();
    final reporterName = typedName.isNotEmpty ? typedName : _userName;
    final typedPhone = _contactPhoneController.text.trim();
    debugPrint(
      '[REPORT-SUBMIT-DISPATCH] calling ReportService.submitCounterfeitReport',
    );
    // Network errors are queued inside ReportService — always finish from
    // the service result so offline submits are not shown as hard failures.
    final result = await ReportService.instance.submitCounterfeitReport(
      items: _selectedItems.map((item) => item.toPayload()).toList(),
      selectedVenue: _effectiveVenue,
      selectedPlace: _placeDetailController.text.trim(),
      selectedWhen: _whenHappened.isEmpty
          ? AppStrings.get('report_when_not_sure')
          : AppStrings.get('report_when_$_whenHappened'),
      evidenceJpeg: _evidenceJpeg,
      selectedBarangay: _barangay,
      voiceTranscript: spoken,
      typedNotes: typedNotes,
      isAnonymous: _isAnonymous,
      reporterName: reporterName,
      contactPhone: _isAnonymous
          ? null
          : (typedPhone.isEmpty ? null : typedPhone),
      correctionOfCaseNumber: _correctingCaseNumber,
    );
    debugPrint('[REPORT-SUBMIT-RESULT] serviceResult=$result');
    if (!mounted) return;
    if (result.kind == ReportSubmitKind.failed) {
      await _failCounterfeitSubmit(offline: false);
      return;
    }
    await _finishSubmit(result);
  }

  /// Network failure on the counterfeit path keeps its own wording, but now
  /// also leaves a visible banner behind instead of only speaking.
  Future<void> _failCounterfeitSubmit({required bool offline}) async {
    final message = offline
        ? _networkFailureSpeech
        : AppStrings.get('report_submit_failed');
    setState(() {
      _isSubmitting = false;
      _isDictating = true;
      _submitOutcome = _SubmitOutcome.failed;
      _submitFailureBody = message;
    });
    await _announceSubmitCritical(message);
  }

  Future<void> _failUnconfiguredSubmit() async {
    final message = AppStrings.get('report_submit_not_configured');
    setState(() {
      _isSubmitting = false;
      _isDictating = true;
      _submitOutcome = _SubmitOutcome.failed;
      _submitFailureBody = message;
    });
    await _announceSubmitCritical(message);
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        unawaited(_goBack());
      },
      child: Scaffold(
        backgroundColor: AppColors.pageBackground,
        body: SafeArea(
          top: false,
          child: Stack(
            children: [
              ExcludeSemantics(
                excluding: _pendingLeaveDest != null,
                child: ExcludeFocus(
                  excluding: _pendingLeaveDest != null,
                  child: Column(
                    children: [
                      Focus(
                        focusNode: _headerFocusNode,
                        child: AppScreenHeader(
                        title: AppStrings.get('report_title'),
                        onBack: () => unawaited(_goBack()),
                      ),
                      ),
                      Expanded(
                        child: _isLoading
                            ? Center(
                                child: CircularProgressIndicator(
                                  semanticsLabel: AppStrings.get(
                                    'report_loading',
                                  ),
                                ),
                              )
                            : ResponsiveContent(
                                minHorizontalPadding: 0,
                                child: _mode == _ReportMode.chooser
                                    ? _buildChooserLayout()
                                    : SingleChildScrollView(
                                        controller: _formScrollController,
                                        padding: const EdgeInsets.fromLTRB(
                                          16,
                                          16,
                                          16,
                                          24,
                                        ),
                                        child: Semantics(
                                          explicitChildNodes: true,
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.stretch,
                                            children: [
                                              ..._buildBodyChildren(),
                                              if (_mode !=
                                                      _ReportMode.chooser &&
                                                  (_submitOutcome == null ||
                                                      _submitOutcome ==
                                                          _SubmitOutcome
                                                              .failed ||
                                                      _submitOutcome ==
                                                          _SubmitOutcome
                                                              .rateLimited)) ...[
                                                const SizedBox(height: 16),
                                                _buildSubmitButton(),
                                              ],
                                            ],
                                          ),
                                        ),
                                      ),
                              ),
                      ),
                    ],
                  ),
                ),
              ),
              if (_pendingLeaveDest != null)
                Positioned.fill(
                  child: ColoredBox(
                    color: AppColors.barrier,
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final width = (constraints.maxWidth - 40).clamp(
                          0.0,
                          420.0,
                        );
                        return Align(
                          alignment: Alignment.center,
                          child: SizedBox(
                            width: width,
                            child: AppConfirmDialog(
                              title: AppStrings.get('report_leave_title'),
                              message: AppStrings.get('report_leave_body'),
                              cancelLabel: AppStrings.get('report_leave_stay'),
                              confirmLabel: AppStrings.get(
                                'report_leave_confirm',
                              ),
                              tone: AppConfirmTone.danger,
                              icon: Icons.logout_rounded,
                              announceAsLiveRegion: true,
                              onCancel: () {
                                setState(() => _pendingLeaveDest = null);
                                unawaited(
                                  _announceAccessible(
                                    AppStrings.get('action_cancelled'),
                                    interrupt: true,
                                  ),
                                );
                              },
                              onConfirm: () => unawaited(_leaveNow()),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
            ],
          ),
        ),
        bottomNavigationBar: AppBottomChrome(
          onBack: () => unawaited(_goBack()),
          onHome: () => unawaited(_leaveToHomeFromChrome()),
          onBackToTop: () => unawaited(_scrollFormToTop()),
          // Hide while a translucent picker is open — otherwise this mic
          // shows through the barrier under the sheet's own Tap to speak.
          mic: (_voiceCommandsEnabled &&
                  _activeOverlay == _ReportOverlay.none)
              ? _holdToSpeakBar()
              : null,
        ),
      ),
    );
  }

  Widget _buildChooserLayout() {
    // Scrollable so the cards stay reachable at large font sizes.
    // Two action cards, not a numbered list. A ListView made TalkBack say
    // "3 of 3" because the spacer counted as a third item.
    return SingleChildScrollView(
      controller: _formScrollController,
      padding: const EdgeInsets.fromLTRB(16, 24, 16, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // No liveRegion: chooser text is announced once via speakAccessible /
          // openFromVoice so TalkBack does not hear it twice on open.
          Semantics(
            header: true,
            label: a11yText(AppStrings.get('report_entry_chooser')),
            child: Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: ExcludeSemantics(
                child: Text(
                  AppStrings.get('report_entry_chooser'),
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    height: 1.25,
                  ),
                ),
              ),
            ),
          ),
          _ChoiceCard(
            title: _feedbackLabel,
            subtitle: AppStrings.get('report_choice_feedback_sub'),
            icon: Icons.feedback_outlined,
            onTap: () {
              debugPrint('[REPORT-TOUCH] Selected $_feedbackLabel | Count=0');
              unawaited(_openFeedback());
            },
          ),
          const SizedBox(height: 18),
          _ChoiceCard(
            title: _counterfeitLabel,
            subtitle: AppStrings.get('report_choice_counterfeit_sub'),
            icon: Icons.money_off_rounded,
            onTap: () {
              debugPrint(
                '[REPORT-TOUCH] Selected $_counterfeitLabel | Count=0',
              );
              unawaited(_openCounterfeitIntake());
            },
          ),
        ],
      ),
    );
  }

  List<Widget> _buildBodyChildren() {
    if (_mode == _ReportMode.chooser) {
      return const [];
    }
    if (_mode == _ReportMode.feedback) {
      return [
        if (_submitOutcome != null) ...[
          _buildResultBanner(),
          const SizedBox(height: 16),
        ],
        _buildAskCard(),
        const SizedBox(height: 16),
        _buildFeedbackCategorySection(),
        const SizedBox(height: 16),
        _buildStorySection(
          controller: _feedbackDetailsController,
          header: AppStrings.get('report_feedback_details_label'),
          fieldLabel: AppStrings.get('report_feedback_details_label'),
          hint: AppStrings.get('report_ask_feedback_details_optional'),
          errorField: _ReportField.details,
          requiredField: true,
          onChanged: (value) {
            if (value.trim().isNotEmpty) {
              _feedbackUsedTyped = true;
            }
            if (_pendingSubmitConfirm) {
              setState(() => _pendingSubmitConfirm = false);
            }
          },
        ),
        if (_statusMessage != null) ...[
          const SizedBox(height: 8),
          _buildStatusLiveText(),
        ],
        const SizedBox(height: 16),
        _buildRecapBanner(),
      ];
    }
    return _buildCounterfeitFormChildren();
  }

  ({Color fill, Color border, IconData icon, String title, String body})
  _outcomeVisuals(_SubmitOutcome outcome) {
    switch (outcome) {
      case _SubmitOutcome.sending:
        return (
          fill: AppColors.iconTile,
          border: AppColors.navy,
          icon: Icons.hourglass_top_rounded,
          title: AppStrings.get('report_result_sending_title'),
          body: AppStrings.get('report_result_sending_body'),
        );
      case _SubmitOutcome.sent:
        final caseId = (_submittedCaseNumber ?? '').trim();
        return (
          fill: AppColors.successSoft,
          border: AppColors.success,
          icon: Icons.check_circle_rounded,
          title: AppStrings.get('report_result_sent_title'),
          body: caseId.isEmpty
              ? AppStrings.get('report_result_sent_body')
              : AppStrings.get(
                  'report_result_sent_body_case',
                  params: {'caseNumber': caseId},
                ),
        );
      case _SubmitOutcome.queued:
        return (
          fill: AppColors.iconTile,
          border: AppColors.navy,
          icon: Icons.cloud_off_rounded,
          title: AppStrings.get('report_result_queued_title'),
          body: AppStrings.get('report_result_queued_body'),
        );
      case _SubmitOutcome.failed:
        return (
          fill: AppColors.dangerSoft,
          border: AppColors.danger,
          icon: Icons.error_rounded,
          title: AppStrings.get('report_result_failed_title'),
          body:
              _submitFailureBody ?? AppStrings.get('report_result_failed_body'),
        );
      case _SubmitOutcome.rateLimited:
        return (
          fill: AppColors.dangerSoft,
          border: AppColors.danger,
          icon: Icons.schedule_rounded,
          title: AppStrings.get('report_result_rate_limited_title'),
          body:
              _submitFailureBody ??
              AppStrings.get('report_result_rate_limited_body'),
        );
    }
  }

  /// The submit outcome as on-screen text, so a user with TTS off still learns
  /// whether the report reached PDAO or is only queued on the device.
  Widget _buildResultBanner() {
    final outcome = _submitOutcome;
    if (outcome == null) return const SizedBox.shrink();
    final visuals = _outcomeVisuals(outcome);
    final showRetry =
        outcome == _SubmitOutcome.failed ||
        outcome == _SubmitOutcome.rateLimited;
    final showAfterSend =
        outcome == _SubmitOutcome.sent &&
        (_submittedCaseNumber ?? '').trim().isNotEmpty;

    return Semantics(
      liveRegion: false,
      readOnly: true,
      label: '${visuals.title}. ${visuals.body}',
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: visuals.fill,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: visuals.border, width: 3),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ExcludeSemantics(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(visuals.icon, size: 32, color: visuals.border),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          visuals.title,
                          style: TextStyle(
                            color: visuals.border,
                            fontSize: 20,
                            fontWeight: FontWeight.w900,
                            height: 1.2,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          visuals.body,
                          style: TextStyle(
                            color: AppColors.textPrimary,
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                            height: 1.3,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            if (showAfterSend) ...[
              const SizedBox(height: 14),
              _buildCaseNumberPlate((_submittedCaseNumber ?? '').trim()),
              const SizedBox(height: 14),
              Semantics(
                button: true,
                excludeSemantics: true,
                label: AppStrings.get('report_result_correct'),
                onTap: () => unawaited(_correctSubmittedReport()),
                child: SizedBox(
                  width: double.infinity,
                  child: OutlinedButton(
                    onPressed: () => unawaited(_correctSubmittedReport()),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.onSurfaceBrand,
                      side: BorderSide(color: AppColors.onSurfaceBrand, width: 2),
                      minimumSize: const Size.fromHeight(56),
                    ),
                    child: ExcludeSemantics(
                      child: Text(
                        AppStrings.get('report_result_correct'),
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Semantics(
                button: true,
                excludeSemantics: true,
                label: AppStrings.get('report_result_close'),
                onTap: () => unawaited(_closeAfterSuccess()),
                child: SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: () => unawaited(_closeAfterSuccess()),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.navy,
                      foregroundColor: Colors.white,
                      minimumSize: const Size.fromHeight(56),
                    ),
                    child: ExcludeSemantics(
                      child: Text(
                        AppStrings.get('report_result_close'),
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
            if (showRetry) ...[
              const SizedBox(height: 14),
              Semantics(
                button: true,
                excludeSemantics: true,
                label: AppStrings.get('report_result_retry'),
                onTap: () => unawaited(_retryAfterFailure()),
                child: SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: () => unawaited(_retryAfterFailure()),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.danger,
                      foregroundColor: Colors.white,
                      minimumSize: const Size.fromHeight(56),
                    ),
                    child: ExcludeSemantics(
                      child: Text(
                        AppStrings.get('report_result_retry'),
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// Visible, icon-backed error text for a required control (WCAG 1.4.1).
  Widget _buildFieldError(_ReportField field) {
    final message = _errorTextFor(field);
    if (message == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      // No liveRegion: _failValidation already announces via speakAccessible.
      child: Semantics(
        readOnly: true,
        label: '${AppStrings.get('report_error_prefix')} $message',
        child: ExcludeSemantics(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(
                Icons.error_outline_rounded,
                size: 22,
                color: AppColors.danger,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  message,
                  style: TextStyle(
                    color: AppColors.danger,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    height: 1.3,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _spokenSelectedMoney() {
    if (_selectedItems.isEmpty) {
      return AppStrings.get('report_no_denom_selected');
    }
    return joinSpokenList(
      _selectedItems.map(
        (item) => spokenReportQty(
          value: item.denomination,
          count: item.quantity,
        ),
      ),
    );
  }

  String _selectedMoneyText() {
    if (_selectedItems.isEmpty) {
      return AppStrings.get('report_no_denom_selected');
    }
    return joinSpokenList(
      _selectedItems.map((item) {
        final label = item.kind == 'coin' && item.denomination == 20
            ? AppStrings.get('report_20_coin_label')
            : AppStrings.get(
                'report_denom_pesos_label',
                params: {'value': '${item.denomination}'},
              );
        return AppStrings.get(
          'report_piece_of',
          params: {'count': '${item.quantity}', 'label': label},
        );
      }),
    );
  }

  String _reportRecapText() {
    if (_mode == _ReportMode.feedback) {
      if (_feedbackCategorySlug == null) {
        return AppStrings.get('report_error_no_category');
      }
      final category = _localizedFeedbackCategoryLabel(_feedbackCategorySlug!);
      final details = _feedbackDetailsController.text.trim();
      if (details.isEmpty) {
        return AppStrings.get(
          'report_feedback_summary_no_details',
          params: {'category': category},
        );
      }
      return AppStrings.get(
        'report_feedback_summary',
        params: {'category': category, 'details': details},
      );
    }
    if (_mode != _ReportMode.counterfeit) {
      return AppStrings.get('report_feedback_ready_summary');
    }
    final pieces = _selectedMoneyText();
    final place = _placeDetailController.text.trim();
    final venueCore = _venueType.isEmpty
        ? AppStrings.get('report_no_venue')
        : _effectiveVenue;
    final when = !_whenResolved || _whenHappened.isEmpty
        ? ''
        : AppStrings.get('report_when_$_whenHappened');
    final venue = [
      venueCore,
      if (place.isNotEmpty) place,
      if (when.isNotEmpty) when,
    ].join('. ');
    final barangay = _barangay.trim().isEmpty
        ? AppStrings.get('report_no_barangay')
        : _displayBarangay(_barangay);
    final mode = _isAnonymous
        ? AppStrings.get('report_anonymous')
        : AppStrings.get('report_need_assistance');
    return AppStrings.get(
      'report_counterfeit_summary',
      params: {
        'pieces': pieces,
        'venue': venue,
        'barangay': barangay,
        'mode': mode,
      },
    );
  }

  Widget _buildRecapBanner() {
    final recapPrefix = AppStrings.get('report_summary_prefix');
    final recapText = _reportRecapText();
    // Not a live region: every change here is already announced explicitly, so
    // marking it live made the screen say everything twice.
    return Semantics(
      label: a11yText('$recapPrefix. $recapText'),
      readOnly: true,
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: AppColors.iconTile,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppColors.navy, width: 2),
        ),
        child: ExcludeSemantics(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                recapPrefix,
                style: TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                recapText,
                style: TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  height: 1.25,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSubmitButton() {
    final label = AppStrings.get('report_submit_label');
    final submitLabel = _pendingSubmitConfirm
        ? AppStrings.get('report_confirm_send')
        : label;
    final submitSemantics = _pendingSubmitConfirm
        ? AppStrings.get('report_confirm_send')
        : label;
    return Semantics(
      button: true,
      enabled: !_isSubmitting,
      excludeSemantics: true,
      label: submitSemantics,
      onTap: _isSubmitting
          ? null
          : () => unawaited(_submitCurrent(fromTouchButton: true)),
      // No fixed height and no FittedBox: shrinking the label would cancel out
      // the larger font size a low-vision user deliberately chose (WCAG 1.4.4).
      child: ElevatedButton(
        onPressed: _isSubmitting
            ? null
            : () => unawaited(_submitCurrent(fromTouchButton: true)),
        style: ElevatedButton.styleFrom(
          backgroundColor: AppColors.navy,
          foregroundColor: Colors.white,
          disabledBackgroundColor: AppColors.disabled,
          minimumSize: const Size.fromHeight(56),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        ),
        child: ExcludeSemantics(
          child: Text(
            _isSubmitting
                ? AppStrings.get('report_submitting_short')
                : submitLabel,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w800,
              height: 1.2,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildStatusLiveText() {
    return Semantics(
      label: _statusMessage,
      readOnly: true,
      liveRegion: true,
      child: ExcludeSemantics(
        // No maxLines / ellipsis: the text must reflow, not truncate, when the
        // user raises the system font size (WCAG 1.4.4).
        child: Text(
          _statusMessage!,
          style: TextStyle(
            color: AppColors.textPrimary,
            fontSize: 15,
            fontWeight: FontWeight.w500,
            height: 1.3,
          ),
        ),
      ),
    );
  }

  Widget _buildFeedbackCategorySection() {
    final header = AppStrings.get('report_feedback_category_header');
    final hint = AppStrings.get('report_feedback_category_hint');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppHeading(header),
        const SizedBox(height: 6),
        ExcludeSemantics(
          child: Text(
            hint,
            style: TextStyle(
              color: AppColors.textSecondary,
              fontSize: 16,
              fontWeight: FontWeight.w500,
              height: 1.3,
            ),
          ),
        ),
        _buildFieldError(_ReportField.category),
        const SizedBox(height: 12),
        for (var i = 0; i < _feedbackCategoryOptions.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: _FeedbackCategoryChip(
              title: AppStrings.get(_feedbackCategoryOptions[i].labelKey),
              subtitle: AppStrings.get(_feedbackCategoryOptions[i].hintKey),
              selected:
                  _feedbackCategorySlug == _feedbackCategoryOptions[i].slug,
              semanticsLabel: talkBackItemPosition(
                label: AppStrings.get(_feedbackCategoryOptions[i].labelKey),
                index: i + 1,
                count: _feedbackCategoryOptions.length,
              ),
              onTap: () => unawaited(
                _selectFeedbackCategory(_feedbackCategoryOptions[i].slug),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildStorySection({
    required TextEditingController controller,
    required String header,
    required String fieldLabel,
    required String hint,
    required bool requiredField,
    _ReportField? errorField,
    ValueChanged<String>? onChanged,
  }) {
    final requiredHint = requiredField
        ? AppStrings.get('field_required_hint')
        : AppStrings.get('field_optional_hint');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppHeading(header),
        const SizedBox(height: 6),
        ExcludeSemantics(
          child: Text(
            hint,
            style: TextStyle(
              color: AppColors.textSecondary,
              fontSize: 16,
              fontWeight: FontWeight.w500,
              height: 1.3,
            ),
          ),
        ),
        if (errorField != null) _buildFieldError(errorField),
        const SizedBox(height: 10),
        Semantics(
          textField: true,
          excludeSemantics: true,
          label: talkBackText('$fieldLabel. $requiredHint'),
          value: a11yText(controller.text),
          child: TextFormField(
            controller: controller,
            minLines: 5,
            maxLines: 8,
            textCapitalization: TextCapitalization.sentences,
            style: TextStyle(
              color: AppColors.textPrimary,
              fontSize: 18,
              fontWeight: FontWeight.w600,
              height: 1.35,
            ),
            cursorColor: AppColors.textPrimary,
            onChanged: (value) {
              _pendingStoryEdit = _StoryEditIntent.none;
              onChanged?.call(value);
            },
            decoration: InputDecoration(
              floatingLabelBehavior: FloatingLabelBehavior.always,
              alignLabelWithHint: true,
              labelText: fieldLabel,
              filled: true,
              fillColor: AppColors.inputFill,
              contentPadding: const EdgeInsets.fromLTRB(16, 20, 16, 16),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: const BorderSide(color: AppColors.navy, width: 2),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildCaseNumberPlate(String caseId) {
    final heading = AppStrings.get('report_case_number_label');
    final remember = AppStrings.get('report_case_number_remember');
    final groups = caseId
        .trim()
        .split(RegExp(r'[-_\s]+'))
        .where((part) => part.isNotEmpty)
        .toList();
    return Semantics(
      readOnly: true,
      label: '$heading. ${spokenCaseNumber(caseId)}. $remember',
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
        decoration: BoxDecoration(
          color: AppColors.cardFill,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: AppColors.navy, width: 3),
        ),
        child: ExcludeSemantics(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                heading,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: AppColors.onSurfaceBrand,
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  height: 1.2,
                ),
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
                decoration: BoxDecoration(
                  color: AppColors.navy,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: SelectableText(
                  groups.isEmpty ? caseId : groups.join('  ·  '),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: AppColors.onBrandFill,
                    fontSize: 28,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 1.6,
                    height: 1.35,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                remember,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  height: 1.35,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Required answers first, then optional when/where/photo using the same
  /// full-width tiles as money and barangay.
  List<Widget> _buildCounterfeitFormChildren() {
    final done =
        _submitOutcome == _SubmitOutcome.sent ||
        _submitOutcome == _SubmitOutcome.queued;
    if (done) {
      return [_buildResultBanner()];
    }
    return [
      if (_submitOutcome != null) ...[
        _buildResultBanner(),
        const SizedBox(height: 16),
      ],
      _buildAskCard(),
      const SizedBox(height: 16),
      _buildPickerButton(
        text: _selectedItems.isEmpty
            ? AppStrings.get('report_money_picker_empty')
            : AppStrings.get(
                'report_money_picker_filled',
                params: {'summary': _selectedMoneyText()},
              ),
        semanticsLabel: _selectedItems.isEmpty
            ? '${AppStrings.get('report_money_picker_empty')}. '
                  '${AppStrings.get('field_required_hint')}'
            : AppStrings.get(
                'report_money_picker_filled',
                params: {'summary': _selectedMoneyText()},
              ),
        filled: _selectedItems.isNotEmpty,
        hasError: _fieldErrors.contains(_ReportField.denomination),
        onTap: () => unawaited(_openMoneyPickerSheet()),
      ),
      _buildFieldError(_ReportField.denomination),
      const SizedBox(height: 12),
      _buildPickerButton(
        text: _barangay.isEmpty
            ? AppStrings.get('report_select_barangay')
            : AppStrings.get(
                'report_barangay_selected',
                params: {'name': _displayBarangay(_barangay)},
              ),
        semanticsLabel: _barangay.isEmpty
            ? '${AppStrings.get('report_select_barangay')}. '
                  '${AppStrings.get('field_required_hint')}'
            : AppStrings.get(
                'report_barangay_selected',
                params: {'name': _displayBarangay(_barangay)},
              ),
        filled: _barangay.isNotEmpty,
        hasError: _fieldErrors.contains(_ReportField.barangay),
        onTap: () => unawaited(_openAllBarangaysSheet()),
      ),
      _buildFieldError(_ReportField.barangay),
      const SizedBox(height: 16),
      Focus(
        key: _venueSectionKey,
        focusNode: _venueHeaderFocusNode,
        child: _buildSectionHeader(AppStrings.get('report_where_got_it')),
      ),
      const SizedBox(height: 6),
      _buildSectionHint(AppStrings.get('report_venue_core_hint')),
      const SizedBox(height: 8),
      _buildChoiceGrid(
        children: [
          for (var i = 0; i < _locationTypes.length; i++)
            _buildLocationChip(
              _locationTypes[i],
              index: i + 1,
              count: _locationTypes.length + 1,
            ),
          _buildSkipVenueChip(index: _locationTypes.length + 1),
        ],
      ),
      if (_venueType == _otherVenue) ...[
        const SizedBox(height: 12),
        _buildSectionHeader(AppStrings.get('report_venue_other_label')),
        const SizedBox(height: 6),
        _buildSectionHint(AppStrings.get('report_venue_other_hint')),
        const SizedBox(height: 10),
        _buildWrappingField(
          controller: _venueOtherController,
          semanticsLabel: AppStrings.get('report_venue_other_label'),
        ),
      ],
      const SizedBox(height: 20),
      _buildSectionHeader(AppStrings.get('report_optional_section')),
      const SizedBox(height: 6),
      _buildSectionHint(AppStrings.get('report_optional_section_hint')),
      const SizedBox(height: 16),
      _buildSectionHeader(AppStrings.get('report_when_header')),
      const SizedBox(height: 8),
      _buildChoiceGrid(
        children: [
          for (var i = 0; i < _whenKeys.length; i++)
            _buildWhenChip(
              _whenKeys[i],
              index: i + 1,
              count: _whenKeys.length,
            ),
        ],
      ),
      const SizedBox(height: 16),
      _buildSectionHeader(AppStrings.get('report_place_label')),
      const SizedBox(height: 6),
      _buildSectionHint(AppStrings.get('report_place_hint')),
      const SizedBox(height: 10),
      _buildWrappingField(
        controller: _placeDetailController,
        semanticsLabel:
            '${AppStrings.get('report_place_label')}. '
            '${AppStrings.get('field_optional_hint')}',
      ),
      const SizedBox(height: 16),
      _buildSectionHeader(AppStrings.get('report_photo_header')),
      const SizedBox(height: 8),
      _buildPhotoCard(),
      const SizedBox(height: 16),
      _buildStorySection(
        controller: _incidentNotesController,
        header: AppStrings.get('report_story_header'),
        fieldLabel: AppStrings.get('report_incident_details_label'),
        hint: AppStrings.get('report_incident_hint'),
        errorField: null,
        requiredField: false,
        onChanged: (value) {
          _voiceTranscript = value;
          if (_pendingSubmitConfirm) {
            setState(() => _pendingSubmitConfirm = false);
          }
        },
      ),
      const SizedBox(height: 16),
      _buildSectionHeader(AppStrings.get('report_mode_header')),
      const SizedBox(height: 10),
      _buildAssistanceCard(),
      if (_statusMessage != null) ...[
        const SizedBox(height: 12),
        _buildStatusLiveText(),
      ],
      const SizedBox(height: 16),
      _buildRecapBanner(),
    ];
  }

  /// The one instruction the user needs right now, as the first focus stop.
  Widget _buildAskCard() {
    final ask = _nextAsk();
    return Semantics(
      readOnly: true,
      focusable: true,
      label: a11yText(ask),
      excludeSemantics: true,
      child: Focus(
        focusNode: _askCardFocusNode,
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: AppColors.navy,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Text(
            ask,
            style: TextStyle(
              color: AppColors.onBrandFill,
              fontSize: 20,
              fontWeight: FontWeight.w800,
              height: 1.25,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPickerButton({
    required String text,
    required String semanticsLabel,
    required bool filled,
    required VoidCallback onTap,
    bool hasError = false,
    IconData? icon,
  }) {
    final borderColor = hasError ? AppColors.danger : AppColors.navy;
    return Semantics(
      button: true,
      excludeSemantics: true,
      label: a11yText(semanticsLabel),
      onTap: onTap,
      child: Material(
        color: filled ? AppColors.iconTile : AppColors.cardFill,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(16),
          child: Container(
            width: double.infinity,
            constraints: const BoxConstraints(minHeight: 64),
            alignment: Alignment.centerLeft,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: borderColor, width: hasError ? 3 : 2),
            ),
            child: ExcludeSemantics(
              child: Row(
                children: [
                  Icon(
                    icon ??
                        (filled
                            ? Icons.check_circle_rounded
                            : Icons.radio_button_unchecked_rounded),
                    size: 26,
                    color: filled ? AppColors.success : borderColor,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      text,
                      softWrap: true,
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                        color: AppColors.textPrimary,
                        height: 1.2,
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
  }

  Widget _buildSectionHeader(String text) {
    return AppHeading(text);
  }

  Widget _buildSectionHint(String text) {
    return Text(
      text,
      style: TextStyle(
        color: AppColors.textSecondary,
        fontSize: 16,
        fontWeight: FontWeight.w500,
        height: 1.35,
      ),
    );
  }

  Widget _buildChoiceGrid({required List<Widget> children, int columns = 2}) {
    final rows = <Widget>[];
    for (var i = 0; i < children.length; i += columns) {
      final slice = children.sublist(
        i,
        i + columns > children.length ? children.length : i + columns,
      );
      rows.add(
        Padding(
          padding: EdgeInsets.only(bottom: i + columns < children.length ? 8 : 0),
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var c = 0; c < columns; c++) ...[
                  if (c > 0) const SizedBox(width: 8),
                  Expanded(
                    child: c < slice.length ? slice[c] : const SizedBox.shrink(),
                  ),
                ],
              ],
            ),
          ),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: rows,
    );
  }

  Widget _buildWrappingField({
    required TextEditingController controller,
    required String semanticsLabel,
    TextInputType? keyboardType,
  }) {
    return Semantics(
      textField: true,
      excludeSemantics: true,
      label: talkBackText(semanticsLabel),
      value: a11yText(controller.text),
      child: TextFormField(
        controller: controller,
        minLines: 2,
        maxLines: 4,
        keyboardType: keyboardType,
        textCapitalization: TextCapitalization.sentences,
        style: TextStyle(
          color: AppColors.textPrimary,
          fontSize: 18,
          fontWeight: FontWeight.w600,
          height: 1.35,
        ),
        cursorColor: AppColors.textPrimary,
        onChanged: (_) => setState(() => _pendingSubmitConfirm = false),
        decoration: InputDecoration(
          filled: true,
          fillColor: AppColors.inputFill,
          floatingLabelBehavior: FloatingLabelBehavior.never,
          alignLabelWithHint: true,
          hintMaxLines: 4,
        ),
      ),
    );
  }

  Future<void> _openMoneyPickerSheet() async {
    if (_activeOverlay != _ReportOverlay.none) return;
    setState(() => _activeOverlay = _ReportOverlay.money);
    final moneyChoices = joinSpokenList([
      for (final option in [..._billOptions, ..._coinOptions])
        '${option.value}',
    ]);
    unawaited(
      _speakFeedback(
        '${AppStrings.get('open_select_money')} ${AppStrings.get('picker_choices', params: {'list': moneyChoices})}',
        interrupt: true,
      ),
    );
    Map<String, int>? result;
    try {
      result = await showAppPopupSheet<Map<String, int>>(
        context: context,
        isScrollControlled: true,
        semanticLabel: AppStrings.get('report_money_sheet_title'),
        persistentFooter: _voiceCommandsEnabled ? _holdToSpeakBar() : null,
        builder: (sheetContext) {
          return _MoneyPickerSheet(
            billOptions: _billOptions,
            coinOptions: _coinOptions,
            initialQuantities: {
              for (final entry in _items.entries) entry.key: entry.value.quantity,
            },
            title: AppStrings.get('report_money_sheet_title'),
            closeLabel: AppStrings.get('report_close_button_semantics'),
          );
        },
      );
    } finally {
      if (mounted) setState(() => _activeOverlay = _ReportOverlay.none);
    }
    if (!mounted) return;
    if (result == null) {
      if (_selectedItems.isEmpty) {
        await _speakFeedback(
          AppStrings.get('no_money_selected'),
          interrupt: true,
        );
      }
      return;
    }
    final picked = result;
    setState(() {
      _items.clear();
      for (final option in [..._billOptions, ..._coinOptions]) {
        final quantity = picked[option.key] ?? 0;
        if (quantity <= 0) continue;
        _items[option.key] = _ReportItem(
          denomination: option.value,
          kind: option.kind,
          quantity: quantity,
        );
      }
      _pendingSubmitConfirm = false;
      if (_items.isNotEmpty) _fieldErrors.remove(_ReportField.denomination);
    });
    debugPrint(
      '[REPORT-TOUCH] Money picker -> ${_selectedItems.map((e) => '${e.denomination}x${e.quantity}').toList()}',
    );
    if (_selectedItems.isEmpty) {
      await _speakFeedback(
        AppStrings.get('no_money_selected'),
        interrupt: true,
      );
      return;
    }
    await _announceAccessible(
      '${_spokenSelectedMoney()}. ${_nextAsk()}',
      interrupt: true,
    );
  }

  Widget _buildAssistanceCard() {
    final anonymousLabel = AppStrings.get('report_anonymous');
    final assistanceLabel = AppStrings.get('report_need_assistance');
    return Semantics(
      explicitChildNodes: true,
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: AppColors.cardFill,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.navy, width: 2),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: _buildAssistanceToggle(
                      selected: _isAnonymous,
                      label: anonymousLabel,
                      onTap: () => unawaited(_setAnonymousMode(true)),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _buildAssistanceToggle(
                      selected: !_isAnonymous,
                      label: assistanceLabel,
                      onTap: () => unawaited(_setAnonymousMode(false)),
                    ),
                  ),
                ],
              ),
            ),
            if (!_isAnonymous) ...[
              const SizedBox(height: 12),
              Semantics(
                textField: true,
                excludeSemantics: true,
                label: talkBackText(AppStrings.get('report_reporter_name')),
                value: a11yText(_reporterNameController.text),
                child: TextFormField(
                  controller: _reporterNameController,
                  textCapitalization: TextCapitalization.words,
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                  ),
                  cursorColor: AppColors.textPrimary,
                  decoration: InputDecoration(
                    labelText: AppStrings.get('report_reporter_name'),
                    filled: true,
                    fillColor: AppColors.inputFill,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Semantics(
                textField: true,
                excludeSemantics: true,
                label: talkBackText(AppStrings.get('report_contact_phone')),
                value: a11yText(_contactPhoneController.text),
                child: TextFormField(
                  controller: _contactPhoneController,
                  keyboardType: TextInputType.phone,
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                  ),
                  cursorColor: AppColors.textPrimary,
                  onChanged: (_) {
                    if (_fieldErrors.contains(_ReportField.contact)) {
                      setState(() => _fieldErrors.remove(_ReportField.contact));
                    }
                  },
                  decoration: InputDecoration(
                    labelText: AppStrings.get('report_contact_phone'),
                    filled: true,
                    fillColor: AppColors.inputFill,
                  ),
                ),
              ),
              _buildFieldError(_ReportField.contact),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildAssistanceToggle({
    required bool selected,
    required String label,
    required VoidCallback onTap,
  }) {
    return Semantics(
      inMutuallyExclusiveGroup: true,
      selected: selected ? true : null,
      button: true,
      excludeSemantics: true,
      label: talkBackText(label),
      onTap: onTap,
      child: Material(
        color: selected ? AppColors.navy : AppColors.cardFill,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 64),
            child: Container(
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.navy, width: 2),
              ),
              child: ExcludeSemantics(
                child: Text(
                  label,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: selected ? Colors.white : AppColors.textPrimary,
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
    );
  }

  Widget _buildWhenChip(
    String key, {
    required int index,
    required int count,
  }) {
    final label = AppStrings.get('report_when_$key');
    final selected = _whenHappened == key;
    return Semantics(
      button: true,
      selected: selected ? true : null,
      excludeSemantics: true,
      label: talkBackItemPosition(label: label, index: index, count: count),
      onTap: () => unawaited(_selectWhen(key)),
      child: _buildEqualChoiceTile(
        selected: selected,
        label: label,
        onTap: () => unawaited(_selectWhen(key)),
      ),
    );
  }

  Future<void> _selectWhen(String key) async {
    setState(() {
      _whenHappened = key;
      _whenResolved = true;
      _pendingSubmitConfirm = false;
    });
    await _announceAnswerThenAsk(AppStrings.get('report_when_$key'));
  }

  Widget _buildPhotoCard() {
    final hasPhoto = _evidenceJpeg != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildPickerButton(
          text: hasPhoto
              ? AppStrings.get('report_photo_attached')
              : AppStrings.get('report_photo_empty'),
          semanticsLabel: hasPhoto
              ? AppStrings.get('report_photo_attached')
              : AppStrings.get('report_photo_empty'),
          filled: hasPhoto,
          icon: hasPhoto
              ? Icons.check_circle_rounded
              : Icons.photo_camera_outlined,
          onTap: () => unawaited(_pickEvidencePhoto()),
        ),
        if (hasPhoto) ...[
          const SizedBox(height: 8),
          ExcludeSemantics(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Image.memory(
                _evidenceJpeg!,
                height: 140,
                width: double.infinity,
                fit: BoxFit.cover,
              ),
            ),
          ),
          const SizedBox(height: 8),
          Semantics(
            button: true,
            excludeSemantics: true,
            label: AppStrings.get('report_photo_remove'),
            onTap: _clearEvidencePhoto,
            child: TextButton(
              onPressed: _clearEvidencePhoto,
              child: ExcludeSemantics(
                child: Text(
                  AppStrings.get('report_photo_remove'),
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: AppColors.onSurfaceBrand,
                  ),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }

  Future<void> _pickEvidencePhoto() async {
    try {
      final bytes = await captureRearCameraPhoto(context);
      if (!mounted) return;
      if (bytes == null || bytes.isEmpty) {
        await _announceAnswerThenAsk(AppStrings.get('report_photo_cancelled'));
        return;
      }
      setState(() {
        _evidenceJpeg = bytes;
        _photoResolved = true;
        _pendingSubmitConfirm = false;
      });
      await _announceAnswerThenAsk(AppStrings.get('report_photo_attached'));
    } catch (e) {
      debugPrint('[REPORT-PHOTO] pick failed: $e');
      if (!mounted) return;
      await _announceAccessible(AppStrings.get('report_photo_failed'));
    }
  }

  void _clearEvidencePhoto() {
    setState(() => _evidenceJpeg = null);
    unawaited(_announceAccessible(AppStrings.get('report_photo_removed')));
  }

  Widget _buildSkipVenueChip({required int index}) {
    final selected = _venueResolved && _venueType.isEmpty;
    final label = AppStrings.get('report_skip_optional');
    return Semantics(
      button: true,
      selected: selected ? true : null,
      excludeSemantics: true,
      label: talkBackItemPosition(
        label: label,
        index: index,
        count: _locationTypes.length + 1,
      ),
      onTap: () => unawaited(_skipVenueSelection()),
      child: _buildEqualChoiceTile(
        selected: selected,
        label: label,
        onTap: () => unawaited(_skipVenueSelection()),
      ),
    );
  }

  Future<void> _skipVenueSelection() async {
    setState(() {
      _venueType = '';
      _venueResolved = true;
      _pendingSubmitConfirm = false;
    });
    await _announceAnswerThenAsk(AppStrings.get('report_skip_optional'));
  }

  Widget _buildLocationChip(
    String location, {
    required int index,
    required int count,
  }) {
    final selected = _venueType == location;
    return Semantics(
      button: true,
      selected: selected ? true : null,
      excludeSemantics: true,
      label: talkBackItemPosition(
        label: AppStrings.get(
          'report_venue_label',
          params: {'location': location},
        ),
        index: index,
        count: count,
      ),
      onTap: () => unawaited(_selectLocationType(location)),
      child: _buildEqualChoiceTile(
        selected: selected,
        label: location,
        onTap: () => unawaited(_selectLocationType(location)),
      ),
    );
  }

  Widget _buildEqualChoiceTile({
    required bool selected,
    required String label,
    required VoidCallback onTap,
  }) {
    return Material(
      color: selected ? AppColors.navy : AppColors.cardFill,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          width: double.infinity,
          constraints: const BoxConstraints(minHeight: 64),
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppColors.navy, width: 2),
          ),
          child: ExcludeSemantics(
            child: Text(
              label,
              textAlign: TextAlign.center,
              softWrap: true,
              style: TextStyle(
                color: selected ? Colors.white : AppColors.textPrimary,
                fontSize: 18,
                fontWeight: FontWeight.w800,
                height: 1.2,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Quantity picker in a sliding overlay. Sighted users tap plus/minus.
/// TalkBack gets one button per bill or coin: double-tap picks that piece
/// and closes. No adjustable / multi-select.
class _MoneyPickerSheet extends StatefulWidget {
  const _MoneyPickerSheet({
    required this.billOptions,
    required this.coinOptions,
    required this.initialQuantities,
    required this.title,
    required this.closeLabel,
  });

  final List<_DenomOption> billOptions;
  final List<_DenomOption> coinOptions;
  final Map<String, int> initialQuantities;
  final String title;
  final String closeLabel;

  @override
  State<_MoneyPickerSheet> createState() => _MoneyPickerSheetState();
}

class _MoneyPickerSheetState extends State<_MoneyPickerSheet> {
  late final Map<String, int> _quantities = {...widget.initialQuantities};

  bool get _isTl => AppStrings.activeLanguage != 'en';

  int get _selectedCount =>
      _quantities.values.fold<int>(0, (sum, value) => sum + value);

  static const int _maxQuantity = 99;

  String _quantityValue(int quantity) {
    if (quantity <= 0) return AppStrings.get('report_denom_value_none');
    return AppStrings.get(
      'report_denom_value',
      params: {'quantity': '$quantity'},
    );
  }

  void _setQuantity(_DenomOption option, int next) {
    final quantity = next.clamp(0, _maxQuantity);
    setState(() {
      if (quantity <= 0) {
        _quantities.remove(option.key);
      } else {
        _quantities[option.key] = quantity;
      }
    });
    debugPrint(
      '[REPORT-TOUCH] Selected ${option.displayLabel} | Count=$quantity',
    );
    // TalkBack already announces the new slider value.
    if (isScreenReaderEnabled()) return;
    final message = quantity <= 0
        ? AppStrings.get('report_removed')
        : AppStrings.get(
            'report_qty_spoken',
            params: {
              'count': spokenCountWord(quantity),
              'value': '${option.value}',
            },
          );
    unawaited(speakAccessible(message, context: context));
  }

  /// Screen-reader shortcut: one activate picks the bill AND closes the sheet,
  /// so the user does not swipe to the bottom Save for the common "one piece"
  /// case. Plus / minus and the Save button still allow several pieces.
  void _selectSingleAndClose(_DenomOption option) {
    setState(() {
      _quantities[option.key] = _quantities[option.key] ?? 1;
    });
    debugPrint(
      '[REPORT-TOUCH] Quick pick ${option.displayLabel} | Count=1',
    );
    _close();
  }

  void _close() => Navigator.of(context).pop(_quantities);

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppSheetTitleBar(
            title: widget.title,
            onClose: _close,
            closeLabel: widget.closeLabel,
          ),
          Expanded(
            child: ListView(
              addSemanticIndexes: false,
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              children: [
                Semantics(
                  readOnly: true,
                  excludeSemantics: true,
                  label: talkBackText(
                    AppStrings.get('report_money_sheet_hint'),
                  ),
                  child: Text(
                    AppStrings.get('report_money_sheet_hint'),
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF475569),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                _sectionHeader(AppStrings.get('report_banknotes')),
                const SizedBox(height: 10),
                _grid(widget.billOptions),
                const SizedBox(height: 18),
                _sectionHeader(AppStrings.get('report_coins')),
                const SizedBox(height: 10),
                _grid(widget.coinOptions),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
            child: Semantics(
              button: true,
              excludeSemantics: true,
              label: talkBackText(
                '${AppStrings.get('report_done_button')}. '
                '${AppStrings.get('report_money_selected_count', params: {'count': '$_selectedCount'})}',
              ),
              onTap: _close,
              child: SizedBox(
                height: 60,
                child: ElevatedButton(
                  onPressed: _close,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.navy,
                    foregroundColor: Colors.white,
                    minimumSize: const Size.fromHeight(60),
                  ),
                  child: ExcludeSemantics(
                    child: Text(
                      AppStrings.get('report_done_button'),
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _sectionHeader(String label) {
    return AppHeading(label);
  }

  Widget _grid(List<_DenomOption> options) {
    final rows = <Widget>[];
    for (var i = 0; i < options.length; i += 2) {
      rows.add(
        Padding(
          padding: EdgeInsets.only(bottom: i + 2 < options.length ? 10 : 0),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: _denomCard(options[i], i + 1, options.length)),
              const SizedBox(width: 10),
              Expanded(
                child: i + 1 < options.length
                    ? _denomCard(options[i + 1], i + 2, options.length)
                    : const SizedBox.shrink(),
              ),
            ],
          ),
        ),
      );
    }
    return Column(children: rows);
  }

  Widget _denomCard(_DenomOption option, int index, int count) {
    final quantity = _quantities[option.key] ?? 0;
    final selected = quantity > 0;
    final readerOn = isScreenReaderEnabled();
    final spoken = talkBackItemPosition(
      label: option.accessibleLabel,
      index: index,
      count: count,
    );

    final card = Material(
      color: selected ? AppColors.iconTile : AppColors.cardFill,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        constraints: const BoxConstraints(minHeight: 120),
        padding: const EdgeInsets.fromLTRB(8, 10, 8, 8),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: selected ? AppColors.navy : AppColors.textPrimary,
            width: 2,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              option.localizedLabel(_isTl),
              textAlign: TextAlign.center,
              style: TextStyle(
                color: selected ? AppColors.onSurfaceBrand : AppColors.textPrimary,
                fontSize: 20,
                fontWeight: FontWeight.w800,
                height: 1.2,
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: _DenomStepButton(
                    icon: Icons.remove,
                    enabled: selected,
                    onPressed: selected
                        ? () => _setQuantity(option, quantity - 1)
                        : null,
                  ),
                ),
                SizedBox(
                  width: 36,
                  child: Text(
                    '$quantity',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ),
                Expanded(
                  child: _DenomStepButton(
                    icon: Icons.add,
                    enabled: true,
                    onPressed: () => _setQuantity(option, quantity + 1),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );

    if (readerOn) {
      return Semantics(
        button: true,
        excludeSemantics: true,
        label: talkBackText(
          spoken,
          hint: AppStrings.get('report_denom_pick_hint'),
        ),
        onTap: () => _selectSingleAndClose(option),
        child: card,
      );
    }

    return Semantics(
      container: true,
      excludeSemantics: true,
      label: spoken,
      value: _quantityValue(quantity),
      onTap: () => _setQuantity(option, selected ? 0 : 1),
      child: card,
    );
  }
}

class _DenomStepButton extends StatelessWidget {
  const _DenomStepButton({
    required this.icon,
    required this.enabled,
    required this.onPressed,
  });

  final IconData icon;
  final bool enabled;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: enabled ? AppColors.navy : AppColors.hairline,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          constraints: const BoxConstraints(minHeight: 56, minWidth: 56),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: enabled ? AppColors.navy : AppColors.disabled,
              width: 2,
            ),
          ),
          child: Icon(
            icon,
            size: 28,
            color: enabled ? Colors.white : AppColors.textMuted,
          ),
        ),
      ),
    );
  }
}

class _BarangayPickerSheet extends StatefulWidget {
  const _BarangayPickerSheet({
    required this.barangays,
    required this.selectedBarangay,
    required this.title,
    required this.closeLabel,
    required this.searchLabel,
  });

  final List<String> barangays;
  final String selectedBarangay;
  final String title;
  final String closeLabel;
  final String searchLabel;

  @override
  State<_BarangayPickerSheet> createState() => _BarangayPickerSheetState();
}

class _BarangayPickerSheetState extends State<_BarangayPickerSheet> {
  late final TextEditingController _searchController;

  @override
  void initState() {
    super.initState();
    _searchController = TextEditingController();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final query = _searchController.text.trim().toLowerCase();
    final filtered = query.isEmpty
        ? widget.barangays
        : widget.barangays
              .where((name) => name.toLowerCase().contains(query))
              .toList();
    final media = MediaQuery.of(context);
    return Padding(
      padding: EdgeInsets.only(bottom: media.viewInsets.bottom),
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AppSheetTitleBar(
              title: widget.title,
              onClose: () => Navigator.of(context).pop(),
              closeLabel: widget.closeLabel,
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: Semantics(
                textField: true,
                excludeSemantics: true,
                label: talkBackText(
                  widget.searchLabel,
                  hint: AppStrings.get('report_search_barangay_hint'),
                ),
                value: a11yText(_searchController.text),
                child: TextField(
                  controller: _searchController,
                  onChanged: (_) => setState(() {}),
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                  ),
                  cursorColor: AppColors.textPrimary,
                  decoration: InputDecoration(
                    labelText: widget.searchLabel,
                    floatingLabelBehavior: FloatingLabelBehavior.always,
                    filled: true,
                    fillColor: AppColors.inputFill,
                    contentPadding: const EdgeInsets.fromLTRB(16, 20, 16, 16),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
              child: Semantics(
                liveRegion: true,
                readOnly: true,
                excludeSemantics: true,
                label: talkBackText(
                  AppStrings.get(
                    'report_barangay_result_count',
                    params: {'count': '${filtered.length}'},
                  ),
                ),
                child: Text(
                  AppStrings.get(
                    'report_barangay_result_count',
                    params: {'count': '${filtered.length}'},
                  ),
                  style: TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
            Expanded(
              child: ListView.builder(
                addSemanticIndexes: false,
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                itemCount: filtered.length,
                itemBuilder: (context, index) {
                  final name = filtered[index];
                  final selected = widget.selectedBarangay == name;
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Semantics(
                      button: true,
                      selected: selected ? true : null,
                      label: talkBackItemPosition(
                        label: name,
                        index: index + 1,
                        count: filtered.length,
                      ),
                      excludeSemantics: true,
                      onTap: () => Navigator.of(context).pop(name),
                      child: Material(
                        color: selected ? AppColors.iconTile : AppColors.cardFill,
                        child: InkWell(
                          onTap: () => Navigator.of(context).pop(name),
                          child: Container(
                            height: 64,
                            alignment: Alignment.centerLeft,
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            decoration: BoxDecoration(
                              border: Border.all(
                                color: selected
                                    ? AppColors.navy
                                    : AppColors.cardBorder,
                                width: 2,
                              ),
                            ),
                            child: ExcludeSemantics(
                              child: Text(
                                name,
                                style: TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.w800,
                                  color: AppColors.textPrimary,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FeedbackCategoryChip extends StatelessWidget {
  const _FeedbackCategoryChip({
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.semanticsLabel,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final bool selected;
  final String semanticsLabel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected ? true : null,
      excludeSemantics: true,
      label: talkBackText(semanticsLabel),
      onTap: onTap,
      child: Material(
        color: selected ? AppColors.iconTile : AppColors.cardFill,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(16),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 72),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: selected ? AppColors.navy : AppColors.cardBorder,
                  width: selected ? 2.5 : 1.5,
                ),
              ),
              child: ExcludeSemantics(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Selection is shown by an icon, not by fill colour alone
                    // (WCAG 1.4.1).
                    Icon(
                      selected
                          ? Icons.check_circle_rounded
                          : Icons.radio_button_unchecked_rounded,
                      size: 26,
                      color: selected
                          ? AppColors.success
                          : AppColors.cardBorder,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            style: TextStyle(
                              color: AppColors.onSurfaceBrand,
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            subtitle,
                            style: TextStyle(
                              color: AppColors.textMuted,
                              fontSize: 16,
                              fontWeight: FontWeight.w500,
                              height: 1.25,
                            ),
                          ),
                        ],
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
}

class _ChoiceCard extends StatelessWidget {
  final String title;
  final String subtitle;
  final IconData icon;
  final VoidCallback onTap;

  const _ChoiceCard({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      excludeSemantics: true,
      onTap: onTap,
      // The subtitle is part of the label so a screen reader user hears what
      // the card actually does, not just its name.
      label: talkBackText('$title. $subtitle'),
      child: Material(
        color: AppColors.isDark ? AppColors.navy : AppColors.cardFill,
        borderRadius: BorderRadius.circular(24),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 110),
            child: Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(24),
                border: Border.all(
                  color: AppColors.isDark
                      ? AppColors.navy
                      : AppColors.cardBorder,
                  width: 1.5,
                ),
              ),
              child: ExcludeSemantics(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: AppColors.isDark
                            ? AppColors.blue
                            : AppColors.iconTile,
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        icon,
                        size: 30,
                        color: AppColors.isDark
                            ? AppColors.onBrandFill
                            : AppColors.navy,
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            title,
                            style: TextStyle(
                              color: AppColors.isDark
                                  ? AppColors.onBrandFill
                                  : AppColors.navy,
                              fontSize: 22,
                              fontWeight: FontWeight.w800,
                              height: 1.25,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            subtitle,
                            style: TextStyle(
                              color: AppColors.isDark
                                  ? AppColors.onHeroMuted
                                  : AppColors.textMuted,
                              fontSize: 15,
                              fontWeight: FontWeight.w500,
                              height: 1.3,
                            ),
                          ),
                        ],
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
}

/// Voice parse of a counterfeit utterance (denomination, venue, barangay).
/// Tiny test hook — the interview UI still owns follow-up state.
class CounterfeitVoiceParse {
  const CounterfeitVoiceParse({
    required this.items,
    this.venue,
    this.barangay,
  });

  final List<({int denomination, int quantity})> items;
  final String? venue;
  final String? barangay;
}

CounterfeitVoiceParse parseCounterfeitUtterance(
  String utterance, {
  bool extractItems = true,
}) {
  final parsed = _CounterfeitNlu.parse(
    utterance,
    extractItems: extractItems,
  );
  return CounterfeitVoiceParse(
    items: [
      for (final item in parsed.items)
        (denomination: item.denomination, quantity: item.quantity),
    ],
    venue: parsed.venue,
    barangay: parsed.barangay,
  );
}

class _ParsedCounterfeit {
  const _ParsedCounterfeit({required this.items, this.venue, this.barangay});

  final List<_ReportItem> items;
  final String? venue;
  final String? barangay;
}

class _CounterfeitNlu {
  static const Map<String, int> _qtyWords = {
    'isa': 1,
    'isang': 1,
    'one': 1,
    'a': 1,
    'dalawa': 2,
    'dalawang': 2,
    'two': 2,
    'tatlo': 3,
    'tatlong': 3,
    'three': 3,
    'apat': 4,
    'apat na': 4,
    'four': 4,
    'lima': 5,
    'limang': 5,
    'five': 5,
    'anim': 6,
    'anim na': 6,
    'six': 6,
    'pito': 7,
    'pitong': 7,
    'seven': 7,
    'walo': 8,
    'walong': 8,
    'eight': 8,
    'siyam': 9,
    'siyam na': 9,
    'nine': 9,
    'sampu': 10,
    'sampung': 10,
    'ten': 10,
  };

  static _ParsedCounterfeit parse(
    String utterance, {
    String? defaultVenue,
    String? defaultBarangay,
    bool extractItems = true,
    bool narrativeMode = false,
  }) {
    // Only digit grouping is stripped here; currency nouns are removed later by
    // _currencyFiller. The old blanket replaceAll('peso', ' ') turned "pesos"
    // into a stray "s" and broke the amount patterns.
    final text = VoiceCommandParser.normalize(utterance.replaceAll(',', ''));
    final items = extractItems
        ? _extractItems(text)
        : (narrativeMode
              ? _extractPekeContextItems(text)
              : const <_ReportItem>[]);
    return _ParsedCounterfeit(
      items: items,
      venue: _extractVenue(text) ?? defaultVenue,
      barangay:
          _extractBarangay(utterance) ??
          _extractBarangay(text) ??
          defaultBarangay,
    );
  }

  static List<_ReportItem> _extractItems(String text) {
    final merged = <String, _ReportItem>{};

    void addItem(int denomination, int quantity, String kind) {
      if (denomination <= 0 || quantity <= 0) return;
      final item = _ReportItem(
        denomination: denomination,
        kind: kind,
        quantity: quantity,
      );
      final existing = merged[item.key];
      if (existing == null) {
        merged[item.key] = item;
      } else {
        existing.quantity += quantity;
      }
    }

    // Spoken amounts become digits first, then quantities are read off the
    // digits. Each match is consumed so leftovers are unambiguous, instead of
    // guessing at overlaps by character offset.
    var remaining = _canonicalizeAmounts(
      _splitGluedAmountSpeech(text),
    ).replaceAll(_currencyFiller, ' ').replaceAll(RegExp(r'\s+'), ' ');

    String consume(
      String source,
      RegExp pattern,
      void Function(Match) onMatch,
    ) {
      return source.replaceAllMapped(pattern, (match) {
        onMatch(match);
        return ' ';
      });
    }

    // "2 piraso ng 100"
    remaining = consume(
      remaining,
      RegExp(
        '\\b(\\d{1,2}|$_qtyWordAlt)\\s*$_pieceAlt\\s*(?:ng\\s+)?($_denomAlt)\\b',
      ),
      (m) {
        final denom = int.parse(m.group(2)!);
        addItem(denom, _parseQty(m.group(1)!), _kindFor(denom, '', text));
      },
    );
    // "500 dalawang piraso"
    remaining = consume(
      remaining,
      RegExp('\\b($_denomAlt)\\s+(\\d{1,2}|$_qtyWordAlt)\\s*$_pieceAlt\\b'),
      (m) {
        final denom = int.parse(m.group(1)!);
        addItem(denom, _parseQty(m.group(2)!), _kindFor(denom, '', text));
      },
    );
    // "tatlong 100" — a word quantity straight before an amount.
    remaining = consume(
      remaining,
      RegExp('\\b($_qtyWordAlt)\\s+(?:na\\s+|ng\\s+)?($_denomAlt)\\b'),
      (m) {
        final denom = int.parse(m.group(2)!);
        addItem(denom, _parseQty(m.group(1)!), _kindFor(denom, '', text));
      },
    );
    // Whatever is left is an amount spoken on its own.
    consume(remaining, RegExp('\\b($_denomAlt)\\b'), (m) {
      final denom = int.parse(m.group(1)!);
      addItem(denom, 1, _kindFor(denom, '', text));
    });

    return merged.values.toList();
  }

  /// From a narrated story, take only the denomination spoken near "peke".
  /// This ignores the amount paid with (e.g. 1000 to the cashier) and keeps
  /// the fake change (500 near "peke pala").
  static List<_ReportItem> _extractPekeContextItems(String rawText) {
    var text = _canonicalizeAmounts(
      rawText,
    ).replaceAll(_currencyFiller, ' ').replaceAll(RegExp(r'\s+'), ' ');
    if (!RegExp(r'pe[kc][ei]|fake|counterfeit|pray|peke').hasMatch(text)) {
      return const [];
    }

    final tokens = text
        .split(RegExp(r'\s+'))
        .where((t) => t.isNotEmpty)
        .toList();
    if (tokens.isEmpty) return const [];

    final pekeAt = <int>[];
    final denomAt = <int, int>{};
    const denoms = {1000, 500, 200, 100, 50, 20, 10, 5, 1};
    for (var i = 0; i < tokens.length; i++) {
      final token = tokens[i];
      if (RegExp(r'pe[kc][ei]|fake|counterfeit|pray|peke').hasMatch(token)) {
        pekeAt.add(i);
      }
      final value = int.tryParse(token);
      if (value != null && denoms.contains(value)) {
        denomAt[i] = value;
      }
    }
    if (pekeAt.isEmpty || denomAt.isEmpty) return const [];

    const window = 10;
    final chosen = <int, int>{};
    for (final pekeIndex in pekeAt) {
      var bestIndex = -1;
      var bestDistance = window + 1;
      for (final entry in denomAt.entries) {
        final distance = (entry.key - pekeIndex).abs();
        if (distance <= window && distance < bestDistance) {
          bestDistance = distance;
          bestIndex = entry.key;
        }
      }
      if (bestIndex >= 0) {
        final denom = denomAt[bestIndex]!;
        chosen[denom] = (chosen[denom] ?? 0) + 1;
      }
    }

    return chosen.entries
        .map(
          (entry) => _ReportItem(
            denomination: entry.key,
            kind: _kindFor(entry.key, '', text),
            quantity: entry.value,
          ),
        )
        .toList();
  }

  static const String _denomAlt = r'(?:1000|500|200|100|50|20|10|5|1)';
  static const String _qtyWordAlt =
      r'(?:isa|isang|dalawa|dalawang|tatlo|tatlong|apat(?:\s+na)?|'
      r'lima|limang|anim(?:\s+na)?|pito|pitong|walo|walong|siyam(?:\s+na)?|'
      r'sampu|sampung|one|two|three|four|five|six|seven|eight|nine|ten)';
  static const String _pieceAlt = r'(?:piraso|pirasong|pcs|pc|pieces|piece)';

  /// Spoken amounts to digits. Tagalog links words with "-ng"/"-g"
  /// ("isang libong", "limang daang"), so every tail is optional — without
  /// that, "isang libong piso" parsed as 1 peso instead of 1000.
  static const List<List<String>> _amountRules = [
    [r'isa(?:ng)?\s+libo(?:ng)?', '1000'],
    [r'one\s+thousand', '1000'],
    [r'lima(?:ng)?\s+daa?n(?:g)?', '500'],
    [r'five\s+hundred', '500'],
    [r'dalawa(?:ng)?\s+daa?n(?:g)?', '200'],
    [r'two\s+hundred', '200'],
    [r'isa(?:ng)?\s+daa?n(?:g)?', '100'],
    [r'one\s+hundred', '100'],
    [r'limampu(?:ng)?', '50'],
    [r'fifty', '50'],
    [r'dalawampu(?:ng)?', '20'],
    [r'twenty', '20'],
    [r'bente(?:ng)?', '20'],
    [r'beinte(?:ng)?', '20'],
    [r'sampu(?:ng)?\s+piso', '10'],
    [r'ten\s+pesos?', '10'],
    [r'di(?:ye|e)s(?:es)?', '10'],
    [r'dyes', '10'],
    [r'lima(?:ng)?\s+piso', '5'],
    [r'five\s+pesos?', '5'],
    [r'singko(?:ng)?', '5'],
    [r'isa(?:ng)?\s+piso', '1'],
    [r'one\s+peso', '1'],
    [r'libo(?:ng)?', '1000'],
    [r'thousand', '1000'],
    [r'daa?n(?:g)?', '100'],
    [r'hundred', '100'],
  ];

  /// Currency nouns that carry no value. "piso" is the generic word for peso,
  /// so scoring it as 1 corrupted every larger amount spoken with it.
  static final RegExp _currencyFiller = RegExp(
    r'\b(php|peso|pesos|piso|pera|perang|barya|baryang|bill|bills|note|notes|'
    r'coin|coins|peke|pekeng|fake|counterfeit|questioned|forged)\b',
  );

  static String _splitGluedAmountSpeech(String text) {
    return text
        .toLowerCase()
        .replaceAllMapped(
          RegExp(r'(?<=[a-zñ])(?=\d)|(?<=\d)(?=[a-zñ])'),
          (_) => ' ',
        )
        .replaceAll(RegExp(r'\b(?:ung|yung)\b'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  static String _canonicalizeAmounts(String text) {
    var result = text;
    for (final rule in _amountRules) {
      result = result.replaceAll(RegExp('\\b${rule[0]}\\b'), ' ${rule[1]} ');
    }
    return result.replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  static int _parseQty(String raw) {
    final text = raw.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
    return int.tryParse(text) ?? (_qtyWords[text] ?? 1);
  }

  static String _kindFor(int denomination, String hint, String fullText) {
    final explicitCoin =
        RegExp(r'\b(coin|coins|barya)\b').hasMatch(hint) ||
        RegExp(r'\b(coin|coins|barya)\b').hasMatch(fullText);
    if (denomination == 20) {
      return explicitCoin ? 'coin' : 'note';
    }
    if (RegExp(r'\b(bill|bills|note|notes|papel)\b').hasMatch(hint)) {
      return 'note';
    }
    if (explicitCoin && const {1, 5, 10}.contains(denomination)) {
      return 'coin';
    }
    return const {1, 5, 10}.contains(denomination) ? 'coin' : 'note';
  }

  static String? _extractVenue(String text) {
    if (RegExp(
      r'\b(jeep|sakay|trike|tricycle|jeepney|bus|fx|taxi|transport|transpo|transpor|biyahi|biyahe)\b',
    ).hasMatch(text)) {
      return 'Transport';
    }
    if (RegExp(
      r'\b(mall|supermarket|supermart)\b',
    ).hasMatch(text)) {
      return 'Mall';
    }
    if (RegExp(
      r'\b(bahay|tahanan|house|home)\b',
    ).hasMatch(text)) {
      return 'Bahay';
    }
    if (RegExp(
      r'\b(7\s*/\s*11|7\s*-\s*11|seven\s*eleven|711)\b',
    ).hasMatch(text)) {
      return 'Tindahan';
    }
    if (RegExp(
      r'\b(tindahan|tinda|retail|sari sari|sari-sari|sari|store|shop|botika|mcdo|mcdonalds|jollibee|fastfood|fast food|restaurant|resto)\b',
    ).hasMatch(text)) {
      return 'Tindahan';
    }
    if (RegExp(r'\b(iba pa|other|iba)\b').hasMatch(text)) {
      return 'Iba pa';
    }
    if (RegExp(
      r'\b(palengke|palenke|palengki|palengque|market|merkado|wet market)\b',
    ).hasMatch(text)) {
      return 'Palengke';
    }
    return _fuzzyVenue(text);
  }

  static const _venueAliases = <String, String>{
    'palengke': 'Palengke',
    'palenke': 'Palengke',
    'palengki': 'Palengke',
    'market': 'Palengke',
    'merkado': 'Palengke',
    'tindahan': 'Tindahan',
    'tinda': 'Tindahan',
    'store': 'Tindahan',
    'shop': 'Tindahan',
    'retail': 'Tindahan',
    'mall': 'Mall',
    'supermarket': 'Mall',
    'bahay': 'Bahay',
    'tahanan': 'Bahay',
    'house': 'Bahay',
    'home': 'Bahay',
    'transport': 'Transport',
    'transpo': 'Transport',
    'jeep': 'Transport',
    'ibapa': 'Iba pa',
    'iba': 'Iba pa',
    'other': 'Iba pa',
  };

  static String? _fuzzyVenue(String text) {
    final words = text
        .toLowerCase()
        .split(RegExp(r'\s+'))
        .where((w) => w.length >= 3)
        .toList();
    String? best;
    var bestDist = 99;
    for (final word in words) {
      for (final entry in _venueAliases.entries) {
        final dist = _editDistance(word, entry.key);
        final allow = entry.key.length <= 4 ? 1 : 2;
        if (dist <= allow && dist < bestDist) {
          bestDist = dist;
          best = entry.value;
        }
      }
    }
    return best;
  }

  static String? _extractBarangay(String text) {
    return matchBarangayFromVoice(text);
  }
}

int _editDistance(String a, String b) {
  if (a == b) return 0;
  if (a.isEmpty) return b.length;
  if (b.isEmpty) return a.length;
  final prev = List<int>.generate(b.length + 1, (i) => i);
  final curr = List<int>.filled(b.length + 1, 0);
  for (var i = 0; i < a.length; i++) {
    curr[0] = i + 1;
    for (var j = 0; j < b.length; j++) {
      final cost = a[i] == b[j] ? 0 : 1;
      final ins = curr[j] + 1;
      final del = prev[j + 1] + 1;
      final sub = prev[j] + cost;
      curr[j + 1] = ins < del
          ? (ins < sub ? ins : sub)
          : (del < sub ? del : sub);
    }
    for (var j = 0; j <= b.length; j++) {
      prev[j] = curr[j];
    }
  }
  return prev[b.length];
}

bool _barangayLooksLike(String spoken, String official) {
  if (spoken.isEmpty || official.isEmpty) return false;
  if (spoken == official) return true;
  if (official.contains(spoken) && spoken.length >= 5) return true;
  if (spoken.contains(official) && official.length >= 5) return true;
  final dist = _editDistance(spoken, official);
  final maxLen = spoken.length > official.length
      ? spoken.length
      : official.length;
  if (maxLen <= 4) return dist == 0;
  if (maxLen <= 6) return dist <= 1;
  if (maxLen <= 10) return dist <= 2;
  return dist <= 3;
}

String? matchBarangayFromVoice(String utterance) {
  final text = VoiceCommandParser.normalize(utterance).trim().toLowerCase();
  if (text.isEmpty) return null;
  final compact = text.replaceAll(RegExp(r'[^a-z0-9]'), '');

  String needleOf(String name) =>
      VoiceCommandParser.normalize(name).replaceAll('.', '').trim();
  String compactOf(String name) =>
      needleOf(name).replaceAll(RegExp(r'[^a-z0-9]'), '');

  final aliases = <String, String>{
    'general t de leon': 'Gen. T. de Leon',
    'gen t de leon': 'Gen. T. de Leon',
    'heneral de leon': 'Gen. T. de Leon',
    'heneral t de leon': 'Gen. T. de Leon',
    'jent de leon': 'Gen. T. de Leon',
    'de leon': 'Gen. T. de Leon',
    'mapulang lupa': 'Mapulang Lupa',
    'mapulan lupa': 'Mapulang Lupa',
    'mapulang': 'Mapulang Lupa',
    'wawang pulo': 'Wawang Pulo',
    'wawang polo': 'Wawang Pulo',
    'veinte reales': 'Veinte Reales',
    'bente reales': 'Veinte Reales',
    'twenty reales': 'Veinte Reales',
    'paso de blas': 'Paso de Blas',
    'paso de blast': 'Paso de Blas',
    'pariancillo villa': 'Pariancillo Villa',
    'pariansilyo villa': 'Pariancillo Villa',
    'pariancillo': 'Pariancillo Villa',
    'canumay east': 'Canumay East',
    'kanumay east': 'Canumay East',
    'canumay west': 'Canumay West',
    'kanumay west': 'Canumay West',
    'arkong bato': 'Arkong Bato',
    'arcong bato': 'Arkong Bato',
    'lawang bato': 'Lawang Bato',
    'caruhatan': 'Karuhatan',
    'karu hatan': 'Karuhatan',
    'karuhaten': 'Karuhatan',
    'kalohan': 'Karuhatan',
    'caloohan': 'Karuhatan',
    'bag baguin': 'Bagbaguin',
    'bagbagin': 'Bagbaguin',
    'coloong': 'Coloong',
    'kulong': 'Coloong',
    'colong': 'Coloong',
    'dalandanan': 'Dalandanan',
    'poblasyon': 'Poblacion',
    'maisan': 'Maysan',
    'rinkon': 'Rincon',
    'punturin': 'Punturin',
    'ponturin': 'Punturin',
    'punturen': 'Punturin',
    'pun turin': 'Punturin',
    'punturn': 'Punturin',
    'inventory': 'Punturin',
    'inventori': 'Punturin',
    'malandey': 'Malanday',
    'ugongg': 'Ugong',
    'tagalog brgy': 'Tagalag',
  };

  final aliasKeys = aliases.keys.toList()
    ..sort((a, b) => b.length.compareTo(a.length));
  for (final key in aliasKeys) {
    final compactKey = key.replaceAll(RegExp(r'[^a-z0-9]'), '');
    if (text.contains(key) ||
        (compactKey.length >= 5 && compact.contains(compactKey))) {
      return aliases[key];
    }
  }

  bool spokenExplicitly(String name) {
    final needle = needleOf(name);
    final compactNeedle = compactOf(name);
    if (needle.isEmpty) return false;
    if (name == 'Lawang Bato') {
      return text.contains('lawang bato') || compact.contains('lawangbato');
    }
    if (name == 'Bignay') {
      return RegExp(r'\bbignay\b').hasMatch(text);
    }
    if (name == 'Arkong Bato') {
      return text.contains('arkong bato') ||
          compact.contains('arkongbato') ||
          RegExp(r'\barko(ng)?\b').hasMatch(text);
    }
    if (name == 'Polo') {
      return RegExp(r'\bpolo\b').hasMatch(text);
    }
    if (name == 'Isla') {
      return RegExp(r'\bisla\b').hasMatch(text);
    }
    if (compactNeedle.length >= 4 && compact.contains(compactNeedle)) {
      return true;
    }
    return needle.length >= 4 && text.contains(needle);
  }

  final sorted = [..._valenzuelaBarangays]
    ..sort((a, b) => b.length.compareTo(a.length));
  for (final name in sorted) {
    if (spokenExplicitly(name)) return name;
  }

  final hinted = <String>[];
  for (final match in RegExp(
    r'(?:barangay|brgy|brgy\.|sa|in)\s+([a-z0-9]+(?:\s+[a-z0-9]+){0,3})',
  ).allMatches(text)) {
    hinted.add(match.group(1)!.trim());
  }
  // Bare short utterances on the barangay step ("punturin", "inventory").
  if (hinted.isEmpty && compact.length >= 5 && compact.length <= 16) {
    hinted.add(text);
  }

  String? bestName;
  var bestDist = 99;
  for (final chunk in hinted) {
    final compactChunk = chunk.replaceAll(RegExp(r'[^a-z0-9]'), '');
    if (compactChunk.length < 4) continue;
    for (final name in sorted) {
      final official = compactOf(name);
      if (official.length < 5) continue;
      if (!_barangayLooksLike(compactChunk, official)) continue;
      final dist = _editDistance(compactChunk, official);
      if (dist < bestDist) {
        bestDist = dist;
        bestName = name;
      }
    }
  }
  if (bestName != null && bestDist <= 3) return bestName;
  return null;
}
