/// Pure-Dart ATS (Applicant Tracking System) resume analyzer for LaTeX sources.
///
/// Checks both LaTeX/PDF extraction safety (glyph mapping, hyphenation, icon
/// fonts, tables, multi-column layout, images) and resume content signals
/// (contact info, standard headings, dates, bullets, action verbs, quantified
/// impact, and word count).

enum AtsSeverity { pass, warn, fail }

class AtsCheckItem {
  const AtsCheckItem({
    required this.id,
    required this.label,
    required this.severity,
    required this.points,
    required this.maxPoints,
    required this.detail,
  });

  final String id;
  final String label;
  final AtsSeverity severity;
  final int points;
  final int maxPoints;
  final String detail;
}

class AtsReport {
  const AtsReport({
    required this.score,
    required this.maxScore,
    required this.items,
    required this.wordCount,
    required this.bulletCount,
    required this.metricCount,
  });

  final int score;
  final int maxScore;
  final List<AtsCheckItem> items;
  final int wordCount;
  final int bulletCount;
  final int metricCount;

  int get percentage => maxScore == 0 ? 0 : ((score * 100) / maxScore).round().clamp(0, 100);

  String get grade {
    final pct = percentage;
    if (pct >= 90) return 'A+';
    if (pct >= 80) return 'A';
    if (pct >= 70) return 'B';
    if (pct >= 60) return 'C';
    return 'D';
  }

  String get summary {
    final pct = percentage;
    if (pct >= 90) return 'Excellent ATS compatibility';
    if (pct >= 80) return 'Strong ATS compatibility';
    if (pct >= 70) return 'Good, with a few parseability gaps';
    if (pct >= 55) return 'Needs cleanup before applying';
    return 'High risk of ATS parsing errors';
  }

  int get passedCount => items.where((i) => i.severity == AtsSeverity.pass).length;
  int get warningCount => items.where((i) => i.severity == AtsSeverity.warn).length;
  int get failedCount => items.where((i) => i.severity == AtsSeverity.fail).length;
}

const _actionVerbs = <String>{
  'accelerated',
  'achieved',
  'architected',
  'automated',
  'built',
  'collaborated',
  'created',
  'cut',
  'delivered',
  'deployed',
  'designed',
  'developed',
  'diagnosed',
  'drove',
  'engineered',
  'established',
  'expanded',
  'improved',
  'increased',
  'integrated',
  'launched',
  'led',
  'maintained',
  'mentored',
  'migrated',
  'optimized',
  'optimised',
  'orchestrated',
  'owned',
  'pioneered',
  'published',
  'reduced',
  'refactored',
  'scaled',
  'shipped',
  'simplified',
  'spearheaded',
  'standardized',
  'streamlined',
  'transformed',
};

final _commentLine = RegExp(r'(?<!\\)%.*$');
final _emailPattern = RegExp(r'[A-Za-z0-9._%+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,}');
final _phonePattern = RegExp(r'(?:\+?\d[\d\s\-().]{7,}\d)');
final _urlPattern = RegExp(r'https?://[^\s}]+|(?:github|linkedin)\.com/[^\s}]+', caseSensitive: false);
final _iconPackagePattern = RegExp(
  r'\\usepackage(?:\[[^\]]*\])?\{[^}]*(?:fontawesome5?|academicons|marvosym|pifont|dingbat|tikzsymbols|utfsym|twemojis)[^}]*\}',
);
final _iconCommandPattern = RegExp(
  r'\\(?:fa[A-Z][A-Za-z]*|phone|mobile|envelope|mapmarker|linkedin|github|globe)\b(?!\w)',
);
final _multiColumnPattern = RegExp(r'\\documentclass\[[^\]]*\btwocolumn\b[^\]]*\]|\\begin\{multicols\}|\\twocolumn\b');
final _tableOrFloatPattern = RegExp(r'\\begin\{(?:tabular\*?|tabularx|longtable|table|figure|wrapfigure|minipage)\}');
final _graphicsPattern = RegExp(r'\\includegraphics\b|\\begin\{tikzpicture\}');
final _glyphUnicodePattern = RegExp(r'\\pdfgentounicode\s*=\s*1|\\input\{glyphtounicode\}');
final _noHyphenPattern = RegExp(r'\\hyphenpenalty\s*=?\s*10000|\\usepackage\[[^\]]*\bnone\b[^\]]*\]\{hyphenat\}');
final _dateRangePattern = RegExp(
  r'\b(?:\d{2}/\d{4}|(?:Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec)[a-z]*\.?\s+\d{4}|\d{4})\s*(?:-{1,3}|–|—|\bto\b)\s*(?:Present|Current|Now|\d{2}/\d{4}|(?:Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec)[a-z]*\.?\s+\d{4}|\d{4})\b',
  caseSensitive: false,
);
final _metricPattern = RegExp(
  r'(?:\d+(?:[.,]\d+)?\s*(?:%|percent|x|ms|s|min|hr|hrs|hours|days|weeks|months|years|K|M|B)\+?|\d+[KMB]\+?|\$\d+|\d+\+\s+[a-z]+)',
  caseSensitive: false,
);
final _puaOrBrokenGlyphPattern = RegExp(r'[\uE000-\uF8FF\uFFFD]');

String _stripComments(String source) {
  return source
      .split('\n')
      .map((line) {
        if (line.trimLeft().startsWith('%')) return '';
        return line.replaceAll(_commentLine, '');
      })
      .join('\n');
}

String _extractBody(String source) {
  var body = source;
  final begin = body.indexOf(r'\begin{document}');
  if (begin != -1) body = body.substring(begin + r'\begin{document}'.length);
  final end = body.indexOf(r'\end{document}');
  if (end != -1) body = body.substring(0, end);
  return body;
}

String _toPlainText(String tex) {
  return tex
      .replaceAll(RegExp(r'\\href\{([^}]*)\}\{([^}]*)\}'), r'$2 $1')
      .replaceAll(RegExp(r'\\url\{([^}]*)\}'), r'$1')
      .replaceAll(RegExp(r'\\(?:begin|end)\{[^}]+\}'), ' ')
      .replaceAll(RegExp(r'\\[A-Za-z@]+\*?(?:\[[^\]]*\])?'), ' ')
      .replaceAll(RegExp(r'[{}$&_^~\\]'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
}

List<String> _extractHeadings(String body) {
  final pattern = RegExp(r'\\(?:section|subsection|resumesection)\*?(?:\[[^\]]*\])?\{([^}]*)\}');
  return pattern.allMatches(body).map((m) => _toPlainText(m.group(1) ?? '').toLowerCase()).toList();
}

List<String> _extractBullets(String body) {
  final itemPattern = RegExp(r'\\item\b(?:\[[^\]]*\])?\s*([^\n]+(?:\n(?!\s*\\item|\s*\\end|\s*\\section|\s*\\subsection)[^\n]+)*)');
  final bullets = <String>[];
  for (final match in itemPattern.allMatches(body)) {
    final text = _toPlainText(match.group(1) ?? '');
    if (text.isNotEmpty) bullets.add(text);
  }
  return bullets;
}

/// Evaluates a LaTeX resume source and returns an [AtsReport] out of 100 points.
AtsReport evaluateResumeAts(String source) {
  final cleanSource = _stripComments(source);
  final body = _extractBody(cleanSource);
  final plainBody = _toPlainText(body);
  final lowerPlain = plainBody.toLowerCase();
  final headings = _extractHeadings(body);
  final bullets = _extractBullets(body);
  final words = RegExp(r"[A-Za-z0-9]+(?:['’\-/.+][A-Za-z0-9]+)*").allMatches(plainBody).length;
  final metrics = _metricPattern.allMatches(plainBody).length;

  final items = <AtsCheckItem>[];

  // 1. Machine-readable PDF glyph mapping (10 pts)
  final hasGlyphUnicode = _glyphUnicodePattern.hasMatch(cleanSource);
  items.add(
    AtsCheckItem(
      id: 'glyph-unicode',
      label: 'Unicode PDF mapping',
      severity: hasGlyphUnicode ? AtsSeverity.pass : AtsSeverity.warn,
      points: hasGlyphUnicode ? 10 : 4,
      maxPoints: 10,
      detail: hasGlyphUnicode
          ? 'glyphtounicode / pdfgentounicode is enabled so text copies and parses cleanly.'
          : r'Add \input{glyphtounicode} and \pdfgentounicode=1 to prevent ligature extraction bugs.',
    ),
  );

  // 2. Contact details in plain text (10 pts)
  final hasEmail = _emailPattern.hasMatch(cleanSource);
  final hasPhone = _phonePattern.hasMatch(plainBody);
  final hasLink = _urlPattern.hasMatch(cleanSource);
  final contactHits = (hasEmail ? 1 : 0) + (hasPhone ? 1 : 0) + (hasLink ? 1 : 0);
  final missingContact = <String>[
    if (!hasEmail) 'email',
    if (!hasPhone) 'phone',
    if (!hasLink) 'portfolio/GitHub/LinkedIn URL',
  ];
  items.add(
    AtsCheckItem(
      id: 'contact',
      label: 'Contact details',
      severity: contactHits == 3
          ? AtsSeverity.pass
          : contactHits >= 2
          ? AtsSeverity.warn
          : AtsSeverity.fail,
      points: contactHits == 3 ? 10 : (contactHits * 3),
      maxPoints: 10,
      detail: missingContact.isEmpty
          ? 'Email, phone, and profile URL are all readable in plain text.'
          : 'Missing readable ${missingContact.join(', ')}.',
    ),
  );

  // 3. No icon fonts or broken PUA glyphs (10 pts)
  final hasIconPkg = _iconPackagePattern.hasMatch(cleanSource);
  final hasIconCmd = _iconCommandPattern.hasMatch(body);
  final hasPua = _puaOrBrokenGlyphPattern.hasMatch(body);
  final iconIssues = hasIconPkg || hasIconCmd || hasPua;
  items.add(
    AtsCheckItem(
      id: 'no-icons',
      label: 'No icon font glyphs',
      severity: iconIssues ? AtsSeverity.fail : AtsSeverity.pass,
      points: iconIssues ? 0 : 10,
      maxPoints: 10,
      detail: iconIssues
          ? 'Icon fonts (e.g. fontawesome) extract as garbled symbols (+, #, €) in ATS parsers. Use plain text labels instead.'
          : 'Zero icon-font packages or private-use glyphs detected.',
    ),
  );

  // 4. Single-column linear layout (10 pts)
  final hasMultiCol = _multiColumnPattern.hasMatch(cleanSource);
  items.add(
    AtsCheckItem(
      id: 'single-column',
      label: 'Single-column layout',
      severity: hasMultiCol ? AtsSeverity.fail : AtsSeverity.pass,
      points: hasMultiCol ? 2 : 10,
      maxPoints: 10,
      detail: hasMultiCol
          ? 'Multi-column layouts often scramble reading order in ATS parsers. Use a single-column flow.'
          : 'Single-column linear flow preserves reading order.',
    ),
  );

  // 5. No tables, floats, or embedded images (10 pts)
  final hasTablesOrFloats = _tableOrFloatPattern.hasMatch(body);
  final hasGraphics = _graphicsPattern.hasMatch(body);
  final layoutRisk = hasTablesOrFloats && hasGraphics
      ? AtsSeverity.fail
      : (hasTablesOrFloats || hasGraphics ? AtsSeverity.warn : AtsSeverity.pass);
  items.add(
    AtsCheckItem(
      id: 'no-tables-images',
      label: 'No tables or images',
      severity: layoutRisk,
      points: layoutRisk == AtsSeverity.pass ? 10 : (layoutRisk == AtsSeverity.warn ? 5 : 0),
      maxPoints: 10,
      detail: layoutRisk == AtsSeverity.pass
          ? 'No tabular grids, floats, minipages, or images obscuring text.'
          : 'Avoid tables, minipages, and images (headshots/logos) — ATS parsers skip or misorder their content.',
    ),
  );

  // 6. Standard ATS section headings (15 pts)
  bool hasSection(List<String> keywords) =>
      headings.any((h) => keywords.any(h.contains)) ||
      keywords.any((k) => RegExp('\\b$k\\b').hasMatch(lowerPlain));
  final requiredSections = <String, List<String>>{
    'Summary': ['summary', 'profile', 'objective'],
    'Skills': ['skills', 'technologies', 'competencies'],
    'Experience': ['experience', 'employment', 'work history'],
    'Education': ['education', 'academic'],
  };
  final optionalProjects = hasSection(['projects', 'publications', 'open source']);
  final found = <String>[];
  final missing = <String>[];
  for (final entry in requiredSections.entries) {
    if (hasSection(entry.value)) {
      found.add(entry.key);
    } else {
      missing.add(entry.key);
    }
  }
  final sectionPts = ((found.length / requiredSections.length) * 13).round() + (optionalProjects ? 2 : 0);
  items.add(
    AtsCheckItem(
      id: 'sections',
      label: 'Standard section headings',
      severity: missing.isEmpty
          ? AtsSeverity.pass
          : missing.length == 1
          ? AtsSeverity.warn
          : AtsSeverity.fail,
      points: sectionPts.clamp(0, 15),
      maxPoints: 15,
      detail: missing.isEmpty
          ? 'Detected ${found.join(', ')}${optionalProjects ? ', Projects' : ''}.'
          : 'Add standard headings for: ${missing.join(', ')}.',
    ),
  );

  // 7. Hyphenation disabled (5 pts)
  final noHyphen = _noHyphenPattern.hasMatch(cleanSource);
  items.add(
    AtsCheckItem(
      id: 'no-hyphenation',
      label: 'No word hyphenation',
      severity: noHyphen ? AtsSeverity.pass : AtsSeverity.warn,
      points: noHyphen ? 5 : 2,
      maxPoints: 5,
      detail: noHyphen
          ? 'Automatic hyphenation is disabled so keywords never split across lines.'
          : r'Add \hyphenpenalty=10000 and \exhyphenpenalty=10000 so keywords like Flutter or Python never split.',
    ),
  );

  // 8. Consistent date ranges (10 pts)
  final dates = _dateRangePattern.allMatches(plainBody).map((m) => m.group(0)!).toList();
  final mmYyyyCount = dates.where((d) => RegExp(r'^\d{2}/\d{4}').hasMatch(d)).length;
  final monthWordCount = dates.where((d) => RegExp(r'^[A-Za-z]').hasMatch(d)).length;
  final yearOnlyCount = dates.where((d) => RegExp(r'^\d{4}\s').hasMatch(d)).length;
  final distinctFormats = (mmYyyyCount > 0 ? 1 : 0) + (monthWordCount > 0 ? 1 : 0) + (yearOnlyCount > 0 ? 1 : 0);
  final dateSeverity = dates.isEmpty
      ? AtsSeverity.fail
      : distinctFormats <= 1
      ? AtsSeverity.pass
      : AtsSeverity.warn;
  items.add(
    AtsCheckItem(
      id: 'dates',
      label: 'Consistent date format',
      severity: dateSeverity,
      points: dateSeverity == AtsSeverity.pass ? 10 : (dateSeverity == AtsSeverity.warn ? 6 : 0),
      maxPoints: 10,
      detail: dates.isEmpty
          ? 'No employment or education date ranges detected (use MM/YYYY -- MM/YYYY or Mon YYYY -- Present).'
          : distinctFormats <= 1
          ? 'All ${dates.length} date ranges follow one consistent format.'
          : 'Mixed date formats detected ($mmYyyyCount MM/YYYY, $monthWordCount Mon YYYY, $yearOnlyCount YYYY). Pick one format.',
    ),
  );

  // 9. Quantified impact metrics (10 pts)
  final metricSeverity = metrics >= 5
      ? AtsSeverity.pass
      : metrics >= 2
      ? AtsSeverity.warn
      : AtsSeverity.fail;
  items.add(
    AtsCheckItem(
      id: 'metrics',
      label: 'Quantified impact',
      severity: metricSeverity,
      points: metricSeverity == AtsSeverity.pass ? 10 : (metricSeverity == AtsSeverity.warn ? 6 : 2),
      maxPoints: 10,
      detail: metricSeverity == AtsSeverity.pass
          ? 'Found $metrics quantified metrics (%, counts, latency, scale, or duration).'
          : 'Found only $metrics quantified metrics. Aim for 5+ measurable outcomes (%, users, latency, revenue).',
    ),
  );

  // 10. Bullet structure, strong action verbs, and length (10 pts)
  final strongStarts = bullets.where((b) {
    final first = RegExp(r'^[A-Za-z]+').firstMatch(b.trim())?.group(0)?.toLowerCase();
    return first != null && _actionVerbs.contains(first);
  }).length;
  final verbRatio = bullets.isEmpty ? 0.0 : strongStarts / bullets.length;
  final goodWords = words >= 250 && words <= 1100;
  final contentOk = bullets.length >= 4 && verbRatio >= 0.6 && goodWords;
  final contentWarn = bullets.length >= 2 && verbRatio >= 0.35 && words >= 150;
  items.add(
    AtsCheckItem(
      id: 'content-quality',
      label: 'Action verbs & length',
      severity: contentOk
          ? AtsSeverity.pass
          : contentWarn
          ? AtsSeverity.warn
          : AtsSeverity.fail,
      points: contentOk ? 10 : (contentWarn ? 6 : 2),
      maxPoints: 10,
      detail: contentOk
          ? '$words words, $strongStarts/${bullets.length} bullets start with strong action verbs.'
          : '$words words, $strongStarts/${bullets.length} bullets start with action verbs (aim for 250–1100 words and 60%+ action verbs).',
    ),
  );

  final total = items.fold<int>(0, (sum, item) => sum + item.points);
  final maxTotal = items.fold<int>(0, (sum, item) => sum + item.maxPoints);
  return AtsReport(
    score: total,
    maxScore: maxTotal,
    items: items,
    wordCount: words,
    bulletCount: bullets.length,
    metricCount: metrics,
  );
}
