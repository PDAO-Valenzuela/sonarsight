import 'package:flutter/foundation.dart';

/// Localized string catalog for SonarSight.
/// Default active language is Taglish ('tl').
class AppStrings {
  AppStrings._();

  /// Rebuilds [MaterialApp] locale when FIL/EN changes.
  static final ValueNotifier<String> languageListenable = ValueNotifier('tl');

  /// Active language code: `'tl'` (Taglish) or `'en'` (English).
  static String _activeLanguage = 'tl';

  static String get activeLanguage => _activeLanguage;

  static set activeLanguage(String value) {
    final next = value.trim().toLowerCase() == 'en' ? 'en' : 'tl';
    _activeLanguage = next;
    if (languageListenable.value != next) {
      languageListenable.value = next;
    }
  }

  static const Map<String, Map<String, String>> _strings = {
    'tl': {
      // Shared / Chrome
      'back': 'Bumalik',
      'back_button': 'Bumalik',
      'nav_home': 'Home',
      'nav_back_to_top': 'Punta sa taas',
      'nav_back_to_top_done': 'Nasa taas na.',
      'already_at_first_step': 'Nasa unang hakbang ka na.',
      'finish_setup_for_home':
          'Tapusin muna ang setup bago pumunta sa home.',
      'month_1': 'Enero',
      'month_2': 'Pebrero',
      'month_3': 'Marso',
      'month_4': 'Abril',
      'month_5': 'Mayo',
      'month_6': 'Hunyo',
      'month_7': 'Hulyo',
      'month_8': 'Agosto',
      'month_9': 'Setyembre',
      'month_10': 'Oktubre',
      'month_11': 'Nobyembre',
      'month_12': 'Disyembre',
      'month_1_short': 'Ene',
      'month_2_short': 'Peb',
      'month_3_short': 'Mar',
      'month_4_short': 'Abr',
      'month_5_short': 'May',
      'month_6_short': 'Hun',
      'month_7_short': 'Hul',
      'month_8_short': 'Ago',
      'month_9_short': 'Set',
      'month_10_short': 'Okt',
      'month_11_short': 'Nob',
      'month_12_short': 'Dis',
      'picker_when_title': 'Petsa at oras',
      'picker_month': 'Buwan',
      'picker_day': 'Araw',
      'picker_year': 'Taon',
      'picker_hour': 'Oras',
      'picker_minute': 'Minuto',
      'picker_decrease': 'Bawasan',
      'picker_increase': 'Dagdagan',
      'picker_save': 'I-save ang petsa at oras',
      'picker_am': 'AM',
      'picker_pm': 'PM',
      'picker_choose_month': 'Pumili ng buwan',
      'continue': 'Magpatuloy',
      'tap_to_speak': 'Pindutin para magsalita',
      'save': 'I-save',
      'cancel': 'Kanselahin',
      // Home / Start Menu
      'welcome': 'Mabuhay, {name}!',
      'home_language_label': 'Wika',
      'lang_fil_short': 'FIL',
      'lang_en_short': 'EN',
      'recognize_currency': 'I-scan ang Pera',
      'camera_label': 'Camera',
      'savings': 'Pitaka',
      'settings': 'Settings',
      // Camera & Detection
      'camera_ready': 'Handa na ang camera.',
      'scanning': 'Tinitingnan...',
      'detected': 'Na-detect na pera:',
      'save_or_withdraw': 'I-save o itala bilang gastos?',
      'no_denomination_detected':
          'Walang nakitang pera. I-tap ulit ang screen para i-scan.',
      'no_bills_detected':
          'Walang nakitang pera. I-tap ulit ang screen para i-scan.',
      'withdraw_btn': 'Gastos',
      'save_btn': 'I-save',
      'withdraw_category_label': 'Kategorya ng Gastos',
      'save_category_label': 'Kategorya ng Save',
      'category_prompt':
          'Saang kategorya i-save o itala ang gastos? Ang mga kategorya ay...',
      'saving_amount': 'Sini-save ang {amount} pesos.',
      'withdrawing_amount': 'Naitala ang {amount} pesos bilang gastos.',
      'cancel_selected_camera': 'Kinansela. Bumabalik sa camera.',
      'no_internet_scanning':
          'Walang internet. Kumonekta muna saka i-tap ang screen para i-scan.',
      'phone_moving_warning':
          'Malabo ang larawan dahil sa galaw. Hawakan ng maigi, saka i-scan ulit.',
      'too_close_focus_warning':
          'Masyadong malapit. Layuan nang kaunti, saka i-scan ulit.',
      'hold_phone_flat_tip':
          'Hawakan ang phone nang pantay sa taas ng pera para mas accurate.',
      'camera_tap_to_capture':
          'I-tap ang screen para kumuha ng litrato.',
      'camera_opening_short': 'Camera. I-tap para i-scan.',
      'too_dark_warning':
          'Masyadong madilim. Pumunta sa maliwanag na lugar o i-on ang flash saka i-scan ulit.',
      'too_dark_turn_on_flash':
          'Masyadong madilim. I-on ang flash sa taas, o sabihin ang flash on. Pwede ring pumunta sa maliwanag na lugar.',
      'too_dark_enabling_flash': 'Masyadong madilim. I-o-on ang flash.',
      'scan_guide_no_money':
          'Walang nakitang pera. I-gitna, hawakan ng maigi.',
      'scan_guide_retry':
          'Hindi mabasa. I-gitna ang pera, hawakan ng maigi.',
      'scan_guide_too_far':
          'Hindi mabasa. I-gitna ang pera, hawakan ng maigi.',
      'scan_guide_move_left':
          'Ang pera ay nasa kaliwa. Igalaw ang phone pakaliwa para i-gitna, saka i-scan ulit.',
      'scan_guide_move_right':
          'Ang pera ay nasa kanan. Igalaw ang phone pakanan para i-gitna, saka i-scan ulit.',
      'scan_guide_move_up':
          'Ang pera ay nasa itaas. Itaas nang kaunti ang phone para i-gitna, saka i-scan ulit.',
      'scan_guide_move_down':
          'Ang pera ay nasa ibaba. Ibaba nang kaunti ang phone para i-gitna, saka i-scan ulit.',
      'internet_restored_resume':
          'Bumalik na ang internet. Itutuloy na ang live detection.',
      'no_internet_paused': 'Walang internet. Naka-pause ang live detection.',
      'unstable_connection_warning': 'Babala: mahina ang internet connection.',
      'money_detected_scan':
          'May nakitang pera. I-tap ang screen para i-scan.',
      'bills_in_view_one': '1 bill. I-tap para i-scan.',
      'bills_in_view_many': '{count} bills. I-tap para i-scan.',
      'point_camera_banknote':
          'Hindi sure ang detection. Ayusin ang posisyon ng pera, saka i-scan ulit.',
      'camera_not_ready':
          'Hindi pa handa ang camera. Maghintay at subukan ulit.',
      'capture_canceled': 'Kinansela ang pag-capture.',
      'already_in_camera': 'Nasa camera ka na.',
      'camera_loading_wait': 'Naglo-load ang camera, maghintay...',
      'camera_covered':
          'Nakatakip ang camera. Alisin ang kamay saka i-scan ulit.',
      'double_tap_to_scan':
          'Mag-double tap para i-scan. Hawakan nang pantay, mga dalawang palad mula sa pera. I-gitna ang bill.',
      'scan_money_label': 'I-scan ang pera',
      'scan_money_hint':
          'I-double tap para i-scan.',
      'scan_tap_onscreen': 'I-tap ang screen para i-scan',
      'mic_permission_blocked':
          'Naka-block ang microphone. Buksan ang settings para payagan ito.',
      'camera_access_blocked':
          'Naka-block ang camera. Buksan ang settings para payagan ito.',
      // Settings
      'settings_app_language': 'Wika / Language',
      'settings_language_subtitle': 'Pumili ng wika para sa app at boses',
      'settings_rename_categories': 'I-rename ang Categories',
      'settings_accessibility': 'Accessibility Settings',
      'settings_auto_flash': 'Auto Flash',
      'settings_remote_ai': 'Cloud-Enhanced AI Insights',
      'settings_clear_history': 'Burahin ang History',
      'settings_report_problem': 'Mag-report ng Problema',
      'settings_report_problem_sub':
          'Magpadala ng feedback o mag-report ng pekeng pera.',
      'settings_name_label': 'Pangalan',
      'settings_name_hint': 'I-type o sabihin ang pangalan',
      'settings_save_name': 'I-save ang pangalan',
      'settings_section_account': 'Account',
      'settings_section_tools': 'Mga tool',
      'settings_section_language': 'Wika',
      'settings_section_danger': 'Delikadong aksyon',
      'access_section_voice': 'Boses',
      'access_section_speech': 'Pagsasalita',
      'access_section_display': 'Display',
      'access_section_camera': 'Camera',
      'dark_mode_label': 'Dark mode',
      'dark_mode_hint':
          'Mas madilim na background at mas maliwanag na teksto para sa low vision.',
      'dark_mode_on': 'Dark mode on.',
      'dark_mode_off': 'Dark mode off.',
      'dim_light_uncertain':
          'Medyo madilim. Buksan ang flash o maghanap ng mas maliwanag, tapos i-scan ulit.',
      'dim_light_advice':
          'Medyo madilim. Pwede mong buksan ang flash kung gusto mo.',
      'double_tap_hold_label': 'Double tap at hold',
      'double_tap_hold_hint': 'I-hold ang ibaba ng screen para magsalita.',
      'rename_intro':
          'Limang kategorya. Ang ika-5 ang default. I-edit ang pangalan, tapos i-save.',
      'rename_default_badge': 'Default',
      'rename_save_all': 'I-save ang lahat',
      // Shared Voice UX & System Audio
      'listening': 'Magsalita na.',
      'listening_idle_prompt':
          'Hindi pa ako nakakarinig. Magsalita na.',
      'command_not_recognized':
          'Hindi ko naintindihan. Pakiulit, o sabihin ang help para sa mga command.',
      'command_try_hello':
          'Sabihin ang help para marinig ang mga pwede mong command.',
      'already_on_screen': 'Nasa {screen} ka na.',
      'locale_fallback_english':
          'English recognizer. Mas malinaw kung may internet.',
      'no_speech_detected': 'Hindi kita narinig, subukan muli.',
      'unclear_speech': 'Hindi naging malinaw, paki-ulit ang iyong tanong.',
      'opening_screen': 'Binubuksan ang {screen}.',
      // Savings & Summary
      'savings_title': 'Pitaka',
      'current_balance': 'Balanse Ngayon',
      'open_summary': 'Tingnan ang Summary',
      'read_balance': 'Basahin ang Balanse',
      'open_list': 'Tingnan ang Listahan',
      'total_savings': 'Kabuuang Balanse',
      'most_spent_category': 'Pinakamalaking Gastos',
      'monthly_activity': 'Aktibidad Ngayong Buwan',
      'opening_transactions': 'Binubuksan ang transactions tab.',
      'no_transactions_yet': 'Wala pang transactions.',
      'no_tx_balance':
          'Wala pang transaksyon. Ang balanse mo ay {balance} pesos.',
      'empty_transactions': 'Walang naitalang transaksyon.',
      'total_saved_withdrawn':
          '{saved} pesos ang nai-save, {withdrawn} pesos ang nagastos.',
      'last_transaction': 'Ang huling transaction mo ay {transaction}.',
      'highest_expense':
          'Ang pinakamalaking gastos mo ay sa {category}, na nasa {percent} percent.',
      'no_expenses_yet': 'Wala pang naitalang gastos.',
      'no_transactions_period': 'Walang transactions para sa panahong ito.',
      'pagination_info': 'Pahina {page} sa {totalPages}.',
      'end_of_transactions': 'Dulo na ng transactions.',
      'more_on_next_page': 'May karagdagan sa susunod na page.',
      'category_not_identified': 'Hindi matukoy ang kategorya.',
      'unknown_category_number':
          'Walang kategorya {number}. Pumili ng 1 hanggang 5.',
      'unknown_category_name':
          'Walang kategoryang {name}. Sabihin ang 1 hanggang 5, o listahan.',
      'onboarding_continue_without_mic':
          'Hindi na-allow ang mikropono. Pwede ka pa ring magpatuloy. Hindi gagana ang voice commands hangga\'t hindi ito naka-allow.',
      'onboarding_continue_without_camera':
          'Hindi na-allow ang camera. Pwede ka pa ring magpatuloy. Hindi gagana ang pag-scan hangga\'t hindi ito naka-allow.',
      'no_category_transactions':
          'Wala ka pang naitalang transactions sa {category}.',
      'exiting_app': 'Sinasara ang app.',
      'confirm_exit_app':
          'Narinig: {heard}. Sabihin ang oo para isara ang app, o hindi para kanselahin.',
      'action_cancelled': 'Kinansela.',
      'say_yes_no_confirm':
          'Sabihin ang oo para kumpirmahin, o hindi para kanselahin.',
      'confirm_voice_off':
          'I-o-off ang voice commands. Sabihin ang oo para kumpirmahin, o hindi para kanselahin.',
      'confirm_tts_off':
          'I-o-off ang text to speech. Sabihin ang oo para kumpirmahin, o hindi para kanselahin.',
      'report_dictation_continue_hint':
          'Idinagdag sa detalye. Magpatuloy sa pagsasalita, o sabihin ang submit report kapag tapos na.',
      'report_feedback_confirm':
          'Narinig ang feedback mo: {details}. Sabihin ang confirm para ipadala, o kanselahin.',
      // One phrasing for every back navigation, always naming the
      // destination. Replaces going_back_home / going_back_previous /
      // going_back_settings and the bare 'back', which disagreed with each
      // other depending on which screen you happened to be leaving.
      'going_back_to': 'Bumabalik sa {parent}.',
      // Destination names used by going_back_to, matching each screen header.
      'dest_home': 'Home',
      'dest_settings': 'Settings',
      'dest_savings': 'Pitaka',
      'dest_wallet_check': 'Suriin ang Wallet',
      'dest_name': 'pangalan',
      'dest_vision': 'Uri ng paningin',
      'dest_previous': 'nakaraang screen',
      'dest_camera': 'Camera',
      'dest_history': 'Kasaysayan',
      'dest_report': 'Report',
      'dest_accessibility': 'Accessibility',
      'dest_rename': 'Rename categories',
      'name_saved_continue': 'Na-save ang pangalan {name}.',
      'vision_saved_continue': 'Na-save: {type}.',
      'picker_opened': 'Binubuksan: {title}.',
      'going_back_home': 'Bumabalik sa home.',
      'going_back_settings': 'Bumabalik sa settings.',
      'showing_category_transactions':
          'Ipinapakita ang {category} transactions.',
      'total_saved_amount': 'Kabuuang ipon: {amount} pesos.',
      'total_withdrawn_amount': 'Kabuuang gastos: {amount} pesos.',
      'current_balance_amount':
          'Ang kasalukuyang balanse mo ay {amount} pesos.',
      'expense_breakdown_today': 'Gastos Ngayon',
      'period_label': 'Panahon',
      'previous_page': 'Nakaraang page',
      'next_page': 'Susunod na page',
      'state_selected': 'Pili',
      'state_not_selected': 'Hindi pili',
      'btn_tap_to_go_back': 'Pindutin para bumalik.',
      'filter_all_time': 'Lahat',
      'filter_today': 'Ngayon',
      'filter_yesterday': 'Kahapon',
      'filter_this_week': 'Ngayong Linggo',
      'filter_last_week': 'Nakaraang Linggo',
      'filter_this_month': 'Ngayong Buwan',
      'filter_last_month': 'Nakaraang Buwan',
      'filter_this_year': 'Ngayong Taon',
      'filter_last_year': 'Nakaraang Taon',
      'tab_summary': 'Kabuuan',
      'tab_transactions': 'Transaksyon',
      'last_label': 'Huling transaksyon: {transaction}',
      'no_expenses_today': 'Walang naitalang gastos ngayon.',
      'money_in': '{amount} pesos Ipon',
      'money_out': '{amount} pesos Gastos',
      'no_transactions_filters': 'Walang transaksyon sa filter na ito.',
      'internet_required_recognition':
          'Kailangan ng internet, para makilala ang pera.',
      'no_internet_recognition':
          'Walang internet., Mag-connect para makilala ang pera.',
      'report_available_categories': 'Ang mga kategorya ay: ',
      'confidence_high': 'Sigurado ako, ito ay {amount}.',
      'confidence_low': 'Tingin ko ito ay {amount}. Paki-verify.',
      'screen_only': '{screen}',
      'state_on': 'Naka-on',
      'state_off': 'Naka-off',
      'toggle_label': 'I-toggle',
      'showing_x_of_y': 'Ipinapakita ang {count} sa {total} transactions.',
      'x_of_y_transactions': '{count} sa {total} transactions',
      'showing_items': 'Ipinapakita ang {start} hanggang {end}',
      'tx_withdraw_spoken': 'Gumastos ng {amount} para sa {category}',
      'tx_deposit_spoken': 'Nag-ipon ng {amount} mula sa {category}',
      'pagination_count': '{count} sa {total} na transaksyon',
      'listening_tap_to_stop': 'Nakikinig... pindutin para huminto',
      'tap_to_speak_disabled': 'Pindutin para magsalita. Hindi nakikinig.',
      'tap_to_speak_hint': 'Pindutin para magsalita',
      'talkback_mic_ready': 'Pindutin para magsalita',
      'talkback_mic_listening': 'Nakikinig',
      'talkback_mic_stop_hint': 'I-tap nang dalawang beses para isara.',
      'flash_turn_on_a11y': 'Buksan ang flash',
      'flash_turn_off_a11y': 'Patayin ang flash',
      'talk_off': 'Naka-off ang Talk',
      'talk_off_hint':
          'Naka-off ang double tap and hold to talk. I-enable ito sa accessibility settings.',
      'clearing_status': 'Binubura...',
      'no_btn': 'Hindi',
      'yes_btn': 'Oo',
      'clearing_history_tts': 'Binubura ang transaction history.',
      'settings_categories_sub':
          'I-edit ang pangalan. Ang ika-lima ang default.',
      'settings_voice_sub': 'Voice, TTS, at hold-to-talk.',
      'settings_flash_sub':
          'Naka-ilaw ang flash habang nag-scan kung naka-on. Hindi ito i-o-on kapag naka-off.',
      'settings_remote_ai_sub':
          'Gumagamit ng secure cloud (Groq) para sa mas matalinong wallet '
          'insights. Kapag offline, awtomatikong SQLite summary ang gagamitin.',
      'savings_progress_sub':
          'Tingnan ang iyong monthly progress at balance insights.',
      'savings_balance_sub':
          'Pakinggan at tingnan ang iyong kasalukuyang total savings balance.',
      'savings_review_sub':
          'I-review ang mga na-save at nagastos na halaga kada kategorya.',
      'ai_insight_btn': 'Kamusta ang Wallet ko?',
      'ai_insight_sub': 'Pakinggan ang buod ng iyong pera.',
      'tx_history': 'Kasaysayan ng Transaksyon',
      'tx_history_sub': 'Tingnan ang lahat ng na-save at nagastos.',
      'going_back_previous': 'Bumabalik sa nakaraang screen.',
      // Accessibility & Settings Sub-screens
      'voice_commands_label': 'Voice Commands',
      'text_to_speech_label': 'Text to Speech',
      'speech_rate': 'Bilis ng Pagsasalita',
      'speech_rate_set': 'Bilis ng boses, {rate} porsyento.',
      'speech_volume_set': 'Lakas ng boses, {rate} porsyento.',
      'speech_volume': 'Lakas ng Boses',
      'rename_categories_title': 'I-rename ang Kategorya',
      'enter_category_name': 'Ilagay ang pangalan ng kategorya',
      'reset_changes': 'I-reset',
      'voice_commands_on': 'Naka-on ang voice commands.',
      'voice_commands_off_tts': 'Naka-off ang voice commands.',
      'tts_on': 'Naka-on ang text to speech.',
      'tts_off': 'Naka-off ang text to speech.',
      'double_tap_on': 'Naka-on ang double tap to speak.',
      'double_tap_off': 'Naka-off ang double tap to speak.',
      'auto_flash_on': 'Naka-on ang auto flash.',
      'auto_flash_off': 'Naka-off ang auto flash.',
      'auto_scan_label': 'Kusang scan',
      'auto_scan_hint':
          'Kapag naka-on at hindi gumagalaw ang telepono, mag-scan nang mag-isa kapag may pera sa camera. Pwede pa ring pindutin para mag-scan.',
      'auto_scan_on': 'Kusang scan on.',
      'auto_scan_off': 'Kusang scan off.',
      'scan_auto_onscreen': 'Hawakan nang tahimik. Mag-scan ito mag-isa.',
      'remote_ai_on': 'Naka-on ang cloud AI insights.',
      'remote_ai_off':
          'Cloud AI offline mode: lokal na SQLite summary ang gagamitin.',
      'volume_increased': 'Tumaas ang volume.',
      'volume_decreased': 'Bumaba ang volume.',
      'btn_tap_to_open': 'Pindutin para buksan.',
      'slider_adjust': 'I-slide pakaliwa o pakanan para i-adjust.',
      'empty_name_error': 'Hindi pwedeng walang laman ang pangalan.',
      'name_updated': 'Ang pangalan mo ngayon ay {newName}.',
      'name_update_failed': 'Hindi ma-update ang pangalan.',
      'mic_start_failed': 'Hindi mabuksan ang mikropono. Subukan ulit.',
      'settings_help_tts':
          'Pwede mong sabihin: palitan ang pangalan, i-save, Tagalog o English, buksan ang accessibility, palitan ang categories, mag-report ng problema, i-on o i-off ang auto flash, voice, TTS, bilis, lakas ng boses, burahin ang history, back, o help.',
      'lang_tagalog': 'Tagalog / Taglish',
      'lang_english': 'English',
      'access_help_tts':
          'Pwede mong sabihin: i-on o i-off ang voice commands, text to speech, auto flash. Itakda ang bilis hanggang 100 percent. I-reset ang bilis at volume. Lakasan o hinaan ang boses, o itakda ang volume hanggang 100. Sabihin ang back para bumalik sa settings.',
      'accessibility_opening_tts':
          'Accessibility. Sabihin ang help para sa mga command.',
      'rename_categories_opening_tts':
          'Palitan ng kategorya. May lima. Sabihin ang listahan o help.',
      'speech_rate_sample': 'Ito ang bagong bilis. Isa, dalawa, tatlo.',
      'speech_reset_ok':
          'Bilis ng boses at lakas ng boses, default.',
      'access_reset_speech': 'I-reset ang bilis at volume',
      'app_listens_hint': 'Pindutin nang matagal para buksan ang mikropono.',
      'hold_to_speak_follows_voice':
          'Ang Hold to Speak ay nasa baba. I-on o i-off ito kasama ng Voice Commands.',
      'turn_announcements_hint':
          'Anunsyo ng app. Hindi ginagamit kapag naka-on ang screen reader.',
      'tts_off_because_screen_reader':
          'Naka-on ang screen reader, kaya naka-off ang boses ng app. I-off ang TalkBack kung gusto mo ulit ang TTS ng app.',
      'quick_nav_label': 'Madaling paggalaw',
      'quick_nav_hint':
          'Ipakita ang Bumalik, Home, at Punta sa taas sa ibaba ng bawat screen.',
      'quick_nav_on': 'Madaling paggalaw on.',
      'quick_nav_off': 'Madaling paggalaw off.',
      'tap_to_toggle': 'Pindutin para baguhin.',
      'slider_current_value': 'Naka-set sa {value}',
      'open_camera': 'I-scan ang pera.',
      'open_wallet': 'Pitaka.',
      'open_wallet_check': 'Suriin ang Wallet.',
      'open_settings': 'Settings.',
      'open_report': 'Report.',
      'open_history': 'Kasaysayan ng transaksyon.',
      'open_rename': 'I-rename ang kategorya.',
      'open_period': 'Period.',
      'open_category_filter': 'Kategorya.',
      'open_select_money': 'Pumili ng pera.',
      'open_barangay': 'Barangay.',
      'period_set_to': 'Period, {label}.',
      'category_set_to': 'Kategorya, {label}.',
      'no_barangay_selected': 'Walang napiling barangay.',
      'no_money_selected': 'Walang napiling pera.',
      'filter_unchanged': 'Walang binago.',
      'sheet_closed': 'Isinara.',
      'scan_another_cue': 'Mag-scan pa.',
      'tx_undo_confirm_speech':
          'Sigurado ka ba? I-undo o kanselahin.',
      'percent_label': 'porsyento',
      'clear_history_prompt':
          'Burahin ang history. Sigurado ka ba? Sabihin ang yes para ituloy o no para kanselahin.',
      'clear_history_cancel': 'Kinansela ang pagbura ng history.',
      'clear_history_success': 'Nabura na ang history.',
      'clear_history_btn': 'Burahin ang History',
      'clear_history_warning':
          'Permanenteng mabubura ang lahat ng nakasave na transactions.',
      'yes_clear': 'Oo, Burahin',
      'say_yes_no_clear': 'Sabihin ang yes para burahin ang history o cancel.',
      // Report a Problem
      'report_title': 'Mag-report ng Problema',
      'problem_category': 'Kategorya ng Problema',
      'describe_problem': 'Ipaliwanag ang problema',
      'submit_report': 'Ipadala ang Report',
      'report_step': 'Hakbang {step} sa {total}.',
      'report_submitting': 'Ipinapadala ang report. Maghintay...',
      'report_success': 'Naipadala na ang report. Salamat.',
      // Onboarding Screens
      'welcome_sonarsight': 'Welcome sa SonarSight!',
      'tell_us_vision': 'Uri ng paningin',
      'totally_blind': 'Totally Blind',
      'partially_blind': 'Low Vision',
      'enter_your_name': 'Ano ang pangalan mo?',
      'grant_access': 'Payagan ang Access',
      'vision_description':
          'Piliin ang uri ng paningin. Hindi nito binabago kung paano gumagana '
          'ang app. Para lang ito sa data collection.',
      'blind_desc': 'Umaasa ako sa audio at touch.',
      'low_vision_desc': 'May paningin, pero nakakatulong ang audio.',
      'prefer_not_say': 'Ayaw ko munang sabihin',
      'prefer_not_say_desc': 'Hindi ko ibabahagi ang impormasyong ito ngayon.',
      'vision_type_intro_tts':
          'Uri ng paningin. Piliin ang uri ng paningin. Hindi nito binabago '
          'kung paano gumagana ang app. Para lang ito sa data collection. '
          'Totally Blind. Umaasa ako sa audio at touch. '
          'Low Vision. May paningin, pero nakakatulong ang audio. '
          'Ayaw ko munang sabihin. Hindi ko ibabahagi ang impormasyong ito ngayon. '
          'Magpatuloy.',
      'vision_type_help_tts':
          'Sabihin ang Totally Blind, Low Vision, o Ayaw ko munang sabihin, '
          'tapos Magpatuloy. Sabihin ang Bumalik para bumalik.',
      'vision_option_semantics': '{label}. {desc}. {state}.',
      'vision_option_selected': 'Napili',
      'vision_option_unselected': 'Hindi pa napili',
      'vision_select_then_continue':
          'Pumili muna, tapos pindutin ang Magpatuloy.',
      // Shared Alerts / Mic Permission
      'mic_required_title': 'Kailangan ng Access sa Mic',
      'mic_required_msg': 'Kailangan ang mic para sa voice commands.',
      'open_settings_btn': 'Buksan ang Settings',
      'not_now_btn': 'Huwag Muna',
      // Savings / Transactions voice phrases (P0/P1)
      'ai_connect_failed':
          'Paumanhin, hindi maka-konekta sa AI assistant ngayon. Paki-check ang iyong internet.',
      'category_balance_amount':
          'Ang balanse para sa {category} ay {amount} pesos.',
      'category_balance_hint':
          'Subukan mong sabihin balance for Food o balance for Transportation.',
      'nlu_not_supported_yet':
          'Naintindihan kita, pero hindi pa available ang sagot na iyan.',
      'savings_help_tts':
          'Available commands. Sabihin ang magkano o balance para marinig ang total. Sabihin ang kita para sa kita at gastos. Sabihin ang set goal at ang halaga kung walang aktibong layunin. Kung may aktibo, sabihin ang dismiss goal muna. Sabihin ang magdagdag o add money para maglagay ng pera. Sabihin ang gastos o record expense para magtala. Sabihin ang pagkain, pamasahe, o gamot para sa category. Sabihin ang kahapon para sa recent. Sabihin ang wallet check, AI, o chatbot para sa Suriin ang Wallet. Sabihin ang settings, go home, o back.',
      'wallet_ask_category':
          'Aling kategorya? Sabihin ang {labels}.',
      'wallet_unknown_category':
          'Walang kategoryang ganyan. Subukan ang pagkain o food.',
      'wallet_ask_canceled': 'Kinansela. Walang naidagdag.',
      'transactions_help_tts':
          'Available commands. Sabihin ang balance, o last transaction. Sabihin ang expense breakdown, o most spent. Sabihin ang summary para sa totals. Sabihin ang today, yesterday, o this week. Sabihin ang last month, o this year. Sabihin ang susunod na pahina, o nakaraang pahina. Sabihin ang kategorya tulad ng pagkain o food. Pwede ring pagsamahin, tulad ng transaksyon ngayon patungkol sa pagkain. Sabihin ang ipakita lahat para i-reset ang filter. Sabihin ang settings, go home, o back.',
      'summary_intro': 'Buod.',
      'total_savings_is': 'Kabuuang ipon ay {amount} pesos.',
      'transaction_history_for': 'Kasaysayan ng transaksyon para sa {period}.',
      'n_transactions': '{count} na transaksyon.',
      'showing_period_transactions':
          'Ipinapakita ang mga transaksyon para sa {period}.',
      'period_all_time': 'lahat ng panahon',
      'period_today': 'ngayon',
      'period_yesterday': 'kahapon',
      'period_this_week': 'ngayong linggo',
      'period_last_week': 'nakaraang linggo',
      'period_this_month': 'ngayong buwan',
      'period_last_month': 'nakaraang buwan',
      'period_this_year': 'ngayong taon',
      'period_last_year': 'nakaraang taon',
      'expense_breakdown_prefix': 'Breakdown ng gastos: {breakdown}.',
      'spending_breakdown_prefix': 'Breakdown ng spending: {breakdown}.',
      'category_percent': '{category} {percent} percent',
      'already_on_last_page': 'Nasa last page ka na.',
      'already_on_first_page': 'Nasa first page ka na.',
      'no_transactions_to_read': 'Wala pang transactions na babasahin.',
      'no_more_transactions': 'Wala nang transactions na babasahin.',
      'recent_transactions_prefix': 'Mga recent na transactions: {message}.',
      'hear_more_prompt': 'Gusto mo pa bang makinig ng dagdag?',
      'okay_ack': 'Okay.',
      'reading_latest_10': 'Binabasa ang pinakabagong 10 transactions.',
      'reading_all_transactions': 'Binabasa ang lahat ng transactions.',
      'latest_expense': 'Pinakabagong gastos: {transaction}.',
      'last_expense': 'Huling gastos: {transaction}.',
      'no_spending_data': 'Wala pang data ng gastos.',
      'no_transaction_totals': 'Wala pang totals ng transactions.',
      'category_totals_prefix': 'Totals per category: {message}.',
      'date_at_time': '{date} nang {time} - {spoken}',
      'spoken_on_date': '{spoken} noong {date}',
      'filter_period_semantics': '{label}. {index} sa {count}',
      'item_position': '{label}. {index} sa {count}.',
      'time_period_filter_hint': '{label}. {state}.',
      'report_screen_name': 'Mag-report',
      'report_hub_label': 'Mag-report',
      'savings_announce': '{title}. {balance}',
      'savings_balance_semantics': 'Kabuuang balanse: {amount}.',
      'wallet_income': 'Kita',
      'wallet_expense': 'Gastos',
      'wallet_income_semantics': 'Kabuuang kita: {amount}.',
      'wallet_expense_semantics': 'Kabuuang gastos: {amount}.',
      'wallet_coin_tag': 'barya',
      'wallet_goal_title': 'Layunin sa Ipon',
      'wallet_goal_default_title': 'Ipon',
      'wallet_goal_none': 'Wala pang layunin',
      'wallet_goal_none_hint':
          'Ilagay ang target. Susundan ang naipon mula ngayon, hindi ang dating balanse.',
      'wallet_goal_of': '{current} sa {goal}',
      'wallet_goal_left': '{amount} pa',
      'wallet_goal_reached': 'Naabot na ang layunin.',
      'wallet_goal_semantics': 'Layunin. {detail}.',
      'wallet_goal_open': 'Layunin sa ipon.',
      'wallet_goal_help_tts':
          'Kung walang aktibong layunin, sabihin ang set goal at ang halaga. Piliin kung isang beses, araw-araw, lingguhan, o buwanan. Habang may aktibong layunin, hindi ito mababago. Sabihin ang dismiss goal kung gusto mong tanggalin, tapos magtakda ng bago. Sabihin ang back para bumalik.',
      'wallet_goal_amount_label': 'Target na halaga',
      'wallet_goal_amount_hint': 'Halimbawa, 5000',
      'wallet_goal_name_label': 'Pangalan ng layunin',
      'wallet_goal_name_hint': 'Halimbawa, Telepono',
      'wallet_goal_save': 'I-save ang Layunin',
      'wallet_goal_add': 'Magtakda ng Layunin',
      'wallet_goal_add_a11y': 'Magtakda ng layunin sa ipon',
      'wallet_goal_contribute': 'Magdagdag sa Layunin',
      'wallet_goal_contribute_a11y': 'Magdagdag ng pera sa layuning ito',
      'wallet_goal_delete': 'I-dismiss ang Layunin',
      'wallet_goal_clear': 'I-dismiss ang Layunin',
      'wallet_goal_dismiss_confirm_title': 'I-dismiss ang layunin?',
      'wallet_goal_dismiss_confirm_body':
          'Matatanggal ang kasalukuyang layunin. Pagkatapos ay makakapagtakda ka ng bago.',
      'wallet_goal_dismiss_yes': 'I-dismiss',
      'wallet_goal_locked':
          'May aktibong layunin pa. I-dismiss muna ito bago magtakda ng bago.',
      'wallet_goal_saved': 'Naitakda ang layunin {title} na {amount} pesos.',
      'wallet_goal_cleared': 'Na-dismiss ang layunin. Pwede ka nang magtakda ng bago.',
      'wallet_goal_invalid': 'Sabihin o i-type ang halaga, halimbawa 5000.',
      'wallet_goal_progress_speech':
          '{title}. {current} sa {goal} pesos. {percent} percent.',
      'wallet_goal_none_speech':
          'Wala pang layunin. Sabihin ang set goal at ang halaga.',
      'wallet_goal_reached_speech':
          'Naabot mo na ang {title}. Target {goal} pesos. Balanse {current} pesos.',
      'wallet_goal_count': '{count} layunin',
      'wallet_goal_active_summary':
          'Layunin: {title}, {percent} percent.',
      'wallet_goal_list_speech': '{list}',
      'wallet_goal_milestone':
          'Magaling. {title} ay nasa {percent} percent na.',
      'wallet_goal_complete_cheer':
          'Binabati kita. Naabot mo na ang layunin {title}.',
      'wallet_goal_added_speech':
          'Nadagdagan ang {title} ng {amount} pesos. Ngayon {current} sa {goal}.',
      'wallet_goal_insufficient':
          'Hindi sapat ang balanse. Kailangan {amount}, may {balance} ka lang.',
      'wallet_goal_quick_add': 'Mabilisang dagdag',
      'wallet_goal_done_badge': 'Tapos na',
      'wallet_goal_percent_label': '{percent} percent',
      'wallet_goal_scope_label': 'Saan susukatin',
      'wallet_goal_scope_wallet': 'Kabuuang balanse',
      'wallet_goal_auto_track_hint':
          'Sinusundan ang naipon mula nang itakda ang layunin.',
      'wallet_goal_ready_for_next':
          'Natapos ang {title}. Magtakda ng bagong layunin kung gusto mo.',
      'wallet_goal_set_next_prompt':
          'Buksan ang Layunin sa Ipon para ulitin o magtakda ng bago.',
      'wallet_goal_reached_badge': 'Naabot na ang layunin',
      'wallet_goal_reached_tap':
          'Naabot mo na ang layunin. I-tap para ulitin o magtakda ng bago.',
      'wallet_goal_after_choice_title': 'Naabot ang layunin',
      'wallet_goal_after_choice_body':
          'Ulitin ang parehong layunin, o magtakda ng bago?',
      'wallet_goal_repeat_yes': 'Ulitin',
      'wallet_goal_new_yes': 'Bagong layunin',
      'wallet_goal_repeated':
          'Ulit na naman ang layunin {title} na {amount} pesos.',
      'wallet_goal_mode_label': 'Gaano kadalas',
      'wallet_goal_mode_once': 'Isang beses',
      'wallet_goal_mode_repeat': 'Umuulit',
      'wallet_goal_period_label': 'Gaano kadalas',
      'wallet_goal_period_daily': 'Araw-araw',
      'wallet_goal_period_weekly': 'Lingguhan',
      'wallet_goal_period_monthly': 'Buwanan',
      'wallet_goal_create_title': 'Magtakda ng layunin',
      'wallet_goal_saved_this_cycle': 'Naipon sa cycle na ito',
      'wallet_goal_complete_restarted':
          'Naabot ang {title}! Nagsimula na ang bagong cycle.',
      'wallet_tracking_speech':
          'Kita: {income} pesos. Gastos: {expense} pesos. Balanse: {balance} pesos.',
      'wallet_income_speech': 'Kabuuang kita: {amount} pesos.',
      'wallet_expense_speech': 'Kabuuang gastos: {amount} pesos.',
      'ask_ai_label': 'Suriin ang Wallet',
      'ask_ai_working': 'Tinitingnan ang wallet. Maghintay.',
      'wallet_checking': 'Tinitingnan ang wallet.',
      'ask_wallet_field_label': 'Tanong sa wallet',
      'ask_wallet_hint': 'Magkano ang gastos ko?',
      'ask_ai_semantics': 'Suriin ang Wallet',
      'ask_ai_open_hint': 'I-activate para buksan ang Suriin ang Wallet.',
      'ask_ai_close': 'Isara ang suriin ang wallet',
      'ask_ai_submit': 'Kunin ang sagot',
      'ask_ai_hint':
          'I-type muna ang tanong, tapos i-activate para marinig ang sagot.',
      'ask_ai_try': 'O piliin ang tanong',
      'ask_ai_welcome_named': 'Kumusta, {name}.',
      'ask_ai_welcome_anon': 'Kumusta.',
      'ask_ai_welcome_body':
          'Tanungin ako tungkol sa balanse, gastos, o history ng wallet mo.',
      'ask_ai_you': 'Ikaw',
      'ask_ai_assistant': 'SonarSight',
      'ask_ai_typing': 'Tinitingnan ang wallet…',
      'ask_ai_send': 'Ipadala',
      'ask_ai_composer_hint': 'Mag-type ng tanong',
      'ask_ai_action_open': 'Buksan',
      'ask_ai_nav_confirm':
          'Gusto mo ba kitang i-direct sa {screen}? Sabihin ang yes o no.',
      'ask_ai_nav_cancelled': 'Sige, nandito pa tayo sa Suriin ang Wallet.',
      'ask_ai_howto_language_tap':
          'Para palitan ang wika: Home, tap Settings, tap Language, pumili ng FIL o EN.',
      'ask_ai_howto_language_voice':
          'Para palitan ang wika: sabihin ang settings, tapos sabihin ang Filipino o English.',
      'ask_ai_howto_accessibility_tap':
          'Mula sa Home, tap Settings, tapos tap Accessibility.',
      'ask_ai_howto_accessibility_voice':
          'Sabihin ang settings, tapos sabihin ang accessibility.',
      'ask_ai_purpose_accessibility':
          'Ang Accessibility ay para i-customize ang voice at text-to-speech. Nasa Settings ito sa Home.',
      'ask_ai_howto_camera_tap':
          'Mula sa Home, buksan ang Camera at itapat ang phone sa bill o barya.',
      'ask_ai_howto_camera_voice':
          'Sabihin ang scan o camera, tapos itapat ang phone sa bill o barya.',
      'ask_ai_howto_history_tap':
          'Para sa history: buksan ang Pitaka, tap Kasaysayan.',
      'ask_ai_howto_history_voice':
          'Para sa history: sabihin ang history o kasaysayan.',
      'ask_ai_howto_categories_tap':
          'Para i-rename ang categories: Home, tap Settings, tap I-rename ang Categories.',
      'ask_ai_howto_categories_voice':
          'Para i-rename ang categories: sabihin ang rename categories o settings.',
      'ask_ai_no_login':
          'Walang login, password, o QR code ang SonarSight. Direct mong magagamit ang Camera at Pitaka.',
      'ask_ai_suggest_next': 'Subukan din',
      'ask_ai_earn_tips':
          'Maghanap ng legal na trabaho at i-track ang pera mo dito sa wallet.',
      'ask_ai_cant_give_money':
          'Hindi ako makapagbigay ng pera. Mag-scan o magdagdag sa Wallet.',
      'ask_ai_action_settings': 'Settings',
      'ask_ai_action_accessibility': 'Accessibility',
      'ask_ai_action_camera': 'Camera',
      'ask_ai_action_history': 'Kasaysayan',
      'ask_ai_action_categories': 'I-rename ang Categories',
      'ask_ai_action_subtitle': 'Tap para buksan',
      'ask_ai_short_unclear':
          'Hindi ko makuha ang buong tanong. Tanungin ako tungkol sa balanse, gastos, o mga kategorya — halimbawa: Magkano ang balanse ko?',
      'ask_ai_offtopic':
          'Transaksyon at settings lang ng app ang matutulongan ko. Magtanong tungkol sa wallet.',
      'ask_ai_hello':
          'Kumusta! Ano ang maitutulong ko sa wallet mo ngayon?',
      'ask_ai_your_name': 'Ang naka-rehistro mong pangalan ay {name}.',
      'ask_ai_no_name':
          'Walang naka-save na custom na pangalan. Pwede mo itong i-set sa unang paggamit.',
      'ask_ai_no_burn_rate':
          'Walang naitalang gastos, kaya hindi ko matantiya kung kailan mauubos ang balanse. Magtala ng gastos para masukat ang spending rate.',
      'ask_ai_burn_rate':
          'Base sa usual mong gastos, ang ₱{balance} balanse mo ay maaaring tumagal ng mga {days} araw.',
      'ask_ai_last_entry':
          'Ang huli mong entry ay {amount} pesos {kind} {category} noong {when}.',
      'ask_ai_last_none': 'Wala pang naitalang transaksyon.',
      'ask_ai_kind_added': 'na naidagdag sa',
      'ask_ai_kind_spent': 'na ginastos sa',
      'ask_ai_categories_count':
          'May {count} categories: {list}.',
      'ask_ai_settings_overview_tap':
          'Sa Settings: Language, I-rename ang Categories, at Accessibility para sa voice at TTS.',
      'ask_ai_settings_overview_voice':
          'Sa Settings: sabihin ang language, rename categories, o accessibility para sa voice at TTS.',
      'ask_ai_howto_settings_tap': 'Mula sa Home, tap Settings.',
      'ask_ai_howto_settings_voice': 'Sabihin ang settings.',
      'ask_ai_open_below': 'Pwede mong buksan ang {screen} sa baba.',
      'ask_ai_howto_flash_tap':
          'Sa Camera, tap ang flash sa taas para i-on o i-off. Auto flash ay nasa Settings.',
      'ask_ai_howto_flash_voice':
          'Sa Camera, sabihin ang flash on o flash off. Auto flash ay nasa Settings.',
      'ask_ai_action_manual': 'Magdagdag ng pera',
      'ask_ai_chip_balance': 'Magkano ang natitira?',
      'ask_ai_chip_yesterday': 'Gastos kahapon',
      'ask_ai_chip_biggest': 'Pinakamalaking gastos',
      'ask_ai_chip_recent': 'Huling transaksyon',
      'history_button_semantics': 'Kasaysayan ng transaksyon',
      'history_button_hint': 'I-activate para buksan ang kasaysayan.',
      'manual_add_money': 'Magdagdag ng pera',
      'manual_record_expense': 'Magtala ng gastos',
      'manual_add_money_semantics': 'Magdagdag ng pera nang manual',
      'manual_record_expense_semantics': 'Magtala ng gastos nang manual',
      'manual_add_money_hint':
          'I-activate para maglagay ng amount at kategorya.',
      'manual_record_expense_hint':
          'I-activate para magtala ng gastos nang may amount at kategorya.',
      'manual_entry_amount_label': 'Halaga (pesos)',
      'manual_entry_when_label': 'Kailan',
      'manual_entry_use_now': 'Ngayon',
      'manual_entry_pick_time': 'Pumili ng oras',
      'manual_entry_confirm': 'I-save ang transaksyon',
      'manual_entry_invalid_amount':
          'Maglagay ng valid na amount na higit sa zero.',
      'manual_entry_opened_add': 'Magkano ang idadagdag?',
      'manual_entry_opened_expense': 'Magkano ang gastos?',
      'manual_entry_canceled': 'Kinansela ang manual na transaksyon.',
      'manual_record_button': 'Magdagdag',
      'manual_record_semantics': 'Magdagdag ng transaksyon',
      'manual_record_hint':
          'I-activate para magdagdag ng pera o magtala ng gastos.',
      'manual_entry_title': 'Bagong transaksyon',
      'manual_entry_income': 'Kita',
      'manual_entry_expense': 'Gastos',
      'manual_entry_income_semantics': 'Pumili: Kita',
      'manual_entry_expense_semantics': 'Pumili: Gastos',
      'manual_entry_backspace': 'Burahin ang huling numero',
      'manual_entry_decimal': 'Tuldok',
      'manual_entry_category_value': 'Kategorya: {label}',
      'manual_entry_pick_category': 'Pumili ng kategorya',
      'manual_entry_date_semantics': 'Petsa: {when}',
      'manual_entry_opened': 'Magkano? Sabihin kung kita o gastos.',
      'manual_entry_help_tts':
          'Sabihin ang kita o gastos, ang amount, at ang kategorya. '
          'Pwede sabay-sabay. Tapos sabihin ang save.',
      'manual_entry_type_set': 'Napili: {type}.',
      'manual_entry_amount_set': '{amount} pesos. Kategorya {label}.',
      'manual_entry_category_set': 'Kategorya {id}. {label}.',
      'manual_entry_added': 'Naidagdag {amount} pesos sa {label}.',
      'manual_entry_amount_hint': '0',
      'loading_savings': 'Naglo-load ang data ng ipon',
      'loading_transactions': 'Naglo-load ng transaksyon',
      'negative_amount_pesos': 'negatibong {amount} pesos',
      'amount_pesos_plain': '{amount} pesos',
      'previous_page_disabled': 'Nakaraang page. Nasa first page ka na.',
      'next_page_disabled': 'Susunod na page. Nasa last page ka na.',
      'category_label': 'Kategorya',
      'filter_all_categories': 'Lahat ng kategorya',
      'filter_category_semantics': '{label}. {index} sa {count}',
      'tx_row_semantics': '{spoken}. {date}. {time}.',
      'settings_opening_tts': 'Settings. Sabihin ang help para sa mga command.',
      'save_name_semantics': 'I-save ang pangalan',
      'settings_language_radio': '{label}',
      'settings_action_semantics': '{title}. {subtitle}',
      'hold_to_speak_ready': 'Voice Assistant handa na',
      'hold_to_speak_hint': 'Pindutin nang matagal. Bitawan para ipadala.',
      'voice_commands_off_label': 'Naka-off ang Voice Commands',
      'voice_commands_off_hint':
          'Naka-off ang voice commands. I-on ito sa Settings.',
      'voice_permission_required_label': 'Kailangan ang pahintulot sa mic',
      'voice_permission_required_hint':
          'Kailangan ang mic bago magamit ang Hold to Speak.',
      'voice_permission_blocked_hint':
          'Naka-block ang pahintulot sa mic. I-activate para buksan ang settings.',
      'language_set_tagalog': 'Naka-set ang wika sa Tagalog.',
      'language_set_english': 'Naka-set ang wika sa English.',
      'field_optional_hint': 'Optional.',
      'field_required_hint': 'Required.',
      'currency_spoken': 'piso',
      'field_ptt_hint': 'Pwede mong i-type o gamitin ang voice command.',
      'barangay_item_label': '{name}',
      // Home / global voice
      'voice_access_confirmed': 'Na-confirm na ang Voice Command Access.',
      'open_home': 'Home.',
      'home_help_tts':
          'Home. Pwede mong i-scan ang pera, buksan ang pitaka, mag-report, o pumunta sa settings. Sabihin ang scan, pitaka, report, o settings.',
      'guide_home':
          'Home. Pwede mong i-scan ang pera, buksan ang pitaka, mag-report, o pumunta sa settings. Sabihin ang scan, pitaka, report, o settings.',
      'wallet_check_help_tts':
          'Suriin ang Wallet. Magtanong tungkol sa balanse, gastos, o huling transaksyon. Halimbawa: magkano ang balanse, gastos kahapon, o pinakamalaking gastos. Pumili din sa mga suggestion sa baba.',
      'guide_camera': 'I-scan ang pera.',
      'scan_tips_title': 'Mga tip sa pag-scan',
      'scan_tips_body':
          'Pwede mag-scan ng higit sa isang bill. Ilapag nang pantay at hiwalay para walang natatakpan. Para mas sigurado ang total, i-scan isa-isa.',
      'scan_tips_dont_show': 'Huwag nang ipakita ulit',
      'scan_tips_got_it': 'OK',
      'scan_tips_button': 'Mga tip sa pag-scan',
      'scan_tips_button_a11y': 'Buksan ang mga tip sa pag-scan',
      'scan_session_added':
          'May {amount} pesos. Kabuuan, {total} pesos. I-tap para mag-scan pa, o sabihin ang tapos para i-save.',
      'scan_session_scan_another': 'Mag-scan pa',
      'scan_session_done': 'Tapos na',
      'scan_session_remove_last': 'Alisin ang huli',
      'scan_session_empty': 'Walang bill sa session. Mag-scan muna.',
      'scan_session_removed_last':
          'Inalis ang huling scan. Kabuuan, {total} pesos.',
      'scan_session_cleared': 'Na-clear ang scan session.',
      'tx_undo_hint': ' Sabihin ang undo kung mali iyon, o buksan ang wallet.',
      'tx_undo_success':
          'Tinanggal ang {kind} na {amount} pesos. Bagong balance: ₱{balance}.',
      'tx_undo_none': 'Walang ma-u-undo na transaksyon.',
      'tx_undo_expired':
          'Tapos na ang mabilisang undo. Sa wallet o history, pindutin ang Alisin para tanggalin ang mali.',
      'tx_undo_last': 'I-undo ang huling transaksyon',
      'tx_undo_last_a11y':
          'I-undo ang huling transaksyon. Tinatanggal ang pinakabagong save o gastos.',
      'tx_delete': 'Alisin',
      'tx_delete_a11y': 'Alisin ang transaksyong ito',
      'tx_delete_confirm_title': 'Alisin ang transaksyon?',
      'tx_delete_confirm_body':
          '{spoken}. Tanggalin ito sa history at i-update ang balance?',
      'tx_delete_confirm_yes': 'Oo, alisin',
      'tx_delete_success':
          'Tinanggal. Bagong balance: ₱{balance}.',
      'tx_delete_failed': 'Hindi matanggal ang transaksyon. Subukan ulit.',
      'guide_savings': 'Pitaka.',
      'guide_wallet_check': 'Suriin ang Wallet.',
      'guide_settings': 'Settings.',
      'guide_accessibility': 'Accessibility.',
      'guide_rename': 'I-rename ang kategorya.',
      'guide_report': 'Report.',
      'guide_history': 'Kasaysayan ng transaksyon.',
      'guide_cant_do':
          'Hindi pwede yun dito. {can}',
      'voice_guide_can_do':
          'Pwede mong i-scan ang pera, buksan ang pitaka, settings, report, o history.',
      'voice_guide_try_again':
          'Hindi ko nakuha. Pakiulit.',
      'voice_commands_off_open_settings':
          'Naka-off ang voice commands. Buksan ang Settings para i-on.',
      'mic_needed_allow':
          'Kailangan ang mic para sa voice commands. Paki-allow.',
      'already_at_home': 'Nasa home menu ka na.',
      'name_not_found_settings':
          'Walang naka-save na pangalan. Buksan ang Settings para mag-set.',
      'default_user_name': 'User',
      // Permissions onboarding
      'onboarding_features_title': 'Ano ang kaya ng SonarSight?',
      'onboarding_voice_btn_title': 'Voice Command Button mo',
      'onboarding_voice_access_title': 'Microphone',
      'onboarding_camera_access_title': 'Camera',
      'onboarding_privacy_title': 'Abiso sa Privacy',
      'onboarding_welcome_desc':
          'Ang SonarSight ay para sa blind at low-vision users. '
          'Kinikilala nito ang Philippine banknotes at binabasa ang '
          'halaga nang malakas.',
      'onboarding_welcome_tts':
          'Welcome sa SonarSight! Ang SonarSight ay para sa blind at '
          'low-vision users. Kinikilala nito ang Philippine banknotes '
          'at binabasa ang halaga nang malakas. Magpatuloy.',
      'onboarding_features_desc':
          'Camera: i-scan ang pera at marinig ang halaga.\n'
          'Pitaka: i-track ang pera at gastos.\n'
          'Report: magpadala ng feedback.\n'
          'Settings: i-adjust ang speech at categories.',
      'onboarding_feature_camera':
          'Camera: i-scan ang pera at marinig ang halaga.',
      'onboarding_feature_savings': 'Pitaka: i-track ang pera at gastos.',
      'onboarding_feature_report': 'Report: magpadala ng feedback.',
      'onboarding_feature_settings':
          'Settings: i-adjust ang speech at categories.',
      'onboarding_hold_practice_desc': '',
      'onboarding_mic_desc':
          'Kailangan ang microphone para sa voice commands. '
          'Pindutin ang Allow Microphone.',
      'onboarding_camera_desc':
          'Kailangan ang camera para ma-scan ang Philippine banknotes. '
          'Pindutin ang Allow Camera.',
      'onboarding_privacy_desc':
          'Kapag magpapadala ng report, maaaring kolektahin ang app version '
          'at device type. Ginagamit ito para sa technical support at '
          'pagpapabuti ng serbisyo. Hindi ito ibinebenta o ginagamit para '
          'sa advertising.',
      'onboarding_get_started': 'Magpatuloy',
      'onboarding_skip_practice': 'Laktawan',
      'onboarding_allow_continue': 'Sang-ayon',
      'onboarding_do_not_allow': 'Hindi muna',
      'onboarding_allow_mic': 'Allow Microphone',
      'onboarding_allow_camera': 'Allow Camera',
      'onboarding_step_of': 'Hakbang {current} sa {total}.',
      'onboarding_nav_hint': 'Pindutin ang Magpatuloy.',
      'onboarding_nav_hint_voice':
          'Pindutin ang Magpatuloy, o sabihin ang continue sa baba.',
      'onboarding_back_hint': 'Bumalik sa nakaraang hakbang.',
      'onboarding_screen_reader_welcome':
          'May screen reader. I-explore ang buttons, tapos pindutin ang Magpatuloy.',
      'onboarding_features_tts':
          'Ano ang kaya ng SonarSight? '
          'Camera: i-scan ang pera at marinig ang halaga. '
          'Pitaka: i-track ang pera at gastos. '
          'Report: magpadala ng feedback. '
          'Settings: i-adjust ang speech at categories. '
          'Magpatuloy.',
      'onboarding_hold_practice_tts': '',
      'onboarding_setup_permissions_intro':
          'Microphone. Kailangan ang microphone para sa voice commands. '
          'Pindutin ang Allow Microphone.',
      'onboarding_voice_access_tts':
          'Microphone. Kailangan ang microphone para sa voice commands. '
          'Pindutin ang Allow Microphone.',
      'onboarding_camera_access_tts':
          'Camera. Kailangan ang camera para ma-scan ang Philippine banknotes. '
          'Pindutin ang Allow Camera.',
      'onboarding_privacy_tts':
          'Abiso sa Privacy. Kapag magpapadala ng report, maaaring kolektahin '
          'ang app version at device type. Ginagamit ito para sa technical '
          'support at pagpapabuti ng serbisyo. Hindi ito ibinebenta o ginagamit '
          'para sa advertising. Opsyonal ang pahintulot na ito. '
          'Sang-ayon. Hindi muna.',
      'onboarding_privacy_metadata':
          'Opsyonal ang pahintulot na ito. Puwede mong piliin ang Hindi muna.',
      'mic_permission_confirmed': 'Na-allow na ang microphone.',
      'cam_permission_confirmed': 'Na-allow na ang camera.',
      'mic_permission_allowed': 'Na-allow na ang microphone.',
      'cam_permission_allowed': 'Na-allow na ang camera.',
      'permission_blocked_open_settings':
          'Naka-block ang permission. Binubuksan ang app settings.',
      'permission_prompt_tap_allow': 'Piliin ang Allow sa phone prompt.',
      'permission_prompt_open': 'Naka-open ang phone prompt. Piliin ang Allow.',
      'permission_blocked_tap_settings':
          'Naka-block. Pindutin ulit para buksan ang settings.',
      'mic_permission_denied_settings':
          'Na-deny ang microphone. Pindutin ulit para buksan ang settings.',
      'mic_permission_denied_retry':
          'Na-deny ang microphone. Pindutin ulit para subukan.',
      'cam_permission_denied_settings':
          'Na-deny ang camera. Pindutin ulit para buksan ang settings.',
      'cam_permission_denied_retry':
          'Na-deny ang camera. Pindutin ulit para subukan.',
      'privacy_consent_saved': 'Salamat. Pupunta na tayo sa name setup.',
      'privacy_no_metadata':
          'Okay. Walang metadata na kukunin. Pupunta na tayo sa name setup.',
      'voice_commands_off_settings': 'Naka-off ang voice commands sa settings.',
      'voice_command_worked': 'Ayos! Gumana ang voice command!',
      'got_it': 'Okay.',
      'please_wait': 'Sandali…',
      'onboarding_voice_commands_help':
          'Pwede mong sabihin: continue, allow, back, ulit, o help.',
      'opening_app_settings': 'Binubuksan ang app settings.',
      'voice_permission_required': 'Kailangan ng Voice Permission',
      'home_menu_intro_tts':
          'Nasa home menu ka. Merong Camera, Pitaka, Report, at Settings. '
          'Sabihin ang help kung kailangan mo ang listahan ng commands.',
      'home_welcome_tts': 'Welcome sa SonarSight, {name}.',
      'opened_app_settings':
          'Binuksan ang settings. I-on ang permiso, tapos bumalik sa SonarSight.',
      'unable_open_settings':
          'Hindi mabuksan ang settings. Subukan ulit.',
      'camera_error':
          'May error sa camera. Subukan ulit o bumalik sa home.',
      'capture_failed':
          'Hindi nakuha ang larawan. I-tap ulit ang screen para i-scan.',
      'reposition_note':
          'Subukan ulit. I-gitna ang pera, hawakan ng maigi.',
      'flash_on_tts': 'Naka-on ang flash.',
      'flash_off_tts': 'Naka-off ang flash.',
      'detection_reset': 'Na-reset ang detection.',
      'tts_turned_off_snackbar': 'Na-off ang text to speech.',
      'camera_perm_denied':
          'Na-deny ang camera permission. Pindutin ang Subukan ulit.',
      'camera_access_needed_retry':
          'Kailangan ang camera para sa scanning. Pindutin ang Subukan ulit para i-allow.',
      'camera_perm_denied_retry_tts':
          'Na-deny ang camera permission. Pindutin ang Subukan ulit kapag handa ka na.',
      'cannot_withdraw_empty':
          'Hindi pwedeng itala ang gastos. Walang laman ang balanse. Mag-ipon muna. Bumabalik sa camera.',
      'cannot_withdraw_insufficient':
          'Hindi pwedeng itala ang {amount} pesos bilang gastos. May {balance} pesos ka lang. Subukan ulit? I-scan ulit ang pera para i-adjust. Bumabalik sa camera.',
      'category_general': 'Pangkalahatan',
      'category_fallback': 'Kategorya {id}',
      'no_selection_save_general': 'Walang napili. I-save sa {label}.',
      'unable_save_transaction': 'Hindi ma-save ang transaction. Subukan ulit.',
      'tx_save_failed': 'Hindi na-save. Subukan ulit.',
      'tx_cannot_complete':
          'Hindi matapos ang {type}. Tingnan ang amount at balanse.',
      'tx_balance_not_enough': 'Hindi matapos ang {type}. Kulang ang balanse.',
      'tx_saved_success':
          'Na-save ang {amount} pesos sa Kategorya {number} {label}. Balanse: ₱{balance}.',
      'tx_withdrew_success':
          'Nagastos ang {amount} pesos sa Kategorya {number} {label}. Balanse: ₱{balance}.',
      'camera_help_category':
          'Para sa kategorya: sabihin ang 1 hanggang 5, pangalan tulad ng Food o General, listahan, o cancel.',
      'camera_help_detected':
          'Pagkatapos mag-scan: sabihin ang tapos para i-save ang kabuuan, mag-scan pa, o alisin ang huli. Pagkatapos ng tapos: save o gastos. Cancel para kanselahin. Sabihin ang undo agad kung mali ang na-save.',
      'camera_help_main':
          'Sa camera: sabihin ang scan, save o gastos, flash on o off, settings, go home, report, o help.',
      'detected_amount_semantics': 'Nakitang halaga: {amount}',
      'camera_preview_semantics': '{label}. {hint}',
      'camera_error_semantics':
          'May error sa camera. {error}. Pindutin ang Subukan ulit ang camera.',
      'retry_camera': 'Subukan ulit ang camera',
      'retry_camera_hint': 'I-double tap para subukan ulit ang camera',
      'retry_btn': 'Subukan ulit',
      'report_issue_semantics': 'Mag-report ng issue',
      'go_back_semantics': 'Bumalik',
      'sonarsight_label': 'SonarSight',
      'word_and': 'at',
      'word_or': 'o',
      'amount_total_pesos': '{total} pesos lahat.',
      'quantity_semantics': 'Dami: {detail}',
      'denom_peso_coin': '{count} {amount}-peso barya',
      'denom_peso_coins': '{count} {amount}-peso barya',
      'denom_peso_bill': '{count} {amount}-peso bill',
      'denom_peso_bills': '{count} {amount}-peso bills',
      'denom_bill_spoken': '{amount} piso',
      'denom_bills_spoken': '{count} piraso ng {amount} piso',
      'denom_coin_spoken': '{amount} piso na barya',
      'denom_coins_spoken': '{count} piraso ng {amount} piso na barya',
      'peso_spoken_1': 'isang',
      'peso_spoken_5': 'limang',
      'peso_spoken_10': 'sampung',
      'peso_spoken_20': 'dalawampung',
      'peso_spoken_50': 'limampung',
      'peso_spoken_100': 'isang daang',
      'peso_spoken_200': 'dalawang daang',
      'peso_spoken_500': 'limang daang',
      'peso_spoken_1000': 'isang libong',
      'count_spoken_1': 'isang',
      'count_spoken_2': 'dalawang',
      'count_spoken_3': 'tatlong',
      'count_spoken_4': 'apat na',
      'count_spoken_5': 'limang',
      'count_spoken_6': 'anim na',
      'count_spoken_7': 'pitong',
      'count_spoken_8': 'walong',
      'count_spoken_9': 'siyam na',
      'count_spoken_10': 'sampung',
      'camera_init_failed': 'Hindi ma-initialize ang camera.',
      // Rename categories
      'category_empty_error': 'Hindi pwedeng walang laman ang Kategorya {id}.',
      'category_labels_saved': 'Na-save ang mga kategorya.',
      'unable_update_categories': 'Hindi ma-update ang mga kategorya.',
      'unsaved_changes_prompt':
          'May hindi pa na-save. I-discard o i-save? Sabihin ang save, discard, o huwag i-save.',
      'unsaved_changes_title': 'Hindi pa Na-save',
      'unsaved_changes_body':
          'I-save bago umalis? Sabihin ang save o discard, o tap sa baba.',
      'rename_help_tts':
          'May limang kategorya. Palitan ang pangalan. Sabihin ang listahan, pang ilan yung bills, save, o back.',
      'category_now_say_save':
          'Ang Kategorya {id} ay {label} na. Sabihin ang save para i-keep.',
      'reset_confirm_prompt':
          'Sigurado ka ba? I-reset o kanselahin.',
      'reset_categories_cancelled': 'Kinansela ang pag-reset.',
      'category_labels_reset': 'Mga pangalan ng kategorya, default.',
      'unable_reset_categories': 'Hindi ma-reset ang mga kategorya.',
      'reset_confirm_suffix': 'Sigurado ka ba? I-reset o kanselahin.',
      'category_row_label': 'Kategorya {id}',
      'category_input_semantics': 'Kategorya {id}. Kasalukuyang value: {value}',
      'empty_value': 'walang laman',
      'discard_btn': 'I-discard',
      // Name entry
      'name_entry_help_tts':
          'Sabihin ang pangalan mo, tulad ng: ang pangalan ko ay Sam. '
          'Tapos Magpatuloy. O sabihin ang Laktawan.',
      'name_entry_intro_tts':
          'Pangalan mo. I-type o sabihin ang pangalan. Puwede ring Laktawan. '
          'Magpatuloy.',
      'name_set_confirm_tts':
          '{name}. Tama ba? Pindutin o sabihin ang Magpatuloy.',
      'opening_home_menu': 'Binubuksan ang home menu.',
      'moving_vision_selection': 'Pupunta sa pagpili ng vision type.',
      'default_name_applied': 'Default na "User" ang ginamit.',
      'name_field_semantics': 'Field ng pangalan. Type o gamitin ang mic.',
      'continue_hint_semantics': 'I-save ang pangalan at magpatuloy.',
      'name_entry_title': 'Pangalan mo',
      'name_entry_subtitle':
          'I-type o sabihin ang pangalan. Puwede ring Laktawan.',
      'name_entry_skip': 'Laktawan',
      'name_entry_skip_hint': 'Gamitin ang default na pangalan at magpatuloy.',
      'sonarsight_logo_semantics': 'SonarSight logo',
      // Settings voice
      'no_saved_name': 'Walang naka-save na pangalan.',
      'current_name_is': 'Ang pangalan mo ay {name}.',
      'category_is': 'Ang kategorya {id} ay {label}.',
      'no_saved_categories': 'Walang naka-save na kategorya.',
      'categories_list': 'Mga kategorya: {list}.',
      'rename_what_can_change':
          'Pwede mong palitan ang pangalan ng bawat kategorya.',
      'rename_how_many':
          'May limang kategorya na pwedeng palitan ang pangalan.',
      'category_slot_is': 'Ang {label} ay {slot}.',
      'ordinal_slot_1': 'unang kategorya',
      'ordinal_slot_2': 'pangalawang kategorya',
      'ordinal_slot_3': 'pangatlong kategorya',
      'ordinal_slot_4': 'pang-apat na kategorya',
      'ordinal_slot_5': 'panglimang kategorya',
      'rename_screen_describe':
          'Nandito ka sa palitan ng mga kategorya. Limang pangalan: {list}. May Save All at Reset sa baba.',
      'settings_screen_describe':
          'Nandito ka sa Settings. Pwede mong palitan ang pangalan, wika, auto flash, accessibility, at mga kategorya.',
      'access_screen_describe':
          'Nandito ka sa Accessibility. Pwede mong i-on o i-off ang voice at TTS, at baguhin ang bilis at volume.',
      'category_updated': 'Na-update ang kategorya {id} sa {label}.',
      'user_name_input_semantics': 'Field ng pangalan',
      'loading_settings': 'Naglo-load ang settings',
      // App shell
      'loading_app': 'Naglo-load ang SonarSight. Maghintay.',
      // Report voice
      'report_set_anonymous': 'Naka-set sa Anonymous.',
      'report_set_assistance': 'Naka-set sa Humingi ng Tulong.',
      // Report screen (feedback + counterfeit)
      'report_feedback_label': 'Ulat sa App',
      'report_counterfeit_label': 'Mag-report ng pekeng pera',
      'report_select_denom_barangay':
          'Kailangan pumili ng pera at barangay bago mag-submit.',
      'report_counterfeit_opening':
          'Report ng pekeng pera. Pumili ng pera at barangay. Sabihin ang help kung kailangan.',
      'report_chooser_opening': 'Report. Pumili ng uri ng report.',
      'report_network_failure':
          'Walang internet. Pakisuri ang connection at subukan ulit.',
      'report_feedback_opening':
          'App feedback. Pumili ng uri tapos i-describe ang problema.',
      'report_hint_chooser': 'Sabihin ang pekeng pera, o app feedback.',
      'report_hint_feedback':
          'Pumili ng uri, sabihin ang problema, tapos sabihin ang isumite.',
      'report_feedback_category_header': 'Uri ng feedback',
      'report_feedback_category_hint':
          'Pumili ng isa. Pwede ring sabihin ang bug, suggestion, usability, o general.',
      'report_cat_bug': 'Bug o Error',
      'report_cat_bug_hint': 'Crash, error, o hindi gumagana ang feature.',
      'report_cat_suggestion': 'Suggestion',
      'report_cat_suggestion_hint': 'May ideya o improvement sa app.',
      'report_cat_usability': 'Usability',
      'report_cat_usability_hint':
          'Mahirap gamitin, TalkBack, buttons, o layout.',
      'report_cat_general': 'General',
      'report_cat_general_hint': 'Iba pang feedback tungkol sa app.',
      'report_cat_selected': 'Napili: {category}.',
      'report_cat_not_selected':
          '{category}. Hindi pa napili. I-tap para piliin.',
      'report_feedback_from_screen': 'Mula sa screen: {screen}',
      'report_ask_feedback_category':
          'Anong uri? Bug, suggestion, usability, o general?',
      // Details are required by submit_user_report (3–2000 chars).
      'report_ask_feedback_details_optional': 'Ano ang problema?',
      'report_pick_category_first': 'Pumili muna ng uri ng feedback.',
      'report_feedback_auto_body':
          '{category} feedback mula sa {screen} screen.',
      'report_feedback_summary': 'Buod: {category}. {details}',
      'report_feedback_summary_no_details':
          'Buod: {category}. Walang dagdag na detalye.',
      'report_hint_pick_denom':
          'Sabihin ang pera, halimbawa isang libong piso.',
      'report_hint_pick_barangay':
          'Pumili o sabihin ang barangay kung saan nakuha. Pwede ring hindi ko alam.',
      'report_hint_ready_submit':
          'Sabihin ang ipadala kung handa ka na. '
          'Pwede ring magdagdag ng litrato, kwento, o tulong ng PDAO.',
      'report_menu_with_hint': 'Menu ng report. {hint}',
      'report_no_description_yet': 'Wala pang deskripsyon.',
      'report_you_said': 'Sinabi mo: {details}',
      'report_barangay_picker_hint':
          'Maghanap o pumili mula sa listahan. Pwede ring sabihin ang hindi ko alam.',
      'report_help_chooser':
          'Report. Dalawang pagpipilian: ulat sa app, o mag-report ng pekeng pera. Sabihin ang feedback o pekeng pera. Sabihin ang balik para umalis.',
      'report_help_counterfeit':
          'Sabihin ang pera, tapos ang barangay. '
          'Kung hindi mo alam, sabihin ang hindi ko alam. '
          'Tapos ang klaseng lugar, o laktawan. '
          'Kung gusto mo, dagdagan ng litrato, kwento, o tulong ng PDAO. '
          'Kung hindi, sabihin ang ipadala.',
      'report_help_feedback':
          'Sabihin ang uri. Tapos ang problema. Tapos ipadala. '
          'Sabihin ang ulitin para marinig ang sagot.',
      'report_already_on_counterfeit':
          'Nandito ka na sa ulat ng pekeng pera. {hint}',
      'report_heard': 'Narinig: {utterance}',
      'report_heard_with_hint': 'Narinig: {utterance}. {hint}',
      'report_heard_no_venue':
          'Narinig kita, pero walang lugar. Subukan: palengke, tindahan, mall, transport, bahay, o iba pa.',
      'report_heard_ok': 'Narinig kita.',
      'report_story_header': 'Dagdag na kuwento',
      'report_story_voice_hint':
          'I-type dito kung nakikita mo ang kahon. '
          'O gamitin ang Hold to Speak. '
          'Kung may kuwento na, sabihin ang dagdag, o palitan ang kuwento.',
      'report_story_append': 'Dagdag',
      'report_story_replace': 'Palitan',
      'report_story_clear': 'Burahin',
      'report_story_append_prompt': 'Magsalita para idagdag sa kuwento.',
      'report_story_replace_prompt': 'Magsalita para palitan ang kuwento.',
      'report_story_cleared': 'Binura ang kuwento.',
      'report_story_already_filled':
          'May kuwento na. Sabihin ang dagdag para magdagdag, '
          'o palitan ang kuwento para palitan lahat.',
      'report_story_added': 'Idinagdag sa kuwento.',
      'report_story_replaced': 'Pinalitan ang kuwento.',
      'report_story_empty': 'Wala pang kuwento.',
      'report_cat_selected_next': 'Napili: {category}. Ano ang problema?',
      'report_error_no_details': 'I-describe muna ang problema.',
      'report_leave_unsaved':
          'May report na hindi naipadala. Sabihin ang oo para umalis, '
          'o hindi para manatili.',
      'report_leave_title': 'Hindi pa naipadala',
      'report_leave_body':
          'May report na hindi pa naipadala. Umalis o manatili?',
      'report_leave_stay': 'Manatili',
      'report_leave_confirm': 'Umalis',
      'report_anonymous': 'Anonymous',
      'report_all_barangays': 'Lahat ng Barangay',
      'close': 'Isara',
      'button': 'Button',
      'report_search_barangay': 'Hanapin ang barangay',
      'report_search_barangay_hint':
          'Mag-type para paikliin ang listahan, o pindutin ang mic at sabihin '
          'ang barangay.',
      'report_barangay_result_count': '{count} barangay sa listahan.',
      'report_choose_mode_first':
          'Pumili muna ng App Feedback o Mag-report ng pekeng pera.',
      'report_describe_first': 'I-describe muna ang problema.',
      'report_feedback_details_optional_hint': 'Kailangan.',
      // Report — visible result banner (WCAG 3.3.1, 4.1.3)
      'report_result_sent_title': 'Naipadala ang report',
      'report_result_sent_body':
          'Natanggap na ng PDAO ang iyong report. Salamat.',
      'report_result_sent_body_case':
          'Natanggap na ng PDAO. Isulat o tandaan ang case number sa ibaba.',
      'report_sent_with_case':
          'Naipadala ang report. Ang case number ay {caseNumber}. Tandaan ito. Kahit anonymous, kailangan ito para makilala ng PDAO ang iyong report.',
      'report_case_number_label': 'Case number',
      'report_case_number_remember':
          'Tandaan o kopyahin. Kahit anonymous, ito ang unique na reference ng iyong report. Hindi ito magkapareho sa ibang tao.',
      'report_result_correct': 'Magpadala ng pagwawasto',
      'report_correcting':
          'Wawastohan ang report {caseNumber}. Ayusin, tapos ipadala ulit.',
      'report_place_label': 'Pangalan ng lugar',
      'report_place_hint': 'Halimbawa: tapat ng simbahan. O wala.',
      'report_when_header': 'Kailan nangyari?',
      'report_when_today': 'Ngayon',
      'report_when_yesterday': 'Kahapon',
      'report_when_this_week': 'Ngayong linggo',
      'report_when_not_sure': 'Hindi sigurado',
      'report_optional_header': 'Karagdagang detalye. Optional.',
      'report_photo_header': 'Larawan ng pera. Optional.',
      'report_photo_empty': 'Kunan ng larawan',
      'report_photo_attached': 'May nakalakip na larawan.',
      'report_photo_remove': 'Tanggalin ang larawan',
      'report_photo_cancelled': 'Walang kinuha na larawan.',
      'report_photo_failed': 'Hindi mabuksan ang camera para sa larawan.',
      'report_photo_removed': 'Tinanggal ang larawan.',
      'report_result_queued_title': 'Nai-save sa device',
      'report_result_queued_body':
          'Wala kang internet ngayon. Awtomatikong ipapadala ang report kapag '
          'bumalik ang koneksyon.',
      'report_result_failed_title': 'Hindi naipadala',
      'report_result_failed_body':
          'Hindi maipadala ang report ngayon. Pindutin ang subukan ulit.',
      'report_result_rate_limited_title': 'Subukan ulit mamaya',
      'report_result_rate_limited_body':
          'Masyadong maraming report. Hindi ito na-save. Subukan ulit mamaya.',
      'report_result_retry': 'Subukan ulit',
      'report_result_close': 'Isara',
      'report_result_sending_title': 'Ipinapadala ang report',
      'report_result_sending_body': 'Maghintay lang po.',
      // Report — visible validation errors
      'report_error_prefix': 'Kailangan ayusin:',
      'report_error_no_category': 'Pumili ng uri ng feedback.',
      'report_error_no_denom': 'Pumili ng pera na peke.',
      'report_error_no_barangay': 'Pumili ng barangay.',
      'report_error_no_phone':
          'Ilagay ang numero ng telepono para hingin ang tulong.',
      'report_ask_phone':
          'Sabihin ang numero, digit-digit. Halimbawa zero nine one seven.',
      'report_story_box_hint': 'I-type dito',
      'report_details_opened':
          'Bukas ang iba pang detalye. Saan nakuha ang pera?',
      // Report — progress
      'report_step_of': 'Hakbang {step} sa {total}',
      // Report — chooser cards
      'report_choice_feedback_sub':
          'Mag-ulat ng bug, suggestion, o problema sa paggamit ng app.',
      'report_choice_counterfeit_sub':
          'Mag-ulat ng pekeng pera sa PDAO. Pwedeng anonymous.',
      'report_sending': 'Ipinapadala...',
      'report_submit_failed':
          'Hindi maipadala ang report ngayon. Subukan ulit.',
      'report_rate_limited':
          'Masyadong maraming report. Subukan ulit mamaya.',
      'report_submit_not_configured':
          'Hindi maipadala. Walang server configuration sa app na ito. '
          'Hindi ito problema ng iyong internet.',
      'report_sent_ok': 'Naipadala na ang report.',
      'report_queued_ok':
          'Nai-save ang report sa device. Ipapadala kapag may internet.',
      'report_need_barangay_then_submit':
          'Sabihin ang barangay kung saan nakuha ang pera, o hindi ko alam, tapos sabihin ang submit.',
      'report_confirm_send_hint':
          'Kung tama, sabihin ulit ang ipadala. Kung mali, sabihin ang hindi.',
      'report_loading': 'Naglo-load ang report screen',
      'report_feedback_ready_summary': 'Buod: Ulat sa app, handa nang ipadala.',
      'report_no_denom_selected': 'walang napiling pera',
      'report_no_venue': 'walang lugar',
      'report_no_barangay': 'walang barangay',
      'report_need_assistance': 'Hingi ng Tulong',
      'report_counterfeit_summary':
          'Buod: {pieces} sa {venue}, {barangay}. Naka-set sa {mode}.',
      'report_summary_prefix': 'Buod ng Report',
      'report_confirm_send': 'Kumpirmahin ang pagpapadala',
      'report_submit_label': 'Ipadala ang Report',
      'report_submitting_short': 'Ipinapadala',
      'report_feedback_details_label': 'Detalye ng feedback',
      'report_incident_title': 'Deskripsyon ng Insidente',
      'report_incident_details_label': 'Deskripsyon',
      'report_incident_hint':
          'I-describe ang nangyari. Pwede mong i-type o gamitin ang Hold to Speak.',
      'report_banknotes': 'Mga bill',
      'report_coins': 'Barya',
      'report_where_got_it': 'Anong klaseng lugar?',
      'report_venue_hint':
          'Palengke, tindahan, mall, transport, bahay, o iba pa.',
      'report_barangay_required_semantics':
          'Barangay, kailangan. Pumili sa listahan, o sabihin ang pangalan.',
      'report_barangay_selected_semantics':
          'Barangay {name}. Pindutin para palitan.',
      'report_select_barangay': 'Pumili ng Barangay',
      'report_barangay_selected': 'Barangay: {name}',
      'report_mode_header': 'Paraan ng pag-ulat',
      'report_reporter_name': 'Pangalan ng Reporter',
      'report_contact_phone': 'Numero ng Telepono',
      'report_venue_label': '{location}',
      'report_quantity_word': 'Dami',
      'report_decrease_qty':
          'Bawasan ang {label}. Kasalukuyang dami: {quantity}',
      'report_increase_qty':
          'Dagdagan ang {label}. Kasalukuyang dami: {quantity}',
      'report_removed': 'Inalis.',
      'report_qty_pieces': '{value} Pesos, {count} piraso',
      'report_qty_spoken': '{count} {value} pesos',
      'report_piece_of': '{count} piraso ng {label}',
      'report_20_coin_label': '20 Barya',
      'report_denom_pesos_label': '{value} Pesos',
      'report_opening_fake_money': 'Binubuksan ang ulat ng pekeng pera.',
      'report_opening': 'Binubuksan ang report.',
      'report_default_reporter': 'PWD Reporter',
      'report_denom_coin_20_a11y': '20 piso na barya',
      'report_denom_pesos_a11y': '{value} piso',
      'report_close_button_semantics': 'Isara',
      // Report — short entry lines (one sentence, details on demand)
      'report_entry_chooser':
          'Pumili ng uri ng report. Ulat sa app, o mag-report ng pekeng pera.',
      'picker_choices': 'Mga pagpipilian: {list}.',
      'report_entry_counterfeit': 'Anong pera ang peke?',
      'report_entry_feedback':
          'Anong uri? Bug, suggestion, usability, o general?',
      'report_ask_denom': 'Anong pera ang peke?',
      'report_ask_when':
          'Kailan nangyari? Ngayon, kahapon, ngayong linggo, o hindi sigurado?',
      'report_ask_venue':
          'Anong klaseng lugar? Palengke, tindahan, mall, transport, bahay, iba pa, o laktawan.',
      'report_ask_place': 'May pangalan ba ang lugar? Sabihin kung meron, o wala.',
      'report_ask_photo': 'Gusto mo bang maglakip ng larawan? Oo o hindi.',
      'report_ask_want_story':
          'Gusto mo bang magdagdag ng kuwento? Oo o hindi.',
      'report_ask_story_now': 'Sige. Anong nangyari?',
      'report_ask_barangay':
          'Saang barangay mo ito nakuha? O sabihin ang hindi ko alam.',
      'report_barangay_unknown': 'Hindi alam',
      'report_ask_extras':
          'May dagdag ka pa? Sabihin ang litrato, kwento, o tulong. O sabihin ang ipadala kung tapos ka na.',
      'report_ask_extras_which':
          'Sabihin ang litrato, kwento, o tulong.',
      'report_ask_extras_more':
          'May idadagdag ka pa? Litrato, kwento, tulong, o sabihin ang ipadala.',
      'report_optional_section': 'Puwedeng laktawan',
      'report_optional_section_hint':
          'Hindi kailangan. Kuha ng litrato, kwento, o tulong ng PDAO kung gusto mo.',
      'report_venue_core_hint':
          'Pumili ng klaseng lugar. Puwede ring laktawan kung hindi mo alam.',
      'report_skip_optional': 'Laktawan',
      'report_ask_privacy':
          'Ipadala nang anonymous, o iwan ang numero para ma-contact ka ng PDAO?',
      'report_ready_send':
          'Tapos na ang kailangan. Sabihin ang ipadala. Tapos sabihin ulit ang ipadala para kumpirmahin.',
      'report_repeat_hint': 'Sabihin ang ulitin, tulong, o ipadala.',
      'report_first_question':
          'Unang tanong pa lang. Anong pera ang peke?',
      'report_went_back': 'Bumalik sa nakaraang tanong.',
      'report_explain_denom':
          'Sabihin ang halaga, tulad ng 100 o 20. Isa-isa lang.',
      'report_explain_barangay':
          'Sabihin ang barangay sa Valenzuela, o hindi ko alam.',
      'report_explain_venue':
          'Sabihin kung palengke, tindahan, mall, transport, bahay, o laktawan.',
      'report_explain_extras':
          'Hindi kailangan. Sabihin ang litrato, kwento, tulong, o hindi.',
      'report_explain_story':
          'Ikawento nang maikli. O sabihin ang laktawan.',
      'report_explain_phone':
          'Sabihin ang numero, o anonymous.',
      'report_explain_send':
          'Sabihin ang ipadala para i-send. Sabihin ulit para kumpirmahin.',
      'report_help_step': '{explain} {ask}',
      // Report — collapsed pickers
      'report_money_picker_empty': 'Pumili ng pera',
      'report_money_picker_filled': 'Pera: {summary}',
      'report_ask_denom_only': 'Anong pera ang peke?',
      'report_money_sheet_title': 'Anong pera ang peke?',
      'report_money_sheet_hint':
          'Pindutin ang plus o minus para sa dami. Screen reader: i-double tap '
          'ang isang pera para piliin ito at isara.',
      'report_denom_pick_hint':
          'I-double tap para piliin ang isang piraso at isara.',
      'report_denom_value_none': 'hindi pa napili',
      'report_denom_value': '{quantity} piraso',
      'report_money_selected_count': '{count} napili',
      'report_details_section': 'Iba pang detalye',
      'report_details_expand': 'Buksan ang iba pang detalye',
      'report_details_collapse': 'Isara ang iba pang detalye',
      'report_progress': '{done} sa {total} na kailangan ay tapos na.',
      'report_done_button': 'I-save',
      'report_venue_other_label': 'Ibang lugar',
      'report_venue_other_hint': 'Halimbawa: sa harap ng simbahan',
      'report_venue_other_prompt': 'Saan po? Sabihin ang lugar.',
      // Transaction history — short entry + collapsed filters
      'tx_entry_summary':
          '{count} transaksyon. Balanse {amount} piso. Sabihin ang basahin.',
      'tx_entry_empty': 'Kasaysayan ng Transaksyon. Wala pang transaksyon.',
      'tx_filter_period_button': 'Salain ng panahon. {value}',
      'tx_filter_category_button': 'Salain ng kategorya. {value}',
      'tx_pick_period_title': 'Pumili ng panahon',
      'tx_pick_category_title': 'Pumili ng kategorya',
      'tx_filter_applied': '{label}. {count} transaksyon.',
      'tx_read_page': 'Basahin ang pahina',
      'tx_read_page_hint': '{count} transaksyon sa pahinang ito',
      'tx_page_changed': 'Pahina {page} sa {totalPages}. {count} transaksyon.',
      'tx_reset_filters': 'I-reset ang filter',
      'tx_reset_filters_value': 'Lahat',
      'tx_reset_filters_semantics':
          'I-reset ang filter. Ipakita lahat ng transaksyon.',
      'filters_cleared': 'Na-reset ang filter. Ipinapakita ang lahat.',
      'history_unknown_category':
          'Walang kategoryang ganyan. Subukan ang pagkain o food, o sabihin ang ipakita lahat.',
      'tx_help_short':
          'Sabihin ang basahin para marinig ang transaksyon sa pahina. Pwede ring buod, susunod na pahina, nakaraang pahina, panahon, kategorya, ipakita lahat, o balik.',
      // Camera mic / access extras
      'mic_required_hold_to_speak':
          'Kailangan ang mic bago gamitin ang hold to speak. Touch controls pa rin available.',
      'mic_unavailable_touch':
          'Hindi available ang mic ngayon. Pwede mo pa ring gamitin ang touch controls.',
      'mic_needed_when_prompted':
          'Kailangan ang mic para sa voice commands. Paki-allow kapag lumabas ang prompt.',
      'mic_permanently_denied_settings':
          'Naka-block ang mic. Buksan ang settings at payagan ang microphone.',
      'mic_granted_hold_ready':
          'Na-allow na ang mic. Handa na ang hold to speak.',
      'mic_required_hold_bottom':
          'Kailangan ang mic bago gamitin ang hold to speak. Nasa baba ng screen ang button.',
      'no_camera_device':
          'Walang camera sa device na ito. Bumalik sa home.',
      'inference_not_configured':
          'Hindi handa ang detection. I-tap ulit ang screen para i-scan o bumalik sa home.',
      'no_clear_frame':
          'Walang malinaw na frame. Hawakan ng maigi, saka i-scan ulit.',
      'voice_commands_off_short': 'Naka-off ang voice commands.',
      'insufficient_balance_withdraw':
          'Kulang ang balanse. Sinusubukang itala ang ₱{amount} bilang gastos, pero may ₱{balance} ka lang. I-scan pa ng pera?',
      'categories_are_list': 'Ang mga kategorya ay: {list}.',
      'no_detected_amount_scan':
          'Walang na-detect na halaga. Sabihin muna ang scan.',
      'camera_access_blocked_title': 'Naka-block ang Camera Access',
      'camera_access_required_title': 'Kailangan ang Camera Access',
      'camera_access_required_desc':
          'Kailangan ang camera para ma-detect at basahin ang pera.',
      'audio_guidance_unavailable':
          'Hindi available ang audio guidance. Gamitin ang on-screen controls.',
      'philippine_peso': 'Philippine Peso',
    },
    'en': {
      // Shared / Chrome
      'back': 'Back',
      'back_button': 'Back',
      'nav_home': 'Home',
      'nav_back_to_top': 'Back to top',
      'nav_back_to_top_done': 'At the top.',
      'already_at_first_step': 'You are already on the first step.',
      'finish_setup_for_home':
          'Finish setup first to go to Home.',
      'month_1': 'January',
      'month_2': 'February',
      'month_3': 'March',
      'month_4': 'April',
      'month_5': 'May',
      'month_6': 'June',
      'month_7': 'July',
      'month_8': 'August',
      'month_9': 'September',
      'month_10': 'October',
      'month_11': 'November',
      'month_12': 'December',
      'month_1_short': 'Jan',
      'month_2_short': 'Feb',
      'month_3_short': 'Mar',
      'month_4_short': 'Apr',
      'month_5_short': 'May',
      'month_6_short': 'Jun',
      'month_7_short': 'Jul',
      'month_8_short': 'Aug',
      'month_9_short': 'Sep',
      'month_10_short': 'Oct',
      'month_11_short': 'Nov',
      'month_12_short': 'Dec',
      'picker_when_title': 'Date and time',
      'picker_month': 'Month',
      'picker_day': 'Day',
      'picker_year': 'Year',
      'picker_hour': 'Hour',
      'picker_minute': 'Minute',
      'picker_decrease': 'Decrease',
      'picker_increase': 'Increase',
      'picker_save': 'Save date and time',
      'picker_am': 'AM',
      'picker_pm': 'PM',
      'picker_choose_month': 'Choose month',
      'continue': 'Continue',
      'tap_to_speak': 'Tap to Speak',
      'save': 'Save',
      'cancel': 'Cancel',
      // Home / Start Menu
      'welcome': 'Welcome, {name}!',
      'home_language_label': 'Language',
      'lang_fil_short': 'FIL',
      'lang_en_short': 'EN',
      'recognize_currency': 'Recognize Currency',
      'camera_label': 'Camera',
      'savings': 'Wallet',
      'settings': 'Settings',
      // Camera & Detection
      'camera_ready': 'Camera ready.',
      'scanning': 'Scanning...',
      'detected': 'DETECTED AMOUNT',
      'save_or_withdraw': 'Save or record expense?',
      'no_denomination_detected':
          'No money detected. Tap the screen to scan again.',
      'no_bills_detected':
          'No money detected. Tap the screen to scan again.',
      'withdraw_btn': 'Expense',
      'save_btn': 'Save',
      'withdraw_category_label': 'Expense Category',
      'save_category_label': 'Save Category',
      'category_prompt':
          'Which category to save or record as expense? Available categories are...',
      'saving_amount': 'Saving {amount} pesos.',
      'withdrawing_amount': 'Recording {amount} pesos as expense.',
      'cancel_selected_camera': 'Cancel selected. Returning to camera.',
      'no_internet_scanning':
          'No internet. Connect then tap the screen to scan again.',
      'phone_moving_warning':
          'Photo is blurry from movement. Hold firmly, then scan again.',
      'too_close_focus_warning':
          'Too close to focus. Move a little farther, then scan again.',
      'hold_phone_flat_tip':
          'Hold the phone flat above the money for better accuracy.',
      'camera_tap_to_capture': 'Tap the screen to capture.',
      'camera_opening_short': 'Camera. Tap to scan.',
      'too_dark_warning':
          'Too dark. Move to a brighter area or turn on flash then scan again.',
      'too_dark_turn_on_flash':
          'Too dark. Turn on flash at the top, or say flash on. You can also move to a brighter area.',
      'too_dark_enabling_flash': 'Too dark. Turning flash on.',
      'scan_guide_no_money':
          'No money found. Center it and hold firmly.',
      'scan_guide_retry':
          'Could not read it. Center the money and hold firmly.',
      'scan_guide_too_far':
          'Could not read it. Center the money and hold firmly.',
      'scan_guide_move_left':
          'The money is on the left. Move the phone left to center it, then scan again.',
      'scan_guide_move_right':
          'The money is on the right. Move the phone right to center it, then scan again.',
      'scan_guide_move_up':
          'The money is toward the top. Move the phone up a little to center it, then scan again.',
      'scan_guide_move_down':
          'The money is toward the bottom. Move the phone down a little to center it, then scan again.',
      'internet_restored_resume':
          'Internet connection restored. Live detection resumed.',
      'no_internet_paused': 'No internet connection. Live detection is paused.',
      'unstable_connection_warning':
          'Warning: internet connection is unstable.',
      'money_detected_scan':
          'Money detected. Tap the screen to scan.',
      'bills_in_view_one': '1 bill in view. Tap to scan.',
      'bills_in_view_many': '{count} bills in view. Tap to scan.',
      'point_camera_banknote':
          'Detection is unclear. Reposition the money, then scan again.',
      'camera_not_ready': 'Camera is not ready yet. Please wait and try again.',
      'capture_canceled': 'Capture canceled.',
      'already_in_camera': 'Already in camera.',
      'camera_loading_wait': 'Camera loading, please wait.',
      'camera_covered':
          'The camera is covered. Uncover the lens, then scan again.',
      'double_tap_to_scan':
          'Double tap to scan. Hold the phone flat, about two hands above the money. Center the bill.',
      'scan_money_label': 'Scan money',
      'scan_money_hint': 'Double-tap to scan.',
      'scan_tap_onscreen': 'Tap the screen to scan',
      'mic_permission_blocked':
          'Microphone permission is blocked. Open app settings and allow microphone.',
      'camera_access_blocked':
          'Camera access is blocked. Open Settings and allow Camera.',
      // Settings
      'settings_app_language': 'App Language',
      'settings_language_subtitle': 'Select UI and voice language',
      'settings_rename_categories': 'Rename Categories',
      'settings_accessibility': 'Accessibility Settings',
      'settings_auto_flash': 'Auto Flash',
      'settings_remote_ai': 'Cloud-Enhanced AI Insights',
      'settings_clear_history': 'Clear Transaction History',
      'settings_report_problem': 'Report a Problem',
      'settings_report_problem_sub':
          'Send app feedback or report counterfeit money.',
      'settings_name_label': 'Name',
      'settings_name_hint': 'Type or say the name',
      'settings_save_name': 'Save name',
      'settings_section_account': 'Account',
      'settings_section_tools': 'Tools',
      'settings_section_language': 'Language',
      'settings_section_danger': 'Dangerous action',
      'access_section_voice': 'Voice',
      'access_section_speech': 'Speech',
      'access_section_display': 'Display',
      'access_section_camera': 'Camera',
      'dark_mode_label': 'Dark mode',
      'dark_mode_hint':
          'Darker background and brighter text for low vision.',
      'dark_mode_on': 'Dark mode on.',
      'dark_mode_off': 'Dark mode off.',
      'dim_light_uncertain':
          'Lighting is dim. Turn on the flash or move to a brighter spot, then scan again.',
      'dim_light_advice':
          'Lighting is a bit dim. You can turn on the flash if you want.',
      'double_tap_hold_label': 'Double tap and hold',
      'double_tap_hold_hint': 'Hold the bottom of the screen to speak.',
      'rename_intro':
          'Five categories. Category 5 is the default. Edit a name, then save.',
      'rename_default_badge': 'Default',
      'rename_save_all': 'Save all',
      // Shared Voice UX & System Audio
      'listening': 'Listening now.',
      'listening_idle_prompt':
          'I have not heard you yet. Please speak now.',
      'command_not_recognized':
          'I did not catch that. Please say it again, or say help for possible commands.',
      'command_try_hello':
          'Say help to hear possible commands you can use.',
      'already_on_screen': 'You are already on {screen}.',
      'locale_fallback_english':
          'Using the English recognizer. Clearer with internet.',
      'no_speech_detected': 'I didn\'t hear you, please try again.',
      'unclear_speech':
          'I did not catch that clearly, please repeat your question.',
      'opening_screen': 'Opening {screen}.',
      // Savings & Summary
      'savings_title': 'Wallet',
      'current_balance': 'Current Balance',
      'open_summary': 'Open Summary',
      'read_balance': 'Read Balance',
      'open_list': 'Open List',
      'total_savings': 'Total Balance',
      'most_spent_category': 'Most Spent Category',
      'monthly_activity': 'Monthly Activity',
      'opening_transactions': 'Opening transactions tab.',
      'no_transactions_yet': 'No transactions yet.',
      'no_tx_balance': 'No transaction yet. Your balance is {balance} pesos.',
      'empty_transactions': 'No recorded transactions.',
      'total_saved_withdrawn':
          '{saved} pesos saved, {withdrawn} pesos spent.',
      'last_transaction': 'Your last transaction was {transaction}.',
      'highest_expense':
          'Your highest expense is from {category} at {percent} percent.',
      'no_expenses_yet': 'No recorded expenses yet.',
      'no_transactions_period': 'No transactions for this period.',
      'pagination_info': 'Page {page} of {totalPages}.',
      'end_of_transactions': 'End of transactions.',
      'more_on_next_page': 'More on next page.',
      'category_not_identified': 'Could not identify the category.',
      'unknown_category_number':
          'There is no category {number}. Choose 1 to 5.',
      'unknown_category_name':
          'There is no category named {name}. Say 1 to 5, or list categories.',
      'onboarding_continue_without_mic':
          'Microphone was not allowed. You can still continue. Voice commands will not work until it is allowed.',
      'onboarding_continue_without_camera':
          'Camera was not allowed. You can still continue. Scanning will not work until it is allowed.',
      'no_category_transactions':
          'You have no recorded transactions in {category} yet.',
      'exiting_app': 'Exiting app.',
      'confirm_exit_app':
          'I heard: {heard}. Say yes to close the app, or no to cancel.',
      'action_cancelled': 'Cancelled.',
      'say_yes_no_confirm': 'Say yes to confirm, or no to cancel.',
      'confirm_voice_off':
          'This will turn off voice commands. Say yes to confirm, or no to cancel.',
      'confirm_tts_off':
          'This will turn off text to speech. Say yes to confirm, or no to cancel.',
      'report_dictation_continue_hint':
          'Added to your details. Keep speaking, or say submit report when done.',
      'report_feedback_confirm':
          'I heard your feedback: {details}. Say confirm to send, or cancel.',
      'going_back_to': 'Going back to {parent}.',
      'dest_home': 'Home',
      'dest_settings': 'Settings',
      'dest_savings': 'Wallet',
      'dest_wallet_check': 'Wallet Check',
      'dest_name': 'your name',
      'dest_vision': 'Vision type',
      'dest_previous': 'the previous screen',
      'dest_camera': 'Camera',
      'dest_history': 'History',
      'dest_report': 'Report',
      'dest_accessibility': 'Accessibility',
      'dest_rename': 'Rename categories',
      'name_saved_continue': 'Saved the name {name}.',
      'vision_saved_continue': 'Saved: {type}.',
      'picker_opened': 'Opening: {title}.',
      'going_back_home': 'Going back to home.',
      'going_back_settings': 'Going back to settings.',
      'showing_category_transactions': 'Showing {category} transactions.',
      'total_saved_amount': 'Total saved: {amount} pesos.',
      'total_withdrawn_amount': 'Total spent: {amount} pesos.',
      'current_balance_amount': 'Your current balance is {amount} pesos.',
      'expense_breakdown_today': 'Expense Breakdown Today',
      'period_label': 'Period',
      'previous_page': 'Previous page',
      'next_page': 'Next page',
      'state_selected': 'Selected',
      'state_not_selected': 'Not selected',
      'btn_tap_to_go_back': 'Tap to go back.',
      'filter_all_time': 'All Time',
      'filter_today': 'Today',
      'filter_yesterday': 'Yesterday',
      'filter_this_week': 'This Week',
      'filter_last_week': 'Last Week',
      'filter_this_month': 'This Month',
      'filter_last_month': 'Last Month',
      'filter_this_year': 'This Year',
      'filter_last_year': 'Last Year',
      'tab_summary': 'Summary',
      'tab_transactions': 'Transactions',
      'last_label': 'Last transaction: {transaction}',
      'no_expenses_today': 'No expenses recorded today.',
      'money_in': '{amount} pesos In',
      'money_out': '{amount} pesos Out',
      'no_transactions_filters': 'No transactions match the current filters.',
      'internet_required_recognition':
          'Internet is required for Currency Recognition.',
      'no_internet_recognition':
          'No internet. Connect to use Currency Recognition.',
      'report_available_categories': 'Available categories are: ',
      'confidence_high': "I'm quite confident this is {amount}.",
      'confidence_low': 'I think this might be {amount}. Please verify.',
      'screen_only': '{screen}',
      'state_on': 'On',
      'state_off': 'Off',
      'toggle_label': 'Toggle',
      'showing_x_of_y': 'Showing {count} of {total} transactions.',
      'x_of_y_transactions': '{count} of {total} transactions',
      'showing_items': 'Showing {start} to {end}',
      'tx_withdraw_spoken': 'Spent {amount} for {category}',
      'tx_deposit_spoken': 'Saved {amount} from {category}',
      'pagination_count': '{count} of {total} transactions',
      'listening_tap_to_stop': 'Listening... tap to stop',
      'tap_to_speak_disabled': 'Tap to speak. Not listening.',
      'tap_to_speak_hint': 'Tap to speak',
      'talkback_mic_ready': 'Tap to speak',
      'talkback_mic_listening': 'Listening',
      'talkback_mic_stop_hint': 'Double tap to close.',
      'flash_turn_on_a11y': 'Turn on flash',
      'flash_turn_off_a11y': 'Turn off flash',
      'talk_off': 'Talk off',
      'talk_off_hint':
          'Double tap and hold to talk is off. Enable it in accessibility settings.',
      'clearing_status': 'Clearing...',
      'no_btn': 'No',
      'yes_btn': 'Yes',
      'clearing_history_tts': 'Clearing transaction history.',
      'settings_categories_sub':
          'Edit category names. Category 5 is the default.',
      'settings_voice_sub': 'Voice, TTS, and hold-to-talk.',
      'settings_flash_sub':
          'Keeps the flash on while scanning when enabled. It will not turn on if you switch it off.',
      'settings_remote_ai_sub':
          'Uses secure cloud (Groq) for smarter wallet insights. When offline, '
          'a local SQLite summary is used automatically.',
      'savings_progress_sub':
          'View your monthly progress and balance insights.',
      'savings_balance_sub':
          'Hear and view your current total savings balance.',
      'savings_review_sub': 'Review saved and spent amounts by category.',
      'ai_insight_btn': 'Wallet Check',
      'ai_insight_sub': 'Hear an AI summary of your finances.',
      'tx_history': 'Transaction History',
      'tx_history_sub': 'Review all saved and spent amounts.',
      'going_back_previous': 'Going to previous screen.',
      // Accessibility & Settings Sub-screens
      'voice_commands_label': 'Voice Commands',
      'text_to_speech_label': 'Text to Speech',
      'speech_rate': 'Speech Speed',
      'speech_volume': 'Speech Volume',
      'rename_categories_title': 'Rename Categories',
      'enter_category_name': 'Enter category name',
      'reset_changes': 'Reset',
      'voice_commands_on': 'Voice commands on.',
      'voice_commands_off_tts': 'Voice commands off.',
      'tts_on': 'Text to speech on.',
      'tts_off': 'Text to speech off.',
      'double_tap_on': 'Double tap and hold to speak on.',
      'double_tap_off': 'Double tap and hold to speak off.',
      'auto_flash_on': 'Auto flash on.',
      'auto_flash_off': 'Auto flash off.',
      'auto_scan_label': 'Auto scan',
      'auto_scan_hint':
          'When on and your hands are still, scan automatically if money is in view. You can still tap to scan.',
      'auto_scan_on': 'Auto scan on.',
      'auto_scan_off': 'Auto scan off.',
      'scan_auto_onscreen': 'Hold still. It will scan on its own.',
      'remote_ai_on': 'Cloud AI insights on.',
      'remote_ai_off':
          'Cloud AI offline mode: local SQLite summary will be used.',
      'volume_increased': 'Volume increased.',
      'volume_decreased': 'Volume decreased.',
      'btn_tap_to_open': 'Tap to open.',
      'slider_adjust': 'Slide left or right to adjust.',
      'empty_name_error': 'Name cannot be empty.',
      'name_updated': 'Your name is now {newName}.',
      'name_update_failed': 'Unable to update name.',
      'mic_start_failed': 'Could not start microphone. Try again.',
      'settings_help_tts':
          'You can say: change my name, save, Tagalog or English, open accessibility, rename categories, report a problem, turn auto flash, voice, or TTS on or off, adjust speech speed or volume, clear history, back, or help.',
      'lang_tagalog': 'Tagalog / Taglish',
      'lang_english': 'English',
      'access_help_tts':
          'You can say: turn voice commands, text to speech, or auto flash on or off. Set speech speed up to 100 percent. Reset speed and volume. Increase or decrease volume, or set volume up to 100. Say back to return to settings.',
      'accessibility_opening_tts': 'Accessibility. Say help for commands.',
      'rename_categories_opening_tts':
          'Rename categories. There are five names. Say list or help.',
      'speech_rate_set': 'Speech speed set to {rate} percent.',
      'speech_volume_set': 'Speech volume set to {rate} percent.',
      'speech_rate_sample': 'This is the new speed. One, two, three.',
      'speech_reset_ok':
          'Speech speed and speech volume set to default.',
      'access_reset_speech': 'Reset speed and volume',
      'app_listens_hint': 'Press and hold to open the microphone.',
      'hold_to_speak_follows_voice':
          'Hold to Speak is at the bottom. Turn it on or off with Voice Commands.',
      'turn_announcements_hint':
          'App announcements. Not used when a screen reader is on.',
      'tts_off_because_screen_reader':
          'A screen reader is on, so app voice is off. Turn TalkBack off if you want the app TTS again.',
      'quick_nav_label': 'Easy navigation',
      'quick_nav_hint':
          'Show Back, Home, and Go to top at the bottom of every screen.',
      'quick_nav_on': 'Easy navigation on.',
      'quick_nav_off': 'Easy navigation off.',
      'tap_to_toggle': 'Tap to toggle.',
      'slider_current_value': 'Set to {value}',
      'open_camera': 'Recognize currency.',
      'open_wallet': 'Wallet.',
      'open_wallet_check': 'Wallet check.',
      'open_settings': 'Settings.',
      'open_report': 'Report.',
      'open_history': 'Transaction history.',
      'open_rename': 'Rename categories.',
      'open_period': 'Period.',
      'open_category_filter': 'Category.',
      'open_select_money': 'Select money.',
      'open_barangay': 'Barangay.',
      'period_set_to': 'Period set to {label}.',
      'category_set_to': 'Category set to {label}.',
      'no_barangay_selected': 'No barangay selected.',
      'no_money_selected': 'No money selected.',
      'filter_unchanged': 'No change.',
      'sheet_closed': 'Closed.',
      'scan_another_cue': 'Scan another.',
      'tx_undo_confirm_speech':
          'Are you sure? Undo or cancel.',
      'percent_label': 'percent',
      'clear_history_prompt':
          'Clear transaction history. Are you sure? Say yes to confirm or no to cancel.',
      'clear_history_cancel': 'Clear history cancelled.',
      'clear_history_success': 'Transaction history cleared.',
      'clear_history_btn': 'Clear Transaction History',
      'clear_history_warning':
          'This will permanently remove all saved transactions.',
      'yes_clear': 'Yes, Clear',
      'say_yes_no_clear': 'Say yes to remove history or cancel.',
      // Report a Problem
      'report_title': 'Report a Problem',
      'problem_category': 'Problem Category',
      'describe_problem': 'Describe the problem',
      'submit_report': 'Submit Report',
      'report_step': 'Step {step} of {total}.',
      'report_submitting': 'Submitting report. Please wait.',
      'report_success': 'Report submitted successfully. Thank you.',
      // Onboarding Screens
      'welcome_sonarsight': 'Welcome to SonarSight!',
      'tell_us_vision': 'Vision type',
      'totally_blind': 'Totally Blind',
      'partially_blind': 'Low Vision',
      'enter_your_name': 'What is your name?',
      'grant_access': 'Grant Access',
      'vision_description':
          'Choose your vision type. This does not change how the app works. '
          'It is for data collection only.',
      'blind_desc': 'I rely on audio and touch.',
      'low_vision_desc': 'I have some vision, but audio helps.',
      'prefer_not_say': 'Prefer not to say',
      'prefer_not_say_desc': 'I will not share this information now.',
      'vision_type_intro_tts':
          'Vision type. Choose your vision type. This does not change how the '
          'app works. It is for data collection only. '
          'Totally Blind. I rely on audio and touch. '
          'Low Vision. I have some vision, but audio helps. '
          'Prefer not to say. I will not share this information now. '
          'Continue.',
      'vision_type_help_tts':
          'Say Totally Blind, Low Vision, or Prefer not to say, '
          'then Continue. Say Back to go back.',
      'vision_option_semantics': '{label}. {desc}. {state}.',
      'vision_option_selected': 'Selected',
      'vision_option_unselected': 'Not selected',
      'vision_select_then_continue': 'Choose an option, then tap Continue.',
      // Shared Alerts / Mic Permission
      'mic_required_title': 'Microphone Permission Required',
      'mic_required_msg': 'Microphone is needed for voice commands.',
      'open_settings_btn': 'Open Settings',
      'not_now_btn': 'Not Now',
      // Savings / Transactions voice phrases (P0/P1)
      'ai_connect_failed':
          'Sorry, cannot connect to the AI assistant right now. Please check your internet.',
      'category_balance_amount': 'Balance for {category} is {amount} pesos.',
      'category_balance_hint':
          'Try saying balance for Food or balance for Transportation.',
      'nlu_not_supported_yet':
          'I understood you, but that answer is not available yet.',
      'savings_help_tts':
          'Available commands. Say how much or balance to hear your total. Say income for money in and spending. Say set goal and an amount only if no goal is active. If one is active, say dismiss goal first. Say add money to deposit. Say record expense to log spending. Say food, transpo, or medicine for a category. Say yesterday for recent transactions. Say wallet check, AI, or chatbot to open Wallet Check. Say settings, go home, or back.',
      'wallet_ask_category':
          'Which category? Say {labels}.',
      'wallet_unknown_category':
          'There is no category like that. Try food or pagkain.',
      'wallet_ask_canceled': 'Canceled. Nothing was added.',
      'transactions_help_tts':
          'Available commands. Say balance, or last transaction. Say expense breakdown, or most spent. Say summary to hear totals. Say today, yesterday, or this week. Say last month, or this year. Say next page, or previous page, or susunod na pahina. Say a category like food or pagkain. You can combine them, like today food transactions. Say show all to reset filters. Say settings, go home, or back.',
      'summary_intro': 'Summary.',
      'total_savings_is': 'Total savings is {amount} pesos.',
      'transaction_history_for': 'Transaction history for {period}.',
      'n_transactions': '{count} transactions.',
      'showing_period_transactions': 'Showing {period} transactions.',
      'period_all_time': 'all time',
      'period_today': 'today',
      'period_yesterday': 'yesterday',
      'period_this_week': 'this week',
      'period_last_week': 'last week',
      'period_this_month': 'this month',
      'period_last_month': 'last month',
      'period_this_year': 'this year',
      'period_last_year': 'last year',
      'expense_breakdown_prefix': 'Expense breakdown: {breakdown}.',
      'spending_breakdown_prefix': 'Spending breakdown: {breakdown}.',
      'category_percent': '{category} {percent} percent',
      'already_on_last_page': 'You are already on the last page.',
      'already_on_first_page': 'You are already on the first page.',
      'no_transactions_to_read': 'No transactions to read yet.',
      'no_more_transactions': 'No more transactions to read.',
      'recent_transactions_prefix': 'Recent transactions: {message}.',
      'hear_more_prompt': 'Would you like to hear more?',
      'okay_ack': 'Okay.',
      'reading_latest_10': 'Reading the latest 10 transactions.',
      'reading_all_transactions': 'Reading all transactions.',
      'latest_expense': 'Latest expense: {transaction}.',
      'last_expense': 'Last expense: {transaction}.',
      'no_spending_data': 'No spending data yet.',
      'no_transaction_totals': 'No transaction totals yet.',
      'category_totals_prefix': 'Category totals: {message}.',
      'date_at_time': '{date} at {time} - {spoken}',
      'spoken_on_date': '{spoken} on {date}',
      'filter_period_semantics': '{label}. {index} of {count}',
      'item_position': '{label}. {index} of {count}.',
      'time_period_filter_hint': '{label}. {state}.',
      'report_screen_name': 'Report',
      'report_hub_label': 'Report',
      'savings_announce': '{title}. {balance}',
      'savings_balance_semantics': 'Total balance: {amount}.',
      'wallet_income': 'Income',
      'wallet_expense': 'Expenses',
      'wallet_income_semantics': 'Total income: {amount}.',
      'wallet_expense_semantics': 'Total expenses: {amount}.',
      'wallet_coin_tag': 'coin',
      'wallet_goal_title': 'Savings Goal',
      'wallet_goal_default_title': 'Savings',
      'wallet_goal_none': 'No goal yet',
      'wallet_goal_none_hint':
          'Enter a target. Progress counts what you save from now, not money you already have.',
      'wallet_goal_of': '{current} of {goal}',
      'wallet_goal_left': '{amount} to go',
      'wallet_goal_reached': 'Goal reached.',
      'wallet_goal_semantics': 'Goal. {detail}.',
      'wallet_goal_open': 'Savings goal.',
      'wallet_goal_help_tts':
          'If no goal is active, say set goal and an amount. Choose one time, daily, weekly, or monthly. While a goal is active, it cannot be changed. Say dismiss goal to remove it, then set a new one. Say back to return.',
      'wallet_goal_amount_label': 'Target amount',
      'wallet_goal_amount_hint': 'Example, 5000',
      'wallet_goal_name_label': 'Goal name',
      'wallet_goal_name_hint': 'Example, Phone',
      'wallet_goal_save': 'Save Goal',
      'wallet_goal_add': 'Set Goal',
      'wallet_goal_add_a11y': 'Set a savings goal',
      'wallet_goal_contribute': 'Add to Goal',
      'wallet_goal_contribute_a11y': 'Add money toward this goal',
      'wallet_goal_delete': 'Dismiss Goal',
      'wallet_goal_clear': 'Dismiss Goal',
      'wallet_goal_dismiss_confirm_title': 'Dismiss this goal?',
      'wallet_goal_dismiss_confirm_body':
          'The current goal will be removed. After that you can set a new one.',
      'wallet_goal_dismiss_yes': 'Dismiss',
      'wallet_goal_locked':
          'A goal is already active. Dismiss it first before setting a new one.',
      'wallet_goal_saved': 'Goal {title} set to {amount} pesos.',
      'wallet_goal_cleared': 'Goal dismissed. You can set a new one now.',
      'wallet_goal_invalid': 'Say or type an amount, for example 5000.',
      'wallet_goal_progress_speech':
          '{title}. {current} of {goal} pesos. {percent} percent.',
      'wallet_goal_none_speech':
          'No savings goal yet. Say set goal and an amount.',
      'wallet_goal_reached_speech':
          'You reached {title}. Target {goal} pesos. Balance {current} pesos.',
      'wallet_goal_count': '{count} goals',
      'wallet_goal_active_summary':
          'Goal: {title}, {percent} percent.',
      'wallet_goal_list_speech': '{list}',
      'wallet_goal_milestone':
          'Nice. {title} is now at {percent} percent.',
      'wallet_goal_complete_cheer':
          'Congratulations. You reached the goal {title}.',
      'wallet_goal_added_speech':
          'Added {amount} pesos to {title}. Now {current} of {goal}.',
      'wallet_goal_insufficient':
          'Not enough balance. Need {amount}, you only have {balance}.',
      'wallet_goal_quick_add': 'Quick add',
      'wallet_goal_done_badge': 'Done',
      'wallet_goal_percent_label': '{percent} percent',
      'wallet_goal_scope_label': 'Track against',
      'wallet_goal_scope_wallet': 'Total balance',
      'wallet_goal_auto_track_hint':
          'Tracks what you save from when the goal was set.',
      'wallet_goal_ready_for_next':
          '{title} is done. Set a new goal whenever you want.',
      'wallet_goal_set_next_prompt':
          'Open Savings Goal to repeat it or set a new one.',
      'wallet_goal_reached_badge': 'Goal reached',
      'wallet_goal_reached_tap':
          'You reached your goal. Tap to repeat it or set a new one.',
      'wallet_goal_after_choice_title': 'Goal reached',
      'wallet_goal_after_choice_body':
          'Repeat the same goal, or set a new one?',
      'wallet_goal_repeat_yes': 'Repeat',
      'wallet_goal_new_yes': 'New goal',
      'wallet_goal_repeated':
          'Goal {title} restarted at {amount} pesos.',
      'wallet_goal_mode_label': 'How often',
      'wallet_goal_mode_once': 'One time',
      'wallet_goal_mode_repeat': 'Repeating',
      'wallet_goal_period_label': 'How often',
      'wallet_goal_period_daily': 'Daily',
      'wallet_goal_period_weekly': 'Weekly',
      'wallet_goal_period_monthly': 'Monthly',
      'wallet_goal_create_title': 'Set a goal',
      'wallet_goal_saved_this_cycle': 'Saved this cycle',
      'wallet_goal_complete_restarted':
          '{title} reached! A new cycle has started.',
      'wallet_tracking_speech':
          'Income: {income} pesos. Expenses: {expense} pesos. Balance: {balance} pesos.',
      'wallet_income_speech': 'Total income: {amount} pesos.',
      'wallet_expense_speech': 'Total expenses: {amount} pesos.',
      'ask_ai_label': 'Wallet Check',
      'ask_ai_working': 'Looking at your wallet. Please wait.',
      'wallet_checking': 'Looking at your wallet.',
      'ask_wallet_field_label': 'Wallet question',
      'ask_wallet_hint': 'How much did I spend?',
      'ask_ai_semantics': 'Wallet Check',
      'ask_ai_open_hint': 'Activate to open Wallet Check.',
      'ask_ai_close': 'Close wallet check',
      'ask_ai_submit': 'Get answer',
      'ask_ai_hint': 'Type a question first, then activate to hear the answer.',
      'ask_ai_try': 'Or pick a question',
      'ask_ai_welcome_named': 'Hi, {name}.',
      'ask_ai_welcome_anon': 'Hi.',
      'ask_ai_welcome_body':
          'Ask me about your balance, spending, or wallet history.',
      'ask_ai_you': 'You',
      'ask_ai_assistant': 'SonarSight',
      'ask_ai_typing': 'Looking at your wallet…',
      'ask_ai_send': 'Send',
      'ask_ai_composer_hint': 'Type a question',
      'ask_ai_action_open': 'Open',
      'ask_ai_nav_confirm':
          'Would you like me to open {screen}? Say yes or no.',
      'ask_ai_nav_cancelled': 'Okay, staying on Wallet Check.',
      'ask_ai_howto_language_tap':
          'To change language: Home, tap Settings, tap Language, choose FIL or EN.',
      'ask_ai_howto_language_voice':
          'To change language: say settings, then say Filipino or English.',
      'ask_ai_howto_accessibility_tap':
          'From the Home screen, tap Settings, then tap Accessibility.',
      'ask_ai_howto_accessibility_voice':
          'Say settings, then say accessibility.',
      'ask_ai_purpose_accessibility':
          'Accessibility settings customize voice and text-to-speech features. You can find them under Settings on the Home screen.',
      'ask_ai_howto_camera_tap':
          'From the Home screen, open the camera and point your device at the bill or coin.',
      'ask_ai_howto_camera_voice':
          'Say scan or camera, then point your device at the bill or coin.',
      'ask_ai_howto_history_tap':
          'For history: open Wallet, tap History.',
      'ask_ai_howto_history_voice':
          'For history: say history.',
      'ask_ai_howto_categories_tap':
          'To rename categories: Home, tap Settings, tap Rename Categories.',
      'ask_ai_howto_categories_voice':
          'To rename categories: say rename categories or settings.',
      'ask_ai_no_login':
          'SonarSight has no login, password, or QR code. You can use Camera and Wallet directly.',
      'ask_ai_suggest_next': 'Try also',
      'ask_ai_earn_tips':
          'Look for honest work, and track your money in this wallet.',
      'ask_ai_cant_give_money':
          'I can’t give you money. Scan bills or add money in Wallet.',
      'ask_ai_action_settings': 'Settings',
      'ask_ai_action_accessibility': 'Accessibility',
      'ask_ai_action_camera': 'Camera',
      'ask_ai_action_history': 'History',
      'ask_ai_action_categories': 'Rename Categories',
      'ask_ai_action_subtitle': 'Tap to open',
      'ask_ai_short_unclear':
          'I need a fuller question. Ask about your balance, spending, or categories — for example: How much do I have?',
      'ask_ai_offtopic':
          'I can only help with your app transactions and settings. Please ask a wallet-related question.',
      'ask_ai_hello': 'Hello! How can I help you with your wallet today?',
      'ask_ai_your_name': 'Your registered name is {name}.',
      'ask_ai_no_name':
          'There is no custom name saved yet. You can set it when you first use the app.',
      'ask_ai_no_burn_rate':
          'Without any recorded expenses, I cannot estimate how long your balance will last. Start adding expenses to track your spending rate.',
      'ask_ai_burn_rate':
          'Based on your usual spending, your ₱{balance} balance may last about {days} days.',
      'ask_ai_last_entry':
          'Your last entry was {amount} pesos {kind} {category} on {when}.',
      'ask_ai_last_none': 'You have no recorded transactions yet.',
      'ask_ai_kind_added': 'added to',
      'ask_ai_kind_spent': 'spent on',
      'ask_ai_categories_count': 'There are {count} categories: {list}.',
      'ask_ai_settings_overview_tap':
          'In Settings you can change Language, Rename Categories, and Accessibility for voice and TTS.',
      'ask_ai_settings_overview_voice':
          'In Settings: say language, rename categories, or accessibility for voice and TTS.',
      'ask_ai_howto_settings_tap': 'From the Home screen, tap Settings.',
      'ask_ai_howto_settings_voice': 'Say settings.',
      'ask_ai_open_below': 'You can open {screen} below.',
      'ask_ai_howto_flash_tap':
          'On Camera, tap the flash button at the top to turn it on or off. Auto flash is also in Settings.',
      'ask_ai_howto_flash_voice':
          'On Camera, say flash on or flash off. Auto flash is also in Settings.',
      'ask_ai_action_manual': 'Add money',
      'ask_ai_chip_balance': 'How much do I have?',
      'ask_ai_chip_yesterday': 'Spent yesterday',
      'ask_ai_chip_biggest': 'Biggest expense',
      'ask_ai_chip_recent': 'Recent transactions',
      'history_button_semantics': 'Transaction History',
      'history_button_hint': 'Activate to open your transactions.',
      'manual_add_money': 'Add money',
      'manual_record_expense': 'Record expense',
      'manual_add_money_semantics': 'Add money manually',
      'manual_record_expense_semantics': 'Record an expense manually',
      'manual_add_money_hint': 'Activate to enter an amount and category.',
      'manual_record_expense_hint':
          'Activate to log an expense with amount and category.',
      'manual_entry_amount_label': 'Amount (pesos)',
      'manual_entry_when_label': 'When',
      'manual_entry_use_now': 'Now',
      'manual_entry_pick_time': 'Pick date and time',
      'manual_entry_confirm': 'Save transaction',
      'manual_entry_invalid_amount': 'Enter a valid amount greater than zero.',
      'manual_entry_opened_add': 'How much are you adding?',
      'manual_entry_opened_expense': 'How much is the expense?',
      'manual_entry_canceled': 'Manual transaction canceled.',
      'manual_record_button': 'Add',
      'manual_record_semantics': 'Add a transaction',
      'manual_record_hint': 'Activate to add money or record an expense.',
      'manual_entry_title': 'New transaction',
      'manual_entry_income': 'Income',
      'manual_entry_expense': 'Expense',
      'manual_entry_income_semantics': 'Choose: Income',
      'manual_entry_expense_semantics': 'Choose: Expense',
      'manual_entry_backspace': 'Delete last digit',
      'manual_entry_decimal': 'Decimal point',
      'manual_entry_category_value': 'Category: {label}',
      'manual_entry_pick_category': 'Choose a category',
      'manual_entry_date_semantics': 'Date: {when}',
      'manual_entry_opened': 'How much? Say income or expense.',
      'manual_entry_help_tts':
          'Say income or expense, the amount, and the category. '
          'You can say them together. Then say save.',
      'manual_entry_type_set': 'Selected: {type}.',
      'manual_entry_amount_set': '{amount} pesos. Category {label}.',
      'manual_entry_category_set': 'Category {id}. {label}.',
      'manual_entry_added': 'Added {amount} pesos to {label}.',
      'manual_entry_amount_hint': '0',
      'loading_savings': 'Loading savings data',
      'loading_transactions': 'Loading transactions',
      'negative_amount_pesos': 'negative {amount} pesos',
      'amount_pesos_plain': '{amount} pesos',
      'previous_page_disabled':
          'Previous page. You are already on the first page.',
      'next_page_disabled': 'Next page. You are already on the last page.',
      'category_label': 'Category',
      'filter_all_categories': 'All categories',
      'filter_category_semantics': '{label}. {index} of {count}',
      'tx_row_semantics': '{spoken}. {date}. {time}.',
      'settings_opening_tts': 'Settings. Say help for commands.',
      'save_name_semantics': 'Save name',
      'settings_language_radio': '{label}',
      'settings_action_semantics': '{title}. {subtitle}',
      'hold_to_speak_ready': 'Voice Assistant ready',
      'hold_to_speak_hint': 'Hold to talk. Release to send.',
      'voice_commands_off_label': 'Voice Commands Off',
      'voice_commands_off_hint':
          'Voice commands are off. Turn on voice commands in Settings.',
      'voice_permission_required_label': 'Voice permission required',
      'voice_permission_required_hint':
          'Microphone permission is required before Hold to Speak can be used.',
      'voice_permission_blocked_hint':
          'Voice permission is blocked. Activate to open settings.',
      'language_set_tagalog': 'Language set to Tagalog.',
      'language_set_english': 'Language set to English.',
      'field_optional_hint': 'Optional.',
      'field_required_hint': 'Required.',
      'currency_spoken': 'pesos',
      'field_ptt_hint': 'You can type or use voice command.',
      'barangay_item_label': '{name}',
      // Home / global voice
      'voice_access_confirmed': 'Voice Command Access confirmed.',
      'open_home': 'Home.',
      'home_help_tts':
          'Home. You can scan money, open wallet, send a report, or open settings. Say scan, wallet, report, or settings.',
      'guide_home':
          'Home. You can scan money, open wallet, send a report, or open settings. Say scan, wallet, report, or settings.',
      'wallet_check_help_tts':
          'Wallet check. Ask about your balance, spending, or last transaction. For example: what is my balance, spending yesterday, or biggest expense. You can also pick a suggestion below.',
      'guide_camera': 'Recognize currency.',
      'guide_savings': 'Wallet.',
      'guide_wallet_check': 'Wallet check.',
      'guide_settings': 'Settings.',
      'guide_accessibility': 'Accessibility.',
      'guide_rename': 'Rename categories.',
      'guide_report': 'Report.',
      'guide_history': 'Transaction history.',
      'scan_tips_title': 'Scanning tips',
      'scan_tips_body':
          'You can scan more than one bill. Keep them flat and spread apart so none cover another. For the most reliable total, scan one bill at a time.',
      'scan_tips_dont_show': 'Don\'t show again',
      'scan_tips_got_it': 'Got it',
      'scan_tips_button': 'Scanning tips',
      'scan_tips_button_a11y': 'Open scanning tips',
      'scan_session_added':
          '{amount} pesos added. Running total {total} pesos. Tap to scan another, or say done to save.',
      'scan_session_scan_another': 'Scan another',
      'scan_session_done': 'Done',
      'scan_session_remove_last': 'Remove last',
      'scan_session_empty': 'No bills in this session yet. Scan first.',
      'scan_session_removed_last':
          'Removed the last scan. Running total {total} pesos.',
      'scan_session_cleared': 'Scan session cleared.',
      'tx_undo_hint': ' Say undo if that was wrong, or open wallet.',
      'tx_undo_success':
          'Removed {kind} of {amount} pesos. Updated balance: ₱{balance}.',
      'tx_undo_none': 'Nothing to undo.',
      'tx_undo_expired':
          'Quick undo ended. In wallet or history, tap Remove to delete a wrong entry.',
      'tx_undo_last': 'Undo last transaction',
      'tx_undo_last_a11y':
          'Undo last transaction. Removes the most recent save or expense.',
      'tx_delete': 'Remove',
      'tx_delete_a11y': 'Remove this transaction',
      'tx_delete_confirm_title': 'Remove this transaction?',
      'tx_delete_confirm_body':
          '{spoken}. Remove it from history and update the balance?',
      'tx_delete_confirm_yes': 'Yes, remove',
      'tx_delete_success':
          'Removed. Updated balance: ₱{balance}.',
      'tx_delete_failed': 'Could not remove that transaction. Try again.',
      'guide_cant_do':
          'That is not available here. {can}',
      'voice_guide_can_do':
          'You can scan money, open wallet, settings, report, or history.',
      'voice_guide_try_again':
          'I did not catch that. Please try again.',
      'voice_commands_off_open_settings':
          'Voice commands are off. Open Settings to turn voice commands on.',
      'mic_needed_allow':
          'Microphone permission is needed for voice commands. Please allow it.',
      'already_at_home': 'Already at home menu.',
      'name_not_found_settings':
          'Name not found. Open Settings to set your name.',
      'default_user_name': 'User',
      // Permissions onboarding
      'onboarding_features_title': 'What Can SonarSight Do?',
      'onboarding_voice_btn_title': 'Your Voice Command Button',
      'onboarding_voice_access_title': 'Microphone',
      'onboarding_camera_access_title': 'Camera',
      'onboarding_privacy_title': 'Privacy Notice',
      'onboarding_welcome_desc':
          'SonarSight is for blind and low-vision users. '
          'It recognizes Philippine banknotes and reads the value aloud.',
      'onboarding_welcome_tts':
          'Welcome to SonarSight! SonarSight is for blind and low-vision users. '
          'It recognizes Philippine banknotes and reads the value aloud. '
          'Continue.',
      'onboarding_features_desc':
          'Camera: scan money and hear the value.\n'
          'Wallet: track money in and expenses.\n'
          'Report: send feedback.\n'
          'Settings: adjust speech and categories.',
      'onboarding_feature_camera': 'Camera: scan money and hear the value.',
      'onboarding_feature_savings': 'Wallet: track money in and expenses.',
      'onboarding_feature_report': 'Report: send feedback.',
      'onboarding_feature_settings': 'Settings: adjust speech and categories.',
      'onboarding_hold_practice_desc': '',
      'onboarding_mic_desc':
          'Microphone access is required for voice commands. '
          'Tap Allow Microphone.',
      'onboarding_camera_desc':
          'Camera access is required to scan Philippine banknotes. '
          'Tap Allow Camera.',
      'onboarding_privacy_desc':
          'When you submit a report, the app may collect the app version and '
          'device type. This is used for technical support and service '
          'improvement. It is not sold or used for advertising.',
      'onboarding_get_started': 'Continue',
      'onboarding_skip_practice': 'Skip',
      'onboarding_allow_continue': 'I Agree',
      'onboarding_do_not_allow': 'Not Now',
      'onboarding_allow_mic': 'Allow Microphone',
      'onboarding_allow_camera': 'Allow Camera',
      'onboarding_step_of': 'Step {current} of {total}.',
      'onboarding_nav_hint': 'Tap Continue.',
      'onboarding_nav_hint_voice':
          'Tap Continue, or say continue at the bottom.',
      'onboarding_back_hint': 'Go back to the previous step.',
      'onboarding_screen_reader_welcome':
          'Screen reader detected. Explore the buttons, then tap Continue.',
      'onboarding_features_tts':
          'What Can SonarSight Do? '
          'Camera: scan money and hear the value. '
          'Wallet: track money in and expenses. '
          'Report: send feedback. '
          'Settings: adjust speech and categories. '
          'Continue.',
      'onboarding_hold_practice_tts': '',
      'onboarding_setup_permissions_intro':
          'Microphone. Microphone access is required for voice commands. '
          'Tap Allow Microphone.',
      'onboarding_voice_access_tts':
          'Microphone. Microphone access is required for voice commands. '
          'Tap Allow Microphone.',
      'onboarding_camera_access_tts':
          'Camera. Camera access is required to scan Philippine banknotes. '
          'Tap Allow Camera.',
      'onboarding_privacy_tts':
          'Privacy Notice. When you submit a report, the app may collect the '
          'app version and device type. This is used for technical support and '
          'service improvement. It is not sold or used for advertising. '
          'This permission is optional. I Agree. Not Now.',
      'onboarding_privacy_metadata':
          'This permission is optional. You may choose Not Now.',
      'mic_permission_confirmed': 'Microphone allowed.',
      'cam_permission_confirmed': 'Camera allowed.',
      'mic_permission_allowed': 'Microphone allowed.',
      'cam_permission_allowed': 'Camera allowed.',
      'permission_blocked_open_settings':
          'Permission blocked. Opening app settings.',
      'permission_prompt_tap_allow': 'Choose Allow on the phone prompt.',
      'permission_prompt_open': 'Phone prompt is open. Choose Allow.',
      'permission_blocked_tap_settings':
          'Blocked. Press again to open settings.',
      'mic_permission_denied_settings':
          'Microphone denied. Press again to open settings.',
      'mic_permission_denied_retry':
          'Microphone denied. Press again to try once more.',
      'cam_permission_denied_settings':
          'Camera denied. Press again to open settings.',
      'cam_permission_denied_retry':
          'Camera denied. Press again to try once more.',
      'privacy_consent_saved': 'Thank you. Moving to name setup.',
      'privacy_no_metadata':
          'Okay. No metadata will be collected. Moving to name setup.',
      'voice_commands_off_settings':
          'Voice commands are turned off in settings.',
      'voice_command_worked': 'Great! Voice command worked!',
      'got_it': 'Okay.',
      'please_wait': 'Please wait…',
      'onboarding_voice_commands_help':
          'You can say: continue, allow, back, repeat, or help.',
      'opening_app_settings': 'Opening app settings.',
      'voice_permission_required': 'Voice Permission Required',
      'home_menu_intro_tts':
          'You are on the home menu. There is Camera, Wallet, Report, and Settings. '
          'Say help if you need the list of commands.',
      'home_welcome_tts': 'Welcome to SonarSight, {name}.',
      // Camera
      'opened_app_settings':
          'Opened settings. Enable permissions, then return to SonarSight.',
      'unable_open_settings':
          'Unable to open settings. Please try again.',
      'camera_error':
          'Camera error. Try again or go back to home.',
      'capture_failed':
          'Photo capture failed. Tap the screen to scan again.',
      'reposition_note': 'Try again. Center the money and hold firmly.',
      'flash_on_tts': 'Flash on.',
      'flash_off_tts': 'Flash off.',
      'detection_reset': 'Detection reset.',
      'tts_turned_off_snackbar': 'Text to speech turned off.',
      'camera_perm_denied':
          'Camera permission denied. Tap retry when you are ready.',
      'camera_access_needed_retry':
          'Camera access is needed for scanning. Tap Retry to allow it.',
      'camera_perm_denied_retry_tts':
          'Camera permission was denied. Tap Retry when you are ready.',
      'cannot_withdraw_empty':
          'Cannot record an expense. Your balance is empty. Save money first. Returning to camera.',
      'cannot_withdraw_insufficient':
          'Cannot spend {amount} pesos. You only have {balance} pesos. Would you like to try again? Scan your bills again to adjust the amount. Returning to camera.',
      'category_general': 'General',
      'category_fallback': 'Category {id}',
      'no_selection_save_general': 'No selection detected. Saving to {label}.',
      'unable_save_transaction':
          'Unable to save transaction. Please try again.',
      'tx_save_failed': 'Save failed. Try again.',
      'tx_cannot_complete':
          'Cannot complete this {type}. Check that the amount is valid and the balance is enough.',
      'tx_balance_not_enough':
          'Cannot complete this {type}. Balance is not enough.',
      'tx_saved_success':
          'Saved {amount} pesos to Category {number} {label}. Updated balance: ₱{balance}.',
      'tx_withdrew_success':
          'Spent {amount} pesos from Category {number} {label}. Updated balance: ₱{balance}.',
      'camera_help_category':
          'Category commands. Say a number from 1 to 5. Say a category name like Food or General. Say list categories to hear all options. Say cancel to go back.',
      'camera_help_detected':
          'After each scan: say done to save the running total, scan another to add more, or remove last. After done: say save or expense. Say cancel to dismiss. Say undo soon after saving if that was wrong.',
      'camera_help_main':
          'Camera commands. Say scan to capture. Say save or expense after detecting. Say flash on or flash off. Say settings or go home. Say report or help.',
      'detected_amount_semantics': 'Detected Amount: {amount}',
      'camera_preview_semantics': '{label}. {hint}',
      'camera_error_semantics':
          'Camera error. {error}. Tap retry camera to try again.',
      'retry_camera': 'Retry camera',
      'retry_camera_hint': 'Double tap to retry camera initialization',
      'retry_btn': 'Retry',
      'report_issue_semantics': 'Report an issue',
      'go_back_semantics': 'Go back',
      'sonarsight_label': 'SonarSight',
      'word_and': 'and',
      'word_or': 'or',
      'amount_total_pesos': 'That is {total} pesos.',
      'quantity_semantics': 'Quantity: {detail}',
      'denom_peso_coin': '{count} {amount}-peso coin',
      'denom_peso_coins': '{count} {amount}-peso coins',
      'denom_peso_bill': '{count} {amount}-peso bill',
      'denom_peso_bills': '{count} {amount}-peso bills',
      'denom_bill_spoken': '{amount} peso bill',
      'denom_bills_spoken': '{count} {amount} peso bills',
      'denom_coin_spoken': '{amount} peso coin',
      'denom_coins_spoken': '{count} {amount} peso coins',
      'peso_spoken_1': 'one',
      'peso_spoken_5': 'five',
      'peso_spoken_10': 'ten',
      'peso_spoken_20': 'twenty',
      'peso_spoken_50': 'fifty',
      'peso_spoken_100': 'one hundred',
      'peso_spoken_200': 'two hundred',
      'peso_spoken_500': 'five hundred',
      'peso_spoken_1000': 'one thousand',
      'count_spoken_1': 'one',
      'count_spoken_2': 'two',
      'count_spoken_3': 'three',
      'count_spoken_4': 'four',
      'count_spoken_5': 'five',
      'count_spoken_6': 'six',
      'count_spoken_7': 'seven',
      'count_spoken_8': 'eight',
      'count_spoken_9': 'nine',
      'count_spoken_10': 'ten',
      'camera_init_failed':
          'Unable to initialize camera at available resolutions.',
      // Rename categories
      'category_empty_error': 'Category {id} name cannot be empty.',
      'category_labels_saved': 'Category labels saved.',
      'unable_update_categories': 'Unable to update category labels.',
      'unsaved_changes_prompt':
          'You have unsaved changes. Discard or save. Commands are save, discard, or do not save.',
      'unsaved_changes_title': 'Unsaved Changes',
      'unsaved_changes_body':
          'Save before leaving? Say save or discard, or tap below.',
      'rename_help_tts':
          'There are five categories. Change the names. Say list, which number is Bills, save, or back.',
      'category_now_say_save':
          'Category {id} is now {label}. Say save to keep it.',
      'reset_confirm_prompt':
          'Are you sure you want to reset? Reset or cancel.',
      'reset_categories_cancelled': 'Reset cancelled.',
      'category_labels_reset': 'Category names set to default.',
      'unable_reset_categories': 'Unable to reset category labels.',
      'reset_confirm_suffix':
          'Are you sure you want to reset? Reset or cancel.',
      'category_row_label': 'Category {id}',
      'category_input_semantics':
          'Category {id} input field, current value {value}',
      'empty_value': 'empty',
      'discard_btn': 'Discard',
      // Name entry
      'name_entry_help_tts':
          'Say your name, like: my name is Sam. '
          'Then Continue. Or say Skip.',
      'name_entry_intro_tts':
          'Your name. Type or say your name. You can also Skip. '
          'Continue.',
      'name_set_confirm_tts': '{name}. Is that right? Tap or say Continue.',
      'opening_home_menu': 'Opening home menu.',
      'moving_vision_selection': 'Moving to vision type selection.',
      'default_name_applied': 'Default name "User" was used.',
      'name_field_semantics': 'Name field. Type or use the mic.',
      'continue_hint_semantics': 'Saves your name and continues.',
      'name_entry_title': 'Your name',
      'name_entry_subtitle': 'Type or say your name. You can also Skip.',
      'name_entry_skip': 'Skip',
      'name_entry_skip_hint': 'Use the default name and continue.',
      'sonarsight_logo_semantics': 'SonarSight logo',
      // Settings voice
      'no_saved_name': 'No saved name found.',
      'current_name_is': 'Your name is {name}.',
      'category_is': 'Category {id} is {label}.',
      'no_saved_categories': 'No saved categories found.',
      'categories_list': 'Categories: {list}.',
      'rename_what_can_change':
          'You can change each category name.',
      'rename_how_many': 'There are five categories whose names you can change.',
      'category_slot_is': '{label} is the {slot}.',
      'ordinal_slot_1': 'first category',
      'ordinal_slot_2': 'second category',
      'ordinal_slot_3': 'third category',
      'ordinal_slot_4': 'fourth category',
      'ordinal_slot_5': 'fifth category',
      'rename_screen_describe':
          'You are on Rename Categories. Five names: {list}. Save All and Reset are at the bottom.',
      'settings_screen_describe':
          'You are on Settings. You can change your name, language, auto flash, accessibility, and category names.',
      'access_screen_describe':
          'You are on Accessibility. You can turn voice and TTS on or off, and change speech rate and volume.',
      'category_updated': 'Category {id} updated to {label}.',
      'user_name_input_semantics': 'User Name input field',
      'loading_settings': 'Loading settings',
      // App shell
      'loading_app': 'Loading SonarSight. Please wait.',
      // Report voice
      'report_set_anonymous': 'Set to Anonymous.',
      'report_set_assistance': 'Set to Need Assistance.',
      // Report screen (feedback + counterfeit)
      'report_feedback_label': 'App Feedback',
      'report_counterfeit_label': 'Report suspected fake money',
      'report_select_denom_barangay':
          'Please choose a denomination and barangay before submitting.',
      'report_counterfeit_opening':
          'Fake money report. Choose the money and barangay. Say help if you need commands.',
      'report_chooser_opening': 'Report. Choose a report type.',
      'report_network_failure':
          'No internet connection. Please check your connection and try again.',
      'report_feedback_opening':
          'App feedback. Pick a type then describe the problem.',
      'report_hint_chooser': 'Say fake money, or say app feedback.',
      'report_hint_feedback':
          'Pick a type, say the problem, then say submit report.',
      'report_feedback_category_header': 'Feedback type',
      'report_feedback_category_hint':
          'Pick one. You can also say bug, suggestion, usability, or general.',
      'report_cat_bug': 'Bug or Error',
      'report_cat_bug_hint': 'Crash, error, or broken feature.',
      'report_cat_suggestion': 'Suggestion',
      'report_cat_suggestion_hint': 'New idea or improvement.',
      'report_cat_usability': 'Usability',
      'report_cat_usability_hint': 'Hard to use, TalkBack, buttons, or layout.',
      'report_cat_general': 'General',
      'report_cat_general_hint': 'Other app feedback.',
      'report_cat_selected': 'Selected: {category}.',
      'report_cat_not_selected':
          '{category}. Not selected. Double-tap to select.',
      'report_feedback_from_screen': 'From screen: {screen}',
      'report_ask_feedback_category':
          'What type? Bug, suggestion, usability, or general?',
      'report_ask_feedback_details_optional': 'What is the problem?',
      'report_pick_category_first': 'Pick a feedback type first.',
      'report_feedback_auto_body': '{category} feedback from {screen} screen.',
      'report_feedback_summary': 'Summary: {category}. {details}',
      'report_feedback_summary_no_details':
          'Summary: {category}. No extra details.',
      'report_hint_pick_denom':
          'Say the bill or coin, for example one thousand pesos.',
      'report_hint_pick_barangay':
          'Select or say the barangay where you got it. You can also say I do not know.',
      'report_hint_ready_submit':
          'Say send when you are ready. '
          'You can also add a photo, a story, or PDAO help.',
      'report_menu_with_hint': 'Report menu. {hint}',
      'report_no_description_yet': 'No description yet.',
      'report_you_said': 'You said: {details}',
      'report_barangay_picker_hint':
          'Search or pick from the list. You can also say I don\'t know.',
      'report_help_chooser':
          'Report. Two choices: app feedback, or report suspected fake money. Say feedback or fake money. Say back to leave.',
      'report_help_counterfeit':
          'Say the bill, then the barangay. '
          'If you do not know, say I do not know. '
          'Then the kind of place, or skip. '
          'You can add a photo, a story, or PDAO help. '
          'If not, say send.',
      'report_help_feedback':
          'Say the type. Then the problem. Then send. '
          'Say repeat to hear your answers.',
      'report_already_on_counterfeit':
          'You are already on the fake money report. {hint}',
      'report_heard': 'Heard: {utterance}',
      'report_heard_with_hint': 'Heard: {utterance}. {hint}',
      'report_heard_no_venue':
          'I heard you, but venue was not set. Try palengke, store, mall, transport, home, or other.',
      'report_heard_ok': 'I heard you.',
      'report_story_header': 'Add a story',
      'report_story_voice_hint':
          'Type in the box if you can see it. '
          'Or use Hold to Speak. '
          'If there is already a story, say add more, or say replace the story.',
      'report_story_append': 'Add more',
      'report_story_replace': 'Replace',
      'report_story_clear': 'Clear',
      'report_story_append_prompt': 'Speak to add to the story.',
      'report_story_replace_prompt': 'Speak to replace the story.',
      'report_story_cleared': 'The story was cleared.',
      'report_story_already_filled':
          'There is already a story. Say add more to append, '
          'or replace the story to start over.',
      'report_story_added': 'Added to the story.',
      'report_story_replaced': 'The story was replaced.',
      'report_story_empty': 'No story yet.',
      'report_cat_selected_next': 'Selected: {category}. What is the problem?',
      'report_error_no_details': 'Please describe the problem first.',
      'report_leave_unsaved':
          'You have a report that is not sent yet. Say yes to leave, '
          'or no to stay.',
      'report_leave_title': 'Report not sent',
      'report_leave_body':
          'You have a report that is not sent yet. Leave or stay?',
      'report_leave_stay': 'Stay',
      'report_leave_confirm': 'Leave',
      'report_anonymous': 'Anonymous',
      'report_all_barangays': 'All Barangays',
      'close': 'Close',
      'button': 'Button',
      'report_search_barangay': 'Search barangay',
      'report_search_barangay_hint':
          'Type to shorten the list, or press the mic and say the barangay.',
      'report_barangay_result_count': '{count} barangays in the list.',
      'report_choose_mode_first':
          'Choose App Feedback or Report Suspected Fake Money first.',
      'report_describe_first': 'Please describe the problem first.',
      'report_sending': 'Sending...',
      'report_submit_failed':
          'Could not submit the report right now. Please try again.',
      'report_rate_limited':
          'Too many reports. Please send again later.',
      'report_submit_not_configured':
          'Cannot send. This app build has no server configuration. '
          'This is not an internet problem.',
      'report_sent_ok': 'Report sent successfully.',
      'report_queued_ok':
          'Report saved on this device. It will send when you are back online.',
      'report_need_barangay_then_submit':
          'Say the barangay where you got the money, or I do not know, then say submit.',
      'report_confirm_send_hint':
          'If this is correct, say send again. If not, say no.',
      'report_loading': 'Loading report screen',
      'report_feedback_ready_summary': 'Summary: App feedback ready to send.',
      'report_no_denom_selected': 'no denomination selected',
      'report_no_venue': 'no venue',
      'report_no_barangay': 'no barangay',
      'report_need_assistance': 'Need Assistance',
      'report_counterfeit_summary':
          'Summary: {pieces} at {venue}, {barangay}. Set to {mode}.',
      'report_summary_prefix': 'Report summary',
      'report_confirm_send': 'Confirm Send',
      'report_submit_label': 'Submit Report',
      'report_submitting_short': 'Submitting',
      'report_feedback_details_label': 'Feedback details',
      'report_feedback_details_optional_hint': 'Required.',
      // Report — visible result banner (WCAG 3.3.1, 4.1.3)
      'report_result_sent_title': 'Report sent',
      'report_result_sent_body': 'PDAO has received your report. Thank you.',
      'report_result_sent_body_case':
          'PDAO received it. Write down or remember the case number below.',
      'report_sent_with_case':
          'Report sent. Case number {caseNumber}. Remember it. Even anonymous reports need this so PDAO can tell yours apart from others.',
      'report_case_number_label': 'Case number',
      'report_case_number_remember':
          'Remember or copy it. Even if anonymous, this is the unique reference for your report. It will not match someone else\'s.',
      'report_result_correct': 'Send a correction',
      'report_correcting':
          'Correcting report {caseNumber}. Fix it, then send again.',
      'report_place_label': 'Place name',
      'report_place_hint': 'For example: in front of the church. Or none.',
      'report_when_header': 'When did it happen?',
      'report_when_today': 'Today',
      'report_when_yesterday': 'Yesterday',
      'report_when_this_week': 'This week',
      'report_when_not_sure': 'Not sure',
      'report_optional_header': 'More details. Optional.',
      'report_photo_header': 'Photo of the bill. Optional.',
      'report_photo_empty': 'Take a photo',
      'report_photo_attached': 'Photo attached.',
      'report_photo_remove': 'Remove photo',
      'report_photo_cancelled': 'No photo taken.',
      'report_photo_failed': 'Could not open the camera for a photo.',
      'report_photo_removed': 'Photo removed.',
      'report_result_queued_title': 'Saved on this device',
      'report_result_queued_body':
          'You are offline right now. The report will send automatically once '
          'you are back online.',
      'report_result_failed_title': 'Not sent',
      'report_result_failed_body':
          'The report could not be sent right now. Press try again.',
      'report_result_rate_limited_title': 'Try again later',
      'report_result_rate_limited_body':
          'Too many reports. This one was not saved. Please send again later.',
      'report_result_retry': 'Try again',
      'report_result_close': 'Close',
      'report_result_sending_title': 'Sending report',
      'report_result_sending_body': 'Please wait.',
      // Report — visible validation errors
      'report_error_prefix': 'Needs attention:',
      'report_error_no_category': 'Choose a feedback type.',
      'report_error_no_denom': 'Choose which money was fake.',
      'report_error_no_barangay': 'Choose a barangay.',
      'report_error_no_phone':
          'Enter a phone number so PDAO can contact you for help.',
      'report_ask_phone':
          'Say the phone number, digit by digit. For example zero nine one seven.',
      'report_story_box_hint': 'Type here',
      'report_details_opened': 'More details is open. Where did you get it?',
      // Report — progress
      'report_step_of': 'Step {step} of {total}',
      // Report — chooser cards
      'report_choice_feedback_sub':
          'Report a bug, a suggestion, or a problem using the app.',
      'report_choice_counterfeit_sub':
          'Report fake money to PDAO. Can be anonymous.',
      'report_incident_title': 'Incident Description',
      'report_incident_details_label': 'Description',
      'report_incident_hint':
          'Describe what happened. You can type or use Hold to Speak.',
      'report_banknotes': 'Banknotes',
      'report_coins': 'Coins',
      'report_where_got_it': 'What kind of place?',
      'report_venue_hint': 'Palengke, store, mall, transport, home, or other.',
      'report_barangay_required_semantics':
          'Barangay, required. Choose from the list, or say the barangay name.',
      'report_barangay_selected_semantics': 'Barangay {name}. Tap to change.',
      'report_select_barangay': 'Select Barangay',
      'report_barangay_selected': 'Barangay: {name}',
      'report_mode_header': 'Report mode',
      'report_reporter_name': 'Reporter Name',
      'report_contact_phone': 'Contact Phone Number',
      'report_venue_label': '{location}',
      'report_quantity_word': 'Quantity',
      'report_decrease_qty': 'Decrease {label}. Current quantity: {quantity}',
      'report_increase_qty': 'Increase {label}. Current quantity: {quantity}',
      'report_removed': 'Removed.',
      'report_qty_pieces': '{value} Pesos, {count} pieces',
      'report_qty_spoken': '{count} {value} pesos',
      'report_piece_of': '{count} pieces of {label}',
      'report_20_coin_label': '20 Coin',
      'report_denom_pesos_label': '{value} Pesos',
      'report_opening_fake_money': 'Opening fake money report.',
      'report_opening': 'Opening report.',
      'report_default_reporter': 'PWD Reporter',
      'report_denom_coin_20_a11y': '20 peso coin',
      'report_denom_pesos_a11y': '{value} pesos',
      'report_close_button_semantics': 'Close',
      // Report — short entry lines (one sentence, details on demand)
      'report_entry_chooser':
          'Choose report type. App feedback, or report suspected fake money.',
      'picker_choices': 'Choices: {list}.',
      'report_entry_counterfeit': 'Which bill was fake?',
      'report_entry_feedback':
          'What type? Bug, suggestion, usability, or general?',
      'report_ask_denom': 'Which bill was fake?',
      'report_ask_when':
          'When did it happen? Today, yesterday, this week, or not sure?',
      'report_ask_venue':
          'What kind of place? Palengke, store, mall, transport, home, other, or skip.',
      'report_ask_place': 'Does the place have a name? Say it, or say none.',
      'report_ask_photo': 'Do you want to attach a photo? Yes or no.',
      'report_ask_want_story': 'Do you want to add a short story? Yes or no.',
      'report_ask_story_now': 'Okay. What happened?',
      'report_ask_barangay':
          'Which barangay did you get it from? Or say I do not know.',
      'report_barangay_unknown': 'I do not know',
      'report_ask_extras':
          'Want to add more? Say photo, story, or help. Or say send if you are done.',
      'report_ask_extras_which': 'Say photo, story, or help.',
      'report_ask_extras_more':
          'Anything else? Photo, story, help, or say send.',
      'report_optional_section': 'Optional',
      'report_optional_section_hint':
          'Not required. Add a photo, a story, or PDAO help if you want.',
      'report_venue_core_hint':
          'Pick the kind of place. You can skip if you do not know.',
      'report_skip_optional': 'Skip',
      'report_ask_privacy':
          'Send anonymously, or leave a number so PDAO can reach you?',
      'report_ready_send':
          'Required fields are done. Say send. Then say send again to confirm.',
      'report_repeat_hint': 'Say repeat, help, or send.',
      'report_first_question':
          'That is still the first question. Which bill was fake?',
      'report_went_back': 'Back to the previous question.',
      'report_explain_denom':
          'Say the amount, like 100 or 20. One at a time.',
      'report_explain_barangay':
          'Say the Valenzuela barangay, or I do not know.',
      'report_explain_venue':
          'Say market, store, mall, transport, home, or skip.',
      'report_explain_extras':
          'Optional. Say photo, story, help, or no.',
      'report_explain_story':
          'Tell a short story. Or say skip.',
      'report_explain_phone':
          'Say the number, or anonymous.',
      'report_explain_send':
          'Say send to submit. Say send again to confirm.',
      'report_help_step': '{explain} {ask}',
      // Report — collapsed pickers
      'report_money_picker_empty': 'Select money',
      'report_money_picker_filled': 'Money: {summary}',
      'report_ask_denom_only': 'Which bill was fake?',
      'report_money_sheet_title': 'Which bill was fake?',
      'report_money_sheet_hint':
          'Tap plus or minus to set how many. Screen reader: double tap one '
          'bill or coin to pick it and close.',
      'report_denom_pick_hint':
          'Double tap to pick one piece and close.',
      'report_denom_value_none': 'not selected',
      'report_denom_value': '{quantity} pieces',
      'report_money_selected_count': '{count} selected',
      'report_details_section': 'More details',
      'report_details_expand': 'Expand more details',
      'report_details_collapse': 'Collapse more details',
      'report_progress': '{done} of {total} required items done.',
      'report_done_button': 'Save',
      'report_venue_other_label': 'Other place',
      'report_venue_other_hint': 'For example: in front of the church',
      'report_venue_other_prompt': 'Where exactly? Say the place.',
      // Transaction history — short entry + collapsed filters
      'tx_entry_summary':
          '{count} transactions. Balance {amount} pesos. Say read.',
      'tx_entry_empty': 'Transaction History. No transactions yet.',
      'tx_filter_period_button': 'Time period filter. {value}',
      'tx_filter_category_button': 'Category filter. {value}',
      'tx_pick_period_title': 'Select period',
      'tx_pick_category_title': 'Select category',
      'tx_filter_applied': '{label}. {count} transactions.',
      'tx_read_page': 'Read page',
      'tx_read_page_hint': '{count} transactions on this page',
      'tx_page_changed': 'Page {page} of {totalPages}. {count} transactions.',
      'tx_reset_filters': 'Reset filters',
      'tx_reset_filters_value': 'All',
      'tx_reset_filters_semantics':
          'Reset filters. Show all transactions.',
      'filters_cleared': 'Filters reset. Showing all transactions.',
      'history_unknown_category':
          'There is no category like that. Try food or pagkain, or say show all.',
      'tx_help_short':
          'Say read to hear the transactions on this page. You can also say summary, next page, previous page, period, category, show all, or back.',
      // Camera mic / access extras
      'mic_required_hold_to_speak':
          'Microphone permission is required before hold to speak can be used. Touch controls remain available.',
      'mic_unavailable_touch':
          'Microphone access is currently unavailable. You can continue using touch controls.',
      'mic_needed_when_prompted':
          'Microphone permission is needed for voice commands. Please allow it when prompted.',
      'mic_permanently_denied_settings':
          'Microphone permission is permanently denied or restricted. Open app settings, then enable microphone permission to restore voice commands.',
      'mic_granted_hold_ready':
          'Microphone permission granted. Hold to Speak is ready.',
      'mic_required_hold_bottom':
          'Microphone permission is required before Hold to Speak can be used. Hold to Speak is at the bottom of the screen.',
      'no_camera_device':
          'No camera available on this device. Go back to home.',
      'inference_not_configured':
          'Detection is not ready. Tap the screen to scan again or go back to home.',
      'no_clear_frame':
          'No clear frame available yet. Hold firmly, then scan again.',
      'voice_commands_off_short': 'Voice commands off.',
      'insufficient_balance_withdraw':
          'Insufficient balance. You are trying to spend ₱{amount}, but you only have ₱{balance}. Would you like to scan more bills first?',
      'categories_are_list': 'Categories are: {list}.',
      'no_detected_amount_scan': 'No detected amount yet. Say scan first.',
      'camera_access_blocked_title': 'Camera Access Blocked',
      'camera_access_required_title': 'Camera Access Required',
      'camera_access_required_desc':
          'Camera access is needed to detect and read currency denominations.',
      'audio_guidance_unavailable':
          'Audio guidance unavailable. Use on-screen controls.',
      'philippine_peso': 'Philippine Peso',
    },
  };

  /// Returns the localized string for [key] in [activeLanguage].
  /// Replaces `{param}` placeholders using [params] when provided.
  static String get(String key, {Map<String, String>? params}) {
    final lang = activeLanguage == 'en' ? 'en' : 'tl';
    var value = _strings[lang]?[key] ?? _strings['tl']?[key] ?? key;

    if (params != null) {
      for (final entry in params.entries) {
        value = value.replaceAll('{${entry.key}}', entry.value);
      }
    }

    // "1 pesos" is ungrammatical. Do not match 11/21/31 (digit lookbehind).
    value = value.replaceAllMapped(RegExp(r'(?<!\d)1 pesos\b'), (_) => '1 peso');
    value = value.replaceAllMapped(RegExp(r'(?<!\d)1 Pesos\b'), (_) => '1 Peso');

    return value;
  }
}
