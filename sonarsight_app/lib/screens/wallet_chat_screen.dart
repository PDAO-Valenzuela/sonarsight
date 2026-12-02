import 'dart:async';

import 'package:flutter/material.dart';

import '../database/database_helper.dart';
import '../models/transaction_entry.dart';
import 'manual_entry_screen.dart';
import '../services/accessible_announce.dart';
import '../services/ai_summary_service.dart';
import '../services/ding_player.dart';
import '../services/global_voice_router.dart';
import '../services/tts_message_helper.dart';
import '../services/tts_service.dart';
import '../services/voice_command_parser.dart';
import '../services/voice_command_service.dart';
import '../services/voice_interaction_helper.dart';
import '../services/voice_screen_guide.dart';
import '../theme/app_theme.dart';
import '../utils/app_strings.dart';
import '../widgets/app_chrome.dart';
import '../widgets/hold_to_speak_button.dart';

class WalletChatScreen extends StatefulWidget {
  const WalletChatScreen({super.key});

  @override
  State<WalletChatScreen> createState() => _WalletChatScreenState();
}

class _ChatAction {
  const _ChatAction({
    required this.dest,
    required this.title,
    required this.icon,
  });

  final String dest;
  final String title;
  final IconData icon;
}

class _ChatTurn {
  const _ChatTurn({
    required this.id,
    required this.text,
    required this.fromUser,
    this.typing = false,
    this.actions = const [],
    this.suggestions = const [],
  });

  final int id;
  final String text;
  final bool fromUser;
  final bool typing;
  final List<_ChatAction> actions;
  final List<String> suggestions;
}

class _LocalReply {
  const _LocalReply({
    required this.text,
    this.actions = const [],
    this.suggestions = const [],
    this.pendingDest,
  });

  final String text;
  final List<_ChatAction> actions;
  final List<String> suggestions;
  final String? pendingDest;
}

class _WalletChatScreenState extends State<WalletChatScreen> {
  final TextEditingController _composer = TextEditingController();
  final FocusNode _composerFocus = FocusNode(debugLabel: 'walletChatComposer');
  final FocusNode _headerFocus = FocusNode(debugLabel: 'walletChatHeader');
  final ScrollController _chatScroll = ScrollController();
  final GlobalKey _latestTurnKey = GlobalKey();
  final VoiceCommandService _voice = VoiceCommandService();

  final List<_ChatTurn> _turns = [];
  List<TransactionEntry> _transactions = const [];
  bool _busy = false;
  bool _voiceCommandsEnabled = true;
  bool _voiceReady = false;
  bool _pushToTalkActive = false;
  bool _heardSpeech = false;
  int _turnId = 0;
  int _askId = 0;
  String? _pendingNavDest;

  @override
  void initState() {
    super.initState();
    unawaited(_boot());
  }

  @override
  void dispose() {
    _composer.dispose();
    _composerFocus.dispose();
    _headerFocus.dispose();
    _chatScroll.dispose();
    AISummaryService.cancelPendingInsight();
    unawaited(cancelAccessibleSpeech());
    unawaited(_voice.stop());
    super.dispose();
  }

  Future<void> _boot() async {
    final db = DatabaseHelper.instance;
    final voiceOn = await db.getVoiceCommandsEnabled();
    final profile = await db.getFirstUser();
    final txs = await db.getTransactions();
    if (!mounted) return;
    final name = profile?.name.trim() ?? '';
    final defaultName = AppStrings.get('default_user_name');
    final greet = (name.isNotEmpty && name != defaultName)
        ? AppStrings.get('ask_ai_welcome_named', params: {'name': name})
        : AppStrings.get('ask_ai_welcome_anon');
    final body = AppStrings.get('ask_ai_welcome_body');
    setState(() {
      _voiceCommandsEnabled = voiceOn;
      _transactions = txs;
      _turns.add(
        _ChatTurn(id: ++_turnId, text: '$greet $body', fromUser: false),
      );
    });
    if (voiceOn) {
      _voiceReady = await _voice.initialize();
    }
    await speakAccessible(
      '${AppStrings.get('open_wallet_check')} $greet $body',
      interrupt: true,
    );
  }

  List<String> get _chips => [
        AppStrings.get('ask_ai_chip_balance'),
        AppStrings.get('ask_ai_chip_yesterday'),
        AppStrings.get('ask_ai_chip_biggest'),
        AppStrings.get('ask_ai_chip_recent'),
      ];

  bool get _showChips =>
      !_busy && _turns.where((t) => t.fromUser).isEmpty;

  /// Voice hints only when this turn came from speech or TalkBack is on.
  /// Typed questions get tap instructions even if mic is enabled on the screen.
  bool _useVoiceHints({required bool fromVoice}) =>
      fromVoice || isScreenReaderEnabled();

  Future<void> _scrollToLatest() async {
    Future<void> pinLatest() async {
      if (!mounted) return;
      final targetContext = _latestTurnKey.currentContext;
      if (targetContext != null) {
        await Scrollable.ensureVisible(
          targetContext,
          alignment: 1.0,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
        );
        return;
      }
      if (!_chatScroll.hasClients) return;
      await _chatScroll.animateTo(
        _chatScroll.position.maxScrollExtent,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
      );
    }

    await Future<void>.delayed(const Duration(milliseconds: 24));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(pinLatest());
      WidgetsBinding.instance.addPostFrameCallback((_) {
        unawaited(pinLatest());
      });
    });
  }

  Future<void> _leaveToWallet() async {
    if (!mounted) return;
    final navigator = Navigator.of(context);
    await leaveThenAnnounce(
      message: AppStrings.get(
        'going_back_to',
        params: {'parent': AppStrings.get('dest_savings')},
      ),
      beforeLeave: TtsOpeningGuard.markNavigationSpoken,
      leave: navigator.pop,
    );
  }

  Future<void> _leaveToHome() async {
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

  Future<void> _scrollToTop() async {
    await scrollToTopThenFocus(
      controller: _chatScroll,
      headerFocus: _headerFocus,
      context: context,
    );
  }

  bool _isAffirmative(String raw) {
    final t = VoiceCommandParser.normalize(raw).toLowerCase().trim();
    return t == 'yes' ||
        t == 'oo' ||
        t == 'opo' ||
        t == 'sige' ||
        t == 'ok' ||
        t == 'okay' ||
        t == 'yep' ||
        t == 'yeah' ||
        t == 'confirm' ||
        t == 'go' ||
        t == 'open' ||
        t == 'buksan' ||
        t == 'tuloy';
  }

  bool _isNegative(String raw) {
    final t = VoiceCommandParser.normalize(raw).toLowerCase().trim();
    return t == 'no' ||
        t == 'hindi' ||
        t == 'huwag' ||
        t == 'wag' ||
        t == 'cancel' ||
        t == 'stop' ||
        t == 'stay' ||
        t == 'dito';
  }

  _ChatAction _actionFor(String dest) {
    return switch (dest) {
      'accessibility' => _ChatAction(
          dest: dest,
          title: AppStrings.get('ask_ai_action_accessibility'),
          icon: Icons.accessibility_new_rounded,
        ),
      'camera' => _ChatAction(
          dest: dest,
          title: AppStrings.get('ask_ai_action_camera'),
          icon: Icons.photo_camera_rounded,
        ),
      'history' => _ChatAction(
          dest: dest,
          title: AppStrings.get('ask_ai_action_history'),
          icon: Icons.history_rounded,
        ),
      'rename_categories' => _ChatAction(
          dest: dest,
          title: AppStrings.get('ask_ai_action_categories'),
          icon: Icons.category_rounded,
        ),
      'manual_entry' => _ChatAction(
          dest: dest,
          title: AppStrings.get('ask_ai_action_manual'),
          icon: Icons.add_rounded,
        ),
      _ => _ChatAction(
          dest: 'settings',
          title: AppStrings.get('ask_ai_action_settings'),
          icon: Icons.settings_rounded,
        ),
    };
  }

  String _howtoKey(String base, {required bool fromVoice}) =>
      _useVoiceHints(fromVoice: fromVoice) ? '${base}_voice' : '${base}_tap';

  bool _isBareChoiceToken(String prompt) {
    final t = VoiceCommandParser.normalize(prompt).toLowerCase().trim();
    if (t.isEmpty) return false;
    if (RegExp(r'^[1-5]$').hasMatch(t)) return true;
    if (RegExp(r'^[a-d]$').hasMatch(t)) return true;
    const words = {
      'one',
      'two',
      'three',
      'four',
      'five',
      'una',
      'isa',
      'pangalawa',
      'pangatlo',
      'pangapat',
      'panglima',
      'first',
      'second',
      'third',
      'fourth',
      'fifth',
      'letter a',
      'letter b',
      'letter c',
      'letter d',
    };
    return words.contains(t);
  }

  bool _isNonText(String prompt) {
    return prompt.replaceAll(RegExp(r'[^a-zA-Z]'), '').isEmpty;
  }

  bool _isGreeting(String prompt) {
    final t = VoiceCommandParser.normalize(prompt).toLowerCase().trim();
    return t == 'hi' ||
        t == 'hello' ||
        t == 'hey' ||
        t == 'yo' ||
        t == 'kumusta' ||
        t == 'kamusta' ||
        t == 'thanks' ||
        t == 'thank you' ||
        t == 'salamat';
  }

  bool _isTakeMe(String prompt) {
    final l = prompt.toLowerCase();
    if (l.contains('dalin') ||
        l.contains('dalhin') ||
        l.contains('ihatid') ||
        l.contains('take me') ||
        l.contains('bring me') ||
        l.contains('direct me') ||
        l.contains('idirect') ||
        l.contains('i-direct')) {
      return true;
    }
    if ((l.contains('open') || l.contains('buksan')) && !_isHowToGo(prompt)) {
      return true;
    }
    return false;
  }

  bool _isHowToGo(String prompt) {
    final l = prompt.toLowerCase();
    return l.contains('paano') ||
        l.contains('pano') ||
        l.contains('how to') ||
        l.contains('how do') ||
        l.contains('where') ||
        l.contains('saan') ||
        l.contains('pumunta') ||
        l.contains('go to');
  }

  bool _isPurpose(String prompt) {
    final l = prompt.toLowerCase();
    return l.contains('para saan') ||
        l.contains('what is it for') ||
        l.contains('whats it for') ||
        l.contains("what's it for") ||
        l.contains('purpose') ||
        l.contains('ano ang gamit') ||
        l.contains('para saan ang');
  }

  bool _looksLikeNonsense(String prompt) {
    final compact = prompt.toLowerCase().replaceAll(RegExp(r'[^a-z]'), '');
    if (compact.isEmpty) return true;
    const blocked = {
      'wuwa',
      'blah',
      'blahblah',
      'asdf',
      'qwer',
      'testtest',
      'lorem',
      'hahaha',
      'hehe',
    };
    if (blocked.contains(compact)) return true;
    if (compact.length <= 4 &&
        !RegExp(
          r'(pera|scan|cash|save|home|help|name|hi|hey|yes|no|oo|bill|food|open|add)',
        ).hasMatch(compact)) {
      return true;
    }
    return false;
  }

  bool _mentionsCategories(String lower, String compact) {
    return lower.contains('category') ||
        lower.contains('categories') ||
        lower.contains('kategorya') ||
        lower.contains('kategories') ||
        compact.contains('category') ||
        compact.contains('categories') ||
        compact.contains('kategorya');
  }

  String _joinSpokenList(List<String> items) {
    if (items.isEmpty) return '';
    if (items.length == 1) return items.first;
    if (items.length == 2) return '${items[0]} and ${items[1]}';
    return '${items.sublist(0, items.length - 1).join(', ')}, and ${items.last}';
  }

  String _spokenWhen(DateTime raw) {
    final d = raw.toLocal();
    const months = [
      'January',
      'February',
      'March',
      'April',
      'May',
      'June',
      'July',
      'August',
      'September',
      'October',
      'November',
      'December',
    ];
    final day = d.day;
    final suffix = (day >= 11 && day <= 13)
        ? 'th'
        : switch (day % 10) {
            1 => 'st',
            2 => 'nd',
            3 => 'rd',
            _ => 'th',
          };
    final hour12 = d.hour % 12 == 0 ? 12 : d.hour % 12;
    final minute = d.minute.toString().padLeft(2, '0');
    final ampm = d.hour >= 12 ? 'PM' : 'AM';
    return '${months[d.month - 1]} $day$suffix at $hour12:$minute $ampm';
  }

  _LocalReply _featureReply({
    required String prompt,
    required bool fromVoice,
    required _ChatAction action,
    required String howToText,
    required String purposeText,
  }) {
    if (_isTakeMe(prompt)) {
      final confirm = isScreenReaderEnabled();
      return _LocalReply(
        text: AppStrings.get(
          'ask_ai_open_below',
          params: {'screen': action.title},
        ),
        actions: [action],
        pendingDest: confirm ? action.dest : null,
      );
    }
    if (_isPurpose(prompt)) {
      return _LocalReply(text: purposeText, actions: [action]);
    }
    return _howtoReply(howToText, action, fromVoice: fromVoice);
  }

  Future<_LocalReply?> _resolveLocalReply(
    String prompt, {
    required bool fromVoice,
  }) async {
    final lower = prompt.toLowerCase();
    final compact = lower.replaceAll(RegExp(r'[^a-z0-9]'), '');

    if (_isNonText(prompt) || _isGreeting(prompt)) {
      return _LocalReply(text: AppStrings.get('ask_ai_hello'));
    }

    if (VoiceCommandParser.isHelpCommand(prompt) ||
        VoiceScreenGuide.isOrientationAsk(prompt)) {
      return _LocalReply(
        text: VoiceScreenGuide.help('wallet_check'),
        suggestions: _chips,
      );
    }

    if (lower.contains('bomba') ||
        lower.contains('bomb') ||
        compact.contains('bomba')) {
      return _LocalReply(
        text: AppStrings.get('ask_ai_offtopic'),
        suggestions: _chips,
      );
    }

    if (_looksLikeNonsense(prompt)) {
      return _LocalReply(
        text: AppStrings.get('ask_ai_offtopic'),
        suggestions: _chips,
      );
    }

    // Lone a–d / 1–5 must not become fake balance or category reports.
    if (_isBareChoiceToken(prompt) ||
        (_pendingNavDest == null &&
            (_isAffirmative(prompt) || _isNegative(prompt)) &&
            prompt.trim().split(RegExp(r'\s+')).length <= 2)) {
      return _LocalReply(
        text: AppStrings.get('ask_ai_short_unclear'),
        suggestions: _chips,
      );
    }

    final asksName = (lower.contains('my name') ||
            lower.contains('ny name') ||
            lower.contains('pangalan ko') ||
            compact.contains('whatsmyname') ||
            compact.contains('whatsnyname') ||
            compact.contains('anongpangalan')) &&
        (lower.contains('what') ||
            lower.contains('whats') ||
            lower.contains("what's") ||
            lower.contains('ano') ||
            lower.contains('who'));
    if (asksName) {
      final profile = await DatabaseHelper.instance.getFirstUser();
      final name = profile?.name.trim() ?? '';
      final defaultName = AppStrings.get('default_user_name');
      if (name.isNotEmpty && name != defaultName) {
        return _LocalReply(
          text: AppStrings.get('ask_ai_your_name', params: {'name': name}),
        );
      }
      return _LocalReply(text: AppStrings.get('ask_ai_no_name'));
    }

    final asksLogin = lower.contains('password') ||
        lower.contains('login') ||
        lower.contains('log in') ||
        lower.contains('sign in') ||
        lower.contains('qr code') ||
        (lower.contains('qr') && lower.contains('code')) ||
        compact.contains('password') ||
        compact.contains('login');
    if (asksLogin) {
      return _LocalReply(
        text: AppStrings.get('ask_ai_no_login'),
        suggestions: _chips,
      );
    }

    final asksGiveMoney = lower.contains('bigyan') ||
        lower.contains('give me money') ||
        lower.contains('give money') ||
        (lower.contains('bigay') && lower.contains('pera')) ||
        compact.contains('bigyanmoako') ||
        compact.contains('bigyanako') ||
        compact.contains('givememoney');
    if (asksGiveMoney) {
      return _LocalReply(
        text: AppStrings.get('ask_ai_cant_give_money'),
        suggestions: _chips,
        actions: [_actionFor('camera')],
      );
    }

    final asksEarn = lower.contains('earn') ||
        lower.contains('get rich') ||
        lower.contains('kumita') ||
        lower.contains('yumaman') ||
        lower.contains('yuman') ||
        lower.contains('magkapera') ||
        lower.contains('magka pera') ||
        lower.contains('makapera') ||
        compact.contains('kumita') ||
        compact.contains('kumira') ||
        compact.contains('yumaman') ||
        compact.contains('yumanma') ||
        compact.contains('yaman');
    if (asksEarn) {
      return _LocalReply(
        text: AppStrings.get('ask_ai_earn_tips'),
        suggestions: _chips,
      );
    }

    final asksRenameCategories = _mentionsCategories(lower, compact) &&
        (lower.contains('rename') ||
            lower.contains('baguhin') ||
            lower.contains('palitan') ||
            (lower.contains('change') && lower.contains('name')) ||
            lower.contains('pangalan'));
    final asksListCategories = _mentionsCategories(lower, compact) &&
        (lower.contains('how many') ||
            lower.contains('ilan') ||
            lower.contains('what') ||
            lower.contains('ano') ||
            lower.contains('list') ||
            lower.contains('mga') ||
            lower.contains('available') ||
            lower.contains('which') ||
            lower.contains('meron') ||
            lower.contains('are there'));

    if (asksListCategories && !asksRenameCategories) {
      final labels = await DatabaseHelper.instance.getCategoryLabels();
      final ordered = labels.entries.toList()
        ..sort((a, b) => a.key.compareTo(b.key));
      final names = ordered.map((e) => e.value).toList();
      return _LocalReply(
        text: AppStrings.get(
          'ask_ai_categories_count',
          params: {
            'count': '${names.length}',
            'list': _joinSpokenList(names),
          },
        ),
      );
    }

    if (asksRenameCategories) {
      final action = _actionFor('rename_categories');
      return _featureReply(
        prompt: prompt,
        fromVoice: fromVoice,
        action: action,
        howToText: AppStrings.get(
          _howtoKey('ask_ai_howto_categories', fromVoice: fromVoice),
        ),
        purposeText: AppStrings.get(
          _howtoKey('ask_ai_howto_categories', fromVoice: fromVoice),
        ),
      );
    }

    final asksLast = lower.contains('panghuli') ||
        lower.contains('huling') ||
        lower.contains('last entry') ||
        lower.contains('last transaction') ||
        (lower.contains('last') &&
            (lower.contains('transact') ||
                lower.contains('entry') ||
                lower.contains('uli')));
    if (asksLast) {
      final txs = await DatabaseHelper.instance.getTransactions();
      if (txs.isEmpty) {
        return _LocalReply(text: AppStrings.get('ask_ai_last_none'));
      }
      final labels = await DatabaseHelper.instance.getCategoryLabels();
      final tx = txs.first;
      final category =
          labels[tx.categoryId] ?? AppStrings.get('category_general');
      final kind = tx.type == 'deposit'
          ? AppStrings.get('ask_ai_kind_added')
          : AppStrings.get('ask_ai_kind_spent');
      return _LocalReply(
        text: AppStrings.get(
          'ask_ai_last_entry',
          params: {
            'amount': tx.amount.toStringAsFixed(0),
            'kind': kind,
            'category': category,
            'when': _spokenWhen(tx.createdAt),
          },
        ),
      );
    }

    final asksBurn = lower.contains('mauubos') ||
        lower.contains('run out') ||
        (lower.contains('last') && lower.contains('day')) ||
        lower.contains('how many days') ||
        lower.contains('sparingly') ||
        lower.contains('hanggang kailan') ||
        lower.contains('hanggabg') ||
        (lower.contains('kailan') &&
            (lower.contains('ubos') || compact.contains('mauubos')));
    if (asksBurn) {
      final txs = await DatabaseHelper.instance.getTransactions();
      var income = 0.0;
      var expense = 0.0;
      DateTime? firstExpense;
      for (final tx in txs) {
        if (tx.type == 'deposit') income += tx.amount;
        if (tx.type == 'withdraw') {
          expense += tx.amount;
          final local = tx.createdAt.toLocal();
          if (firstExpense == null || local.isBefore(firstExpense)) {
            firstExpense = local;
          }
        }
      }
      if (expense <= 0 || firstExpense == null) {
        return _LocalReply(text: AppStrings.get('ask_ai_no_burn_rate'));
      }
      final today = DateTime.now();
      final span = today.difference(firstExpense).inDays + 1;
      final days = span < 1 ? 1 : span;
      final avg = expense / days;
      final balance = income - expense;
      if (avg <= 0 || balance <= 0) {
        return _LocalReply(text: AppStrings.get('ask_ai_no_burn_rate'));
      }
      final remaining = (balance / avg).floor().clamp(1, 9999);
      return _LocalReply(
        text: AppStrings.get(
          'ask_ai_burn_rate',
          params: {
            'balance': balance.toStringAsFixed(0),
            'days': '$remaining',
          },
        ),
      );
    }

    final asksFlash = lower.contains('flash') || compact.contains('flash');
    if (asksFlash) {
      return _featureReply(
        prompt: prompt,
        fromVoice: fromVoice,
        action: _actionFor('camera'),
        howToText: AppStrings.get(
          _howtoKey('ask_ai_howto_flash', fromVoice: fromVoice),
        ),
        purposeText: AppStrings.get(
          _howtoKey('ask_ai_howto_flash', fromVoice: fromVoice),
        ),
      );
    }

    final asksManual = lower.contains('manual') ||
        compact.contains('manualentry') ||
        lower.contains('add money') ||
        lower.contains('magdagdag');
    if (asksManual &&
        (_isTakeMe(prompt) || _isHowToGo(prompt) || lower.contains('entry'))) {
      final action = _actionFor('manual_entry');
      if (_isTakeMe(prompt)) {
        return _LocalReply(
          text: AppStrings.get(
            'ask_ai_open_below',
            params: {'screen': action.title},
          ),
          actions: [action],
          pendingDest: isScreenReaderEnabled() ? action.dest : null,
        );
      }
      return _featureReply(
        prompt: prompt,
        fromVoice: fromVoice,
        action: action,
        howToText: AppStrings.get(
          'ask_ai_open_below',
          params: {'screen': action.title},
        ),
        purposeText: AppStrings.get(
          'ask_ai_open_below',
          params: {'screen': action.title},
        ),
      );
    }

    final asksA11y = lower.contains('accessibility') ||
        lower.contains('voice command') ||
        lower.contains('screen reader') ||
        lower.contains('talkback') ||
        compact.contains('accessib') ||
        compact.contains('accessb') ||
        compact.contains('accesib');
    if (asksA11y) {
      final action = _actionFor('accessibility');
      return _featureReply(
        prompt: prompt,
        fromVoice: fromVoice,
        action: action,
        howToText: AppStrings.get(
          _howtoKey('ask_ai_howto_accessibility', fromVoice: fromVoice),
        ),
        purposeText: AppStrings.get('ask_ai_purpose_accessibility'),
      );
    }

    final asksSettings = lower.contains('settings') ||
        lower.contains('setting') ||
        compact.contains('settings');
    if (asksSettings && !_mentionsCategories(lower, compact)) {
      final action = _actionFor('settings');
      final overview = AppStrings.get(
        _howtoKey('ask_ai_settings_overview', fromVoice: fromVoice),
      );
      return _featureReply(
        prompt: prompt,
        fromVoice: fromVoice,
        action: action,
        howToText: AppStrings.get(
          _howtoKey('ask_ai_howto_settings', fromVoice: fromVoice),
        ),
        purposeText: overview,
      );
    }

    final asksLanguage = lower.contains('language') ||
        lower.contains('wika') ||
        lower.contains('tagalog') ||
        lower.contains('filipino') ||
        compact.contains('language') ||
        compact.contains('wika');
    if (asksLanguage) {
      final action = _actionFor('settings');
      return _featureReply(
        prompt: prompt,
        fromVoice: fromVoice,
        action: action,
        howToText: AppStrings.get(
          _howtoKey('ask_ai_howto_language', fromVoice: fromVoice),
        ),
        purposeText: AppStrings.get(
          _howtoKey('ask_ai_howto_language', fromVoice: fromVoice),
        ),
      );
    }

    final asksCamera = lower.contains('scan') ||
        lower.contains('camera') ||
        lower.contains('i-scan') ||
        lower.contains('iscan') ||
        lower.contains('capture') ||
        lower.contains('cpature') ||
        lower.contains('detect') ||
        lower.contains('bill') ||
        lower.contains('coin') ||
        lower.contains('barya') ||
        compact.contains('camera') ||
        compact.contains('scan') ||
        compact.contains('meony') ||
        compact.contains('money');
    if (asksCamera &&
        (_isHowToGo(prompt) ||
            _isTakeMe(prompt) ||
            lower.contains('how') ||
            lower.contains('detect') ||
            lower.contains('point'))) {
      final action = _actionFor('camera');
      return _featureReply(
        prompt: prompt,
        fromVoice: fromVoice,
        action: action,
        howToText: AppStrings.get(
          _howtoKey('ask_ai_howto_camera', fromVoice: fromVoice),
        ),
        purposeText: AppStrings.get(
          _howtoKey('ask_ai_howto_camera', fromVoice: fromVoice),
        ),
      );
    }

    final asksHistory = lower.contains('history') ||
        lower.contains('kasaysayan') ||
        compact.contains('history') ||
        compact.contains('kasaysayan');
    if (asksHistory &&
        (_isHowToGo(prompt) ||
            _isTakeMe(prompt) ||
            lower.contains('open') ||
            lower.contains('buksan'))) {
      final action = _actionFor('history');
      return _featureReply(
        prompt: prompt,
        fromVoice: fromVoice,
        action: action,
        howToText: AppStrings.get(
          _howtoKey('ask_ai_howto_history', fromVoice: fromVoice),
        ),
        purposeText: AppStrings.get(
          _howtoKey('ask_ai_howto_history', fromVoice: fromVoice),
        ),
      );
    }

    return null;
  }

  _LocalReply _howtoReply(
    String body,
    _ChatAction action, {
    required bool fromVoice,
  }) {
    final offerConfirm =
        _useVoiceHints(fromVoice: fromVoice) || isScreenReaderEnabled();
    final text = offerConfirm
        ? '$body ${AppStrings.get('ask_ai_nav_confirm', params: {'screen': action.title})}'
        : body;
    return _LocalReply(
      text: text,
      actions: [action],
      pendingDest: offerConfirm ? action.dest : null,
    );
  }

  bool _looksOffTopic(String prompt, String reply) {
    final lower = prompt.toLowerCase();
    final compact = lower.replaceAll(RegExp(r'[^a-z0-9+\-=]'), '');
    if (RegExp(r'\d+\s*[+\-*/x]\s*\d+').hasMatch(lower)) return true;
    if (compact.contains('1+1') || compact.contains('2+2')) return true;
    if (lower.contains('joke') || lower.contains('trivia')) return true;
    final r = reply.toLowerCase();
    return r.contains('different kind of question') ||
        r.contains('iba yung tanong') ||
        r.contains('mukhang iba');
  }

  Future<void> _openDest(String dest) async {
    _pendingNavDest = null;
    if (!mounted) return;
    if (dest == 'manual_entry') {
      final labels = await DatabaseHelper.instance.getCategoryLabels();
      if (!mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => ManualEntryScreen(
            initiallyDeposit: true,
            categoryLabels: labels,
          ),
        ),
      );
      return;
    }
    await handleGlobalNavDestination(
      context,
      dest,
      alreadyConfirmed: true,
      suppressOpening: false,
    );
  }

  Future<void> _onActionTap(_ChatAction action) async {
    VoiceCommandLog.walletAiRedirect(
      event: isScreenReaderEnabled() ? 'tapped, asking confirm' : 'tapped, opening',
      dest: action.dest,
      title: action.title,
    );
    if (isScreenReaderEnabled()) {
      _pendingNavDest = action.dest;
      await speakAccessible(
        AppStrings.get(
          'ask_ai_nav_confirm',
          params: {'screen': action.title},
        ),
        interrupt: true,
      );
      return;
    }
    // Sighted tap on the card goes straight there — no confirm prompt.
    await _openDest(action.dest);
  }

  Future<bool> _handlePendingNav(String raw) async {
    final dest = _pendingNavDest;
    if (dest == null) return false;
    if (_isAffirmative(raw)) {
      VoiceCommandLog.walletAiRedirect(event: 'confirmed yes', dest: dest);
      await _openDest(dest);
      return true;
    }
    if (_isNegative(raw)) {
      VoiceCommandLog.walletAiRedirect(event: 'declined', dest: dest);
      _pendingNavDest = null;
      final msg = AppStrings.get('ask_ai_nav_cancelled');
      setState(() {
        _turns.add(_ChatTurn(id: ++_turnId, text: msg, fromUser: false));
      });
      unawaited(_scrollToLatest());
      await speakAccessible(msg, interrupt: true);
      return true;
    }
    // New question replaces the pending confirm.
    _pendingNavDest = null;
    return false;
  }

  Future<void> _ask(String raw, {bool fromVoice = false}) async {
    final display = raw.trim();
    if (_busy) {
      // New ask supersedes the in-flight one instead of ignoring the user.
      AISummaryService.cancelPendingInsight();
      _askId++;
      if (mounted) {
        setState(() {
          _busy = false;
          _turns.removeWhere((t) => t.typing);
        });
      } else {
        _busy = false;
      }
    }
    if (display.isEmpty) {
      await speakAccessible(AppStrings.get('ask_ai_hint'), interrupt: true);
      return;
    }

    // Allow re-speaking the same fact (e.g. balance) after each deliberate ask.
    TtsOpeningGuard.noteUserInteraction();

    if (await _handlePendingNav(display)) return;

    final prompt = () {
      final fixed = VoiceCommandParser.normalize(display);
      return fixed.isNotEmpty ? fixed : display;
    }();

    final callId = ++_askId;
    final typingId = ++_turnId;
    setState(() {
      _busy = true;
      _turns.add(_ChatTurn(id: ++_turnId, text: display, fromUser: true));
      _turns.add(
        _ChatTurn(
          id: typingId,
          text: AppStrings.get('ask_ai_typing'),
          fromUser: false,
          typing: true,
        ),
      );
      _composer.clear();
    });
    // Show the user's bubble + typing first, then answer.
    await _scrollToLatest();

    final local = await _resolveLocalReply(prompt, fromVoice: fromVoice);
    if (local != null) {
      await Future<void>.delayed(const Duration(milliseconds: 450));
      if (!mounted || callId != _askId) return;
      _pendingNavDest = local.pendingDest;
      setState(() {
        _turns.removeWhere((t) => t.id == typingId);
        _turns.add(
          _ChatTurn(
            id: ++_turnId,
            text: local.text,
            fromUser: false,
            actions: local.actions,
            suggestions: local.suggestions,
          ),
        );
        _busy = false;
      });
      VoiceCommandLog.walletAi(
        input: display,
        rawInput: display,
        routeType: 'LOCAL_WALLET_CHAT',
        response: local.text,
        action: local.pendingDest ??
            (local.actions.isEmpty ? 'reply' : local.actions.first.dest),
        redirectButtons: [
          for (final a in local.actions) '${a.title} (${a.dest})',
        ],
        awaitingConfirmFor: local.pendingDest,
      );
      await _scrollToLatest();
      await speakAccessible(
        rewriteMoneyAmountsForSpeech(local.text),
        interrupt: true,
      );
      return;
    }

    // Simple wallet facts (balance / category / recent) from SQLite — no
    // internet. Groq is only for harder insight questions when online.
    final labels = await DatabaseHelper.instance.getCategoryLabels();
    final offlineQuery = SavingsVoiceCommandParser.parse(
      prompt,
      labels: labels,
    );
    final canAnswerLocally =
        offlineQuery.kind == SavingsOfflineQueryKind.balance ||
        offlineQuery.kind == SavingsOfflineQueryKind.categoryBalance ||
        offlineQuery.kind == SavingsOfflineQueryKind.recentTransactions;
    if (canAnswerLocally) {
      final txs = await DatabaseHelper.instance.getTransactions();
      if (!mounted || callId != _askId) return;
      _transactions = txs;
      final localFact = await AISummaryService()
          .generateOfflineDeterministicSummary(
            txs,
            userPrompt: prompt,
          );
      if (!mounted || callId != _askId) return;
      setState(() {
        _turns.removeWhere((t) => t.id == typingId);
        _turns.add(
          _ChatTurn(id: ++_turnId, text: localFact, fromUser: false),
        );
        _busy = false;
      });
      VoiceCommandLog.walletAi(
        input: display,
        rawInput: display,
        routeType: 'LOCAL_WALLET_FACTS',
        response: localFact,
        action: offlineQuery.kind.name,
      );
      await _scrollToLatest();
      await speakAccessible(
        rewriteMoneyAmountsForSpeech(localFact),
        interrupt: true,
      );
      return;
    }

    await speakAccessible(AppStrings.get('ask_ai_working'), interrupt: true);
    unawaited(DingPlayer.playProcessingTone());

    final txs = await DatabaseHelper.instance.getTransactions();
    if (!mounted || callId != _askId) return;
    _transactions = txs;
    final insight = await AISummaryService().getWalletInsight(
      _transactions,
      userPrompt: prompt,
    );
    if (!mounted || callId != _askId) return;

    final reply = (insight == null || insight.trim().isEmpty)
        ? AppStrings.get('unclear_speech')
        : insight.trim();
    final suggestions =
        _looksOffTopic(prompt, reply) ? _chips : const <String>[];
    setState(() {
      _turns.removeWhere((t) => t.id == typingId);
      _turns.add(
        _ChatTurn(
          id: ++_turnId,
          text: reply,
          fromUser: false,
          suggestions: suggestions,
        ),
      );
      _busy = false;
    });
    // Groq/offline path already prints via VoiceCommandLog.walletAi.
    await _scrollToLatest();
    await speakAccessible(
      rewriteMoneyAmountsForSpeech(reply),
      interrupt: true,
    );
  }

  Future<void> _startPushToTalk() async {
    _heardSpeech = false;
    final started = await VoiceInteractionHelper.runPushToTalkSession(
      voiceCommandsEnabled: _voiceCommandsEnabled,
      isPushToTalkActive: () => _pushToTalkActive,
      setPushToTalkActive: (active) {
        if (mounted) setState(() => _pushToTalkActive = active);
      },
      voice: _voice,
      stopTts: TtsService.instance.stop,
      ensureVoiceReady: () async {
        if (_voiceReady) return true;
        final ok = await _voice.initialize(
          onPermissionExplain: (_) async {
            await speakAccessible(
              AppStrings.get('mic_required_msg'),
              interrupt: true,
            );
          },
        );
        if (mounted) setState(() => _voiceReady = ok);
        return ok;
      },
      listenOnce: _listen,
      isMounted: () => mounted,
    );
    if (!mounted) return;
    await _stopPushToTalk();
    if (!started) {
      await speakAccessible(AppStrings.get('mic_start_failed'), interrupt: true);
    }
  }

  Future<void> _stopPushToTalk() async {
    final wasActive = _pushToTalkActive;
    await VoiceInteractionHelper.endPushToTalkSession(
      wasActive: wasActive,
      setPushToTalkActive: (active) {
        if (mounted) setState(() => _pushToTalkActive = active);
      },
      stopVoice: _voice.stop,
      voice: _voice,
      heardSpeechThisPress: _heardSpeech,
      speakNoSpeech: () => speakAccessible(
        AppStrings.get('no_speech_detected'),
        interrupt: true,
      ),
      onResetHeardSpeech: () => _heardSpeech = false,
    );
  }

  Future<bool> _listen() async {
    var handled = false;
    var accumulated = '';

    String stitch(String a, String b) {
      final left = a.trim();
      final right = b.trim();
      if (left.isEmpty) return right;
      if (right.isEmpty) return left;
      if (right.startsWith(left) || left.startsWith(right)) {
        return right.length >= left.length ? right : left;
      }
      return right.length >= left.length ? right : left;
    }

    final didStart = await _voice.listenOnce(
      listenFor: VoiceInteractionHelper.tapListenFor,
      pauseFor: VoiceInteractionHelper.singleShotPauseFor,
      onResult: (result) async {
        if (handled) return;
        final raw = result.recognizedWords.trim();
        final stitched = _voice.lastRecognizedWords.trim();
        final candidate = stitched.isNotEmpty ? stitched : raw;
        if (candidate.isEmpty) return;
        if (VoiceCommandService.isUsableCommandText(candidate)) {
          _heardSpeech = true;
        }
        accumulated = stitch(accumulated, candidate);
        if (_pushToTalkActive) return;
      },
    );

    final lastWords = stitch(accumulated, _voice.lastRecognizedWords);
    if (!handled && lastWords.trim().isNotEmpty && mounted) {
      handled = true;
      final heard = VoiceCommandParser.normalize(lastWords);
      final display = lastWords.trim();
      final utterance = heard.isNotEmpty ? heard : display;
      // Same Groq brain as global Hold-to-Speak:
      // - leave / take-me / open → global cloud nav (flexible Taglish, no
      //   hardcoding every phrase)
      // - wallet questions → stay in chat
      if (_pendingNavDest == null &&
          (_isLeaveChatVoice(utterance) || _wantsDirectNav(utterance))) {
        final navigated = await handleGlobalVoiceCommand(
          context,
          utterance,
          isFinalResult: true,
        );
        if (!navigated && mounted) {
          await _ask(display, fromVoice: true);
        }
      } else if (mounted) {
        await _ask(display, fromVoice: true);
      }
    }

    return didStart;
  }

  /// Explicit leave only.
  bool _isLeaveChatVoice(String utterance) {
    final dest = VoiceCommandParser.parseGlobalNavIntent(utterance);
    return dest == 'back' || dest == 'home' || dest == 'exit';
  }

  /// Go-now intents share global Groq nav (not every synonym hard-coded).
  /// How-to / purpose questions stay in the chat.
  bool _wantsDirectNav(String utterance) {
    if (_isPurpose(utterance)) return false;
    final n = VoiceCommandParser.normalize(utterance).toLowerCase();
    final howTo = n.contains('paano') ||
        n.contains('pano') ||
        n.contains('how to') ||
        n.contains('how do') ||
        n.contains('how can');
    if (howTo && !_isTakeMe(utterance)) return false;
    if (_isTakeMe(utterance)) return true;
    if (n.contains('buksan') ||
        n.contains('open ') ||
        n.startsWith('open') ||
        n.contains('go to') ||
        n.contains('puntahan') ||
        n.contains('punta sa') ||
        (n.contains('punta') &&
            (n.contains('camera') ||
                n.contains('settings') ||
                n.contains('pitaka') ||
                n.contains('wallet') ||
                n.contains('history')))) {
      return true;
    }
    // Short dest names: "settings", "camera", "history" → global/Groq opens.
    final dest = VoiceCommandParser.parseGlobalNavIntent(utterance);
    if (dest == null || dest == 'back' || dest == 'home' || dest == 'exit') {
      return false;
    }
    return n.split(RegExp(r'\s+')).length <= 5;
  }

  @override
  Widget build(BuildContext context) {
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        unawaited(_leaveToWallet());
      },
      child: Scaffold(
        backgroundColor: AppColors.pageBackground,
        resizeToAvoidBottomInset: true,
        body: SafeArea(
          top: false,
          bottom: false,
          child: Column(
            children: [
              Focus(
                focusNode: _headerFocus,
                child: AppScreenHeader(
                  title: AppStrings.get('ask_ai_label'),
                  onBack: () => unawaited(_leaveToWallet()),
                ),
              ),
              Expanded(child: _buildThread()),
              _ComposerBar(
                controller: _composer,
                focusNode: _composerFocus,
                enabled: !_busy,
                onSend: () => unawaited(_ask(_composer.text)),
              ),
              SizedBox(height: keyboard > 0 ? 8 : 0),
            ],
          ),
        ),
        bottomNavigationBar: keyboard > 0
            ? null
            : AppBottomChrome(
                onBack: () => unawaited(_leaveToWallet()),
                onHome: () => unawaited(_leaveToHome()),
                onBackToTop: () => unawaited(_scrollToTop()),
                mic: _voiceCommandsEnabled
                    ? HoldToSpeakButton(
                        isActive: _pushToTalkActive,
                        isEnabled: _voiceCommandsEnabled,
                        width: double.infinity,
                        onLongPressStart: (_) => unawaited(_startPushToTalk()),
                        onLongPressEnd: (_) => unawaited(_stopPushToTalk()),
                        onLongPressCancel: () => unawaited(_stopPushToTalk()),
                      )
                    : null,
              ),
      ),
    );
  }

  Widget _buildThread() {
    return ListView(
      controller: _chatScroll,
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
      children: [
        for (var i = 0; i < _turns.length; i++) ...[
          KeyedSubtree(
            key: i == _turns.length - 1
                ? _latestTurnKey
                : ValueKey(_turns[i].id),
            child: _ChatBubble(
              turn: _turns[i],
              onAction: (action) => unawaited(_onActionTap(action)),
              onSuggestion: (chip) => unawaited(_ask(chip)),
            ),
          ),
          const SizedBox(height: 12),
        ],
        if (_showChips) ...[
          Text(
            AppStrings.get('ask_ai_try'),
            style: TextStyle(
              color: AppColors.textSecondary,
              fontSize: 16,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final chip in _chips)
                _PromptChip(
                  label: chip,
                  onTap: () => unawaited(_ask(chip)),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

class _ChatBubble extends StatelessWidget {
  final _ChatTurn turn;
  final ValueChanged<_ChatAction>? onAction;
  final ValueChanged<String>? onSuggestion;

  const _ChatBubble({
    required this.turn,
    this.onAction,
    this.onSuggestion,
  });

  @override
  Widget build(BuildContext context) {
    final fromUser = turn.fromUser;
    final speaker = fromUser
        ? AppStrings.get('ask_ai_you')
        : AppStrings.get('ask_ai_assistant');
    final radius = BorderRadius.only(
      topLeft: const Radius.circular(22),
      topRight: const Radius.circular(22),
      bottomLeft: Radius.circular(fromUser ? 22 : 6),
      bottomRight: Radius.circular(fromUser ? 6 : 22),
    );

    return Align(
      alignment: fromUser ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width * 0.9,
        ),
        child: Column(
          crossAxisAlignment:
              fromUser ? CrossAxisAlignment.end : CrossAxisAlignment.start,
          children: [
            Semantics(
              label: talkBackText('$speaker. ${turn.text}'),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: fromUser ? AppColors.navy : AppColors.surface,
                  borderRadius: radius,
                  border: fromUser
                      ? null
                      : Border.all(color: AppColors.cardBorder, width: 1.5),
                  boxShadow: AppColors.cardShadow,
                ),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            fromUser
                                ? Icons.person_rounded
                                : Icons.auto_awesome_rounded,
                            size: 18,
                            color: fromUser
                                ? AppColors.onHeroMuted
                                : AppColors.onSurfaceBrand,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            speaker,
                            style: TextStyle(
                              color: fromUser
                                  ? AppColors.onHeroMuted
                                  : AppColors.textSecondary,
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      if (turn.typing)
                        _TypingDots(color: AppColors.onSurfaceBrand)
                      else
                        Text(
                          turn.text,
                          style: TextStyle(
                            color:
                                fromUser ? Colors.white : AppColors.textPrimary,
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                            height: 1.35,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
            if (!fromUser && turn.actions.isNotEmpty) ...[
              const SizedBox(height: 8),
              for (final action in turn.actions) ...[
                _NavActionCard(
                  action: action,
                  onTap: onAction == null ? null : () => onAction!(action),
                ),
                const SizedBox(height: 8),
              ],
            ],
            if (!fromUser && turn.suggestions.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                AppStrings.get('ask_ai_suggest_next'),
                style: TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final chip in turn.suggestions)
                    _PromptChip(
                      label: chip,
                      onTap: onSuggestion == null
                          ? () {}
                          : () => onSuggestion!(chip),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _NavActionCard extends StatelessWidget {
  final _ChatAction action;
  final VoidCallback? onTap;

  const _NavActionCard({required this.action, this.onTap});

  @override
  Widget build(BuildContext context) {
    final subtitle = AppStrings.get('ask_ai_action_subtitle');
    final label = talkBackText(
      '${AppStrings.get('ask_ai_action_open')} ${action.title}. $subtitle',
    );
    return Semantics(
      button: true,
      excludeSemantics: true,
      label: a11yText(label),
      onTap: onTap,
      child: Material(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(18),
          child: Ink(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: AppColors.cardBorder, width: 1.5),
              gradient: LinearGradient(
                begin: Alignment.centerLeft,
                end: Alignment.centerRight,
                colors: [
                  AppColors.accentSoft,
                  AppColors.surface,
                ],
              ),
              boxShadow: AppColors.cardShadow,
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
              child: Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: AppColors.navy,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(action.icon, color: Colors.white, size: 22),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          subtitle,
                          style: TextStyle(
                            color: AppColors.textSecondary,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          action.title,
                          style: TextStyle(
                            color: AppColors.textPrimary,
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Icon(
                    Icons.chevron_right_rounded,
                    color: AppColors.onSurfaceBrand,
                    size: 28,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TypingDots extends StatefulWidget {
  final Color color;
  const _TypingDots({required this.color});

  @override
  State<_TypingDots> createState() => _TypingDotsState();
}

class _TypingDotsState extends State<_TypingDots>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    )..repeat();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (context, _) {
        return Semantics(
          liveRegion: true,
          label: AppStrings.get('ask_ai_typing'),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var i = 0; i < 3; i++) ...[
                Opacity(
                  opacity: ((_ctrl.value + (i * 0.2)) % 1.0) < 0.55 ? 1 : 0.3,
                  child: Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: widget.color,
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
                if (i < 2) const SizedBox(width: 6),
              ],
            ],
          ),
        );
      },
    );
  }
}

class _PromptChip extends StatelessWidget {
  final String label;
  final VoidCallback onTap;

  const _PromptChip({required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      excludeSemantics: true,
      label: a11yText(label),
      onTap: onTap,
      child: Material(
        color: AppColors.accentSoft,
        borderRadius: BorderRadius.circular(22),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(22),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Text(
              label,
              style: TextStyle(
                color: AppColors.onSurfaceBrand,
                fontSize: 16,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ComposerBar extends StatelessWidget {
  final TextEditingController controller;
  final FocusNode focusNode;
  final bool enabled;
  final VoidCallback onSend;

  const _ComposerBar({
    required this.controller,
    required this.focusNode,
    required this.enabled,
    required this.onSend,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.surface,
      elevation: 8,
      shadowColor: AppColors.shadowStrong,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: Semantics(
                textField: true,
                label: a11yText(AppStrings.get('ask_wallet_field_label')),
                child: TextField(
                  controller: controller,
                  focusNode: focusNode,
                  enabled: enabled,
                  minLines: 1,
                  maxLines: 4,
                  textInputAction: TextInputAction.send,
                  onSubmitted: (_) {
                    if (enabled) onSend();
                  },
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                  ),
                  decoration: InputDecoration(
                    hintText: AppStrings.get('ask_ai_composer_hint'),
                    hintStyle: TextStyle(
                      color: AppColors.textMuted,
                      fontSize: 17,
                      fontWeight: FontWeight.w600,
                    ),
                    filled: true,
                    fillColor: AppColors.inputFill,
                    contentPadding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(22),
                      borderSide: BorderSide(color: AppColors.cardBorder),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(22),
                      borderSide: BorderSide(color: AppColors.cardBorder),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Semantics(
              button: true,
              enabled: enabled,
              excludeSemantics: true,
              label: a11yText(AppStrings.get('ask_ai_send')),
              onTap: enabled ? onSend : null,
              child: Material(
                color: enabled ? AppColors.navy : AppColors.disabled,
                shape: const CircleBorder(),
                child: InkWell(
                  onTap: enabled ? onSend : null,
                  customBorder: const CircleBorder(),
                  child: const SizedBox(
                    width: 56,
                    height: 56,
                    child: Icon(
                      Icons.send_rounded,
                      color: Colors.white,
                      size: 24,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
