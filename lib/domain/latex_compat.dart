/// pdfLaTeX compatibility helpers.
///
/// Siglum's browser build of XeLaTeX currently cannot initialize its font
/// database (`internal error; cannot read font names`). Rather than failing
/// documents that use XeLaTeX-only font setup, Refract can strip that setup
/// and compile with pdfLaTeX, which supports the vast majority of LaTeX
/// documents once `fontspec`/`unicode-math` declarations are removed.
class LatexCompatResult {
  const LatexCompatResult({
    required this.source,
    this.removedPackages = const [],
    this.removedOptions = const [],
    this.removedCommands = 0,
    this.unicodeReplacements = 0,
    this.patchedItemize = false,
    this.injectedLatinModern = false,
  });

  final String source;
  final List<String> removedPackages;
  final List<String> removedOptions;
  final int removedCommands;
  final int unicodeReplacements;
  final bool patchedItemize;
  final bool injectedLatinModern;

  bool get changed =>
      removedPackages.isNotEmpty ||
      removedOptions.isNotEmpty ||
      removedCommands > 0 ||
      unicodeReplacements > 0 ||
      patchedItemize ||
      injectedLatinModern;

  String get summary {
    final parts = <String>[];
    if (removedPackages.isNotEmpty) parts.add('removed ${removedPackages.toSet().join(', ')}');
    if (removedOptions.isNotEmpty) parts.add('removed babel ${removedOptions.toSet().join(', ')}');
    if (removedCommands > 0) parts.add('$removedCommands font/language command${removedCommands == 1 ? '' : 's'}');
    if (injectedLatinModern) parts.add('switched to Latin Modern fonts');
    if (patchedItemize) parts.add('mapped itemize bullets to math symbols');
    if (unicodeReplacements > 0) parts.add('$unicodeReplacements Unicode symbol${unicodeReplacements == 1 ? '' : 's'}');
    return parts.join(', ');
  }
}

/// Packages that only work with XeLaTeX/LuaLaTeX and stop pdfLaTeX.
const _xelatexOnlyPackages = {
  'fontspec',
  'unicode-math',
  'polyglossia',
  'xeCJK',
  'xeCJKfntef',
  'mathspec',
};

/// Font packages whose Type 1/TFM files are not shipped in Siglum's browser
/// TeX Live subset (each one fails with "Metric (TFM) file not found" or a
/// missing Type 1 font). They are dropped and Latin Modern is loaded instead so
/// the document still compiles. Font packages that do work in the bundle
/// (lmodern, lmodern variants, TeX Gyre `tg*`, libertine/libertinus,
/// ebgaramond, kpfonts, stix2, mlmodern, courier, fontawesome5, pifont) are
/// intentionally not listed here.
const _unsupportedFontPackages = {
  'mathptmx',
  'mathptm',
  'mathpazo',
  'mathpple',
  'mathdesign',
  'times',
  'helvet',
  'newtx',
  'newtxtext',
  'newtxmath',
  'newpx',
  'newpxtext',
  'newpxmath',
  'txfonts',
  'pxfonts',
  'XCharter',
  'xcharter',
  'charter',
  'fourier',
  'fouriernc',
  'utopia',
  'bookman',
  'newcent',
  'cmbright',
  'arev',
  'kerkis',
  'anttor',
  'antt',
  'sourcesanspro',
  'roboto',
  'noto',
  'opensans',
  'fira',
  'lato',
  'raleway',
  'cochineal',
  'crimson',
  'gentium',
  'gentiumbook',
};

/// Commands that configure fonts/languages through fontspec, polyglossia or xeCJK.
const _xelatexOnlyCommands = {
  'setmainfont',
  'setsansfont',
  'setmonofont',
  'setmathfont',
  'setmathrm',
  'setboldmathrm',
  'setromanfont',
  'setmathsf',
  'setmathtt',
  'defaultfontfeatures',
  'defaultCJKfontfeatures',
  'fontspec',
  'newfontfamily',
  'newfontface',
  'newunicodefont',
  'addfontfeature',
  'addfontfeatures',
  'setdefaultlanguage',
  'setotherlanguage',
  'setotherlanguages',
  'setmainlanguage',
  'babelfont',
  'babelprovide',
  'setCJKmainfont',
  'setCJKsansfont',
  'setCJKmonofont',
  'setCJKfamilyfont',
  'newCJKfontfamily',
};

final _xelatexIndicator = RegExp(
  r'\\(?:usepackage|RequirePackage)(?:\[[^\]]*\])?\{[^}]*(?:fontspec|unicode-math|polyglossia|xeCJK|mathspec)[^}]*\}'
  r'|\\(?:setmainfont|setsansfont|setmonofont|setmathfont|setromanfont|setmathrm|newfontfamily|newfontface|fontspec|defaultfontfeatures|babelfont|babelprovide)\b'
  r'|\\usepackage\s*\[[^\]]*\bbidi\s*=[^\]]*\]\s*\{[^}]*\bbabel\b',
);

bool needsXelatexCompatibility(String source) => _xelatexIndicator.hasMatch(source);

const _unicodeReplacements = <String, String>{
  'α': r'\ensuremath{\alpha}',
  'β': r'\ensuremath{\beta}',
  'γ': r'\ensuremath{\gamma}',
  'δ': r'\ensuremath{\delta}',
  'ε': r'\ensuremath{\epsilon}',
  'ζ': r'\ensuremath{\zeta}',
  'η': r'\ensuremath{\eta}',
  'θ': r'\ensuremath{\theta}',
  'ι': r'\ensuremath{\iota}',
  'κ': r'\ensuremath{\kappa}',
  'λ': r'\ensuremath{\lambda}',
  'μ': r'\ensuremath{\mu}',
  'ν': r'\ensuremath{\nu}',
  'ξ': r'\ensuremath{\xi}',
  'π': r'\ensuremath{\pi}',
  'ρ': r'\ensuremath{\rho}',
  'σ': r'\ensuremath{\sigma}',
  'τ': r'\ensuremath{\tau}',
  'φ': r'\ensuremath{\phi}',
  'χ': r'\ensuremath{\chi}',
  'ψ': r'\ensuremath{\psi}',
  'ω': r'\ensuremath{\omega}',
  'Γ': r'\ensuremath{\Gamma}',
  'Δ': r'\ensuremath{\Delta}',
  'Θ': r'\ensuremath{\Theta}',
  'Λ': r'\ensuremath{\Lambda}',
  'Ξ': r'\ensuremath{\Xi}',
  'Π': r'\ensuremath{\Pi}',
  'Σ': r'\ensuremath{\Sigma}',
  'Φ': r'\ensuremath{\Phi}',
  'Ψ': r'\ensuremath{\Psi}',
  'Ω': r'\ensuremath{\Omega}',
  '≤': r'\ensuremath{\leq}',
  '≥': r'\ensuremath{\geq}',
  '≠': r'\ensuremath{\neq}',
  '≈': r'\ensuremath{\approx}',
  '≡': r'\ensuremath{\equiv}',
  '∈': r'\ensuremath{\in}',
  '∉': r'\ensuremath{\notin}',
  '⊂': r'\ensuremath{\subset}',
  '⊆': r'\ensuremath{\subseteq}',
  '∪': r'\ensuremath{\cup}',
  '∩': r'\ensuremath{\cap}',
  '→': r'\ensuremath{\rightarrow}',
  '←': r'\ensuremath{\leftarrow}',
  '↔': r'\ensuremath{\leftrightarrow}',
  '⇒': r'\ensuremath{\Rightarrow}',
  '⇔': r'\ensuremath{\Leftrightarrow}',
  '∞': r'\ensuremath{\infty}',
  '∑': r'\ensuremath{\sum}',
  '∏': r'\ensuremath{\prod}',
  '∫': r'\ensuremath{\int}',
  '√': r'\ensuremath{\sqrt{}}',
  '∂': r'\ensuremath{\partial}',
  '∇': r'\ensuremath{\nabla}',
  '±': r'\ensuremath{\pm}',
  '×': r'\ensuremath{\times}',
  '÷': r'\ensuremath{\div}',
  '·': r'\ensuremath{\cdot}',
  '−': r'\ensuremath{-}',
  '∉': r'\ensuremath{\notin}',
  '\u00a0': '~',
  '\u2013': '--',
  '\u2014': '---',
  '\u2018': '`',
  '\u2019': "'",
  '\u201c': '``',
  '\u201d': "''",
  '\u2026': r'\ldots{}',
};

int _findClosing(String source, int openIndex, String open, String close) {
  var depth = 0;
  for (var i = openIndex; i < source.length; i++) {
    final ch = source[i];
    if (ch == r'\') {
      i += 1;
      continue;
    }
    if (ch == open) depth += 1;
    if (ch == close) {
      depth -= 1;
      if (depth == 0) return i;
    }
  }
  return -1;
}

String _stripXelatexPackages(String source, List<String> removed) {
  final command = RegExp(r'\\(?:usepackage|RequirePackage)(\s*\[[^\]]*\])?\s*\{([^}]*)\}');
  return source.replaceAllMapped(command, (match) {
    final options = match.group(1) ?? '';
    final packages = match.group(2)!.split(',').map((p) => p.trim()).where((p) => p.isNotEmpty).toList();
    final kept = <String>[];
    for (final package in packages) {
      if (_xelatexOnlyPackages.contains(package) || _unsupportedFontPackages.contains(package)) {
        removed.add(package);
      } else {
        kept.add(package);
      }
    }
    if (kept.length == packages.length) return match.group(0)!;
    if (kept.isEmpty) return '';
    return '\\usepackage$options{${kept.join(',')}}';
  });
}

bool _loadsPackage(String source, String name) {
  final command = RegExp(r'\\(?:usepackage|RequirePackage)(?:\s*\[[^\]]*\])?\s*\{([^}]*)\}');
  for (final match in command.allMatches(source)) {
    final packages = match.group(1)!.split(',').map((p) => p.trim());
    if (packages.contains(name)) return true;
  }
  return false;
}

String _injectBeforeDocument(String source, String block) {
  final index = source.indexOf(r'\begin{document}');
  if (index == -1) return source;
  return source.replaceRange(index, index, '$block\n');
}

String _sanitizeBabelOptions(String source, List<String> removedOptions) {
  final command = RegExp(r'\\(?:usepackage|RequirePackage)(\s*\[([^\]]*)\])?\s*\{([^}]*)\}');
  return source.replaceAllMapped(command, (match) {
    final rawOptions = match.group(2);
    if (rawOptions == null) return match.group(0)!;
    final packages = match.group(3)!.split(',').map((p) => p.trim()).toList();
    if (!packages.contains('babel')) return match.group(0)!;
    final options = rawOptions.split(',').map((o) => o.trim()).where((o) => o.isNotEmpty).toList();
    final kept = <String>[];
    for (final option in options) {
      final lower = option.toLowerCase();
      if (lower.startsWith('bidi=')) {
        if (lower != 'bidi=default') removedOptions.add(option);
      } else {
        kept.add(option);
      }
    }
    if (kept.length == options.length) return match.group(0)!;
    final sanitized = kept.isEmpty ? '' : '[${kept.join(', ')}]';
    return '\\usepackage$sanitized{${packages.join(', ')}}';
  });
}

/// pdfTeX in the browser bundle lacks the Text Companion fonts (`tcrm*`), so
/// the default `itemize` bullets fail with "Font tcrm1095 not found". Map the
/// four default bullet labels to math symbols that ship with Computer Modern.
const String _itemizeBulletFix = r'''\renewcommand{\labelitemi}{\ensuremath{\bullet}}
\renewcommand{\labelitemii}{\ensuremath{\circ}}
\renewcommand{\labelitemiii}{\ensuremath{\ast}}
\renewcommand{\labelitemiv}{\ensuremath{\cdot}}''';

bool needsItemizeBulletFix(String source) =>
    source.contains(r'\begin{itemize}') &&
    source.contains(r'\begin{document}') &&
    !source.contains(r'\labelitemi}{\ensuremath{\bullet}}');

String _injectItemizeBulletFix(String source) {
  if (!needsItemizeBulletFix(source)) return source;
  final docIndex = source.indexOf(r'\begin{document}');
  return source.replaceRange(docIndex, docIndex, '$_itemizeBulletFix\n');
}

String _stripXelatexCommands(String source, List<String> removedCommands) {
  final command = RegExp(r'\\([A-Za-z@]+)');
  final buffer = StringBuffer();
  var cursor = 0;
  while (cursor < source.length) {
    final match = command.firstMatch(source.substring(cursor));
    if (match == null) {
      buffer.write(source.substring(cursor));
      break;
    }
    final start = cursor + match.start;
    final name = match.group(1)!;
    if (!_xelatexOnlyCommands.contains(name)) {
      buffer.write(source.substring(cursor, cursor + match.end));
      cursor += match.end;
      continue;
    }
    buffer.write(source.substring(cursor, start));
    var end = cursor + match.end;
    // Consume an optional control-sequence argument (\newfontfamily\foo{...}),
    // followed by any optional [..] and mandatory {..} groups (with nesting).
    var scan = end;
    while (scan < source.length) {
      final ch = source[scan];
      if (ch == ' ' || ch == '\t') {
        scan += 1;
        continue;
      }
      if (ch == r'\') {
        final cs = RegExp(r'\\[A-Za-z@]+').matchAsPrefix(source, scan);
        if (cs == null) break;
        scan = cs.end;
        end = scan;
        continue;
      }
      if (ch == '[') {
        final close = _findClosing(source, scan, '[', ']');
        if (close == -1) break;
        scan = close + 1;
        end = scan;
        continue;
      }
      if (ch == '{') {
        final close = _findClosing(source, scan, '{', '}');
        if (close == -1) break;
        scan = close + 1;
        end = scan;
        continue;
      }
      break;
    }
    removedCommands.add(name);
    cursor = end;
  }
  return buffer.toString();
}

/// Rewrites a XeLaTeX-leaning source file so pdfLaTeX can compile it.
LatexCompatResult makePdfLatexCompatible(String source) {
  final removedPackages = <String>[];
  final removedOptions = <String>[];
  final removedCommands = <String>[];
  var text = _stripXelatexPackages(source, removedPackages);
  text = _sanitizeBabelOptions(text, removedOptions);
  text = _stripXelatexCommands(text, removedCommands);
  var replacements = 0;
  final buffer = StringBuffer();
  for (final rune in text.runes) {
    final ch = String.fromCharCode(rune);
    final replacement = _unicodeReplacements[ch];
    if (replacement != null) {
      buffer.write(replacement);
      replacements += 1;
    } else {
      buffer.write(ch);
    }
  }
  // Tidy up lines that only held a removed command, collapsing 3+ blank lines.
  var cleaned = buffer.toString().replaceAll(RegExp(r'[ \t]+\n'), '\n').replaceAll(RegExp(r'\n{4,}'), '\n\n');
  final removedUnsupportedFont = removedPackages.any(_unsupportedFontPackages.contains);
  final classNeedsLatinModern = RegExp(r'\\documentclass(?:\[[^\]]*\])?\{elsarticle\}').hasMatch(cleaned);
  final needsLatinModern =
      removedUnsupportedFont ||
      _loadsPackage(cleaned, 'fontenc') ||
      _loadsPackage(cleaned, 'textcomp') ||
      classNeedsLatinModern;
  final injectedLatinModern = needsLatinModern && !_loadsPackage(cleaned, 'lmodern');
  if (injectedLatinModern) {
    cleaned = _injectBeforeDocument(cleaned, r'\usepackage{lmodern}');
  }
  final patchedItemize = needsItemizeBulletFix(cleaned);
  if (patchedItemize) cleaned = _injectItemizeBulletFix(cleaned);
  return LatexCompatResult(
    source: cleaned,
    removedPackages: removedPackages,
    removedOptions: removedOptions,
    removedCommands: removedCommands.length,
    unicodeReplacements: replacements,
    patchedItemize: patchedItemize,
    injectedLatinModern: injectedLatinModern,
  );
}

/// True when pdfTeX failed because the browser bundle lacks the Text Companion
/// font used by default list bullets (for example `tcrm1095`).
bool isMissingTextCompanionFontFailure({required String error, required String log}) {
  final combined = '$error\n$log';
  return RegExp(r'(?:file|Font)\s+tcrm\d+').hasMatch(combined);
}

/// True when a pdfLaTeX failure is one the font/list compatibility shim can
/// repair (missing Text Companion / EC / Type 1 fonts, or an unavailable font
/// package). Used to decide whether an explicit pdfLaTeX compile should retry
/// with `makePdfLatexCompatible`.
bool needsPdfLatexCompatRetry({required String error, required String log}) {
  if (isMissingTextCompanionFontFailure(error: error, log: log)) return true;
  final combined = '$error\n$log';
  return combined.contains('Metric (TFM) file not found') ||
      combined.contains('cannot open Type 1 font file') ||
      combined.contains('Font ecrm') ||
      combined.contains('Font lmr') ||
      RegExp(r'Font [A-Za-z0-9_-]+ at [0-9.]+ not found').hasMatch(combined) ||
      combined.contains('not loadable: Metric (TFM) file not found');
}

/// True when a failed compile is the known browser XeLaTeX font-database failure.
bool isXelatexEngineFailure({required String error, required String log}) {
  final combined = '$error\n$log';
  return combined.contains('cannot read font names') ||
      (combined.contains('This is XeTeX') && error.contains('exit code 3'));
}

/// Converts a XeLaTeX-engine failure into a useful user-facing explanation.
String explainXelatexFailure({required String error, required String log}) {
  if (!isXelatexEngineFailure(error: error, log: log)) return error;
  return 'XeLaTeX could not start in this browser build of TeX Live (its font database reported "cannot read font names"). Refract automatically retries with pdfLaTeX compatibility mode.';
}
