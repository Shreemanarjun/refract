class HighlightToken {
  const HighlightToken(this.text, this.type);

  final String text;
  final String type;
}

const _mathEnvironments = {
  'math',
  'displaymath',
  'equation',
  'equation*',
  'align',
  'align*',
  'alignat',
  'alignat*',
  'gather',
  'gather*',
  'multline',
  'multline*',
  'flalign',
  'flalign*',
  'eqnarray',
  'eqnarray*',
};

const _citeCommands = {
  'cite',
  'citep',
  'citet',
  'citealp',
  'citealt',
  'citeauthor',
  'citeyear',
  'citeyearpar',
  'autocite',
  'parencite',
  'textcite',
  'footcite',
  'nocite',
};

const _refCommands = {
  'ref',
  'eqref',
  'autoref',
  'pageref',
  'cref',
  'Cref',
  'vref',
  'nameref',
  'label',
};

String highlightClassFor(String type) => 'tok-$type';

List<HighlightToken> highlightLatex(String source) {
  final tokens = <HighlightToken>[];
  var i = 0;
  final n = source.length;
  String? mathDelim;
  String? mathEnv;
  String? pendingArg;

  bool inMath() => mathDelim != null || mathEnv != null;

  void add(String text, String type) {
    if (text.isEmpty) return;
    if (tokens.isNotEmpty && tokens.last.type == type && (type == 'plain' || type == 'math')) {
      final last = tokens.removeLast();
      tokens.add(HighlightToken(last.text + text, type));
    } else {
      tokens.add(HighlightToken(text, type));
    }
  }

  int backslashRun(int index) {
    var count = 0;
    var cursor = index - 1;
    while (cursor >= 0 && source.codeUnitAt(cursor) == 0x5c) {
      count += 1;
      cursor -= 1;
    }
    return count;
  }

  int closingBrace(int openIndex) {
    var depth = 0;
    for (var cursor = openIndex; cursor < n; cursor++) {
      final code = source.codeUnitAt(cursor);
      if (code == 0x5c) {
        cursor += 1;
        continue;
      }
      if (code == 0x7b) depth += 1;
      if (code == 0x7d) {
        depth -= 1;
        if (depth == 0) return cursor;
      }
    }
    return -1;
  }

  while (i < n) {
    final char = source[i];

    if (char == '%' && backslashRun(i).isEven) {
      var end = source.indexOf('\n', i);
      if (end == -1) end = n;
      add(source.substring(i, end), 'comment');
      i = end;
      continue;
    }

    if (char == '\\' && i + 1 < n) {
      final nextCode = source.codeUnitAt(i + 1);
      final isLetter =
          (nextCode >= 0x41 && nextCode <= 0x5a) || (nextCode >= 0x61 && nextCode <= 0x7a) || nextCode == 0x40;
      if (isLetter) {
        var end = i + 1;
        while (end < n) {
          final c = source.codeUnitAt(end);
          final letter = (c >= 0x41 && c <= 0x5a) || (c >= 0x61 && c <= 0x7a) || c == 0x40;
          if (!letter) break;
          end += 1;
        }
        if (end < n && source.codeUnitAt(end) == 0x2a) end += 1;
        final command = source.substring(i, end);
        final bare = command.substring(1).replaceAll('*', '');
        add(command, 'command');
        i = end;

        if (bare == 'begin' || bare == 'end') {
          final whitespace = RegExp(r'^\s*').firstMatch(source.substring(i))!.group(0)!;
          add(whitespace, inMath() ? 'math' : 'plain');
          i += whitespace.length;
          if (i < n && source[i] == '{') {
            final close = closingBrace(i);
            if (close != -1) {
              final envName = source.substring(i + 1, close);
              add('{', 'brace');
              add(envName, 'env');
              add('}', 'brace');
              if (bare == 'begin' && _mathEnvironments.contains(envName)) {
                mathEnv = envName;
              } else if (bare == 'end' && mathEnv == envName) {
                mathEnv = null;
              }
              i = close + 1;
            }
          }
          pendingArg = null;
          continue;
        }

        if (_citeCommands.contains(bare)) pendingArg = 'cite';
        if (_refCommands.contains(bare)) pendingArg = 'ref';
        continue;
      }

      final symbol = source.substring(i, i + 2);
      if (source[i + 1] == '(' || source[i + 1] == '[') {
        if (mathEnv == null) mathDelim = symbol;
        add(symbol, 'math');
        i += 2;
        pendingArg = null;
        continue;
      }
      if (source[i + 1] == ')' || source[i + 1] == ']') {
        final opening = source[i + 1] == ')' ? r'\(' : r'\[';
        if (mathEnv == null && mathDelim == opening) mathDelim = null;
        add(symbol, 'math');
        i += 2;
        pendingArg = null;
        continue;
      }
      add(symbol, 'command');
      i += 2;
      continue;
    }

    if (char == '\$' && mathEnv == null) {
      if (mathDelim == null) {
        final delimiter = i + 1 < n && source[i + 1] == '\$' ? r'$$' : r'$';
        mathDelim = delimiter;
        add(delimiter, 'math');
        i += delimiter.length;
        continue;
      }
      if (mathDelim == '\$' || mathDelim == '\$\$') {
        final delimiter = mathDelim;
        if (source.startsWith(delimiter, i)) {
          mathDelim = null;
          add(delimiter, 'math');
          i += delimiter.length;
          continue;
        }
      }
      add('\$', inMath() ? 'math' : 'plain');
      i += 1;
      continue;
    }

    if (char == '{') {
      add('{', 'brace');
      i += 1;
      if (pendingArg != null) {
        final close = closingBrace(i - 1);
        final type = pendingArg;
        pendingArg = null;
        if (close == -1) {
          add(source.substring(i), type);
          i = n;
        } else {
          add(source.substring(i, close), type);
          add('}', 'brace');
          i = close + 1;
        }
      }
      continue;
    }

    if (char == '}') {
      add('}', 'brace');
      i += 1;
      continue;
    }

    var end = i + 1;
    while (end < n) {
      final c = source[end];
      if (c == '%' || c == '\\' || c == r'$' || c == '{' || c == '}') break;
      end += 1;
    }
    add(source.substring(i, end), inMath() ? 'math' : 'plain');
    i = end;
  }

  return tokens;
}
