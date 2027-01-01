// ignore_for_file: unnecessary_brace_in_string_interps

const String snippetCursor = '‸';

class SnippetItem {
  const SnippetItem(this.id, this.label, this.detail, this.template);

  final String id;
  final String label;
  final String detail;
  final String template;
}

class SnippetGroup {
  const SnippetGroup(this.title, this.items);

  final String title;
  final List<SnippetItem> items;
}

const snippetGroups = <SnippetGroup>[
  SnippetGroup('Structures', [
    SnippetItem('section', 'Section', 'Numbered section heading', '\\section{${snippetCursor}}\n'),
    SnippetItem('subsection', 'Subsection', 'Second-level heading', '\\subsection{${snippetCursor}}\n'),
    SnippetItem(
      'equation',
      'Equation',
      'Numbered display equation',
      '\\begin{equation}\n  ${snippetCursor}\n  \\label{eq:label}\n\\end{equation}\n',
    ),
    SnippetItem(
      'align',
      'Align',
      'Aligned multi-line equations',
      '\\begin{align}\n  ${snippetCursor} &= \\\\\n\\end{align}\n',
    ),
    SnippetItem('itemize', 'List', 'Bulleted list', '\\begin{itemize}\n  \\item ${snippetCursor}\n\\end{itemize}\n'),
    SnippetItem(
      'enumerate',
      'Numbered list',
      'Enumerated list',
      '\\begin{enumerate}\n  \\item ${snippetCursor}\n\\end{enumerate}\n',
    ),
    SnippetItem(
      'figure',
      'Figure',
      'Figure with caption and label',
      '\\begin{figure}[ht]\n  \\centering\n  \\includegraphics[width=0.8\\linewidth]{${snippetCursor}}\n  \\caption{A caption.}\n  \\label{fig:label}\n\\end{figure}\n',
    ),
    SnippetItem(
      'table',
      'Table',
      'Booktabs table',
      '\\begin{table}[ht]\n  \\centering\n  \\caption{A caption.}\n  \\label{tab:label}\n  \\begin{tabular}{lrr}\n    \\toprule\n    Method & Score & Time \\\\\n    \\midrule\n    ${snippetCursor}Ours & 0.00 & 0.0 \\\\\n    \\bottomrule\n  \\end{tabular}\n\\end{table}\n',
    ),
    SnippetItem(
      'theorem',
      'Theorem',
      'Theorem and proof skeleton',
      '\\begin{theorem}\n  ${snippetCursor}\n\\end{theorem}\n\\begin{proof}\n  \n\\end{proof}\n',
    ),
    SnippetItem(
      'abstract',
      'Abstract',
      'Abstract environment',
      '\\begin{abstract}\n  ${snippetCursor}\n\\end{abstract}\n',
    ),
    SnippetItem('cite', 'Citation', 'Citation command', '\\cite{${snippetCursor}}'),
    SnippetItem('label', 'Label', 'Cross-reference label', '\\label{${snippetCursor}}'),
    SnippetItem('ref', 'Reference', 'Cross-reference', '\\ref{${snippetCursor}}'),
  ]),
  SnippetGroup('Math', [
    SnippetItem('frac', 'Fraction', 'Numerator over denominator', '\\frac{${snippetCursor}}{}'),
    SnippetItem('sqrt', 'Square root', 'Square root', '\\sqrt{${snippetCursor}}'),
    SnippetItem('sum', 'Summation', 'Sum with limits', '\\sum_{${snippetCursor}}^{}'),
    SnippetItem('prod', 'Product', 'Product with limits', '\\prod_{${snippetCursor}}^{}'),
    SnippetItem('int', 'Integral', 'Definite integral', '\\int_{${snippetCursor}}^{} '),
    SnippetItem('lim', 'Limit', 'Limit operator', '\\lim_{${snippetCursor} \\to \\infty} '),
    SnippetItem('partial', 'Partial', 'Partial derivative', '\\partial ${snippetCursor}'),
    SnippetItem('nabla', 'Gradient', 'Nabla / gradient', '\\nabla ${snippetCursor}'),
    SnippetItem('infty', 'Infinity', 'Infinity symbol', '\\infty${snippetCursor}'),
    SnippetItem('mathbb', 'Blackboard bold', 'Number sets', '\\mathbb{${snippetCursor}}'),
    SnippetItem('mathcal', 'Calligraphic', 'Calligraphic letters', '\\mathcal{${snippetCursor}}'),
    SnippetItem('text', 'Math text', 'Upright text inside math', '\\text{${snippetCursor}}'),
    SnippetItem('hat', 'Hat', 'Accent', '\\hat{${snippetCursor}}'),
    SnippetItem('bar', 'Bar', 'Accent', '\\bar{${snippetCursor}}'),
    SnippetItem('vec', 'Vector', 'Accent', '\\vec{${snippetCursor}}'),
    SnippetItem('dot', 'Dot', 'Time derivative accent', '\\dot{${snippetCursor}}'),
  ]),
  SnippetGroup('Symbols', [
    SnippetItem('alpha', 'α', 'Alpha', '\\alpha'),
    SnippetItem('beta', 'β', 'Beta', '\\beta'),
    SnippetItem('gamma', 'γ', 'Gamma', '\\gamma'),
    SnippetItem('delta', 'δ', 'Delta', '\\delta'),
    SnippetItem('epsilon', 'ε', 'Epsilon', '\\epsilon'),
    SnippetItem('theta', 'θ', 'Theta', '\\theta'),
    SnippetItem('lambda', 'λ', 'Lambda', '\\lambda'),
    SnippetItem('mu', 'μ', 'Mu', '\\mu'),
    SnippetItem('sigma', 'σ', 'Sigma', '\\sigma'),
    SnippetItem('phi', 'φ', 'Phi', '\\phi'),
    SnippetItem('omega', 'ω', 'Omega', '\\omega'),
    SnippetItem('times', '×', 'Times', '\\times'),
    SnippetItem('cdot', '·', 'Dot product', '\\cdot'),
    SnippetItem('leq', '≤', 'Less or equal', '\\leq'),
    SnippetItem('geq', '≥', 'Greater or equal', '\\geq'),
    SnippetItem('neq', '≠', 'Not equal', '\\neq'),
    SnippetItem('approx', '≈', 'Approximately', '\\approx'),
    SnippetItem('equiv', '≡', 'Equivalent', '\\equiv'),
    SnippetItem('in', '∈', 'Element of', '\\in'),
    SnippetItem('subset', '⊂', 'Subset', '\\subset'),
    SnippetItem('cup', '∪', 'Union', '\\cup'),
    SnippetItem('cap', '∩', 'Intersection', '\\cap'),
    SnippetItem('forall', '∀', 'For all', '\\forall'),
    SnippetItem('exists', '∃', 'Exists', '\\exists'),
    SnippetItem('rightarrow', '→', 'Right arrow', '\\rightarrow'),
    SnippetItem('Rightarrow', '⇒', 'Implies', '\\Rightarrow'),
  ]),
  SnippetGroup('Text', [
    SnippetItem('textbf', 'Bold', 'Bold text', '\\textbf{${snippetCursor}}'),
    SnippetItem('textit', 'Italic', 'Italic text', '\\textit{${snippetCursor}}'),
    SnippetItem('emph', 'Emphasis', 'Context-sensitive emphasis', '\\emph{${snippetCursor}}'),
    SnippetItem('texttt', 'Monospace', 'Monospaced text', '\\texttt{${snippetCursor}}'),
    SnippetItem('underline', 'Underline', 'Underlined text', '\\underline{${snippetCursor}}'),
    SnippetItem('footnote', 'Footnote', 'Footnote', '\\footnote{${snippetCursor}}'),
    SnippetItem('url', 'URL', 'Web address', '\\url{${snippetCursor}}'),
    SnippetItem('href', 'Link', 'Hyperlink', '\\href{${snippetCursor}}{}'),
  ]),
];

final Map<String, SnippetItem> snippetById = {
  for (final group in snippetGroups)
    for (final item in group.items) item.id: item,
};

class LatexCommand {
  const LatexCommand(this.label, this.insertText, this.detail);

  final String label;
  final String insertText;
  final String detail;
}

const latexCommands = <LatexCommand>[
  LatexCommand('\\documentclass', '\\documentclass{${snippetCursor}}', 'Class declaration'),
  LatexCommand('\\usepackage', '\\usepackage{${snippetCursor}}', 'Load a package'),
  LatexCommand('\\begin', '\\begin{${snippetCursor}}', 'Open an environment'),
  LatexCommand('\\end', '\\end{${snippetCursor}}', 'Close an environment'),
  LatexCommand('\\section', '\\section{${snippetCursor}}', 'Section heading'),
  LatexCommand('\\subsection', '\\subsection{${snippetCursor}}', 'Subsection heading'),
  LatexCommand('\\subsubsection', '\\subsubsection{${snippetCursor}}', 'Subsubsection heading'),
  LatexCommand('\\paragraph', '\\paragraph{${snippetCursor}}', 'Paragraph heading'),
  LatexCommand('\\textbf', '\\textbf{${snippetCursor}}', 'Bold text'),
  LatexCommand('\\textit', '\\textit{${snippetCursor}}', 'Italic text'),
  LatexCommand('\\emph', '\\emph{${snippetCursor}}', 'Emphasis'),
  LatexCommand('\\texttt', '\\texttt{${snippetCursor}}', 'Monospaced text'),
  LatexCommand('\\underline', '\\underline{${snippetCursor}}', 'Underlined text'),
  LatexCommand('\\item', '\\item ${snippetCursor}', 'List item'),
  LatexCommand('\\label', '\\label{${snippetCursor}}', 'Cross-reference label'),
  LatexCommand('\\ref', '\\ref{${snippetCursor}}', 'Reference a label'),
  LatexCommand('\\eqref', '\\eqref{${snippetCursor}}', 'Reference an equation'),
  LatexCommand('\\cite', '\\cite{${snippetCursor}}', 'Cite a bibliography entry'),
  LatexCommand('\\citep', '\\citep{${snippetCursor}}', 'Parenthetical citation'),
  LatexCommand('\\citet', '\\citet{${snippetCursor}}', 'Textual citation'),
  LatexCommand('\\includegraphics', '\\includegraphics[width=0.8\\linewidth]{${snippetCursor}}', 'Include an image'),
  LatexCommand('\\caption', '\\caption{${snippetCursor}}', 'Figure or table caption'),
  LatexCommand('\\centering', '\\centering${snippetCursor}', 'Center content'),
  LatexCommand('\\title', '\\title{${snippetCursor}}', 'Document title'),
  LatexCommand('\\author', '\\author{${snippetCursor}}', 'Document author'),
  LatexCommand('\\date', '\\date{${snippetCursor}}', 'Document date'),
  LatexCommand('\\maketitle', '\\maketitle${snippetCursor}', 'Render the title block'),
  LatexCommand('\\tableofcontents', '\\tableofcontents${snippetCursor}', 'Table of contents'),
  LatexCommand('\\bibliography', '\\bibliography{${snippetCursor}}', 'Bibliography database'),
  LatexCommand('\\bibliographystyle', '\\bibliographystyle{${snippetCursor}}', 'Bibliography style'),
  LatexCommand('\\footnote', '\\footnote{${snippetCursor}}', 'Footnote'),
  LatexCommand('\\url', '\\url{${snippetCursor}}', 'URL'),
  LatexCommand('\\href', '\\href{${snippetCursor}}{}', 'Hyperlink'),
  LatexCommand('\\vspace', '\\vspace{${snippetCursor}}', 'Vertical space'),
  LatexCommand('\\hspace', '\\hspace{${snippetCursor}}', 'Horizontal space'),
  LatexCommand('\\noindent', '\\noindent ${snippetCursor}', 'Suppress indentation'),
  LatexCommand('\\frac', '\\frac{${snippetCursor}}{}', 'Fraction'),
  LatexCommand('\\sqrt', '\\sqrt{${snippetCursor}}', 'Square root'),
  LatexCommand('\\sum', '\\sum_{${snippetCursor}}^{}', 'Summation'),
  LatexCommand('\\prod', '\\prod_{${snippetCursor}}^{}', 'Product'),
  LatexCommand('\\int', '\\int_{${snippetCursor}}^{}', 'Integral'),
  LatexCommand('\\lim', '\\lim_{${snippetCursor}}', 'Limit'),
  LatexCommand('\\infty', '\\infty${snippetCursor}', 'Infinity'),
  LatexCommand('\\partial', '\\partial ${snippetCursor}', 'Partial derivative'),
  LatexCommand('\\nabla', '\\nabla ${snippetCursor}', 'Gradient'),
  LatexCommand('\\alpha', '\\alpha${snippetCursor}', 'Greek alpha'),
  LatexCommand('\\beta', '\\beta${snippetCursor}', 'Greek beta'),
  LatexCommand('\\gamma', '\\gamma${snippetCursor}', 'Greek gamma'),
  LatexCommand('\\delta', '\\delta${snippetCursor}', 'Greek delta'),
  LatexCommand('\\epsilon', '\\epsilon${snippetCursor}', 'Greek epsilon'),
  LatexCommand('\\theta', '\\theta${snippetCursor}', 'Greek theta'),
  LatexCommand('\\lambda', '\\lambda${snippetCursor}', 'Greek lambda'),
  LatexCommand('\\mu', '\\mu${snippetCursor}', 'Greek mu'),
  LatexCommand('\\sigma', '\\sigma${snippetCursor}', 'Greek sigma'),
  LatexCommand('\\phi', '\\phi${snippetCursor}', 'Greek phi'),
  LatexCommand('\\omega', '\\omega${snippetCursor}', 'Greek omega'),
  LatexCommand('\\times', '\\times${snippetCursor}', 'Multiplication'),
  LatexCommand('\\cdot', '\\cdot${snippetCursor}', 'Dot product'),
  LatexCommand('\\leq', '\\leq${snippetCursor}', 'Less than or equal'),
  LatexCommand('\\geq', '\\geq${snippetCursor}', 'Greater than or equal'),
  LatexCommand('\\neq', '\\neq${snippetCursor}', 'Not equal'),
  LatexCommand('\\approx', '\\approx${snippetCursor}', 'Approximately equal'),
  LatexCommand('\\equiv', '\\equiv${snippetCursor}', 'Equivalent'),
  LatexCommand('\\in', '\\in${snippetCursor}', 'Element of'),
  LatexCommand('\\subset', '\\subset${snippetCursor}', 'Subset'),
  LatexCommand('\\subseteq', '\\subseteq${snippetCursor}', 'Subset or equal'),
  LatexCommand('\\cup', '\\cup${snippetCursor}', 'Union'),
  LatexCommand('\\cap', '\\cap${snippetCursor}', 'Intersection'),
  LatexCommand('\\forall', '\\forall${snippetCursor}', 'For all'),
  LatexCommand('\\exists', '\\exists${snippetCursor}', 'Exists'),
  LatexCommand('\\rightarrow', '\\rightarrow${snippetCursor}', 'Right arrow'),
  LatexCommand('\\Rightarrow', '\\Rightarrow${snippetCursor}', 'Implies'),
  LatexCommand('\\leftrightarrow', '\\leftrightarrow${snippetCursor}', 'Biconditional'),
  LatexCommand('\\mathbb', '\\mathbb{${snippetCursor}}', 'Blackboard bold'),
  LatexCommand('\\mathcal', '\\mathcal{${snippetCursor}}', 'Calligraphic'),
  LatexCommand('\\mathrm', '\\mathrm{${snippetCursor}}', 'Roman math'),
  LatexCommand('\\text', '\\text{${snippetCursor}}', 'Text inside math'),
  LatexCommand('\\hat', '\\hat{${snippetCursor}}', 'Hat accent'),
  LatexCommand('\\bar', '\\bar{${snippetCursor}}', 'Bar accent'),
  LatexCommand('\\vec', '\\vec{${snippetCursor}}', 'Vector accent'),
  LatexCommand('\\dot', '\\dot{${snippetCursor}}', 'Dot accent'),
  LatexCommand('\\overline', '\\overline{${snippetCursor}}', 'Overline'),
];

enum CompletionKind { command, citation, reference }

class CompletionItem {
  const CompletionItem({required this.label, required this.insertText, required this.detail, required this.kind});

  final String label;
  final String insertText;
  final String detail;
  final CompletionKind kind;
}

class CompletionContext {
  const CompletionContext({
    required this.start,
    required this.end,
    required this.query,
    required this.kind,
    required this.items,
  });

  final int start;
  final int end;
  final String query;
  final CompletionKind kind;
  final List<CompletionItem> items;
}

class TextEditResult {
  const TextEditResult(this.source, this.cursor);

  final String source;
  final int cursor;
}

final _citePrefix = RegExp(
  r'\\(?:cite|citep|citet|citealp|citealt|citeauthor|citeyear|citeyearpar|autocite|parencite|textcite|footcite|nocite)\*?(?:\[[^\]]*\])*\{([^}]*)$',
);
final _refPrefix = RegExp(r'\\(?:ref|eqref|autoref|pageref|cref|Cref|vref|nameref)\{([^}]*)$');

CompletionContext? completionContext(
  String source,
  int cursor, {
  Set<String> bibKeys = const {},
  Map<String, String> bibTitles = const {},
  Set<String> labels = const {},
  int limit = 8,
}) {
  final safeCursor = cursor.clamp(0, source.length);
  final before = source.substring(0, safeCursor);

  final citeMatch = _citePrefix.firstMatch(before);
  if (citeMatch != null) {
    final tail = citeMatch.group(1)!;
    final lastComma = tail.lastIndexOf(',');
    final segment = tail.substring(lastComma + 1);
    final leading = RegExp(r'^\s*').firstMatch(segment)!.group(0)!.length;
    final typed = segment.substring(leading);
    final start = citeMatch.end - typed.length;
    final query = typed.trim();
    final items = bibKeys.where((key) => key.toLowerCase().startsWith(query.toLowerCase())).toList()..sort();
    if (items.isEmpty) return null;
    return CompletionContext(
      start: start,
      end: safeCursor,
      query: query,
      kind: CompletionKind.citation,
      items: [
        for (final key in items.take(limit))
          CompletionItem(
            label: key,
            insertText: key,
            detail: bibTitles[key] ?? 'Bibliography entry',
            kind: CompletionKind.citation,
          ),
      ],
    );
  }

  final refMatch = _refPrefix.firstMatch(before);
  if (refMatch != null) {
    final typed = refMatch.group(1)!;
    final start = refMatch.end - typed.length;
    final query = typed.trim();
    final items = labels.where((label) => label.toLowerCase().startsWith(query.toLowerCase())).toList()..sort();
    if (items.isEmpty) return null;
    return CompletionContext(
      start: start,
      end: safeCursor,
      query: query,
      kind: CompletionKind.reference,
      items: [
        for (final label in items.take(limit))
          CompletionItem(label: label, insertText: label, detail: 'Label', kind: CompletionKind.reference),
      ],
    );
  }

  var slash = -1;
  for (var i = safeCursor - 1; i >= 0; i--) {
    final c = source.codeUnitAt(i);
    final isLetter = (c >= 0x41 && c <= 0x5a) || (c >= 0x61 && c <= 0x7a);
    if (isLetter || c == 0x2a) continue;
    if (source.codeUnitAt(i) == 0x5c) slash = i;
    break;
  }
  if (slash == -1) return null;
  var backslashes = 0;
  var back = slash - 1;
  while (back >= 0 && source.codeUnitAt(back) == 0x5c) {
    backslashes += 1;
    back -= 1;
  }
  if (backslashes.isOdd) return null;
  final query = source.substring(slash, safeCursor);
  final q = query.toLowerCase();
  final items = latexCommands.where((cmd) => cmd.label.toLowerCase().startsWith(q)).toList();
  if (items.isEmpty) return null;
  return CompletionContext(
    start: slash,
    end: safeCursor,
    query: query,
    kind: CompletionKind.command,
    items: [
      for (final cmd in items.take(limit))
        CompletionItem(label: cmd.label, insertText: cmd.insertText, detail: cmd.detail, kind: CompletionKind.command),
    ],
  );
}

TextEditResult insertSnippetAt(String source, int start, int end, String template) {
  final safeStart = start.clamp(0, source.length);
  final safeEnd = end.clamp(safeStart, source.length);
  final marker = template.indexOf(snippetCursor);
  final inserted = template.replaceAll(snippetCursor, '');
  final newSource = source.replaceRange(safeStart, safeEnd, inserted);
  final cursor = marker == -1 ? safeStart + inserted.length : safeStart + marker;
  return TextEditResult(newSource, cursor);
}

TextEditResult applyCompletion(String source, int cursor, CompletionContext context, CompletionItem item) {
  final safeCursor = cursor.clamp(0, source.length);
  final start = context.start.clamp(0, safeCursor);
  return insertSnippetAt(source, start, safeCursor, item.insertText);
}
