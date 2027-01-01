import 'package:refract/domain/bibtex.dart';
import 'package:refract/domain/literature.dart';
import 'package:refract/domain/models.dart';
import 'package:test/test.dart';

const _bib = r'''
% a comment outside entries
@string{jml = "Journal of Machine Learning"}

@article{vaswani2017attention,
  author = {Vaswani, Ashish and Shazeer, Noam and Parmar, Niki},
  title = {{Attention Is All You Need}},
  journal = jml,
  year = 2017,
  pages = {5998--6008},
  doi = {10.48550/arXiv.1706.03762}
}

@book(lamport1994latex,
  author = "Leslie Lamport",
  title = "LaTeX: A Document Preparation System",
  publisher = {Addison-Wesley},
  year = {1994}
)

@misc{notes,
  title = {A Note with {Nested} Braces and {\&} Ampersand},
  year = 2020
}
''';

Project projectWith(Map<String, ProjectFile> files) => Project(
  id: 'prj',
  name: 'Test',
  createdAt: DateTime.utc(2027),
  updatedAt: DateTime.utc(2027),
  mainFile: 'main.tex',
  files: files,
);

void main() {
  group('BibTeX parsing', () {
    test('extracts entries with braces, parentheses, quoted values and nested braces', () {
      final entries = parseBibtex(_bib);
      expect(entries.map((e) => e.key), ['vaswani2017attention', 'lamport1994latex', 'notes']);
      final attention = entries.first;
      expect(attention.type, 'article');
      expect(attention.title, '{Attention Is All You Need}');
      expect(attention.displayTitle, 'Attention Is All You Need');
      expect(attention.year, '2017');
      expect(attention.venue, 'jml');
      expect(attention.doi, '10.48550/arXiv.1706.03762');
      expect(attention.authors, ['Vaswani, Ashish', 'Shazeer, Noam', 'Parmar, Niki']);
      expect(attention.displayAuthors, 'Ashish Vaswani et al.');
      expect(entries[1].type, 'book');
      expect(entries[1].author, 'Leslie Lamport');
      expect(entries[1].venue, 'Addison-Wesley');
      expect(entries[2].displayTitle, 'A Note with Nested Braces and & Ampersand');
    });

    test('ignores comments, strings, preambles and malformed entries', () {
      final entries = parseBibtex('''
@comment{ignored}
@preamble{"\\\\newcommand{\\\\foo}{bar}"}
@article{good, title={Good}, year={2024}}
@article{, title={No key}}
@article{empty,}
@article{alsogood, title="Second", year="2025"}
''');
      expect(entries.map((e) => e.key), ['good', 'alsogood']);
      expect(entries.last.title, 'Second');
      expect(parseBibtex('not bibtex at all'), isEmpty);
    });

    test('is resilient to trailing commas and unknown fields', () {
      final entry = parseBibtex(
        r'@inproceedings{k, author={A and B}, title={T}, booktitle={Venue}, custom={x}, year={2022},}',
      ).single;
      expect(entry.type, 'inproceedings');
      expect(entry.venue, 'Venue');
      expect(entry.fields['custom'], 'x');
      expect(entry.displayAuthors, 'A & B');
    });
  });

  group('BibTeX formatting', () {
    test('escapes special characters once and strips display markup', () {
      expect(escapeBibValue('A & B: 50% of R&D_2 #1'), r'A \& B: 50\% of R\&D\_2 \#1');
      expect(escapeBibValue(r'already \& escaped'), r'already \& escaped');
      expect(plainBibText(r'\emph{Attention} \& {Memory}'), 'Attention & Memory');
    });

    test('formatBibEntry round-trips through the parser', () {
      const entry = BibEntry(
        key: 'test2024title',
        type: 'article',
        fields: {
          'author': 'Doe, Jane and Roe, Richard',
          'title': '{A {Great} Title}',
          'journal': r'Journal \& Review',
          'year': '2024',
          'doi': '10.1000/xyz',
          'url': 'https://example.org/paper',
        },
      );
      final formatted = formatBibEntry(entry);
      expect(formatted, contains('@article{test2024title,'));
      expect(formatted, contains('  title = {{A {Great} Title}},'));
      final parsed = parseBibtex(formatted).single;
      expect(parsed.key, entry.key);
      expect(parsed.title, entry.fields['title']);
      expect(parsed.venue, r'Journal \& Review');
      expect(parsed.doi, '10.1000/xyz');
    });
  });

  group('Citation keys', () {
    test('build author + year + significant title word', () {
      expect(
        generateCitationKey(
          author: 'Vaswani, Ashish and Shazeer, Noam',
          year: '2017',
          title: 'Attention Is All You Need',
        ),
        'vaswani2017attention',
      );
      expect(generateCitationKey(author: 'Jane Doe', year: '2024', title: 'The Study of Things'), 'doe2024study');
      expect(generateCitationKey(author: 'Müller, Jörg', year: '2021', title: 'Über Algorithmen'), 'muller2021uber');
      expect(generateCitationKey(author: '', year: '', title: 'A An The'), 'anonndpaper');
    });

    test('deduplicates keys with letter suffixes then numeric fallback', () {
      expect(
        generateCitationKey(author: 'Doe, Jane', year: '2024', title: 'Graphs', taken: {'doe2024graphs'}),
        'doe2024graphsb',
      );
      final many = {for (var i = 0; i < 26; i++) 'doe2024graphs${String.fromCharCode(98 + i)}'}..add('doe2024graphs');
      expect(generateCitationKey(author: 'Doe, Jane', year: '2024', title: 'Graphs', taken: many), 'doe2024graphs-2');
    });
  });

  group('OpenAlex parsing', () {
    final openAlexJson = {
      'results': [
        {
          'id': 'https://openalex.org/W1',
          'doi': 'https://doi.org/10.48550/arXiv.1706.03762',
          'title': 'Attention Is All You Need',
          'publication_year': 2017,
          'cited_by_count': 123456,
          'authorships': [
            {
              'author': {'display_name': 'Ashish Vaswani'},
            },
            {
              'author': {'display_name': 'Noam Shazeer'},
            },
            {
              'author': {'display_name': 'Niki Parmar'},
            },
            {
              'author': {'display_name': 'Jakob Uszkoreit'},
            },
          ],
          'primary_location': {
            'landing_page_url': 'https://example.org/attention',
            'source': {'display_name': 'NeurIPS'},
          },
          'open_access': {'oa_url': 'https://arxiv.org/pdf/1706.03762'},
        },
        {'id': 'missing-title', 'title': null},
        {
          'id': 'https://openalex.org/W2',
          'title': 'No Venue Paper',
          'publication_year': null,
          'authorships': [],
          'primary_location': {'source': null},
          'doi': null,
        },
      ],
    };

    test('maps OpenAlex works into papers', () {
      final papers = parseOpenAlexWorks(openAlexJson);
      expect(papers.length, 2);
      final first = papers.first;
      expect(first.title, 'Attention Is All You Need');
      expect(first.authors.first, 'Ashish Vaswani');
      expect(first.year, 2017);
      expect(first.venue, 'NeurIPS');
      expect(first.doi, '10.48550/arXiv.1706.03762');
      expect(first.url, 'https://doi.org/10.48550/arXiv.1706.03762');
      expect(first.openAccessUrl, 'https://arxiv.org/pdf/1706.03762');
      expect(first.citedBy, 123456);
      expect(first.authorLine, 'Ashish Vaswani, Noam Shazeer, Niki Parmar et al.');
      final second = papers.last;
      expect(second.year, isNull);
      expect(second.venue, '');
      expect(second.authorLine, 'Unknown authors');
      expect(second.link, 'https://openalex.org/W2');
    });

    test('handles empty and malformed OpenAlex responses', () {
      expect(parseOpenAlexWorks({}), isEmpty);
      expect(parseOpenAlexWorks({'results': 'nope'}), isEmpty);
      expect(
        parseOpenAlexWorks({
          'results': [null, 3, 'x'],
        }),
        isEmpty,
      );
    });

    test('creates a BibTeX entry from an OpenAlex paper', () {
      final paper = parseOpenAlexWorks(openAlexJson).first;
      final entry = bibEntryForPaper(paper, taken: {'vaswani2017attention'});
      expect(entry.key, 'vaswani2017attentionb');
      expect(entry.type, 'article');
      expect(entry.fields['author'], 'Ashish Vaswani and Noam Shazeer and Niki Parmar and Jakob Uszkoreit');
      expect(entry.fields['title'], '{Attention Is All You Need}');
      expect(entry.fields['journal'], 'NeurIPS');
      expect(entry.fields['year'], '2017');
      expect(entry.fields['doi'], '10.48550/arXiv.1706.03762');
      expect(formatBibEntry(entry), contains('@article{vaswani2017attentionb,'));
    });

    test('uses @misc when the paper has no venue', () {
      const paper = Paper(
        title: 'A Preprint & Notes',
        authors: ['Doe, Jane'],
        year: 2025,
        doi: 'https://doi.org/10.1000/abc',
      );
      final entry = bibEntryForPaper(paper, taken: {'doe2025preprint'});
      expect(entry.type, 'misc');
      expect(entry.key, 'doe2025preprintb');
      expect(entry.fields['howpublished'], 'Preprint');
      expect(entry.fields['title'], r'{A Preprint \& Notes}');
      expect(entry.fields['doi'], '10.1000/abc');
    });
  });

  group('Crossref parsing', () {
    final crossrefJson = {
      'message': {
        'items': [
          {
            'title': ['Deep Residual Learning for Image Recognition'],
            'author': [
              {'given': 'Kaiming', 'family': 'He'},
              {'given': 'Xiangyu', 'family': 'Zhang'},
              {'name': 'The Consortium'},
            ],
            'issued': {
              'date-parts': [
                [2016, 6, 27],
              ],
            },
            'container-title': ['CVPR'],
            'DOI': '10.1109/CVPR.2016.90',
            'URL': 'https://doi.org/10.1109/CVPR.2016.90',
            'is-referenced-by-count': 200000,
          },
          {'title': []},
          {
            'title': ['No Date'],
            'issued': <String, dynamic>{},
          },
        ],
      },
    };

    test('maps Crossref works into papers', () {
      final papers = parseCrossrefWorks(crossrefJson);
      expect(papers.length, 2);
      final first = papers.first;
      expect(first.title, 'Deep Residual Learning for Image Recognition');
      expect(first.authors, ['Kaiming He', 'Xiangyu Zhang', 'The Consortium']);
      expect(first.year, 2016);
      expect(first.venue, 'CVPR');
      expect(first.doi, '10.1109/CVPR.2016.90');
      expect(first.citedBy, 200000);
      expect(first.source, 'Crossref');
      expect(papers.last.year, isNull);
      expect(parseCrossrefWorks({}), isEmpty);
    });
  });

  group('Project bibliography', () {
    test('collects entries and keys across .bib files without duplicates', () {
      final project = projectWith({
        'main.tex': const ProjectFile(path: 'main.tex', content: r'\label{sec:intro}\label{eq:main}\label{sec:intro}'),
        'refs.bib': const ProjectFile(path: 'refs.bib', content: '@article{a, title={A}}\n@article{b, title={B}}'),
        'more.bib': const ProjectFile(
          path: 'more.bib',
          content: '@article{b, title={Duplicate B}}\n@book{c, title={C}}',
        ),
        'binary.bib': const ProjectFile(path: 'binary.bib', content: 'not parsed', isBinary: true),
      });
      final entries = projectBibEntries(project);
      expect(entries.map((e) => e.key).toSet(), {'a', 'b', 'c'});
      expect(entries.length, 3);
      expect(projectCitationKeys(project), {'a', 'b', 'c'});
      expect(projectLabels(project), {'sec:intro', 'eq:main'});
    });

    test('appendBibEntries creates references.bib when missing and appends when present', () {
      final empty = projectWith({'main.tex': const ProjectFile(path: 'main.tex', content: 'x')});
      const entry = BibEntry(key: 'k1', type: 'article', fields: {'title': '{T}'});
      final created = appendBibEntries(empty, [entry]);
      expect(created.files.containsKey('references.bib'), isTrue);
      expect(created.files['references.bib']!.content, contains('@article{k1,'));

      final updated = appendBibEntries(created, [
        const BibEntry(key: 'k2', type: 'book', fields: {'title': '{U}'}),
      ]);
      final content = updated.files['references.bib']!.content;
      expect(content, contains('@article{k1,'));
      expect(content, contains('@book{k2,'));
      expect(parseBibtex(content).map((e) => e.key), ['k1', 'k2']);
    });
  });
}
