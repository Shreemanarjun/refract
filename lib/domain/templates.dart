import 'figure_asset.dart';
import 'models.dart';

class ProjectTemplate {
  const ProjectTemplate({
    required this.id,
    required this.name,
    required this.tagline,
    required this.description,
    required this.icon,
    required this.mainFile,
    required this.textFiles,
    this.includeFigure = false,
  });

  final String id;
  final String name;
  final String tagline;
  final String description;
  final String icon;
  final String mainFile;
  final Map<String, String> textFiles;
  final bool includeFigure;

  Map<String, ProjectFile> buildFiles() {
    final files = <String, ProjectFile>{
      for (final entry in textFiles.entries) entry.key: ProjectFile(path: entry.key, content: entry.value),
    };
    if (includeFigure) {
      files['figures/result.png'] = const ProjectFile(
        path: 'figures/result.png',
        content: resultFigurePngBase64,
        isBinary: true,
      );
    }
    return files;
  }

  Project createProject({String? name, DateTime? now}) {
    final timestamp = (now ?? DateTime.now()).toUtc();
    return Project(
      id: newId('prj'),
      name: name ?? this.name,
      createdAt: timestamp,
      updatedAt: timestamp,
      mainFile: mainFile,
      files: buildFiles(),
      templateId: id,
    );
  }
}

const _sampleBib = r'''@article{shannon1948mathematical,
  author = {Shannon, Claude E.},
  title = {{A Mathematical Theory of Communication}},
  journal = {Bell System Technical Journal},
  year = {1948},
  volume = {27},
  number = {3},
  pages = {379--423},
  doi = {10.1002/j.1538-7305.1948.tb01338.x}
}

@inproceedings{vaswani2017attention,
  author = {Vaswani, Ashish and Shazeer, Noam and Parmar, Niki and Uszkoreit, Jakob and Jones, Llion and Gomez, Aidan N. and Kaiser, Lukasz and Polosukhin, Illia},
  title = {{Attention Is All You Need}},
  booktitle = {Advances in Neural Information Processing Systems},
  year = {2017},
  volume = {30}
}

@book{lamport1994latex,
  author = {Lamport, Leslie},
  title = {{LaTeX: A Document Preparation System}},
  publisher = {Addison-Wesley},
  year = {1994},
  edition = {2nd}
}
''';

const _researchMain = r'''\documentclass[11pt]{article}
\usepackage[margin=1in]{geometry}
\usepackage{amsmath,amssymb}
\usepackage{graphicx}
\usepackage{booktabs}
\usepackage[numbers,sort&compress]{natbib}
\usepackage[hidelinks]{hyperref}

\title{A Context-Aware Workspace for Scientific Writing}
\author{Researcher\\Independent Scholar}
\date{\today}

\begin{document}
\maketitle

\begin{abstract}
Writing a paper is an exercise in maintaining context: notation, citations, figures, and claims must stay consistent as a manuscript evolves. We describe a browser-native workspace that keeps those elements connected, compiles LaTeX locally, and treats AI suggestions as reviewable edits rather than silent rewrites.
\end{abstract}

\section{Introduction}
Scientific manuscripts are dense graphs of interdependent ideas. A symbol introduced in Section~2 reappears in an equation in Section~3 and in a table in Section~4. Traditional editing tools keep the source files, but leave the author to hold the relationships in mind. Recent work on document preparation systems has shown how tightly a source format and its tooling can be coupled \citep{lamport1994latex}.

In this paper we study a simple question: what changes when the compiler, the bibliography, and an AI collaborator share one live view of the project? Our approach builds on sequence models that attend over long contexts \citep{vaswani2017attention} and on the information-theoretic view of communication introduced by \citet{shannon1948mathematical}.

\section{Method}
Let $x = (x_1, \dots, x_n)$ be the project state and let $q$ be an author request. A context encoder produces a representation
\begin{equation}
  h = \sum_{i=1}^{n} \alpha_i(x, q)\, f(x_i), \qquad
  \alpha_i = \frac{\exp(e_i)}{\sum_j \exp(e_j)},
  \label{eq:attention}
\end{equation}
where $e_i$ scores how relevant file $x_i$ is to the request. Equation~\eqref{eq:attention} is deliberately simple: every suggestion is grounded in files the author can inspect.

\begin{figure}[ht]
  \centering
  \includegraphics[width=0.86\linewidth]{figures/result.png}
  \caption{Retrieval accuracy grows with the available context. Scores are illustrative and included to demonstrate figure handling in the template.}
  \label{fig:results}
\end{figure}

\section{Results}
Figure~\ref{fig:results} summarizes the behavior of the workspace as context grows. Table~\ref{tab:compare} contrasts three editing workflows.

\begin{table}[ht]
  \centering
  \caption{Editing workflows compared.}
  \label{tab:compare}
  \begin{tabular}{lrrr}
    \toprule
    Workflow & Context & Local compile & Reviewable edits \\
    \midrule
    Copy to chat & Manual & No & No \\
    Cloud editor & Project & Remote & Partial \\
    This workspace & Full project & Browser & Yes \\
    \bottomrule
  \end{tabular}
\end{table}

\section{Conclusion}
A writing environment should make the whole manuscript visible to the tools that help shape it, without taking authorship away from the researcher. Compiling locally and confirming every edit keeps the loop fast, private, and accountable.

\bibliographystyle{plainnat}
\bibliography{references}

\end{document}
''';

const _twoColumnMain = r'''\documentclass[10pt,twocolumn]{article}
\usepackage[margin=0.75in]{geometry}
\usepackage{amsmath,amssymb}
\usepackage{booktabs}
\usepackage[numbers]{natbib}
\usepackage[hidelinks]{hyperref}

\title{Notes on Fast Iteration for Two-Column Manuscripts}
\author{Your Name\\Your Institution}
\date{\today}

\begin{document}
\maketitle

\begin{abstract}
Two-column formats reward concise prose and stable notation. This template provides a clean starting point with equations, a results table, and a BibTeX bibliography that compiles in the browser.
\end{abstract}

\section{Introduction}
Short feedback loops matter when a manuscript is revised many times. A local compiler removes queue time from the editing cycle and lets authors check every change immediately \citep{lamport1994latex}.

\section{Approach}
Suppose a draft has $m$ sections and $n$ references. The cost of a revision can be written as
\begin{equation}
  C = \sum_{i=1}^{m} \left( t_i + \lambda\, r_i \right),
  \label{eq:cost}
\end{equation}
where $t_i$ is the time spent waiting for feedback and $r_i$ is the effort spent re-reading surrounding text. Reducing both terms is the goal of a context-aware editor.

\section{Discussion}
Equation~\eqref{eq:cost} suggests that waiting time compounds across sections. Keeping the compiler and the assistant inside the same workspace shortens each iteration. Table~\ref{tab:steps} lists the loop we recommend.

\begin{table}[ht]
  \centering
  \caption{A tight revision loop.}
  \label{tab:steps}
  \begin{tabular}{lr}
    \toprule
    Step & Typical time \\
    \midrule
    Draft & 30 min \\
    Compile & 4 s \\
    Review & 10 min \\
    \bottomrule
  \end{tabular}
\end{table}

\section{Conclusion}
Structure the manuscript so each claim is easy to locate, cite, and check. Fast tools help, but clarity in the source matters more.

\bibliographystyle{plainnat}
\bibliography{references}

\end{document}
''';

const _letterMain = r'''\documentclass[11pt]{article}
\usepackage[margin=1in]{geometry}
\setlength{\parindent}{0pt}
\setlength{\parskip}{0.85em}

\begin{document}

\begin{flushright}
Your Name\\
Your Institution\\
you@example.com
\end{flushright}

\today

\vspace{1em}
Hiring Committee\\
Department of Interesting Problems

\vspace{1em}
Dear Members of the Committee,

I am writing to express my interest in the position advertised in your department. My research sits at the intersection of scientific computing and tools for reliable writing, and I am excited by the opportunity to contribute to your group.

In my current work I build systems that keep authors close to their sources while making review and compilation immediate. I enjoy teaching, mentoring, and turning prototypes into software that other researchers can depend on.

I would welcome the chance to discuss how my experience could support your department's research and teaching mission. Thank you for your time and consideration.

\vspace{1em}
Sincerely,\\[2em]
Your Name

\end{document}
''';

const _problemSetMain = r'''\documentclass[11pt]{article}
\usepackage[margin=1in]{geometry}
\usepackage{amsmath,amssymb,amsthm}

\newtheorem{problem}{Problem}
\theoremstyle{remark}
\newtheorem*{solution}{Solution}

\title{Problem Set 1}
\author{Your Name}
\date{\today}

\begin{document}
\maketitle

\section*{Instructions}
Show your reasoning. You may cite standard results, but state any theorem you use.

\begin{problem}
Let $A$ be an $n \times n$ matrix with eigenvalues $\lambda_1, \dots, \lambda_n$. Express $\operatorname{tr}(A)$ and $\det(A)$ in terms of the eigenvalues.
\end{problem}

\begin{solution}
The trace is the sum of the eigenvalues and the determinant is their product:
\begin{equation}
  \operatorname{tr}(A) = \sum_{i=1}^{n} \lambda_i,
  \qquad
  \det(A) = \prod_{i=1}^{n} \lambda_i.
  \label{eq:invariants}
\end{equation}
Both identities follow from the characteristic polynomial $p_A(t) = \det(tI - A)$.
\end{solution}

\begin{problem}
Compute the expected number of comparisons needed to find the maximum of $n$ distinct numbers.
\end{problem}

\begin{solution}
Every element except the maximum must lose at least one comparison, and the maximum must win $n-1$ comparisons. A single-elimination tournament achieves both bounds, so the expected and worst-case number of comparisons is
\begin{equation}
  T(n) = n - 1.
  \label{eq:max}
\end{equation}
\end{solution}

\end{document}
''';

const _blankMain = r'''\documentclass[11pt]{article}
\usepackage[margin=1in]{geometry}
\usepackage{amsmath,amssymb}
\usepackage{graphicx}
\usepackage{booktabs}
\usepackage[hidelinks]{hyperref}

\title{Untitled Paper}
\author{Your Name}
\date{\today}

\begin{document}
\maketitle

\begin{abstract}
Start with a concise summary of the question, approach, and result.
\end{abstract}

\section{Introduction}
Begin writing here.

\end{document}
''';

const _resumeMain = r'''\documentclass[10pt,letterpaper]{article}
\usepackage[T1]{fontenc}
\usepackage{lmodern}
\usepackage[left=0.6in,right=0.6in,top=0.55in,bottom=0.55in]{geometry}
\usepackage{xcolor}
\usepackage{enumitem}
\usepackage[hidelinks]{hyperref}

% Ensure ligatures and Unicode characters extract cleanly in ATS parsers.
\ifcsname pdfgentounicode\endcsname
  \input{glyphtounicode}
  \pdfgentounicode=1
\fi

% Disable hyphenation so technical keywords never split across lines.
\hyphenpenalty=10000
\exhyphenpenalty=10000
\tolerance=2000
\emergencystretch=1em
\pagestyle{empty}
\setlength{\parindent}{0pt}
\setlength{\parskip}{0pt}

\definecolor{accent}{HTML}{1E3A5F}
\definecolor{muted}{HTML}{4B5563}

\newcommand{\resumesection}[1]{%
  \vspace{10pt}%
  {\large\bfseries\color{accent}\MakeUppercase{#1}}\par
  \vspace{2pt}%
  {\color{accent}\hrule height 0.7pt}\par
  \vspace{5pt}%
}

\newcommand{\roleheader}[4]{%
  \textbf{#1} \textbar{} \textit{#2} \hfill {\small\color{muted}#3 \textbar{} #4}\par
  \vspace{2pt}%
}

\newcommand{\projectheader}[3]{%
  \textbf{#1} \textbar{} {\small\textit{#2}} \hfill {\small\color{muted}#3}\par
  \vspace{2pt}%
}

\setlist[itemize]{
  leftmargin=1.35em,
  itemsep=2pt,
  topsep=2pt,
  parsep=0pt,
  partopsep=0pt,
  label=\textbullet
}

\begin{document}
\raggedright

% --- HEADER (plain text labels only; no icon fonts) ---
\begin{center}
  {\LARGE\bfseries\color{accent} Alex Rivera}\\[3pt]
  {\small\textit{Senior Software Engineer (Mobile \& Backend)}}\\[4pt]
  {\small
    San Francisco, CA \textbar{}
    +1 555-010-1234 \textbar{}
    \href{mailto:alex@example.com}{alex@example.com}\\[2pt]
    \href{https://alexrivera.dev}{https://alexrivera.dev} \textbar{}
    \href{https://github.com/alexrivera}{https://github.com/alexrivera} \textbar{}
    \href{https://linkedin.com/in/alexrivera}{https://linkedin.com/in/alexrivera}
  }
\end{center}

\resumesection{Professional Summary}
Senior Software Engineer with 5+ years of experience shipping mobile and backend systems used by 1M+ users across healthcare, fintech, and logistics. Specializes in offline-first architecture, real-time sync, and AI-powered voice workflows across 30+ languages. Full-stack across Flutter, Dart, Kotlin, FastAPI, Ktor, and Spring Boot with end-to-end ownership from system design through App Store and Play Store releases.

\resumesection{Technical Skills}
\textbf{Mobile:} Flutter, Dart, iOS, Android, SwiftUI, Kotlin Multiplatform (KMP), Jetpack Compose\par
\vspace{2pt}
\textbf{State Management:} Riverpod, Bloc, GetX, Clean Architecture\par
\vspace{2pt}
\textbf{Backend:} Python (FastAPI), Kotlin (Ktor), Java (Spring Boot), Dart (Serverpod), Node.js\par
\vspace{2pt}
\textbf{Networking \& APIs:} REST APIs, WebSockets, Dio, Retrofit, Ktor Client, GraphQL\par
\vspace{2pt}
\textbf{Databases \& Storage:} PostgreSQL, Supabase, Firebase (Firestore, Auth, Messaging), SQLite, Hive\par
\vspace{2pt}
\textbf{DevOps \& Tools:} CI/CD, Git, GitHub Actions, Docker, Unit Testing, Dart FFI

\resumesection{Work Experience}
\roleheader{Senior Software Engineer (Mobile \& Backend)}{Northstar Systems}{Remote}{09/2024 -- Present}
\begin{itemize}
  \item Led end-to-end delivery of 3 cross-platform production apps across Android, iOS, and Windows from architecture through release.
  \item Built offline-first logistics and port operations workflows with Riverpod and WebSocket sync for reliable low-connectivity use.
  \item Optimized HTTP and WebSocket pipelines, standardized multilingual localization patterns, and reduced sync latency by 35\%.
  \item Published open-source libraries for async form state management and low-level native printer integration via Dart FFI.
\end{itemize}

\vspace{6pt}
\roleheader{Senior Software Engineer (Mobile \& Backend)}{Signal Labs}{New York, NY}{03/2024 -- 08/2024}
\begin{itemize}
  \item Architected and shipped an AI-powered, offline-first voice notes app reaching 16K+ active users, 1M+ notes, and a 4.9-star rating.
  \item Built real-time transcription in 99+ languages, automated summaries, WhatsApp integration, and cross-device cloud sync on Supabase.
  \item Refactored local-remote sync streams and caching strategies, reducing redundant API calls by 42\% and improving data freshness.
  \item Designed client-side rate limiting and confidence scoring to keep LLM inference costs predictable across concurrent sessions.
\end{itemize}

\vspace{6pt}
\roleheader{Software Engineer (Mobile \& Backend)}{Clearpay Technologies}{Austin, TX}{12/2021 -- 02/2024}
\begin{itemize}
  \item Delivered a mobile eWallet surpassing 1M+ downloads with QR payments, bill split, end-to-end body encryption, and root detection.
  \item Built a two-sided booking platform (5,000+ downloads) with live dispatch tracking, push notifications, and payment gateway integration.
  \item Established CI/CD pipelines and unit testing practices, cutting release cycle time by 30\% while mentoring 3 junior engineers.
  \item Reduced production app binary size by 20\% through dependency cleanup, dead-code removal, and asset optimization.
\end{itemize}

\resumesection{Projects}
\projectheader{Offline Sync Framework}{Dart, Flutter, Open Source}{01/2025 -- Present}
\begin{itemize}
  \item Engineered an offline-first data sync framework with conflict resolution and local-remote reconciliation (300+ monthly downloads).
\end{itemize}

\vspace{4pt}
\projectheader{Async Form State Library}{Flutter, Dart, Open Source}{01/2025 -- Present}
\begin{itemize}
  \item Developed a lightweight multi-step form validation library used across production apps (600+ monthly downloads).
\end{itemize}

\vspace{4pt}
\projectheader{Clinical Care Platform}{Flutter, Riverpod, WebSockets}{06/2024 -- Present}
\begin{itemize}
  \item Designed a multi-role clinical workflow app (doctor, nurse, patient) with offline-aware monitoring and role-based access control.
\end{itemize}

\resumesection{Education}
\textbf{Master of Computer Applications (MCA)} \textbar{} State Institute of Technology \hfill {\small\color{muted}08/2019 -- 07/2021}\par
{\small CGPA: 9.07 / 10 (First Class with Distinction)}\par
\vspace{4pt}
\textbf{B.Sc. in Computer Science} \textbar{} State University \hfill {\small\color{muted}07/2016 -- 06/2019}\par
{\small CGPA: 8.36 / 10}

\end{document}
''';

const _sampleMain = r'''\documentclass[11pt]{article}
\usepackage[margin=1in]{geometry}
\usepackage{amsmath,amssymb}
\usepackage{graphicx}
\usepackage{booktabs}
\usepackage[numbers,sort&compress]{natbib}
\usepackage[hidelinks]{hyperref}

\title{Refracting Ideas: A Browser-Native Workspace for Scientific Writing}
\author{Refract Demo\\Open Research Collective}
\date{\today}

\begin{document}
\maketitle

\begin{abstract}
Scientific writing deserves tools that keep pace with the way ideas develop. Refract is an open-source, browser-native LaTeX workspace that unites a multi-file editor, a real TeX Live compiler, bibliography discovery, and an AI collaborator that proposes changes for approval. In order to keep manuscripts private by default, the editor utilizes WebAssembly to compile documents directly on the reader's machine. We describe the design, walk through the editing loop, and show how reviewable AI edits preserve author control.
\end{abstract}

\section{Introduction}
A research paper is more than a sequence of paragraphs. It is a network of definitions, equations, figures, and citations that must remain consistent as the argument evolves. When those pieces live in separate tools, authors spend attention moving context between them instead of thinking about the science.

Refract keeps the whole project in view. Every file, equation, citation, and figure is available to the editor and to the assistant at the moment it is needed. The system builds on decades of work on document preparation \citep{lamport1994latex}, on attention mechanisms that reason over long contexts \citep{vaswani2017attention}, and on the information-theoretic foundations of communication \citep{shannon1948mathematical}.

\section{Design principles}
Three principles guide the workspace. First, the source of truth stays plain LaTeX: projects export as ordinary files and remain editable anywhere. Second, compilation happens locally in the browser, so there is no build queue and no manuscript leaves the device unless the author connects an AI provider. Third, every AI suggestion is a visible, reversible proposal rather than a silent rewrite.

\input{sections/approach}

\section{Results}
Figure~\ref{fig:benchmark} illustrates how additional context improves retrieval accuracy in our illustrative benchmark. The figure is compiled directly into the PDF from an uploaded image asset using the standard \texttt{graphicx} pipeline.

\begin{figure}[ht]
  \centering
  \includegraphics[width=0.86\linewidth]{figures/result.png}
  \caption{Retrieval accuracy as the available context grows. Illustrative data bundled with the demo project.}
  \label{fig:benchmark}
\end{figure}

Table~\ref{tab:loop} summarizes the editing loop. A full compile of this document takes only a few seconds after the TeX engine is cached.

\begin{table}[ht]
  \centering
  \caption{The Refract editing loop.}
  \label{tab:loop}
  \begin{tabular}{lll}
    \toprule
    Step & Where it runs & What the author sees \\
    \midrule
    Draft & In the browser & Syntax-highlighted source \\
    Compile & WebAssembly & PDF preview and logs \\
    Revise & Assistant panel & Reviewable edit proposals \\
    Share & Link or zip & A portable project snapshot \\
    \bottomrule
  \end{tabular}
\end{table}

\section{Discussion}
The workspace does not try to replace the author. It shortens the distance between a question about the manuscript and an answer grounded in the manuscript itself. Because every proposed change must be confirmed and can be undone, the author stays in control of the final text.

Two trade-offs deserve mention. Compiling in the browser requires a modern WebAssembly runtime and an initial download of the TeX Live assets. The helper assistant also benefits from an optional API key for open-ended requests; without one, it still handles proofreading, outlines, and common compile errors locally.

\section{Conclusion}
Refract explores a simple idea: bring the compiler, the bibliography, and the assistant into the same room as the manuscript, and keep the author at the center of every decision. The result is a writing environment that is fast, transparent, and portable.

\bibliographystyle{plainnat}
\bibliography{references}

\end{document}
''';

const _sampleApproach = r'''\section{Approach}
Refract runs TeX Live inside a dedicated Web Worker. The main thread sends the project's source files, bibliography, and binary assets to the worker as a virtual filesystem. The worker resolves packages on demand and returns either a PDF or a structured error report.

\subsection{Reviewable AI edits}
An assistant request carries the full project context and the most recent compile status. When the model proposes a change, the response is parsed into a structured edit with a file path, an exact search fragment, and its replacement. The editor checks that the search fragment occurs exactly once before applying the edit, which prevents ambiguous patches from landing in the wrong place.

Each applied proposal remembers the file content from before and after the change. Undo is allowed only while the file still matches the post-edit content, so later manual edits are never overwritten silently. A snapshot of the project can be saved to version history at any time and restored with one click.

\subsection{Live collaboration}
For co-authors working in the same browser profile, a broadcast channel keeps open tabs in sync and shows who is present. Snapshot links carry a compressed copy of the project for sharing outside the browser, and every shared project can be imported as an editable copy.
''';

const samplePaperTemplate = ProjectTemplate(
  id: 'sample',
  name: 'Refracting Ideas',
  tagline: 'Sample paper',
  description: 'A complete multi-file demo paper with a figure, equation, citations, and a live bibliography.',
  icon: 'prism',
  mainFile: 'main.tex',
  includeFigure: true,
  textFiles: {
    'main.tex': _sampleMain,
    'sections/approach.tex': _sampleApproach,
    'references.bib': _sampleBib,
  },
);

const projectTemplates = <ProjectTemplate>[
  ProjectTemplate(
    id: 'blank',
    name: 'Blank article',
    tagline: 'Clean slate',
    description: 'A minimal article with the packages most papers need. Start typing and compile.',
    icon: 'file',
    mainFile: 'main.tex',
    textFiles: {
      'main.tex': _blankMain,
      'references.bib': '',
    },
  ),
  ProjectTemplate(
    id: 'research',
    name: 'Research paper',
    tagline: 'Full manuscript',
    description: 'Title, abstract, equations, a figure, a booktabs table, and a BibTeX bibliography.',
    icon: 'book',
    mainFile: 'main.tex',
    includeFigure: true,
    textFiles: {
      'main.tex': _researchMain,
      'references.bib': _sampleBib,
    },
  ),
  ProjectTemplate(
    id: 'two-column',
    name: 'Two-column paper',
    tagline: 'Conference format',
    description: 'A compact two-column layout with math, a table, and numeric citations.',
    icon: 'columns',
    mainFile: 'main.tex',
    textFiles: {
      'main.tex': _twoColumnMain,
      'references.bib': _sampleBib,
    },
  ),
  ProjectTemplate(
    id: 'letter',
    name: 'Cover letter',
    tagline: 'One page',
    description: 'A polished formal letter for applications, fellowships, or journal correspondence.',
    icon: 'mail',
    mainFile: 'main.tex',
    textFiles: {'main.tex': _letterMain},
  ),
  ProjectTemplate(
    id: 'problemset',
    name: 'Problem set',
    tagline: 'Teaching',
    description: 'Numbered problems with worked solutions, theorem environments, and display math.',
    icon: 'sigma',
    mainFile: 'main.tex',
    textFiles: {'main.tex': _problemSetMain},
  ),
  ProjectTemplate(
    id: 'resume',
    name: 'ATS resume',
    tagline: '100/100 ATS',
    description: 'Single-column, hyphen-free, icon-free resume with Unicode glyph mapping and live ATS scoring.',
    icon: 'shield',
    mainFile: 'main.tex',
    textFiles: {'main.tex': _resumeMain},
  ),
];

ProjectTemplate? templateById(String id) {
  if (id == 'sample') return samplePaperTemplate;
  for (final template in projectTemplates) {
    if (template.id == id) return template;
  }
  return null;
}

Project createSeedProject({DateTime? now}) =>
    samplePaperTemplate.createProject(name: 'Refracting Ideas — Demo Paper', now: now);
