import 'models.dart';

class BibEntry {
  const BibEntry({required this.key, required this.type, required this.fields});

  final String key;
  final String type;
  final Map<String, String> fields;

  String get title => fields['title'] ?? '';
  String get year => fields['year'] ?? '';
  String get venue => fields['journal'] ?? fields['booktitle'] ?? fields['publisher'] ?? '';
  String get doi => fields['doi'] ?? '';
  String get author => fields['author'] ?? '';

  List<String> get authors {
    if (author.trim().isEmpty) return const [];
    return author
        .split(RegExp(r'\s+and\s+', caseSensitive: false))
        .map((a) => a.trim())
        .where((a) => a.isNotEmpty)
        .toList();
  }

  String get displayTitle => plainBibText(title);

  String get displayAuthors {
    final list = authors;
    if (list.isEmpty) return 'Unknown author';
    String shortName(String name) {
      final parts = name.split(',').map((p) => p.trim()).where((p) => p.isNotEmpty).toList();
      if (parts.length >= 2) return '${parts[1]} ${parts[0]}'.trim();
      final words = name.trim().split(RegExp(r'\s+'));
      if (words.length <= 1) return name.trim();
      return '${words.first} ${words.last}';
    }

    if (list.length <= 2) return list.map(shortName).join(' & ');
    return '${shortName(list.first)} et al.';
  }
}

String plainBibText(String value) {
  var text = value;
  text = text.replaceAll(RegExp(r'\\(?:textit|textbf|emph|mathrm|textrm|text)\s*\{([^{}]*)\}'), r'$1');
  text = text.replaceAll(r'\&', '&').replaceAll(r'\%', '%').replaceAll(r'\_', '_').replaceAll(r'\#', '#');
  text = text.replaceAll('{', '').replaceAll('}', '').replaceAll('~', ' ');
  return text.replaceAll(RegExp(r'\s+'), ' ').trim();
}

String escapeBibValue(String value) {
  final cleaned = value.replaceAll(RegExp(r'\s+'), ' ').trim();
  return cleaned.replaceAllMapped(RegExp(r'(?<!\\)([&%_#])'), (m) => '\\${m[1]}');
}

String asciiFold(String value) {
  const replacements = {
    'à': 'a', 'á': 'a', 'â': 'a', 'ã': 'a', 'ä': 'a', 'å': 'a', 'ā': 'a', 'ă': 'a', 'ą': 'a',
    'ç': 'c', 'ć': 'c', 'č': 'c', 'ď': 'd', 'đ': 'd',
    'è': 'e', 'é': 'e', 'ê': 'e', 'ë': 'e', 'ē': 'e', 'ė': 'e', 'ę': 'e', 'ě': 'e',
    'ì': 'i', 'í': 'i', 'î': 'i', 'ï': 'i', 'ī': 'i', 'į': 'i',
    'ñ': 'n', 'ń': 'n', 'ň': 'n', 'ò': 'o', 'ó': 'o', 'ô': 'o', 'õ': 'o', 'ö': 'o', 'ø': 'o', 'ō': 'o', 'ő': 'o',
    'ř': 'r', 'ś': 's', 'š': 's', 'ß': 'ss', 'ť': 't', 'ù': 'u', 'ú': 'u', 'û': 'u', 'ü': 'u', 'ū': 'u', 'ů': 'u', 'ű': 'u',
    'ý': 'y', 'ÿ': 'y', 'ź': 'z', 'ż': 'z', 'ž': 'z', 'æ': 'ae', 'œ': 'oe', 'ł': 'l',
  };
  final lower = value.toLowerCase();
  final out = StringBuffer();
  for (final rune in lower.runes) {
    final ch = String.fromCharCode(rune);
    final mapped = replacements[ch];
    if (mapped != null) {
      out.write(mapped);
    } else if (RegExp(r'[a-z0-9]').hasMatch(ch)) {
      out.write(ch);
    }
  }
  return out.toString();
}

const _stopWords = {
  'a', 'an', 'and', 'are', 'as', 'at', 'be', 'by', 'for', 'from', 'in', 'into', 'is', 'it', 'of', 'on', 'or', 'the',
  'to', 'toward', 'towards', 'using', 'via', 'with',
};

String generateCitationKey({required String author, required String year, required String title, Set<String> taken = const {}}) {
  final firstAuthor = author.split(RegExp(r'\s+and\s+', caseSensitive: false)).first.trim();
  String family;
  if (firstAuthor.contains(',')) {
    family = firstAuthor.split(',').first;
  } else {
    final words = firstAuthor.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    family = words.isEmpty ? '' : words.last;
  }
  final familyPart = asciiFold(family).replaceAll(RegExp(r'[^a-z]'), '');
  final yearPart = RegExp(r'\d{4}').firstMatch(year)?.group(0) ?? 'nd';
  String titleWord = 'paper';
  for (final raw in asciiFold(title).split(RegExp(r'[^a-z0-9]+'))) {
    if (raw.length > 2 && !_stopWords.contains(raw)) {
      titleWord = raw;
      break;
    }
  }
  final base = '${familyPart.isEmpty ? 'anon' : familyPart}$yearPart$titleWord';
  if (!taken.contains(base)) return base;
  for (var i = 0; i < 26; i++) {
    final suffix = String.fromCharCode(98 + i);
    final candidate = '$base$suffix';
    if (!taken.contains(candidate)) return candidate;
  }
  var counter = 2;
  while (taken.contains('$base-$counter')) {
    counter += 1;
  }
  return '$base-$counter';
}

String formatBibEntry(BibEntry entry) {
  final buffer = StringBuffer('@${entry.type}{${entry.key},\n');
  const preferredOrder = ['author', 'title', 'journal', 'booktitle', 'year', 'volume', 'number', 'pages', 'publisher', 'doi', 'url'];
  final keys = <String>[];
  for (final key in preferredOrder) {
    if (entry.fields.containsKey(key)) keys.add(key);
  }
  for (final key in entry.fields.keys) {
    if (!keys.contains(key)) keys.add(key);
  }
  for (final key in keys) {
    final value = entry.fields[key] ?? '';
    buffer.writeln('  $key = {$value},');
  }
  buffer.write('}');
  return buffer.toString();
}

List<BibEntry> parseBibtex(String source) {
  final entries = <BibEntry>[];
  final header = RegExp(r'@([A-Za-z]+)\s*([{(])');
  var position = 0;
  while (position < source.length) {
    final match = header.allMatches(source, position).firstOrNull;
    if (match == null) break;
    final type = match.group(1)!.toLowerCase();
    final open = match.group(2)!;
    final close = open == '{' ? '}' : ')';
    final openIndex = match.end - 1;
    final closeIndex = _findMatching(source, openIndex, open, close);
    if (closeIndex == -1) break;
    final body = source.substring(openIndex + 1, closeIndex);
    position = closeIndex + 1;
    if (type == 'comment' || type == 'preamble' || type == 'string') continue;
    final entry = _parseEntryBody(type, body);
    if (entry != null) entries.add(entry);
  }
  return entries;
}

int _findMatching(String source, int openIndex, String open, String close) {
  var depth = 0;
  var quote = false;
  for (var i = openIndex; i < source.length; i++) {
    final ch = source[i];
    if (ch == '\\') {
      i += 1;
      continue;
    }
    if (open == '{' && ch == '"') quote = !quote;
    if (quote) continue;
    if (ch == open) depth += 1;
    if (ch == close) {
      depth -= 1;
      if (depth == 0) return i;
    }
  }
  return -1;
}

BibEntry? _parseEntryBody(String type, String body) {
  final comma = body.indexOf(',');
  if (comma == -1) return null;
  final key = body.substring(0, comma).trim();
  if (key.isEmpty) return null;
  final fields = <String, String>{};
  final fieldName = RegExp(r'[A-Za-z][A-Za-z0-9_\-]*');
  var i = comma + 1;
  while (i < body.length) {
    while (i < body.length && RegExp(r'[\s,]').hasMatch(body[i])) {
      i += 1;
    }
    if (i >= body.length) break;
    final nameMatch = fieldName.matchAsPrefix(body, i);
    if (nameMatch == null) {
      final nextComma = body.indexOf(',', i);
      if (nextComma == -1) break;
      i = nextComma + 1;
      continue;
    }
    final name = nameMatch.group(0)!.toLowerCase();
    i = nameMatch.end;
    while (i < body.length && body[i].trim().isEmpty) {
      i += 1;
    }
    if (i >= body.length || body[i] != '=') {
      final nextComma = body.indexOf(',', i);
      if (nextComma == -1) break;
      i = nextComma + 1;
      continue;
    }
    i += 1;
    while (i < body.length && body[i].trim().isEmpty) {
      i += 1;
    }
    if (i >= body.length) break;
    String value;
    if (body[i] == '{') {
      final close = _findBracedValue(body, i);
      if (close == -1) {
        value = body.substring(i + 1).trim();
        i = body.length;
      } else {
        value = body.substring(i + 1, close);
        i = close + 1;
      }
    } else if (body[i] == '"') {
      var end = i + 1;
      var braces = 0;
      while (end < body.length) {
        final ch = body[end];
        if (ch == '\\') {
          end += 2;
          continue;
        }
        if (ch == '{') braces += 1;
        if (ch == '}') braces -= 1;
        if (ch == '"' && braces <= 0) break;
        end += 1;
      }
      value = body.substring(i + 1, end.clamp(i + 1, body.length));
      i = (end + 1).clamp(0, body.length);
    } else {
      var end = i;
      while (end < body.length && body[end] != ',') {
        end += 1;
      }
      value = body.substring(i, end).trim();
      i = end;
    }
    fields[name] = _cleanFieldValue(value);
    while (i < body.length && body[i].trim().isEmpty) {
      i += 1;
    }
    if (i < body.length && body[i] == ',') i += 1;
  }
  return BibEntry(key: key, type: type, fields: fields);
}

int _findBracedValue(String body, int openIndex) {
  var depth = 0;
  for (var i = openIndex; i < body.length; i++) {
    final ch = body[i];
    if (ch == '\\') {
      i += 1;
      continue;
    }
    if (ch == '{') depth += 1;
    if (ch == '}') {
      depth -= 1;
      if (depth == 0) return i;
    }
  }
  return -1;
}

String _cleanFieldValue(String value) {
  var result = value.replaceAll(RegExp(r'\s+'), ' ').trim();
  while (result.length >= 2 && result.startsWith('{') && result.endsWith('}')) {
    final inner = result.substring(1, result.length - 1);
    if (_isWrappedBySingleBraces(inner)) {
      result = inner.trim();
    } else {
      break;
    }
  }
  return result;
}

bool _isWrappedBySingleBraces(String inner) {
  var depth = 0;
  for (var i = 0; i < inner.length; i++) {
    final ch = inner[i];
    if (ch == '\\') {
      i += 1;
      continue;
    }
    if (ch == '{') depth += 1;
    if (ch == '}') {
      depth -= 1;
      if (depth < 0) return false;
    }
  }
  return depth == 0;
}

List<BibEntry> projectBibEntries(Project project) {
  final entries = <BibEntry>[];
  final seen = <String>{};
  for (final file in project.sortedFiles) {
    if (file.isBinary || !file.path.isBibFile) continue;
    for (final entry in parseBibtex(file.content)) {
      if (seen.add(entry.key)) entries.add(entry);
    }
  }
  return entries;
}

Set<String> projectCitationKeys(Project project) => projectBibEntries(project).map((e) => e.key).toSet();

Set<String> projectLabels(Project project) {
  final labels = <String>{};
  final pattern = RegExp(r'\\label\{([^}]+)\}');
  for (final file in project.files.values) {
    if (file.isBinary || !file.path.isTexFile) continue;
    for (final match in pattern.allMatches(file.content)) {
      labels.add(match.group(1)!.trim());
    }
  }
  return labels;
}
