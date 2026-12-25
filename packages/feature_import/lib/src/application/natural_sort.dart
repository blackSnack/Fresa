import 'package:path/path.dart' as p;

/// Human-friendly natural filename sorting (`Ep2 < Ep10`, `S01E02 < S01E10`).
final class NaturalSort {
  NaturalSort._();

  static final RegExp _chunkPattern = RegExp(r'(\d+|\D+)');

  /// Compares [a] and [b] splitting digit runs vs non-digit runs.
  static int compare(String a, String b) {
    final chunksA = _chunkPattern.allMatches(a).map((m) => m.group(0)!).toList();
    final chunksB = _chunkPattern.allMatches(b).map((m) => m.group(0)!).toList();

    final count =
        chunksA.length < chunksB.length ? chunksA.length : chunksB.length;
    for (var i = 0; i < count; i++) {
      final ca = chunksA[i];
      final cb = chunksB[i];
      final na = int.tryParse(ca);
      final nb = int.tryParse(cb);
      if (na != null && nb != null) {
        final cmp = na.compareTo(nb);
        if (cmp != 0) return cmp;
        // If numeric value is identical (`02` vs `2`), prefer shorter token cleanly.
        final lenCmp = ca.length.compareTo(cb.length);
        if (lenCmp != 0) return lenCmp;
      } else {
        final cmp = ca.toLowerCase().compareTo(cb.toLowerCase());
        if (cmp != 0) return cmp;
      }
    }
    return chunksA.length.compareTo(chunksB.length);
  }

  /// Derives a pre-filled virtual series title from folder name or episode stems.
  static String inferSeriesTitle(
    List<String> fileNames, {
    String? folderName,
  }) {
    final cleanFolder = folderName?.trim() ?? '';
    if (cleanFolder.isNotEmpty) return cleanFolder;
    if (fileNames.isEmpty) return '新建虚拟剧集';

    final stems = fileNames
        .map((n) => p.basenameWithoutExtension(n).trim())
        .where((s) => s.isNotEmpty)
        .toList(growable: false);
    if (stems.isEmpty) return '新建虚拟剧集';

    var prefix = stems.first;
    for (var i = 1; i < stems.length; i++) {
      final s = stems[i];
      var matchLen = 0;
      final limit = prefix.length < s.length ? prefix.length : s.length;
      while (matchLen < limit &&
          prefix[matchLen].toLowerCase() == s[matchLen].toLowerCase()) {
        matchLen++;
      }
      prefix = prefix.substring(0, matchLen);
    }

    final trimmed = prefix
        .replaceAll(RegExp(r'[\s._-]+$'), '')
        .replaceAll(
          RegExp(r'(?:S\d+E\d*|Ep\d*|E\d*)$', caseSensitive: false),
          '',
        )
        .trim();
    return trimmed.isNotEmpty ? trimmed : stems.first;
  }
}
