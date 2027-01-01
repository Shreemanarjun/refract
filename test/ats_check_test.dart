import 'package:refract/domain/ats_check.dart';
import 'package:refract/domain/templates.dart';
import 'package:test/test.dart';

void main() {
  group('ATS resume checker', () {
    test('built-in resume template scores 100/100 (A+) with zero warnings or failures', () {
      final template = templateById('resume');
      expect(template, isNotNull);
      final source = template!.textFiles[template.mainFile]!;
      final report = evaluateResumeAts(source);
      expect(report.percentage, 100, reason: report.items.map((i) => '${i.id}: ${i.points}/${i.maxPoints} ${i.detail}').join('\n'));
      expect(report.grade, 'A+');
      expect(report.failedCount, 0);
      expect(report.warningCount, 0);
      expect(report.wordCount, greaterThanOrEqualTo(250));
      expect(report.bulletCount, greaterThanOrEqualTo(10));
      expect(report.metricCount, greaterThanOrEqualTo(5));
    });

    test('penalizes icon fonts, two-column layouts, tables, images, and mixed date formats', () {
      const badResume = r'''\documentclass[twocolumn]{article}
\usepackage{fontawesome5}
\usepackage{graphicx}
\begin{document}
\section{Stuff}
John Doe
\faPhone +1 555-123-4567
\begin{tabular}{ll} A & B \end{tabular}
\includegraphics{photo.png}
\begin{itemize}
  \item Did some tasks in 01/2023 -- 05/2024
  \item Worked on apps in Jan 2022 -- Dec 2022
  \item Helped team in 2021 -- 2022
\end{itemize}
\end{document}
''';
      final report = evaluateResumeAts(badResume);
      expect(report.percentage, lessThan(50));
      expect(report.failedCount, greaterThanOrEqualTo(3));

      final byId = {for (final item in report.items) item.id: item};
      expect(byId['no-icons']!.severity, AtsSeverity.fail);
      expect(byId['single-column']!.severity, AtsSeverity.fail);
      expect(byId['no-tables-images']!.severity, AtsSeverity.fail);
      expect(byId['dates']!.severity, AtsSeverity.warn);
      expect(byId['no-hyphenation']!.severity, AtsSeverity.warn);
    });

    test('detects missing contact fields and rewards standard sections and metrics', () {
      const minimal = r'''\documentclass{article}
\input{glyphtounicode}
\pdfgentounicode=1
\hyphenpenalty=10000
\begin{document}
\section{Summary}
Software engineer building distributed systems.
\section{Skills}
Dart, Flutter, Python, PostgreSQL.
\section{Experience}
\textbf{Acme Corp} 01/2023 -- Present
\begin{itemize}
  \item Built payments API serving 1M+ users with 99.9\% uptime.
  \item Reduced build time by 35\% across 4 pipelines.
  \item Led migration saving 20 hours per week.
  \item Shipped mobile app reaching 50K+ downloads and 4.8x ROI.
\end{itemize}
\section{Education}
B.Sc. Computer Science 01/2018 -- 01/2022
\end{document}
''';
      final report = evaluateResumeAts(minimal);
      final byId = {for (final item in report.items) item.id: item};
      expect(byId['contact']!.severity, AtsSeverity.fail);
      expect(byId['sections']!.severity, AtsSeverity.pass);
      expect(byId['glyph-unicode']!.severity, AtsSeverity.pass);
      expect(byId['no-hyphenation']!.severity, AtsSeverity.pass);
      expect(byId['metrics']!.severity, AtsSeverity.pass);
      expect(byId['dates']!.severity, AtsSeverity.pass);
    });
  });
}
