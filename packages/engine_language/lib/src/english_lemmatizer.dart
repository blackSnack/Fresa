/// Callback checking whether a candidate lemma exists in the core lexicon.
typedef HeadwordExists = bool Function(String candidate);

/// Pure-Dart rule + irregular-table English lemmatizer (`< 1ms` per sentence).
final class EnglishLemmatizer {
  EnglishLemmatizer({HeadwordExists? hasHeadword})
      : _hasHeadword = hasHeadword ?? _alwaysFalse;

  final HeadwordExists _hasHeadword;

  static bool _alwaysFalse(String _) => false;

  static const Map<String, String> _irregulars = <String, String>{
    'am': 'be',
    'is': 'be',
    'are': 'be',
    'was': 'be',
    'were': 'be',
    'been': 'be',
    'being': 'be',
    'ran': 'run',
    'running': 'run',
    'went': 'go',
    'gone': 'go',
    'children': 'child',
    'better': 'good',
    'best': 'good',
    'worse': 'bad',
    'worst': 'bad',
    'got': 'get',
    'gotten': 'get',
    'stuck': 'stick',
    'took': 'take',
    'taken': 'take',
    'saw': 'see',
    'seen': 'see',
    'spoke': 'speak',
    'spoken': 'speak',
    'wrote': 'write',
    'written': 'write',
    'caught': 'catch',
    'taught': 'teach',
    'thought': 'think',
    'mice': 'mouse',
    'teeth': 'tooth',
    'feet': 'foot',
    'men': 'man',
    'women': 'woman',
    'did': 'do',
    'done': 'do',
    'does': 'do',
    'had': 'have',
    'has': 'have',
    'said': 'say',
    'made': 'make',
    'knew': 'know',
    'known': 'know',
    'found': 'find',
    'told': 'tell',
    'left': 'leave',
    'felt': 'feel',
    'brought': 'bring',
    'began': 'begin',
    'begun': 'begin',
    'kept': 'keep',
    'held': 'hold',
    'stood': 'stand',
    'heard': 'hear',
    'meant': 'mean',
    'met': 'meet',
    'led': 'lead',
    'lost': 'lose',
    'paid': 'pay',
    'sent': 'send',
    'built': 'build',
    'spent': 'spend',
    'understood': 'understand',
    'grew': 'grow',
    'grown': 'grow',
    'drew': 'draw',
    'drawn': 'draw',
    'drove': 'drive',
    'driven': 'drive',
    'broke': 'break',
    'broken': 'break',
    'wore': 'wear',
    'worn': 'wear',
    'chose': 'choose',
    'chosen': 'choose',
    'hid': 'hide',
    'hidden': 'hide',
    'fell': 'fall',
    'fallen': 'fall',
    'flew': 'fly',
    'flown': 'fly',
  };

  /// Returns canonical lowercase lemma for [rawWord].
  String lemmatize(String rawWord) {
    final cleaned = rawWord
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'^[^a-z]+|[^a-z]+$'), '');
    if (cleaned.isEmpty) return '';

    final irregular = _irregulars[cleaned];
    if (irregular != null) return irregular;

    if (_hasHeadword(cleaned)) return cleaned;

    // 1. Plurals / 3rd-person singular verbs
    if (cleaned.length > 4 && cleaned.endsWith('ies')) {
      final candidate = '${cleaned.substring(0, cleaned.length - 3)}y';
      if (_hasHeadword(candidate) || !_hasHeadword(cleaned)) {
        return candidate;
      }
    }
    if (cleaned.length > 4 && cleaned.endsWith('ves')) {
      final fe = '${cleaned.substring(0, cleaned.length - 3)}fe';
      if (_hasHeadword(fe)) return fe;
      final f = '${cleaned.substring(0, cleaned.length - 3)}f';
      if (_hasHeadword(f)) return f;
    }
    if (cleaned.length > 3 && cleaned.endsWith('s')) {
      if (cleaned.endsWith('es')) {
        final dropS = cleaned.substring(0, cleaned.length - 1);
        final dropEs = cleaned.substring(0, cleaned.length - 2);
        if (_hasHeadword(dropS)) return dropS;
        if (_hasHeadword(dropEs)) return dropEs;
        if (RegExp(r'(s|x|z|ch|sh)es$').hasMatch(cleaned)) {
          return dropEs;
        }
        return dropS;
      }
      if (!cleaned.endsWith('ss') &&
          !cleaned.endsWith('us') &&
          !cleaned.endsWith('is') &&
          !cleaned.endsWith('ous')) {
        return cleaned.substring(0, cleaned.length - 1);
      }
    }

    // 2. Past tense / past participle (-ied / -ed)
    if (cleaned.length > 4 && cleaned.endsWith('ied')) {
      return '${cleaned.substring(0, cleaned.length - 3)}y';
    }
    if (cleaned.length > 4 && cleaned.endsWith('ed')) {
      final stem = cleaned.substring(0, cleaned.length - 2);
      final plusE = '${stem}e';
      if (_hasHeadword(stem)) return stem;
      if (_hasHeadword(plusE)) return plusE;
      if (_hasDoubledTrailingConsonant(stem)) {
        final undoubled = stem.substring(0, stem.length - 1);
        if (_hasHeadword(undoubled)) return undoubled;
        return undoubled;
      }
      return stem;
    }

    // 3. Present participle / gerund (-ing)
    if (cleaned.length > 5 && cleaned.endsWith('ing')) {
      if (cleaned.endsWith('ying')) {
        final ie = '${cleaned.substring(0, cleaned.length - 4)}ie';
        if (_hasHeadword(ie)) return ie;
      }
      final stem = cleaned.substring(0, cleaned.length - 3);
      final plusE = '${stem}e';
      if (_hasHeadword(stem)) return stem;
      if (_hasHeadword(plusE)) return plusE;
      if (_hasDoubledTrailingConsonant(stem)) {
        final undoubled = stem.substring(0, stem.length - 1);
        if (_hasHeadword(undoubled)) return undoubled;
        return undoubled;
      }
      return plusE;
    }

    // 4. Comparatives / superlatives (-er / -est)
    if (cleaned.length > 5 && cleaned.endsWith('iest')) {
      return '${cleaned.substring(0, cleaned.length - 4)}y';
    }
    if (cleaned.length > 5 && cleaned.endsWith('est')) {
      final stem = cleaned.substring(0, cleaned.length - 3);
      final plusE = '${stem}e';
      if (_hasHeadword(stem)) return stem;
      if (_hasHeadword(plusE)) return plusE;
      if (_hasDoubledTrailingConsonant(stem)) {
        return stem.substring(0, stem.length - 1);
      }
    }
    if (cleaned.length > 4 && cleaned.endsWith('ier')) {
      return '${cleaned.substring(0, cleaned.length - 3)}y';
    }
    if (cleaned.length > 4 && cleaned.endsWith('er')) {
      final stem = cleaned.substring(0, cleaned.length - 2);
      final plusE = '${stem}e';
      if (_hasHeadword(stem)) return stem;
      if (_hasHeadword(plusE)) return plusE;
      if (_hasDoubledTrailingConsonant(stem)) {
        final undoubled = stem.substring(0, stem.length - 1);
        if (_hasHeadword(undoubled)) return undoubled;
      }
    }

    return cleaned;
  }

  static bool _hasDoubledTrailingConsonant(String stem) {
    if (stem.length < 2) return false;
    final last = stem.codeUnitAt(stem.length - 1);
    final prev = stem.codeUnitAt(stem.length - 2);
    if (last != prev) return false;
    return !const <int>{0x61, 0x65, 0x69, 0x6F, 0x75}.contains(last);
  }
}
