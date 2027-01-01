import 'package:jaspr/dom.dart';
import 'package:jaspr/jaspr.dart';
import 'package:signals_core/signals_core.dart';

import '../components/brand.dart';
import '../components/version_badge.dart';
import '../components/icon.dart';
import '../services/browser_service.dart';
import '../state/signal_state.dart';

/// Public marketing landing page for Refract.
///
/// All presentation lives in `web/landing.css`; every class in this file is
/// prefixed with `landing-`.
class LandingPage extends StatelessComponent {
  const LandingPage({
    super.key,
    required this.isDark,
    required this.hasProjects,
    required this.onOpenWorkspace,
    required this.onOpenTemplates,
    required this.onToggleTheme,
  });

  final bool isDark;
  final bool hasProjects;
  final VoidCallback onOpenWorkspace;
  final VoidCallback onOpenTemplates;
  final VoidCallback onToggleTheme;

  @override
  Component build(BuildContext context) {
    return div(id: 'landing-top', classes: 'landing', [
      _Nav(isDark: isDark, onToggleTheme: onToggleTheme, onOpenWorkspace: onOpenWorkspace),
      main_(classes: 'landing-main', [
        _Hero(hasProjects: hasProjects, onOpenWorkspace: onOpenWorkspace, onOpenTemplates: onOpenTemplates),
        const _ProofStrip(),
        const _Features(),
        const _HowItWorks(),
        _Templates(onOpenTemplates: onOpenTemplates),
        _MigrationBand(
          hasProjects: hasProjects,
          onOpenWorkspace: onOpenWorkspace,
          onReadFaq: () => scrollToId('landing-faq'),
        ),
        const _Faq(),
        _FinalCta(hasProjects: hasProjects, onOpenWorkspace: onOpenWorkspace, onOpenTemplates: onOpenTemplates),
      ]),
      _Footer(onOpenWorkspace: onOpenWorkspace, onOpenTemplates: onOpenTemplates),
    ]);
  }
}

// ---------------------------------------------------------------------------
// Sticky navigation
// ---------------------------------------------------------------------------

class _Nav extends StatefulComponent {
  const _Nav({required this.isDark, required this.onToggleTheme, required this.onOpenWorkspace});

  final bool isDark;
  final VoidCallback onToggleTheme;
  final VoidCallback onOpenWorkspace;

  @override
  State<_Nav> createState() => _NavState();
}

class _NavState extends SignalState<_Nav> {
  final _menuOpen = signal(false);

  @override
  void trackSignals() {
    _menuOpen.value;
  }

  void _toggleMenu() => _menuOpen.value = !_menuOpen.value;

  void _closeMenu() {
    if (_menuOpen.value) _menuOpen.value = false;
  }

  void _goTo(String sectionId) {
    _closeMenu();
    scrollToId(sectionId);
  }

  void _openWorkspace() {
    _closeMenu();
    component.onOpenWorkspace();
  }

  @override
  Component build(BuildContext context) {
    final isDark = component.isDark;
    final themeLabel = isDark ? 'Switch to light theme' : 'Switch to dark theme';
    return header(
      classes: 'landing-nav',
      attributes: {'data-testid': 'landing-nav'},
      [
        div(classes: 'landing-nav-inner', [
          Brand(onClick: _openWorkspace),
          nav(
            classes: 'landing-nav-links',
            attributes: {'aria-label': 'Page sections'},
            [
              for (final item in _navItems)
                button(
                  classes: 'landing-nav-link',
                  type: ButtonType.button,
                  attributes: {'data-testid': 'landing-nav-${item.key}'},
                  onClick: () => _goTo(item.sectionId),
                  [Component.text(item.label)],
                ),
            ],
          ),
          div(classes: 'landing-nav-actions', [
            const VersionBadge(),
            button(
              classes: 'landing-icon-btn',
              type: ButtonType.button,
              attributes: {'data-testid': 'landing-theme-toggle', 'aria-label': themeLabel, 'title': themeLabel},
              onClick: component.onToggleTheme,
              [Icon(isDark ? 'sun' : 'moon', size: 18)],
            ),
            _ActionButton(
              label: 'Open workspace',
              onClick: _openWorkspace,
              size: 'sm',
              testId: 'landing-nav-workspace',
              extraClass: 'landing-nav-cta',
            ),
            button(
              classes: 'landing-icon-btn landing-nav-burger',
              type: ButtonType.button,
              attributes: {
                'data-testid': 'landing-mobile-toggle',
                'aria-label': _menuOpen.value ? 'Close menu' : 'Open menu',
                'aria-expanded': _menuOpen.value ? 'true' : 'false',
                'aria-controls': 'landing-mobile-menu',
              },
              onClick: _toggleMenu,
              [Icon(_menuOpen.value ? 'close' : 'menu', size: 20)],
            ),
          ]),
        ]),
        div(
          id: 'landing-mobile-menu',
          classes: 'landing-mobile-menu',
          attributes: {'data-testid': 'landing-mobile-menu', if (!_menuOpen.value) 'hidden': ''},
          [
            for (final item in _navItems)
              button(
                classes: 'landing-mobile-link',
                type: ButtonType.button,
                attributes: {'data-testid': 'landing-mobile-${item.key}'},
                onClick: () => _goTo(item.sectionId),
                [Component.text(item.label), const Icon('chevronRight', size: 16)],
              ),
            _ActionButton(
              label: 'Open workspace',
              onClick: _openWorkspace,
              block: true,
              testId: 'landing-mobile-workspace',
              extraClass: 'landing-mobile-cta',
            ),
          ],
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Hero
// ---------------------------------------------------------------------------

class _Hero extends StatelessComponent {
  const _Hero({required this.hasProjects, required this.onOpenWorkspace, required this.onOpenTemplates});

  final bool hasProjects;
  final VoidCallback onOpenWorkspace;
  final VoidCallback onOpenTemplates;

  @override
  Component build(BuildContext context) {
    return section(
      classes: 'landing-hero',
      attributes: {'aria-labelledby': 'landing-hero-title'},
      [
        div(classes: 'landing-container landing-hero-grid', [
          div(classes: 'landing-hero-copy', [
            span(classes: 'landing-pill', [
              span(classes: 'landing-pill-dot', []),
              Component.text('The open-source successor to Prism — now yours to host'),
            ]),
            h1(id: 'landing-hero-title', classes: 'landing-hero-title', [
              span(classes: 'landing-hero-line', [Component.text('Science writing, ')]),
              span(classes: 'landing-hero-line', [
                em(classes: 'landing-hero-em', [Component.text('refracted'), _heroUnderline()]),
                Component.text(' through AI.'),
              ]),
            ]),
            p(classes: 'landing-hero-lead', [
              Component.text(
                "OpenAI's Prism went offline on January 1, 2027. Refract picks up the workbench: browser-native LaTeX, "
                'a full-project AI co-author that asks before it edits, built-in citations, and every file owned by you.',
              ),
            ]),
            div(classes: 'landing-hero-actions', [
              _ActionButton(
                label: hasProjects ? 'Continue writing' : 'Start writing — free',
                onClick: onOpenWorkspace,
                size: 'lg',
                testId: 'landing-cta-primary',
              ),
              _ActionButton(
                label: 'Explore templates',
                onClick: onOpenTemplates,
                variant: 'ghost',
                size: 'lg',
                icon: 'book',
                iconBefore: true,
                testId: 'landing-cta-templates',
              ),
            ]),
            ul(
              classes: 'landing-trust',
              attributes: {'aria-label': 'Good to know'},
              [
                _trustItem('No account'),
                _trustItem('Runs TeX Live in your browser'),
                _trustItem('Your files stay on this device'),
              ],
            ),
            div(
              classes: 'landing-powered',
              attributes: {'data-testid': 'landing-powered-by'},
              [
                span(classes: 'landing-powered-label', [Component.text('Powered by')]),
                _poweredByLink('Dart', 'https://dart.dev'),
                span(classes: 'landing-powered-sep', [Component.text('·')]),
                _poweredByLink('Dox', 'https://dartondox.dev'),
                span(classes: 'landing-powered-sep', [Component.text('·')]),
                _poweredByLink('Jaspr', 'https://jaspr.site'),
              ],
            ),
          ]),
          div(classes: 'landing-hero-visual', [const _HeroMockup()]),
        ]),
      ],
    );
  }
}

Component _trustItem(String label) {
  return li(classes: 'landing-trust-item', [
    const Icon('check', size: 14, classes: 'landing-trust-icon'),
    span([Component.text(label)]),
  ]);
}

Component _poweredByLink(String label, String href) {
  return a(
    href: href,
    classes: 'landing-powered-link',
    attributes: {'target': '_blank', 'rel': 'noopener noreferrer'},
    [Component.text(label)],
  );
}

Component _heroUnderline() {
  Component stop(String offset, String colorClass) => Component.element(
    tag: 'stop',
    classes: colorClass,
    attributes: {'offset': offset},
  );
  return svg(
    viewBox: '0 0 220 14',
    classes: 'landing-hero-underline',
    attributes: {'preserveAspectRatio': 'none', 'fill': 'none', 'aria-hidden': 'true', 'focusable': 'false'},
    [
      Component.element(
        tag: 'defs',
        children: [
          Component.element(
            tag: 'linearGradient',
            attributes: {'id': 'landing-underline-grad', 'x1': '0', 'y1': '0', 'x2': '1', 'y2': '0'},
            children: [
              stop('0', 'landing-stop-violet'),
              stop('0.34', 'landing-stop-coral'),
              stop('0.66', 'landing-stop-amber'),
              stop('1', 'landing-stop-teal'),
            ],
          ),
        ],
      ),
      path(d: 'M4 8 C 38 2, 72 12, 108 7 S 178 2, 216 8', classes: 'landing-hero-stroke', []),
      path(d: 'M112 11 C 142 8, 182 6, 212 10', classes: 'landing-hero-stroke-echo', []),
    ],
  );
}

// ---------------------------------------------------------------------------
// Hero visual: editor window mock (decorative, real DOM/SVG only)
// ---------------------------------------------------------------------------

class _HeroMockup extends StatelessComponent {
  const _HeroMockup();

  @override
  Component build(BuildContext context) {
    return div(
      classes: 'landing-mock',
      attributes: {'aria-hidden': 'true'},
      [
        div(classes: 'landing-mock-glow', []),
        div(classes: 'landing-window', [
          _windowChrome(),
          div(classes: 'landing-window-body', [
            _fileTree(),
            _editorPane(),
          ]),
        ]),
        _pdfPreview(),
        _aiSuggestion(),
      ],
    );
  }

  Component _windowChrome() {
    return div(classes: 'landing-chrome', [
      div(classes: 'landing-chrome-dots', [
        span(classes: 'landing-chrome-dot landing-chrome-dot-coral', []),
        span(classes: 'landing-chrome-dot landing-chrome-dot-amber', []),
        span(classes: 'landing-chrome-dot landing-chrome-dot-teal', []),
      ]),
      div(classes: 'landing-chrome-title', [
        const RefractMark(size: 15),
        span(classes: 'landing-chrome-name', [Component.text('Refracting Ideas')]),
      ]),
      span(classes: 'landing-chrome-action', [const Icon('play', size: 10), Component.text('Compile')]),
    ]);
  }

  Component _fileTree() {
    return div(classes: 'landing-files', [
      div(classes: 'landing-files-head', [
        span(classes: 'landing-files-label', [Component.text('Explorer')]),
        const Icon('plus', size: 11),
      ]),
      div(classes: 'landing-file landing-file-active', [
        const Icon('file', size: 12),
        span(classes: 'landing-file-name', [Component.text('main.tex')]),
      ]),
      div(classes: 'landing-file landing-file-folder', [
        const Icon('chevronDown', size: 10),
        const Icon('folder', size: 12),
        span(classes: 'landing-file-name', [Component.text('sections')]),
      ]),
      div(classes: 'landing-file landing-file-nested', [
        const Icon('file', size: 12),
        span(classes: 'landing-file-name', [
          span(classes: 'landing-file-prefix', [Component.text('sections/')]),
          Component.text('approach.tex'),
        ]),
      ]),
      div(classes: 'landing-file', [
        const Icon('file', size: 12),
        span(classes: 'landing-file-name', [Component.text('references.bib')]),
      ]),
    ]);
  }

  Component _editorPane() {
    return div(classes: 'landing-editor', [
      div(classes: 'landing-editor-lines', [
        for (final line in _editorLines) _codeLine(line),
      ]),
      div(classes: 'landing-editor-status', [
        span(classes: 'landing-status-item', [
          span(classes: 'landing-status-dot', []),
          Component.text('TeX Live'),
        ]),
        span(classes: 'landing-status-item', [Component.text('Ln 6, Col 1')]),
      ]),
    ]);
  }

  Component _codeLine(_EditorLine line) {
    return div(
      classes: 'landing-code-line${line.pending ? ' landing-code-line-pending' : ''}',
      [
        span(classes: 'landing-gutter', [Component.text(line.gutter)]),
        span(classes: 'landing-code', [
          for (final piece in line.pieces) span(classes: 'landing-tok-${piece.kind}', [Component.text(piece.text)]),
          if (line.pending) span(classes: 'landing-code-tag', [Component.text('AI')]),
          if (line.caret) span(classes: 'landing-caret', []),
        ]),
      ],
    );
  }

  Component _pdfPreview() {
    return div(classes: 'landing-pdf', [
      span(classes: 'landing-pdf-badge', [Component.text('PDF')]),
      div(classes: 'landing-pdf-page', [
        span(classes: 'landing-pdf-journal', [Component.text('Refracted Systems · Vol. 1')]),
        div(classes: 'landing-pdf-title', [Component.text('Refracting Ideas: A Prism-Style Workbench for LaTeX')]),
        span(classes: 'landing-pdf-authors', [Component.text('A. Researcher · B. Coauthor')]),
        span(classes: 'landing-pdf-rule', []),
        div(classes: 'landing-pdf-eq', [
          span(classes: 'landing-pdf-eq-body', [Component.text('∂u/∂t = D∇²u + f(u)')]),
          span(classes: 'landing-pdf-eq-num', [Component.text('(1)')]),
        ]),
        span(classes: 'landing-pdf-line landing-w-100', []),
        span(classes: 'landing-pdf-line landing-w-96', []),
        span(classes: 'landing-pdf-line landing-w-84', []),
        span(classes: 'landing-pdf-line landing-w-88', []),
        span(classes: 'landing-pdf-line landing-w-52', []),
      ]),
    ]);
  }

  Component _aiSuggestion() {
    return div(classes: 'landing-ai', [
      div(classes: 'landing-ai-head', [
        span(classes: 'landing-ai-orb', [const Icon('sparkles', size: 13)]),
        span(classes: 'landing-ai-label', [Component.text('Refract AI')]),
        span(classes: 'landing-ai-state', [span(classes: 'landing-ai-pulse', []), Component.text('Suggestion')]),
      ]),
      div(classes: 'landing-ai-title', [Component.text('Load the booktabs package')]),
      p(classes: 'landing-ai-body', [
        Component.text(r'Your table uses \toprule, \midrule and \bottomrule from booktabs.'),
      ]),
      div(classes: 'landing-ai-actions', [
        span(classes: 'landing-ai-btn landing-ai-btn-primary', [
          const Icon('check', size: 12),
          Component.text('Apply'),
        ]),
        span(classes: 'landing-ai-btn landing-ai-btn-ghost', [Component.text('Dismiss')]),
      ]),
    ]);
  }
}

// ---------------------------------------------------------------------------
// Built-on strip and stats
// ---------------------------------------------------------------------------

class _ProofStrip extends StatelessComponent {
  const _ProofStrip();

  @override
  Component build(BuildContext context) {
    return section(
      classes: 'landing-proof',
      attributes: {'aria-label': 'Built on and by the numbers'},
      [
        div(classes: 'landing-container', [
          div(classes: 'landing-built', [
            span(classes: 'landing-built-label', [Component.text('Built on')]),
            ul(classes: 'landing-built-list', [
              for (final item in _builtOn)
                li(classes: 'landing-built-item landing-accent-${item.accent}', [
                  span(classes: 'landing-built-dot', []),
                  Component.text(item.name),
                ]),
            ]),
          ]),
          div(classes: 'landing-stats', [
            _stat('5', 'start-ready templates'),
            _stat('0', 'servers required'),
            _stat('1-click', 'PDF export'),
            _stat('100%', 'local files'),
          ]),
        ]),
      ],
    );
  }
}

Component _stat(String value, String label) {
  return div(classes: 'landing-stat', [
    span(classes: 'landing-stat-value', [Component.text(value)]),
    Component.text(' '),
    span(classes: 'landing-stat-label', [Component.text(label)]),
  ]);
}

// ---------------------------------------------------------------------------
// Features
// ---------------------------------------------------------------------------

class _Features extends StatelessComponent {
  const _Features();

  @override
  Component build(BuildContext context) {
    return section(id: 'landing-features', classes: 'landing-section landing-features', [
      div(classes: 'landing-container', [
        _SectionHeader(
          eyebrow: 'Features',
          title: [
            Component.text('A full '),
            em([Component.text('workbench')]),
            Component.text(', not a chat window.'),
          ],
          lead:
              'Refract pairs a real LaTeX toolchain with an AI collaborator that works inside your project — '
              'file by file, edit by edit, with you holding the pen.',
        ),
        div(classes: 'landing-feature-grid', [
          for (final feature in _features)
            article(classes: 'landing-feature landing-accent-${feature.accent}', [
              div(classes: 'landing-feature-top', [
                span(classes: 'landing-feature-icon', [Icon(feature.icon, size: 21)]),
                span(classes: 'landing-feature-index', [Component.text(feature.number)]),
              ]),
              h3(classes: 'landing-feature-title', [Component.text(feature.title)]),
              p(classes: 'landing-feature-body', [Component.text(feature.body)]),
              div(classes: 'landing-feature-meta', [
                span(classes: 'landing-feature-meta-dot', []),
                Component.text(feature.meta),
              ]),
            ]),
        ]),
      ]),
    ]);
  }
}

// ---------------------------------------------------------------------------
// How it works
// ---------------------------------------------------------------------------

class _HowItWorks extends StatelessComponent {
  const _HowItWorks();

  @override
  Component build(BuildContext context) {
    return section(id: 'landing-how', classes: 'landing-section landing-how', [
      div(classes: 'landing-container', [
        _SectionHeader(
          eyebrow: 'How it works',
          title: [
            Component.text('Blank page to compiled PDF, in '),
            em([Component.text('three moves.')]),
          ],
          lead: 'No setup wizard, no install, no server to wake up. The whole loop runs in one browser tab.',
        ),
        ol(classes: 'landing-steps', [
          for (final step in _steps)
            li(classes: 'landing-step landing-accent-${step.accent}', [
              div(classes: 'landing-step-top', [
                span(classes: 'landing-step-index', [Component.text('${step.number}.')]),
                span(classes: 'landing-step-tag', [Component.text(step.tag)]),
              ]),
              h3(classes: 'landing-step-title', [Component.text(step.title)]),
              p(classes: 'landing-step-body', [Component.text(step.body)]),
              _stepVisual(step.visual),
            ]),
        ]),
      ]),
    ]);
  }
}

Component _stepVisual(String kind) {
  switch (kind) {
    case 'import':
      return div(
        classes: 'landing-strip',
        attributes: {'aria-hidden': 'true'},
        [
          const Icon('upload', size: 14, classes: 'landing-strip-icon'),
          span(classes: 'landing-strip-strong', [Component.text('import')]),
          Component.element(tag: 'kbd', classes: 'landing-kbd', children: [Component.text('.zip')]),
          span(classes: 'landing-strip-sep', [Component.text('or')]),
          span(classes: 'landing-strip-strong', [Component.text('template')]),
        ],
      );
    case 'compile':
      return div(
        classes: 'landing-strip',
        attributes: {'aria-hidden': 'true'},
        [
          Component.element(tag: 'kbd', classes: 'landing-kbd', children: [Component.text('⌘/Ctrl')]),
          span(classes: 'landing-strip-plus', [Component.text('+')]),
          Component.element(tag: 'kbd', classes: 'landing-kbd', children: [Component.text('Enter')]),
          span(classes: 'landing-strip-sep', [Component.text('to compile')]),
        ],
      );
    default:
      return div(
        classes: 'landing-strip landing-strip-review',
        attributes: {'aria-hidden': 'true'},
        [
          span(classes: 'landing-strip-add', [Component.text('+')]),
          span(classes: 'landing-strip-code', [Component.text(r'\usepackage{booktabs}')]),
          span(classes: 'landing-strip-chips', [
            span(classes: 'landing-strip-chip landing-strip-chip-apply', [
              const Icon('check', size: 11),
              Component.text('Apply'),
            ]),
            span(classes: 'landing-strip-chip', [Component.text('Dismiss')]),
          ]),
        ],
      );
  }
}

// ---------------------------------------------------------------------------
// Templates
// ---------------------------------------------------------------------------

class _Templates extends StatelessComponent {
  const _Templates({required this.onOpenTemplates});

  final VoidCallback onOpenTemplates;

  @override
  Component build(BuildContext context) {
    return section(id: 'landing-templates', classes: 'landing-section landing-templates', [
      div(classes: 'landing-container', [
        _SectionHeader(
          eyebrow: 'Start from a template',
          title: [
            Component.text('Six documents, '),
            em([Component.text('ready on line one.')]),
          ],
          lead:
              'Every template arrives with a working preamble, sensible structure, and the packages you would have '
              'added anyway. Open one, rename it, make it yours.',
          action: _ActionButton(
            label: 'Browse all templates',
            onClick: onOpenTemplates,
            variant: 'ghost',
            testId: 'landing-templates-browse',
          ),
        ),
        div(classes: 'landing-tpl-grid', [
          for (final template in _templates)
            article(classes: 'landing-tpl landing-tpl-${template.id}', [
              div(
                classes: 'landing-tpl-preview',
                attributes: {'aria-hidden': 'true'},
                [
                  div(classes: 'landing-sheet landing-sheet-${template.id}', _sheetChildren(template.id)),
                ],
              ),
              div(classes: 'landing-tpl-body', [
                span(classes: 'landing-tpl-tag', [Component.text(template.tagline)]),
                h3(classes: 'landing-tpl-name', [Component.text(template.name)]),
                p(classes: 'landing-tpl-desc', [Component.text(template.description)]),
                _ActionButton(
                  label: 'Use template',
                  onClick: onOpenTemplates,
                  variant: 'outline',
                  size: 'sm',
                  block: true,
                  ariaLabel: 'Use the ${template.name} template',
                  testId: 'landing-template-${template.id}',
                ),
              ]),
            ]),
        ]),
      ]),
    ]);
  }
}

Component _sbar(int width, [String modifier = '']) {
  return span(classes: 'landing-sb landing-w-$width${modifier.isEmpty ? '' : ' $modifier'}', []);
}

List<Component> _sheetChildren(String id) {
  switch (id) {
    case 'research':
      return [
        div(classes: 'landing-sheet-center', [
          _sbar(82, 'landing-sb-head'),
          _sbar(54, 'landing-sb-head'),
          _sbar(36, 'landing-sb-faint'),
        ]),
        div(classes: 'landing-sheet-fig', [
          span(classes: 'landing-sheet-chart', [
            span(classes: 'landing-sheet-bar landing-sheet-bar-1', []),
            span(classes: 'landing-sheet-bar landing-sheet-bar-2', []),
            span(classes: 'landing-sheet-bar landing-sheet-bar-3', []),
            span(classes: 'landing-sheet-bar landing-sheet-bar-4', []),
          ]),
        ]),
        _sbar(100),
        _sbar(94),
        _sbar(86),
        _sbar(64),
        _sbar(98),
        _sbar(90),
        _sbar(72),
      ];
    case 'two-column':
      return [
        div(classes: 'landing-sheet-center', [
          _sbar(86, 'landing-sb-head'),
          _sbar(60, 'landing-sb-head'),
          _sbar(38, 'landing-sb-faint'),
        ]),
        span(classes: 'landing-sheet-rule', []),
        div(classes: 'landing-sheet-two', [
          div(classes: 'landing-sheet-col', [
            _sbar(100),
            _sbar(96),
            _sbar(90),
            _sbar(100),
            _sbar(84),
            _sbar(92),
            _sbar(64),
          ]),
          div(classes: 'landing-sheet-col', [
            _sbar(100),
            _sbar(92),
            div(classes: 'landing-sheet-table', [
              span(classes: 'landing-sheet-cell landing-sheet-cell-head', []),
              span(classes: 'landing-sheet-cell landing-sheet-cell-head', []),
              span(classes: 'landing-sheet-cell landing-sheet-cell-head', []),
              span(classes: 'landing-sheet-cell', []),
              span(classes: 'landing-sheet-cell', []),
              span(classes: 'landing-sheet-cell', []),
              span(classes: 'landing-sheet-cell', []),
              span(classes: 'landing-sheet-cell', []),
              span(classes: 'landing-sheet-cell', []),
            ]),
            _sbar(100),
            _sbar(88),
            _sbar(94),
            _sbar(70),
            _sbar(56),
          ]),
        ]),
      ];
    case 'letter':
      return [
        div(classes: 'landing-sheet-right', [
          _sbar(36, 'landing-sb-faint'),
          _sbar(26, 'landing-sb-faint'),
        ]),
        _sbar(30, 'landing-sb-faint'),
        span(classes: 'landing-sheet-greeting', [Component.text('Dear Editors,')]),
        _sbar(100),
        _sbar(96),
        _sbar(90),
        _sbar(58),
        _sbar(100),
        _sbar(94),
        _sbar(86),
        _sbar(46),
        _sbar(96),
        _sbar(74),
        span(classes: 'landing-sheet-sign', [Component.text('A. Researcher')]),
      ];
    case 'problemset':
      return [
        _sbar(58, 'landing-sb-head'),
        _sbar(30, 'landing-sb-faint'),
        span(classes: 'landing-sheet-rule', []),
        div(classes: 'landing-sheet-item', [
          span(classes: 'landing-sheet-num', [Component.text('1.')]),
          div(classes: 'landing-sheet-item-body', [
            _sbar(100),
            _sbar(92),
            _sbar(78),
            span(classes: 'landing-sheet-math', [Component.text('∫ x² dx = x³/3 + C')]),
          ]),
        ]),
        div(classes: 'landing-sheet-item', [
          span(classes: 'landing-sheet-num', [Component.text('2.')]),
          div(classes: 'landing-sheet-item-body', [
            _sbar(100),
            _sbar(94),
            _sbar(82),
            _sbar(64),
          ]),
        ]),
        div(classes: 'landing-sheet-item', [
          span(classes: 'landing-sheet-num', [Component.text('3.')]),
          div(classes: 'landing-sheet-item-body', [
            _sbar(100),
            _sbar(88),
            _sbar(56),
          ]),
        ]),
      ];
    case 'resume':
      return [
        div(classes: 'landing-sheet-center', [
          _sbar(52, 'landing-sb-head'),
          _sbar(72, 'landing-sb-faint'),
        ]),
        span(classes: 'landing-sheet-rule', []),
        _sbar(100),
        _sbar(88),
        span(classes: 'landing-sheet-rule', []),
        _sbar(70, 'landing-sb-head'),
        _sbar(96),
        _sbar(84),
        _sbar(66),
        span(classes: 'landing-sheet-rule', []),
        _sbar(64, 'landing-sb-head'),
        _sbar(94),
        _sbar(78),
      ];
    default:
      return [
        _sbar(62, 'landing-sb-head'),
        _sbar(34, 'landing-sb-faint'),
        span(classes: 'landing-sheet-rule', []),
        _sbar(100),
        _sbar(94),
        _sbar(88),
        _sbar(96),
        _sbar(80),
        _sbar(68),
        div(classes: 'landing-sheet-caret-row', [_sbar(36), span(classes: 'landing-sheet-caret', [])]),
        _sbar(92),
        _sbar(74),
      ];
  }
}

// ---------------------------------------------------------------------------
// Prism migration band
// ---------------------------------------------------------------------------

class _MigrationBand extends StatelessComponent {
  const _MigrationBand({required this.hasProjects, required this.onOpenWorkspace, required this.onReadFaq});

  final bool hasProjects;
  final VoidCallback onOpenWorkspace;
  final VoidCallback onReadFaq;

  @override
  Component build(BuildContext context) {
    return section(
      classes: 'landing-migration-wrap',
      attributes: {'aria-labelledby': 'landing-migration-title'},
      [
        div(classes: 'landing-container', [
          div(
            classes: 'landing-migration',
            attributes: {'data-testid': 'landing-migration'},
            [
              div(classes: 'landing-migration-glow landing-migration-glow-a', []),
              div(classes: 'landing-migration-glow landing-migration-glow-b', []),
              div(classes: 'landing-migration-grid', [
                div(classes: 'landing-migration-copy', [
                  span(classes: 'landing-eyebrow landing-eyebrow-inverse', [
                    span(classes: 'landing-eyebrow-dash', []),
                    Component.text('Prism migration'),
                  ]),
                  h2(id: 'landing-migration-title', classes: 'landing-h2 landing-migration-title', [
                    Component.text("Prism is offline. Your research doesn't have to be."),
                  ]),
                  p(classes: 'landing-migration-lead', [
                    Component.text(
                      'OpenAI shut Prism down on January 1, 2027 and deletes its data by February 1, 2027. Refract keeps '
                      'the best of that workflow — LaTeX-native editing, in-context assistance, human-approved edits — in '
                      'a workspace you can run yourself.',
                    ),
                  ]),
                  ul(classes: 'landing-migration-list', [
                    _migrationPoint(
                      'LaTeX-native, not locked in',
                      'Your paper stays readable .tex source, with no proprietary format standing between you and your work.',
                    ),
                    _migrationPoint(
                      'Assistance with a brake pedal',
                      'The AI proposes changes as reviewable edits; nothing touches your manuscript until you approve it.',
                    ),
                    _migrationPoint(
                      'Bring your work with you',
                      'Import your exported LaTeX project as a .zip and pick up where you left off.',
                    ),
                  ]),
                  div(classes: 'landing-migration-actions', [
                    _ActionButton(
                      label: hasProjects ? 'Continue in your workspace' : 'Open your workspace',
                      onClick: onOpenWorkspace,
                      variant: 'inverse',
                      size: 'lg',
                      testId: 'landing-migration-cta',
                    ),
                    button(
                      classes: 'landing-text-btn',
                      type: ButtonType.button,
                      attributes: {'data-testid': 'landing-migration-faq'},
                      onClick: onReadFaq,
                      [
                        Component.text('Read the migration FAQ'),
                        const Icon('arrowRight', size: 15, classes: 'landing-btn-arrow'),
                      ],
                    ),
                  ]),
                ]),
                aside(
                  classes: 'landing-timeline',
                  attributes: {'aria-label': 'Prism shutdown timeline'},
                  [
                    div(classes: 'landing-timeline-head', [
                      span(classes: 'landing-timeline-kicker', [Component.text('The Prism timeline')]),
                      span(classes: 'landing-timeline-source', [Component.text('Dates: OpenAI migration guide')]),
                    ]),
                    ol(classes: 'landing-timeline-list', [
                      for (final item in _timeline)
                        li(classes: 'landing-timeline-item landing-timeline-item-${item.state}', [
                          span(classes: 'landing-timeline-dot', []),
                          span(classes: 'landing-timeline-date', [Component.text(item.date)]),
                          span(classes: 'landing-timeline-label', [Component.text(item.label)]),
                        ]),
                    ]),
                    div(classes: 'landing-timeline-import', [
                      const Icon('upload', size: 16, classes: 'landing-timeline-import-icon'),
                      span(classes: 'landing-timeline-import-text', [
                        Component.text('Import your exported LaTeX project as a .zip.'),
                      ]),
                    ]),
                  ],
                ),
              ]),
            ],
          ),
        ]),
      ],
    );
  }
}

Component _migrationPoint(String title, String body) {
  return li(classes: 'landing-migration-point', [
    span(classes: 'landing-migration-check', [const Icon('check', size: 13)]),
    span(classes: 'landing-migration-point-text', [
      strong([Component.text(title)]),
      Component.text(' — $body'),
    ]),
  ]);
}

// ---------------------------------------------------------------------------
// FAQ
// ---------------------------------------------------------------------------

class _Faq extends StatefulComponent {
  const _Faq();

  @override
  State<_Faq> createState() => _FaqState();
}

class _FaqState extends SignalState<_Faq> {
  final _openIndex = signal<int?>(null);

  @override
  void trackSignals() {
    _openIndex.value;
  }

  void _toggle(int index) {
    _openIndex.value = _openIndex.value == index ? null : index;
  }

  @override
  Component build(BuildContext context) {
    return section(id: 'landing-faq', classes: 'landing-section landing-faq', [
      div(classes: 'landing-container landing-faq-grid', [
        div(classes: 'landing-faq-intro', [
          span(classes: 'landing-eyebrow', [span(classes: 'landing-eyebrow-dash', []), Component.text('FAQ')]),
          h2(classes: 'landing-h2', [
            Component.text('Questions, '),
            em([Component.text('answered plainly')]),
            Component.text('.'),
          ]),
          p(classes: 'landing-lead', [
            Component.text(
              'No asterisks, no fine print. Here is exactly how Refract runs, where your files live, and what leaves '
              'your computer.',
            ),
          ]),
          p(classes: 'landing-faq-note', [
            Component.text(
              'Still weighing it up? The workspace needs no account — open it and compile the demo paper for yourself.',
            ),
          ]),
        ]),
        div(classes: 'landing-faq-list', [
          for (var i = 0; i < _faq.length; i++) _faqItem(i),
        ]),
      ]),
    ]);
  }

  Component _faqItem(int index) {
    final entry = _faq[index];
    final open = _openIndex.value == index;
    final triggerId = 'landing-faq-trigger-$index';
    final panelId = 'landing-faq-panel-$index';
    return div(classes: 'landing-faq-item${open ? ' landing-faq-item-open' : ''}', [
      h3(classes: 'landing-faq-q', [
        button(
          id: triggerId,
          classes: 'landing-faq-trigger',
          type: ButtonType.button,
          attributes: {
            'aria-expanded': open ? 'true' : 'false',
            'aria-controls': panelId,
            'data-testid': 'landing-faq-trigger-$index',
          },
          onClick: () => _toggle(index),
          [
            span(classes: 'landing-faq-question', [Component.text(entry.question)]),
            span(classes: 'landing-faq-mark', [Icon(open ? 'close' : 'plus', size: 16)]),
          ],
        ),
      ]),
      div(
        id: panelId,
        classes: 'landing-faq-panel',
        attributes: {
          'role': 'region',
          'aria-labelledby': triggerId,
          if (!open) 'hidden': '',
        },
        [
          p(classes: 'landing-faq-answer', [Component.text(entry.answer)]),
        ],
      ),
    ]);
  }
}

// ---------------------------------------------------------------------------
// Final call to action
// ---------------------------------------------------------------------------

class _FinalCta extends StatelessComponent {
  const _FinalCta({required this.hasProjects, required this.onOpenWorkspace, required this.onOpenTemplates});

  final bool hasProjects;
  final VoidCallback onOpenWorkspace;
  final VoidCallback onOpenTemplates;

  @override
  Component build(BuildContext context) {
    return section(
      classes: 'landing-final-wrap',
      attributes: {'aria-labelledby': 'landing-final-title'},
      [
        div(classes: 'landing-container', [
          div(classes: 'landing-final', [
            div(classes: 'landing-final-copy', [
              span(classes: 'landing-eyebrow', [
                span(classes: 'landing-eyebrow-dash', []),
                Component.text('Ready when you are'),
              ]),
              h2(id: 'landing-final-title', classes: 'landing-final-title', [
                Component.text('Your next paper '),
                em([Component.text('starts here.')]),
              ]),
              p(classes: 'landing-final-lead', [
                Component.text(
                  'No account. No install. No server. Open the workspace, pick a template, and watch your first PDF '
                  'compile right in the browser.',
                ),
              ]),
              div(classes: 'landing-final-actions', [
                _ActionButton(
                  label: hasProjects ? 'Continue writing' : 'Start writing — free',
                  onClick: onOpenWorkspace,
                  size: 'lg',
                  testId: 'landing-final-cta',
                ),
                _ActionButton(
                  label: 'Explore templates',
                  onClick: onOpenTemplates,
                  variant: 'ghost',
                  size: 'lg',
                  icon: 'book',
                  iconBefore: true,
                  testId: 'landing-final-templates',
                ),
              ]),
            ]),
            _prismArt(),
          ]),
        ]),
      ],
    );
  }
}

Component _prismArt() {
  Component ray(String d, String colorClass) => path(d: d, classes: 'landing-prism-ray $colorClass', []);
  Component spark(String cx, String cy, String r) => circle(cx: cx, cy: cy, r: r, classes: 'landing-prism-spark', []);
  return svg(
    viewBox: '0 0 400 260',
    classes: 'landing-final-art',
    attributes: {'fill': 'none', 'aria-hidden': 'true', 'focusable': 'false'},
    [
      path(d: 'M8 132 H96', classes: 'landing-prism-beam', []),
      path(d: 'M150 34 L232 182 L68 182 Z', classes: 'landing-prism-body', []),
      path(d: 'M96 132 L198 120', classes: 'landing-prism-beam', []),
      ray('M198 120 L392 42', 'landing-prism-ray-violet'),
      ray('M198 120 L392 78', 'landing-prism-ray-teal'),
      ray('M198 120 L392 114', 'landing-prism-ray-amber'),
      ray('M198 120 L392 152', 'landing-prism-ray-coral'),
      spark('304', '40', '2.2'),
      spark('338', '206', '1.8'),
      spark('44', '72', '1.8'),
    ],
  );
}

// ---------------------------------------------------------------------------
// Footer
// ---------------------------------------------------------------------------

class _Footer extends StatelessComponent {
  const _Footer({required this.onOpenWorkspace, required this.onOpenTemplates});

  final VoidCallback onOpenWorkspace;
  final VoidCallback onOpenTemplates;

  @override
  Component build(BuildContext context) {
    return footer(classes: 'landing-footer', [
      div(classes: 'landing-container', [
        div(classes: 'landing-footer-grid', [
          div(classes: 'landing-footer-brand', [
            Brand(onClick: onOpenWorkspace),
            p(classes: 'landing-footer-tagline', [
              Component.text('An open-source, AI-native LaTeX workspace. Your writing, your files, your call.'),
            ]),
          ]),
          nav(
            classes: 'landing-footer-col',
            attributes: {'aria-label': 'Footer sections'},
            [
              span(classes: 'landing-footer-head', [Component.text('Sections')]),
              for (final item in _navItems)
                button(
                  classes: 'landing-foot-link',
                  type: ButtonType.button,
                  attributes: {'data-testid': 'landing-foot-section-${item.key}'},
                  onClick: () => scrollToId(item.sectionId),
                  [Component.text(item.label)],
                ),
            ],
          ),
          div(classes: 'landing-footer-col', [
            span(classes: 'landing-footer-head', [Component.text('Workspace')]),
            button(
              classes: 'landing-foot-link',
              type: ButtonType.button,
              attributes: {'data-testid': 'landing-foot-workspace'},
              onClick: onOpenWorkspace,
              [Component.text('Open workspace')],
            ),
            button(
              classes: 'landing-foot-link',
              type: ButtonType.button,
              attributes: {'data-testid': 'landing-foot-templates'},
              onClick: onOpenTemplates,
              [Component.text('Templates')],
            ),
            button(
              classes: 'landing-foot-link',
              type: ButtonType.button,
              attributes: {'data-testid': 'landing-foot-top'},
              onClick: () => scrollToId('landing-top'),
              [Component.text('Back to top')],
            ),
          ]),
        ]),
        div(classes: 'landing-footer-bottom', [
          span(classes: 'landing-footer-copy', [Component.text('© 2027 Refract')]),
          span(classes: 'landing-footer-note', [
            Component.text('Powered by Dart · Dox · Jaspr · TeX Live via Siglum (MIT) · '),
            const VersionBadge(),
          ]),
        ]),
      ]),
    ]);
  }
}

// ---------------------------------------------------------------------------
// Shared building blocks
// ---------------------------------------------------------------------------

class _SectionHeader extends StatelessComponent {
  const _SectionHeader({required this.eyebrow, required this.title, this.lead, this.action});

  final String eyebrow;
  final List<Component> title;
  final String? lead;
  final Component? action;

  @override
  Component build(BuildContext context) {
    return div(classes: 'landing-section-head', [
      div(classes: 'landing-section-head-main', [
        span(classes: 'landing-eyebrow', [span(classes: 'landing-eyebrow-dash', []), Component.text(eyebrow)]),
        h2(classes: 'landing-h2', title),
        if (lead != null) p(classes: 'landing-lead', [Component.text(lead!)]),
      ]),
      if (action != null) div(classes: 'landing-section-head-action', [action!]),
    ]);
  }
}

class _ActionButton extends StatelessComponent {
  const _ActionButton({
    required this.label,
    required this.onClick,
    this.variant = 'primary',
    this.size = 'md',
    this.icon = 'arrowRight',
    this.iconBefore = false,
    this.block = false,
    this.testId,
    this.ariaLabel,
    this.extraClass,
  });

  final String label;
  final VoidCallback onClick;
  final String variant;
  final String size;
  final String? icon;
  final bool iconBefore;
  final bool block;
  final String? testId;
  final String? ariaLabel;
  final String? extraClass;

  @override
  Component build(BuildContext context) {
    final classes = [
      'landing-btn',
      'landing-btn-$variant',
      if (size != 'md') 'landing-btn-$size',
      if (block) 'landing-btn-block',
      if (extraClass != null) extraClass!,
    ].join(' ');
    return button(
      classes: classes,
      type: ButtonType.button,
      attributes: {
        if (testId != null) 'data-testid': testId!,
        if (ariaLabel != null) 'aria-label': ariaLabel!,
      },
      onClick: onClick,
      [
        if (icon != null && iconBefore) Icon(icon!, size: 17, classes: 'landing-btn-icon'),
        span(classes: 'landing-btn-text', [Component.text(label)]),
        if (icon != null && !iconBefore) Icon(icon!, size: 17, classes: 'landing-btn-arrow'),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Content
// ---------------------------------------------------------------------------

class _NavItem {
  const _NavItem(this.key, this.label, this.sectionId);

  final String key;
  final String label;
  final String sectionId;
}

const _navItems = <_NavItem>[
  _NavItem('features', 'Features', 'landing-features'),
  _NavItem('how', 'How it works', 'landing-how'),
  _NavItem('templates', 'Templates', 'landing-templates'),
  _NavItem('faq', 'FAQ', 'landing-faq'),
];

class _BuiltOnItem {
  const _BuiltOnItem(this.name, this.accent);

  final String name;
  final String accent;
}

const _builtOn = <_BuiltOnItem>[
  _BuiltOnItem('TeX Live 2026', 'violet'),
  _BuiltOnItem('WebAssembly', 'coral'),
  _BuiltOnItem('BibTeX', 'amber'),
  _BuiltOnItem('OpenAlex', 'teal'),
  _BuiltOnItem('Jaspr', 'rose'),
];

class _Feature {
  const _Feature(this.number, this.icon, this.accent, this.title, this.body, this.meta);

  final String number;
  final String icon;
  final String accent;
  final String title;
  final String body;
  final String meta;
}

const _features = <_Feature>[
  _Feature(
    '01',
    'terminal',
    'violet',
    'Real LaTeX, compiled locally',
    'Write plain .tex and compile it with TeX Live 2026 running as WebAssembly inside a Web Worker. Errors, PDF '
        'preview, and download all happen in the tab — no server queue, no upload step.',
    'TeX Live · WebAssembly · PDF preview',
  ),
  _Feature(
    '02',
    'sparkles',
    'coral',
    'An AI co-author that asks first',
    'Every suggestion arrives as a reviewable edit tied to a file and an exact snippet. Apply it, dismiss it, or '
        'undo it later — nothing changes until you approve. Requests carry your full project and latest compile log, '
        'so fixes are specific.',
    'Full-project context · Apply / Dismiss / Undo',
  ),
  _Feature(
    '03',
    'search',
    'amber',
    'Literature search to BibTeX',
    r'Search OpenAlex, with Crossref as a fallback, without leaving the editor. Pick a paper and Refract formats its '
        r'BibTeX entry in references.bib, then inserts \cite{...} at your cursor.',
    'OpenAlex · Crossref · BibTeX',
  ),
  _Feature(
    '04',
    'folder',
    'teal',
    'Multi-file projects, images and BibTeX',
    'Organize chapters in folders, choose any file as the main document, upload figures, and let BibTeX resolve '
        'citations at compile time. Six templates cover papers, letters, problem sets, and ATS resumes from the first minute.',
    'Folders · Figures · .bib files · Templates',
  ),
  _Feature(
    '05',
    'history',
    'rose',
    'History, share links and live tabs',
    'Snapshot a draft before a big rewrite and restore it in one click. Share a compressed link that opens as an '
        'editable copy, or open a second tab to co-edit live with presence and comments.',
    'Snapshots · Share links · Live tabs',
  ),
  _Feature(
    '06',
    'globe',
    'violet',
    'Yours to host, yours to own',
    'Refract is an open-source static site: no backend to run, no account to create. Host the build anywhere that '
        'serves files. With no API key configured it still edits, compiles, and searches — AI stays optional.',
    'Open source · Static hosting · No account',
  ),
];

class _Step {
  const _Step(this.number, this.accent, this.tag, this.title, this.body, this.visual);

  final String number;
  final String accent;
  final String tag;
  final String title;
  final String body;
  final String visual;
}

const _steps = <_Step>[
  _Step(
    '01',
    'violet',
    'Start',
    'Create or import',
    'Pick one of six start-ready templates, or bring an existing project in as a .zip. Your files open in a '
        'multi-file tree with the main document already selected.',
    'import',
  ),
  _Step(
    '02',
    'coral',
    'Write',
    'Write, compile, ask',
    'Edit with syntax highlighting, snippets, and live word counts. Press ⌘/Ctrl + Enter to compile with TeX Live in '
        'the browser, and ask the AI for a reviewable suggestion whenever you want a second pair of eyes.',
    'compile',
  ),
  _Step(
    '03',
    'teal',
    'Ship',
    'Review, share, export',
    'Apply or undo each AI proposal line by line. Keep snapshots in history, send a compressed link that imports as '
        'an editable copy, or download the finished PDF.',
    'review',
  ),
];

class _Template {
  const _Template(this.id, this.name, this.tagline, this.description);

  final String id;
  final String name;
  final String tagline;
  final String description;
}

const _templates = <_Template>[
  _Template(
    'research',
    'Research paper',
    'Full manuscript',
    'Title, abstract, equation, figure, booktabs table, and a BibTeX bibliography.',
  ),
  _Template(
    'two-column',
    'Two-column paper',
    'Conference format',
    'A compact two-column layout with display math, a table, and numeric citations.',
  ),
  _Template(
    'letter',
    'Cover letter',
    'One page',
    'A polished formal letter for applications, fellowships, and journal correspondence.',
  ),
  _Template(
    'problemset',
    'Problem set',
    'Teaching',
    'Numbered problems with worked solutions, theorem environments, and display math.',
  ),
  _Template(
    'resume',
    'ATS resume',
    '100/100 ATS',
    'Single-column, hyphen-free, icon-free resume with Unicode glyph mapping and live ATS scoring.',
  ),
  _Template(
    'blank',
    'Blank article',
    'Clean slate',
    'A minimal article with the packages most papers need. Start typing and compile.',
  ),
];

class _TimelineEntry {
  const _TimelineEntry(this.date, this.label, this.state);

  final String date;
  final String label;
  final String state;
}

const _timeline = <_TimelineEntry>[
  _TimelineEntry('Jan 1, 2027', 'Prism goes offline', 'past'),
  _TimelineEntry('Feb 1, 2027', 'Prism deletes its data', 'due'),
  _TimelineEntry('Now', 'Your paper compiles in Refract', 'now'),
];

class _FaqEntry {
  const _FaqEntry(this.question, this.answer);

  final String question;
  final String answer;
}

const _faq = <_FaqEntry>[
  _FaqEntry(
    'Is Refract free?',
    'Yes. Refract is open source and runs entirely in your browser: no subscription, no seat count, and no '
        'per-compile fee. You can host the static build yourself. If you connect a hosted AI model, you pay that '
        'provider directly for what you use.',
  ),
  _FaqEntry(
    'Is it really a Prism alternative?',
    'It covers the same core loop Prism was built around — LaTeX-native editing, in-context AI help, and '
        'human-approved changes — and adds multi-file projects, literature search to BibTeX, version history, share '
        'links, and local compilation. Refract is independent and not affiliated with OpenAI. It cannot import Prism '
        'data automatically; bring your exported LaTeX project as a .zip.',
  ),
  _FaqEntry(
    'Does my writing leave my computer?',
    "Not by default. Refract is a static app with no backend. Projects and settings live in your browser's "
        'localStorage, and compilation runs in a Web Worker on your machine. Two things use the network, and only '
        'when you use them: literature search queries OpenAlex (falling back to Crossref), and AI requests go to the '
        'provider you pick. ChatGPT and Claude requests go directly from your browser; OpenCode Go requests pass '
        'through the same-origin serverless proxy on the hosted site. Your API key is stored locally and is never '
        'included in exports or share links.',
  ),
  _FaqEntry(
    'Do I need a TeX installation?',
    'No. TeX Live runs locally via Siglum (MIT) as WebAssembly inside a Web Worker, so there is nothing to install '
        'and no server compiles your paper. The first compile downloads the compiler assets into your browser.',
  ),
  _FaqEntry(
    'Which AI models work?',
    'Three integrations ship in Settings: OpenCode Go (models such as GLM 5.3, Kimi K3.1 Pro, and DeepSeek V4 Pro '
        'through the included serverless proxy), ChatGPT (OpenAI API models such as GPT-6.3 Astra), and Claude '
        '(Anthropic models such as Claude Sonnet 5.6). You can also edit the base URL and model ID for a gateway. '
        'Prefer to stay offline? The local assistant still handles proofreading, outlines, and common compile fixes '
        'without a key.',
  ),
  _FaqEntry(
    'Can I self-host and collaborate?',
    'Yes to both, with one honest caveat. The build is a static site, so any host that serves files will do. Live '
        'co-editing works across tabs in the same browser via BroadcastChannel, with presence and comments. For '
        'people on other devices, share links send a compressed snapshot that imports as an editable copy — it is '
        'not real-time cross-device sync.',
  ),
];

class _CodePiece {
  const _CodePiece(this.kind, this.text);

  final String kind;
  final String text;
}

class _EditorLine {
  const _EditorLine(this.gutter, this.pieces, {this.pending = false, this.caret = false});

  final String gutter;
  final List<_CodePiece> pieces;
  final bool pending;
  final bool caret;
}

const _editorLines = <_EditorLine>[
  _EditorLine('1', [
    _CodePiece('cmd', r'\documentclass'),
    _CodePiece('brace', '{'),
    _CodePiece('arg', 'article'),
    _CodePiece('brace', '}'),
  ]),
  _EditorLine('2', [
    _CodePiece('cmd', r'\usepackage'),
    _CodePiece('brace', '{'),
    _CodePiece('arg', 'amsmath'),
    _CodePiece('brace', '}'),
  ]),
  _EditorLine('3', [
    _CodePiece('cmd', r'\usepackage'),
    _CodePiece('brace', '{'),
    _CodePiece('arg', 'graphicx'),
    _CodePiece('brace', '}'),
  ]),
  _EditorLine(
    '+',
    [
      _CodePiece('cmd', r'\usepackage'),
      _CodePiece('brace', '{'),
      _CodePiece('arg', 'booktabs'),
      _CodePiece('brace', '}'),
    ],
    pending: true,
  ),
  _EditorLine('4', [
    _CodePiece('cmd', r'\begin'),
    _CodePiece('brace', '{'),
    _CodePiece('env', 'document'),
    _CodePiece('brace', '}'),
  ]),
  _EditorLine('5', [
    _CodePiece('cmd', r'\title'),
    _CodePiece('brace', '{'),
    _CodePiece('arg', 'Refracting Ideas'),
    _CodePiece('brace', '}'),
  ]),
  _EditorLine(
    '6',
    [
      _CodePiece('cmd', r'\maketitle'),
    ],
    caret: true,
  ),
  _EditorLine('7', [
    _CodePiece('cmd', r'\input'),
    _CodePiece('brace', '{'),
    _CodePiece('arg', 'sections/approach'),
    _CodePiece('brace', '}'),
  ]),
  _EditorLine('8', [
    _CodePiece('cmd', r'\bibliography'),
    _CodePiece('brace', '{'),
    _CodePiece('arg', 'references'),
    _CodePiece('brace', '}'),
  ]),
  _EditorLine('9', [
    _CodePiece('cmd', r'\end'),
    _CodePiece('brace', '{'),
    _CodePiece('env', 'document'),
    _CodePiece('brace', '}'),
  ]),
];
