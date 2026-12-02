/// Phonetic "did you mean" recovery for on-device speech recognition.
///
/// [VoiceCommandParser.normalize] already rewrites known mishearings through an
/// exact-match dictionary, but on-device STT invents spellings faster than the
/// dictionary can grow. Tagalog recognizers also glue words together, so
/// "pekeng pera" comes back as the single token "pekempera" and every
/// word-boundary regex misses it.
///
/// This layer folds a token down to a rough phonetic skeleton and matches it
/// against the app's command vocabulary, the same way a search engine offers a
/// spelling correction. It only ever runs after exact matching has failed, and
/// it refuses to touch anything it is not confident about — a wrong correction
/// is worse than no correction for a blind user who cannot see the misread.
class SpeechCorrection {
  SpeechCorrection._();

  /// Minimum folded similarity before a lone token may be rewritten.
  static const double _minSimilarity = 0.82;

  /// A near-tie between two vocabulary words means we cannot guess safely.
  static const double _ambiguityMargin = 0.04;

  /// Similarity required for the halves of a glued token such as "pekempera".
  static const double _minGlueSimilarity = 0.85;

  /// Above this, a single-token fuzzy hit is trusted even if a runner-up exists.
  static const double _confidentSimilarity = 0.9;

  /// Shortest token worth correcting. Below this, edit distance is noise.
  /// Polo and Isla are 4 letters, so they still qualify; 3-letter quantity
  /// words such as isa and libo stay in [_neverCorrect] and never attract.
  static const int _minTokenLength = 4;

  /// Adjacent tokens shorter than this cannot form a compound barangay.
  static const int _minCompoundLength = 8;

  /// Command and domain vocabulary that mishearings may be pulled toward.
  ///
  /// Reports (barangay, denomination, note condition) and wallet insight
  /// (spending, categories, venues) both flow through [apply], so this list
  /// covers those domains. Every entry is still an attractor: generic
  /// narrative belongs in [_neverCorrect] instead.
  static const List<String> _targets = [
    // App name.
    'sonarsight',
    // Navigation.
    'home', 'back', 'balik', 'umalis', 'exit', 'close', 'quit', 'isara',
    'cancel', 'kansela',
    'reset', 'default',
    'next', 'kasunod', 'continue', 'tuloy', 'skip', 'laktawan',
    'help', 'tulong', 'repeat', 'ulitin', 'status', 'summary', 'buod',
    // Directional and spatial — camera framing and "move the phone".
    'kaliwa', 'kanan', 'deretso', 'diretso', 'harap', 'likod',
    'itaas', 'ibaba', 'gilid', 'harapan', 'likuran', 'gitna',
    'left', 'right', 'straight', 'forward', 'down', 'center',
    'closer', 'farther', 'palapit', 'palayo', 'pantay',
    // Screens.
    'settings', 'accessibility', 'camera', 'savings', 'ipon',
    'transactions', 'transaksyon', 'history', 'kasaysayan',
    'report', 'feedback', 'manual', 'profile', 'language', 'wika',
    'tagalog', 'taglish', 'filipino', 'pilipino', 'ingles', 'english',
    'lenggwahe', 'lengwahe',
    'voice', 'boses', 'volume', 'speed', 'bilis',
    // Actions and audio controls.
    'scan', 'scam', 'kuha', 'capture', 'flash', 'submit', 'isumite',
    'ipadala', 'send', 'save', 'delete', 'burahin', 'edit', 'baguhin',
    'palitan', 'rename',
    'confirm', 'kompirmahin', 'describe', 'listen', 'stop',
    'lakasan', 'hinaan', 'pabilisin', 'bagalan', 'pabagalin', 'bilisan',
    'patayin', 'buksan', 'ilaw', 'hawakan',
    // Money nouns and coin/bill forms.
    'pera', 'peso', 'pesos', 'piso', 'barya', 'bill', 'money', 'coin',
    'currency', 'papel', 'salapi', 'sentimo', 'sentimos',
    'balance', 'balanse', 'natitira', 'magkano',
    'gastos', 'nagastos', 'ginastos', 'paggasta', 'spending', 'spent',
    'kita', 'sahod', 'sweldo', 'income', 'budget', 'withdraw', 'deposit',
    'amount', 'halaga', 'remaining', 'leftover',
    // Spoken denominations that amount parsing turns into digits.
    'bente', 'beinte', 'singko', 'diyes', 'dyes', 'diez',
    'limampu', 'dalawampu', 'twenty', 'fifty',
    // Counterfeit reports.
    'pekeng', 'peke', 'fake', 'counterfeit', 'questioned', 'forged',
    'estafa', 'barangay', 'anonymous', 'pdao',
    'reklamo', 'sumbong', 'aberya', 'nasira', 'sirang', 'palpak',
    'malabo', 'madilim', 'punit', 'lukot',
    // Feedback, wallet categories, venues.
    'problema', 'problem', 'crash', 'error', 'mali', 'bug',
    'pagkain', 'food', 'pamasahe', 'transpo', 'transportation',
    'commute', 'jeep', 'trike', 'sakay',
    'bills', 'bayarin', 'kuryente', 'tubig', 'gamot', 'medicine',
    'kalusugan', 'ospital', 'pharmacy', 'botika',
    'others', 'general', 'pangkalahatan', 'grocery',
    'palengke', 'tindahan', 'market', 'merkado',
    'category', 'kategorya', 'pangalan', 'insight', 'explain', 'listahan',
    'kamakailan', 'pinakamalaki', 'pinakamaliit',
    // Dates used by history queries.
    'kahapon', 'ngayon', 'bukas', 'kanina', 'linggo', 'buwan',
    'yesterday', 'today', 'tomorrow', 'week', 'month',
    // Official Valenzuela barangays (single-token names).
    'bagbaguin', 'balangkas', 'bignay', 'bisig', 'canumay', 'coloong',
    'dalandanan', 'isla', 'karuhatan', 'lingunan', 'mabolo', 'malanday',
    'malinta', 'marulas', 'maysan', 'palasan', 'parada', 'pariancillo',
    'pasolo', 'poblacion', 'polo', 'punturin', 'rincon', 'tagalag',
    'ugong', 'bato', 'mapulang',
  ];

  /// Multi-word barangays, stored without spaces so glued STT output and
  /// adjacent tokens ("lawang batu") can resolve to the spaced name used by
  /// [matchBarangayFromVoice].
  static const Map<String, String> _compoundToCanonical = {
    'arkongbato': 'arkong bato',
    'arcongbato': 'arkong bato',
    'lawangbato': 'lawang bato',
    'mapulanglupa': 'mapulang lupa',
    'mapulanlupa': 'mapulang lupa',
    'veintereales': 'veinte reales',
    'bentereales': 'veinte reales',
    'twentyreales': 'veinte reales',
    'wawangpulo': 'wawang pulo',
    'wawangpolo': 'wawang pulo',
    'canumayeast': 'canumay east',
    'kanumayeast': 'canumay east',
    'canumaywest': 'canumay west',
    'kanumaywest': 'canumay west',
    'pasodeblas': 'paso de blas',
    'pasodeblast': 'paso de blas',
    'pariancillovilla': 'pariancillo villa',
    'pariansilyovilla': 'pariancillo villa',
    'gentdeleon': 'gen t de leon',
    'generaltdeleon': 'gen t de leon',
    'heneraltdeleon': 'gen t de leon',
    'heneraldeleon': 'gen t de leon',
    'jentdeleon': 'gen t de leon',
  };

  /// Real words that must survive untouched.
  ///
  /// Quantity words stay here so a mishearing cannot silently change a peso
  /// amount. Short function words are listed even when [_minTokenLength]
  /// already skips them, so a later threshold change cannot start rewriting
  /// "sa" or "na".
  static const List<String> _neverCorrect = [
    // Spoken numbers, ordinals, and quantities.
    'isa', 'isang', 'dalawa', 'dalawang', 'tatlo', 'tatlong', 'apat', 'lima',
    'limang', 'anim', 'pito', 'pitong', 'walo', 'walong', 'siyam',
    'sampu', 'sampung', 'labing', 'libo', 'libong', 'daan', 'daang',
    'una', 'unang', 'pangalawa', 'pangatlo',
    'one', 'two', 'ten', 'six', 'three', 'four', 'five', 'seven', 'eight',
    'nine', 'hundred', 'thousand', 'piraso', 'pirasong', 'piece', 'pieces',
    'singkwenta', 'trenta', 'kwarenta',
    // "pulo" must not snap to barangay Polo; Wawang Pulo is a compound.
    'pulo',
    // Screen / page words — "current" must not become "kuryente".
    'current', 'page', 'pages', 'pahina', 'screen', 'scroll', 'down', 'up',
    'read', 'red', 'feel', 'filter', 'filters', 'today', 'zero', 'percent',
    // Street-level narrative that must not become a barangay.
    'kalsada', 'kalye', 'kanto', 'bahay', 'umaga', 'gabi', 'hapon',
    'tanghali', 'trabaho', 'opisina',
    // Filipino function words and question markers.
    'ako', 'akong', 'aking', 'ikaw', 'siya', 'niya', 'kami', 'kayo',
    'tayo', 'nila', 'sila', 'natin', 'ito', 'iyan', 'iyon', 'yung', 'iyong',
    'ang', 'mga', 'para', 'kasi', 'tapos', 'pero', 'lang', 'naman',
    'talaga', 'kaya', 'dito', 'doon', 'meron', 'mayroon', 'wala',
    'hindi', 'huwag', 'salamat', 'sana', 'nung', 'noong', 'kapag',
    'dapat', 'puwede', 'pwede', 'gusto', 'ayaw', 'alam', 'sabi', 'sabihin',
    'ulit', 'pangkain', 'gawing', 'gawin', 'mong',
    'kay', 'kina', 'sa', 'mo', 'ko', 'ba', 'pa', 'na', 'din', 'rin',
    'daw', 'raw', 'ano', 'sino', 'saan', 'paano', 'bakit',
    // English function words.
    'about', 'this', 'that', 'with', 'from', 'have', 'when', 'what',
    'where', 'which', 'there', 'then', 'than', 'they', 'them', 'your',
    'will', 'would', 'could', 'should', 'been', 'very', 'just', 'like',
    'want', 'need', 'know', 'said', 'please', 'thank', 'hello',
    'because', 'again', 'also', 'only', 'some', 'many', 'much',
    // Language names must not snap to barangay Tagalag.
    'tagalog', 'taglish', 'filipino', 'pilipino', 'ingles', 'english',
    // Inventory / generic nouns that steal barangay names (punturin).
    'inventory', 'inventories', 'memory', 'category', 'history',
  ];

  static Map<String, String>? _foldedTargetsCache;
  static Set<String>? _foldedNeverCorrectCache;
  static Map<String, String>? _foldedCompoundsCache;
  static List<MapEntry<String, String>>? _compoundEntriesCache;
  static final Set<String> _targetSet = {
    ..._targets,
    ..._compoundToCanonical.keys,
  };
  static final Set<String> _neverCorrectSet = _neverCorrect.toSet();
  static final Map<String, String> _tokenCache = {};

  /// Folded skeleton -> canonical spelling. Earlier [_targets] entries win a
  /// collision, so the list order doubles as priority. Compound barangays
  /// resolve to their spaced names.
  static Map<String, String> get _foldedTargets {
    final cached = _foldedTargetsCache;
    if (cached != null) return cached;
    final map = <String, String>{};
    for (final target in _targets) {
      final folded = fold(target);
      if (folded.isEmpty) continue;
      map.putIfAbsent(folded, () => target);
    }
    for (final entry in _compoundToCanonical.entries) {
      final folded = fold(entry.key);
      if (folded.isEmpty) continue;
      map.putIfAbsent(folded, () => entry.value);
    }
    return _foldedTargetsCache = map;
  }

  static Map<String, String> get _foldedCompounds {
    final cached = _foldedCompoundsCache;
    if (cached != null) return cached;
    final map = <String, String>{};
    for (final entry in _compoundToCanonical.entries) {
      final folded = fold(entry.key);
      if (folded.isEmpty) continue;
      map.putIfAbsent(folded, () => entry.value);
    }
    return _foldedCompoundsCache = map;
  }

  static List<MapEntry<String, String>> get _compoundEntries {
    final cached = _compoundEntriesCache;
    if (cached != null) return cached;
    final entries = _compoundToCanonical.entries.toList()
      ..sort((a, b) => b.key.length.compareTo(a.key.length));
    return _compoundEntriesCache = entries;
  }

  static Set<String> get _foldedNeverCorrect {
    final cached = _foldedNeverCorrectCache;
    if (cached != null) return cached;
    return _foldedNeverCorrectCache = {
      for (final word in _neverCorrect) fold(word),
    }..remove('');
  }

  /// Rewrites misheard tokens in already-normalized, space-separated [text].
  ///
  /// Returns [text] unchanged when nothing clears the confidence bar.
  static String apply(String text) {
    if (text.isEmpty) return text;
    // Phrase fixes before per-token fuzzy (red→read, etc.).
    var prep = text;
    prep = prep.replaceAllMapped(
      RegExp(r'\bred\s+(?:the\s+)?(?:current\s+)?page\b'),
      (_) => 'read current page',
    );
    prep = prep.replaceAllMapped(
      RegExp(r'\bred\s+(?:the\s+)?(?:current\s+)?(?:transactions?|pahina)\b'),
      (_) => 'read current page',
    );
    final tokens = prep.split(' ').where((token) => token.isNotEmpty).toList();
    if (tokens.isEmpty) return text;
    final merged = _mergeCompounds(tokens);
    final output = <String>[];
    for (final token in merged) {
      if (token.contains(' ')) {
        output.add(token);
        continue;
      }
      output.add(_expandCompound(_correctToken(token)));
    }
    return output.join(' ');
  }

  static String _expandCompound(String token) =>
      _compoundToCanonical[token] ?? token;

  /// Joins adjacent words that together name a multi-word barangay.
  static List<String> _mergeCompounds(List<String> tokens) {
    final result = <String>[];
    var i = 0;
    while (i < tokens.length) {
      var matched = false;
      for (var span = 4; span >= 2; span--) {
        if (i + span > tokens.length) continue;
        final glued = tokens.sublist(i, i + span).join();
        if (glued.length < _minCompoundLength) continue;
        final canonical = _matchCompound(glued);
        if (canonical == null) continue;
        result.add(canonical);
        i += span;
        matched = true;
        break;
      }
      if (!matched) {
        result.add(tokens[i]);
        i++;
      }
    }
    return result;
  }

  static String? _matchCompound(String glued) {
    final exact = _compoundToCanonical[glued];
    if (exact != null) return exact;
    final folded = fold(glued);
    if (folded.isEmpty) return null;
    final foldedHit = _foldedCompounds[folded];
    if (foldedHit != null) return foldedHit;

    String? best;
    var bestScore = 0.0;
    for (final entry in _compoundEntries) {
      final candidate = fold(entry.key);
      if (candidate.isEmpty) continue;
      if (candidate.codeUnitAt(0) != folded.codeUnitAt(0)) continue;
      if ((candidate.length - folded.length).abs() > 3) continue;
      final score = _similarity(folded, candidate);
      if (score >= _minGlueSimilarity && score > bestScore) {
        bestScore = score;
        best = entry.value;
      }
    }
    return best;
  }

  static String _correctToken(String token) {
    final expanded = _compoundToCanonical[token];
    if (expanded != null) return expanded;
    if (token.length < _minTokenLength) return token;
    if (_hasDigit(token)) return token;
    if (_neverCorrectSet.contains(token)) return token;
    if (_targetSet.contains(token)) return _expandCompound(token);

    final cached = _tokenCache[token];
    if (cached != null) return cached;
    final resolved = _resolve(token);
    // Partial results re-normalize the same words many times per utterance, so
    // caching matters. Dictation can invent endless tokens, hence the cap.
    if (_tokenCache.length > 2000) _tokenCache.clear();
    _tokenCache[token] = resolved;
    return resolved;
  }

  static String _resolve(String token) {
    final folded = fold(token);
    if (folded.isEmpty) return token;
    if (_foldedNeverCorrect.contains(folded)) return token;

    // A folded exact hit is an alternate spelling of a known command:
    // "piking" and "pekeng" share the skeleton "pikin".
    final exact = _foldedTargets[folded];
    if (exact != null) return exact;

    return _resolveGlued(token) ?? _resolveFuzzy(folded) ?? token;
  }

  /// Splits recognizer glue such as "pekempera" into "pekeng pera".
  ///
  /// Both halves must be vocabulary words and at least one must be an exact
  /// phonetic hit, so ordinary long words are left alone.
  static String? _resolveGlued(String token) {
    if (token.length < 6) return null;

    String? best;
    var bestScore = 0.0;
    for (var i = 3; i <= token.length - 3; i++) {
      final left = _matchHalf(fold(token.substring(0, i)));
      if (left == null) continue;
      final right = _matchHalf(fold(token.substring(i)));
      if (right == null) continue;
      if (!left.isExact && !right.isExact) continue;

      final score = left.score + right.score;
      if (score > bestScore) {
        bestScore = score;
        best = '${left.word} ${right.word}';
      }
    }
    return best;
  }

  static _HalfMatch? _matchHalf(String folded) {
    if (folded.isEmpty) return null;
    final exact = _foldedTargets[folded];
    if (exact != null) return _HalfMatch(exact, 1, isExact: true);

    for (final entry in _foldedTargets.entries) {
      if (entry.key.isEmpty) continue;
      if (entry.key.codeUnitAt(0) != folded.codeUnitAt(0)) continue;
      final score = _similarity(folded, entry.key);
      if (score >= _minGlueSimilarity) {
        return _HalfMatch(entry.value, score, isExact: false);
      }
    }
    return null;
  }

  /// Nearest vocabulary word, refusing to guess when two candidates tie.
  static String? _resolveFuzzy(String folded) {
    String? best;
    var bestScore = 0.0;
    var runnerUp = 0.0;

    for (final entry in _foldedTargets.entries) {
      final candidate = entry.key;
      if (candidate.isEmpty) continue;
      // A dropped or swapped first sound is a different word more often than
      // it is a mishearing, and length gaps this wide are never one word.
      if (candidate.codeUnitAt(0) != folded.codeUnitAt(0)) continue;
      if ((candidate.length - folded.length).abs() > 3) continue;

      final score = _similarity(folded, candidate);
      if (score > bestScore) {
        runnerUp = bestScore;
        bestScore = score;
        best = entry.value;
      } else if (score > runnerUp) {
        runnerUp = score;
      }
    }

    if (best == null || bestScore < _minSimilarity) return null;
    if (bestScore < _confidentSimilarity &&
        bestScore - runnerUp < _ambiguityMargin) {
      return null;
    }
    // Never rewrite protected words even if fuzzy somehow ranked them.
    if (_neverCorrectSet.contains(best)) return null;
    return best;
  }

  /// Reduces a word to the sounds Filipino and English speakers blur together,
  /// so spelling drift stops mattering before edit distance is measured.
  ///
  /// Exposed for tests.
  static String fold(String word) {
    var value = word.toLowerCase().replaceAll(RegExp(r'[^a-z]'), '');
    if (value.isEmpty) return '';

    value = value
        .replaceAll('ph', 'f')
        .replaceAll('qu', 'k')
        .replaceAll('ck', 'k')
        .replaceAll('x', 'ks')
        .replaceAll('c', 'k')
        .replaceAll('q', 'k')
        .replaceAll('z', 's')
        .replaceAll('v', 'b')
        .replaceAll('f', 'p')
        .replaceAll('j', 'h')
        .replaceAll('y', 'i')
        .replaceAll('w', 'u');

    // Nasals collapse at a word ending: "pekem" is "pekeng" cut short.
    value = value.replaceAll('ng', 'n');
    if (value.endsWith('m')) {
      value = '${value.substring(0, value.length - 1)}n';
    }
    if (value.endsWith('h')) {
      value = value.substring(0, value.length - 1);
    }

    // Filipino vowel merges: e/i and o/u are one sound to most speakers.
    value = value.replaceAll('e', 'i').replaceAll('o', 'u');

    return _collapseRuns(value);
  }

  static String _collapseRuns(String value) {
    if (value.length < 2) return value;
    final buffer = StringBuffer()..writeCharCode(value.codeUnitAt(0));
    for (var i = 1; i < value.length; i++) {
      if (value.codeUnitAt(i) != value.codeUnitAt(i - 1)) {
        buffer.writeCharCode(value.codeUnitAt(i));
      }
    }
    return buffer.toString();
  }

  static double _similarity(String a, String b) {
    if (a.isEmpty || b.isEmpty) return 0;
    if (a == b) return 1;
    final maxLen = a.length > b.length ? a.length : b.length;
    return 1 - (_levenshtein(a, b) / maxLen);
  }

  static int _levenshtein(String a, String b) {
    final m = a.length;
    final n = b.length;
    if (m == 0) return n;
    if (n == 0) return m;

    var previous = List<int>.generate(n + 1, (j) => j, growable: false);
    var current = List<int>.filled(n + 1, 0);

    for (var i = 1; i <= m; i++) {
      current[0] = i;
      for (var j = 1; j <= n; j++) {
        final cost = a.codeUnitAt(i - 1) == b.codeUnitAt(j - 1) ? 0 : 1;
        var min = previous[j] + 1;
        final insertion = current[j - 1] + 1;
        if (insertion < min) min = insertion;
        final substitution = previous[j - 1] + cost;
        if (substitution < min) min = substitution;
        current[j] = min;
      }
      final swap = previous;
      previous = current;
      current = swap;
    }
    return previous[n];
  }

  static bool _hasDigit(String token) {
    for (var i = 0; i < token.length; i++) {
      final code = token.codeUnitAt(i);
      if (code >= 0x30 && code <= 0x39) return true;
    }
    return false;
  }
}

class _HalfMatch {
  const _HalfMatch(this.word, this.score, {required this.isExact});

  final String word;
  final double score;
  final bool isExact;
}
