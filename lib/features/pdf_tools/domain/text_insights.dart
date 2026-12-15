import 'dart:math' as math;

import 'package:equatable/equatable.dart';

/// Offline text analysis for Key points and Ask the PDF. Pure Dart: no
/// model, no network. Works with any script that separates words with
/// spaces (English and Tamil included).

/// A sentence or passage and the page it came from (1-based).
final class PageSnippet extends Equatable {
  const PageSnippet(this.pageNumber, this.text);

  final int pageNumber;
  final String text;

  @override
  List<Object?> get props => [pageNumber, text];
}

final class KeyPoints extends Equatable {
  const KeyPoints({required this.points, required this.keywords});

  /// The chosen sentences, in reading order.
  final List<PageSnippet> points;

  /// The most telling words, most important first.
  final List<String> keywords;

  /// Plain text for copying or saving.
  String asText(String title) {
    final buffer = StringBuffer('Key points: $title\n\n');
    for (final point in points) {
      buffer.writeln('• ${point.text} (page ${point.pageNumber})');
    }
    if (keywords.isNotEmpty) {
      buffer
        ..writeln()
        ..writeln('Key words: ${keywords.join(', ')}');
    }
    return buffer.toString();
  }

  @override
  List<Object?> get props => [points, keywords];
}

/// A passage that matches a question, with the words that matched.
final class PassageMatch extends Equatable {
  const PassageMatch(
    this.snippet,
    this.matchedWords,
    this.score, {
    this.questionWords = 0,
  });

  final PageSnippet snippet;
  final Set<String> matchedWords;
  final double score;

  /// How many meaningful words the question had.
  final int questionWords;

  /// True when at most half of the question's words appear here, so the
  /// passage may not answer the question.
  bool get isPartial =>
      matchedWords.length < questionWords &&
      matchedWords.length * 2 <= questionWords;

  @override
  List<Object?> get props => [snippet, matchedWords, score, questionWords];
}

abstract final class TextInsights {
  static final _word = RegExp(r'[\p{L}\p{M}\p{N}]+', unicode: true);

  /// Sentence ends: . ! ? and the Devanagari danda, or line breaks.
  static final _sentenceEnd = RegExp(r'(?<=[.!?।])\s+|\n\s*\n|\n(?=[•\-*\d])');

  /// Common English and Tamil words that say little about the content.
  static const stopWords = {
    'a', 'an', 'and', 'are', 'as', 'at', 'be', 'been', 'but', 'by', 'can',
    'could', 'did', 'do', 'does', 'for', 'from', 'had', 'has', 'have', 'he',
    'her', 'his', 'how', 'i', 'if', 'in', 'into', 'is', 'it', 'its', 'may',
    'me', 'more', 'most', 'my', 'no', 'not', 'of', 'on', 'or', 'our', 'out',
    'over', 'she', 'should', 'so', 'some', 'such', 'than', 'that', 'the',
    'their', 'them', 'then', 'there', 'these', 'they', 'this', 'those', 'to',
    'up', 'us', 'was', 'we', 'were', 'what', 'when', 'where', 'which', 'who',
    'whom', 'why', 'will', 'with', 'would', 'you', 'your', 'all', 'also',
    'any', 'each', 'other', 'very', 'just', 'about', 'after', 'before',
    'only', 'own', 'same', 'both', 'being', 'am', 'here', 'tell', 'please',
    'show', 'find', 'give', 'get', 'got', 'per', 'much', 'many', 'whose',
    'know', 'want',
    // Tamil
    'ஒரு', 'மற்றும்', 'இந்த', 'அந்த', 'என்று', 'என', 'உள்ள', 'இது', 'அது',
    'அவர்', 'அவர்கள்', 'நான்', 'நாங்கள்', 'நீங்கள்', 'இல்லை', 'உண்டு',
    'மேலும்', 'போன்ற', 'எந்த', 'என்ன', 'எப்படி', 'ஏன்', 'எங்கே', 'எப்போது',
    'ஆனால்', 'அல்லது', 'கூட', 'தான்', 'வேண்டும்', 'இருந்து', 'வரை',
  };

  /// Words of [text], lower-cased, without stop words or 1-letter words.
  static List<String> terms(String text) => [
    for (final m in _word.allMatches(text.toLowerCase()))
      if (m[0]!.length > 1 && !stopWords.contains(m[0])) _stem(m[0]!),
  ];

  /// A light English stemmer, so "invoices" matches "invoice". Other
  /// scripts are matched by prefix instead (see [_matches]).
  static String _stem(String word) {
    if (!RegExp(r'^[a-z]+$').hasMatch(word) || word.length < 5) return word;
    for (final suffix in [
      'ations',
      'ation',
      'ings',
      'ing',
      'ies',
      'ed',
      'es',
      's',
    ]) {
      if (word.endsWith(suffix) && word.length - suffix.length >= 3) {
        final base = word.substring(0, word.length - suffix.length);
        return suffix == 'ies' ? '${base}y' : base;
      }
    }
    return word;
  }

  /// Sentences of [page], tidied, keeping those of a useful length.
  static List<String> sentences(String page) {
    final out = <String>[];
    for (final block in _blocks(page)) {
      if (block.heading) continue;
      for (final raw in block.text.split(_sentenceEnd)) {
        final text = raw.replaceAll(RegExp(r'\s+'), ' ').trim();
        final words = _word.allMatches(text).length;
        if (words >= 4 && words <= 80) out.add(text);
      }
    }
    return out;
  }

  static final _endsSentence = RegExp(r'[.!?:;।]$');

  /// Joins wrapped lines back into paragraphs, and marks short lines with
  /// no end punctuation (headings, labels, page numbers) as headings.
  static List<({String text, bool heading})> _blocks(String page) {
    final blocks = <({String text, bool heading})>[];
    final current = StringBuffer();
    void flush() {
      if (current.isNotEmpty) {
        blocks.add((text: current.toString(), heading: false));
      }
      current.clear();
    }

    for (final raw in page.split('\n')) {
      final line = raw.trim();
      if (line.isEmpty) {
        flush();
        continue;
      }
      final short = _word.allMatches(line).length <= 8;
      if (short && !_endsSentence.hasMatch(line)) {
        flush();
        blocks.add((text: line, heading: true));
        continue;
      }
      if (current.isNotEmpty) current.write(' ');
      current.write(line);
      if (short) flush();
    }
    flush();
    return blocks;
  }

  /// The most important sentences of [pages], by how many distinctive
  /// words they hold (TF-IDF), with a small bonus for the start of the
  /// document. Near-duplicates are skipped.
  static KeyPoints keyPoints(List<String> pages, {int? maxPoints}) {
    final all = <PageSnippet>[];
    for (var i = 0; i < pages.length; i++) {
      for (final s in sentences(pages[i])) {
        all.add(PageSnippet(i + 1, s));
      }
    }
    if (all.isEmpty) return const KeyPoints(points: [], keywords: []);

    final sentenceTerms = [for (final s in all) terms(s.text)];
    final tf = <String, int>{};
    final df = <String, int>{};
    for (final list in sentenceTerms) {
      for (final t in list) {
        tf[t] = (tf[t] ?? 0) + 1;
      }
      for (final t in list.toSet()) {
        df[t] = (df[t] ?? 0) + 1;
      }
    }
    final n = all.length;
    double weight(String t) =>
        (1 + math.log(tf[t]!)) * math.log(1 + n / df[t]!);

    final scores = <double>[];
    for (var i = 0; i < n; i++) {
      final unique = sentenceTerms[i].toSet();
      if (unique.isEmpty) {
        scores.add(0);
        continue;
      }
      final sum = unique.fold<double>(0, (a, t) => a + weight(t));
      final position = 1 + 0.25 * (1 - i / n);
      scores.add(sum / math.sqrt(unique.length + 4) * position);
    }

    final limit = maxPoints ?? (n * 0.15).round().clamp(3, 10);
    final order = List.generate(n, (i) => i)
      ..sort((a, b) => scores[b].compareTo(scores[a]));
    final chosen = <int>[];
    for (final i in order) {
      if (chosen.length >= limit || scores[i] <= 0) break;
      final terms = sentenceTerms[i].toSet();
      final duplicate = chosen.any((j) {
        final other = sentenceTerms[j].toSet();
        final union = terms.union(other).length;
        return union > 0 && terms.intersection(other).length / union > 0.6;
      });
      if (!duplicate) chosen.add(i);
    }
    chosen.sort();

    // Key words: frequent and distinctive, at least twice in the text,
    // shown as the word most often written (not its stem).
    final written = <String, Map<String, int>>{};
    for (final s in all) {
      for (final m in _word.allMatches(s.text.toLowerCase())) {
        final word = m[0]!;
        if (word.length < 2 || stopWords.contains(word)) continue;
        final forms = written.putIfAbsent(_stem(word), () => {});
        forms[word] = (forms[word] ?? 0) + 1;
      }
    }
    String display(String stem) {
      final forms = written[stem];
      if (forms == null || forms.isEmpty) return stem;
      return (forms.entries.toList()..sort((a, b) {
            final byCount = b.value.compareTo(a.value);
            return byCount != 0
                ? byCount
                : a.key.length.compareTo(b.key.length);
          }))
          .first
          .key;
    }

    final keywords =
        (tf.keys
                .where(
                  (t) => tf[t]! >= 2 && t.length > 2 && !_digits.hasMatch(t),
                )
                .toList()
              ..sort(
                (a, b) => (weight(b) * tf[b]!).compareTo(weight(a) * tf[a]!),
              ))
            .take(8)
            .map(display)
            .toList();

    return KeyPoints(
      points: [for (final i in chosen) all[i]],
      keywords: keywords,
    );
  }

  static final _latin = RegExp(r'^[a-z0-9]+$');

  /// Pieces of numbers, such as the "000" of 1,20,000.00, are not words.
  static final _digits = RegExp(r'^\p{N}+$', unicode: true);

  /// Whether a word of the text answers a word of the question: the same
  /// word, a longer form of it ("invoice" → "invoiced"), or, for scripts
  /// like Tamil whose endings change (சம்பளம் → சம்பளத்தை), a long enough
  /// shared start.
  static bool _matches(String passageTerm, String queryTerm) {
    if (passageTerm == queryTerm) return true;
    if (queryTerm.length >= 3 && passageTerm.startsWith(queryTerm)) {
      return true;
    }
    if (passageTerm.length >= 3 &&
        queryTerm.length > passageTerm.length &&
        queryTerm.startsWith(passageTerm) &&
        queryTerm.length - passageTerm.length <= 3) {
      return true;
    }
    if (_latin.hasMatch(queryTerm) ||
        queryTerm.length < 4 ||
        passageTerm.length < 4) {
      return false;
    }
    final shorter = math.min(queryTerm.length, passageTerm.length);
    var common = 0;
    while (common < shorter &&
        queryTerm.codeUnitAt(common) == passageTerm.codeUnitAt(common)) {
      common++;
    }
    return common >= 3 && common >= shorter - 2;
  }
}

/// Passages of a document (about three sentences each, overlapping by
/// one), ready to rank against questions with BM25.
final class PassageIndex {
  PassageIndex._(this.passages, this._terms, this._avgLength);

  factory PassageIndex.build(List<String> pages) {
    final passages = <PageSnippet>[];
    for (var i = 0; i < pages.length; i++) {
      final sentences = TextInsights.sentences(pages[i]);
      if (sentences.isEmpty) {
        final text = pages[i].replaceAll(RegExp(r'\s+'), ' ').trim();
        if (text.isNotEmpty) passages.add(PageSnippet(i + 1, text));
        continue;
      }
      for (var start = 0; start < sentences.length; start += 2) {
        final end = math.min(start + 3, sentences.length);
        passages.add(
          PageSnippet(i + 1, sentences.sublist(start, end).join(' ')),
        );
        if (end == sentences.length) break;
      }
    }
    final terms = [for (final p in passages) TextInsights.terms(p.text)];
    final total = terms.fold<int>(0, (a, t) => a + t.length);
    return PassageIndex._(
      passages,
      terms,
      passages.isEmpty ? 1 : math.max(1, total / passages.length),
    );
  }

  final List<PageSnippet> passages;
  final List<List<String>> _terms;
  final double _avgLength;

  bool get isEmpty => passages.isEmpty;

  /// The best [limit] passages for [question], best first. Empty when no
  /// word of the question appears.
  List<PassageMatch> search(String question, {int limit = 3}) {
    final query = TextInsights.terms(question).toSet();
    if (query.isEmpty || passages.isEmpty) return const [];
    const k1 = 1.2;
    const b = 0.75;
    final n = passages.length;
    final df = {
      for (final q in query)
        q: _terms
            .where((t) => t.any((w) => TextInsights._matches(w, q)))
            .length,
    };
    final results = <PassageMatch>[];
    for (var i = 0; i < n; i++) {
      final words = _terms[i];
      var score = 0.0;
      final matched = <String>{};
      for (final q in query) {
        final freq = words.where((w) => TextInsights._matches(w, q)).length;
        if (freq == 0) continue;
        matched.add(q);
        final idf = math.log(1 + (n - df[q]! + 0.5) / (df[q]! + 0.5));
        score +=
            idf *
            freq *
            (k1 + 1) /
            (freq + k1 * (1 - b + b * words.length / _avgLength));
      }
      if (score > 0) {
        // Passages that hold more of the question's words come first.
        score *= 1 + matched.length / query.length;
        results.add(
          PassageMatch(
            passages[i],
            matched,
            score,
            questionWords: query.length,
          ),
        );
      }
    }
    results.sort((x, y) => y.score.compareTo(x.score));
    return results.take(limit).toList();
  }

  /// True if a word of [text] matches one of [queryTerms]; for
  /// highlighting.
  static bool wordMatches(String word, Set<String> queryTerms) {
    final terms = TextInsights.terms(word);
    return terms.isNotEmpty &&
        queryTerms.any((q) => TextInsights._matches(terms.first, q));
  }
}
