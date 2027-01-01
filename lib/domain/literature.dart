import 'bibtex.dart';
import 'models.dart';

class Paper {
  const Paper({
    required this.title,
    required this.authors,
    this.year,
    this.venue = '',
    this.doi = '',
    this.url = '',
    this.citedBy = 0,
    this.openAccessUrl = '',
    this.source = 'OpenAlex',
  });

  final String title;
  final List<String> authors;
  final int? year;
  final String venue;
  final String doi;
  final String url;
  final int citedBy;
  final String openAccessUrl;
  final String source;

  String get authorLine {
    if (authors.isEmpty) return 'Unknown authors';
    if (authors.length <= 3) return authors.join(', ');
    return '${authors.take(3).join(', ')} et al.';
  }

  String? get link {
    if (url.trim().isNotEmpty) return url.trim();
    if (doi.trim().isNotEmpty) return 'https://doi.org/${doi.trim()}';
    if (openAccessUrl.trim().isNotEmpty) return openAccessUrl.trim();
    return null;
  }
}

String _cleanDoi(String raw) =>
    raw.replaceFirst(RegExp(r'^https?://(dx\.)?doi\.org/', caseSensitive: false), '').trim();

List<Paper> parseOpenAlexWorks(Map<String, dynamic> json) {
  final results = json['results'];
  if (results is! List) return const [];
  final papers = <Paper>[];
  for (final raw in results) {
    if (raw is! Map) continue;
    final title = (raw['title'] ?? '').toString().trim();
    if (title.isEmpty) continue;
    final authors = <String>[];
    final authorships = raw['authorships'];
    if (authorships is List) {
      for (final authorship in authorships) {
        if (authorship is! Map) continue;
        final author = authorship['author'];
        if (author is Map) {
          final name = (author['display_name'] ?? '').toString().trim();
          if (name.isNotEmpty) authors.add(name);
        }
      }
    }
    String venue = '';
    String landing = '';
    final location = raw['primary_location'];
    if (location is Map) {
      landing = (location['landing_page_url'] ?? '').toString();
      final source = location['source'];
      if (source is Map) venue = (source['display_name'] ?? '').toString();
    }
    final openAccess = raw['open_access'];
    final oaUrl = openAccess is Map ? (openAccess['oa_url'] ?? '').toString() : '';
    final doi = _cleanDoi((raw['doi'] ?? '').toString());
    papers.add(
      Paper(
        title: title,
        authors: authors,
        year: (raw['publication_year'] as num?)?.toInt(),
        venue: venue,
        doi: doi,
        url: doi.isNotEmpty ? 'https://doi.org/$doi' : (landing.isNotEmpty ? landing : (raw['id'] ?? '').toString()),
        citedBy: (raw['cited_by_count'] as num?)?.toInt() ?? 0,
        openAccessUrl: oaUrl,
        source: 'OpenAlex',
      ),
    );
  }
  return papers;
}

List<Paper> parseCrossrefWorks(Map<String, dynamic> json) {
  final message = json['message'];
  if (message is! Map) return const [];
  final items = message['items'];
  if (items is! List) return const [];
  final papers = <Paper>[];
  for (final raw in items) {
    if (raw is! Map) continue;
    final titleList = raw['title'];
    final title = titleList is List && titleList.isNotEmpty ? titleList.first.toString().trim() : '';
    if (title.isEmpty) continue;
    final authors = <String>[];
    final rawAuthors = raw['author'];
    if (rawAuthors is List) {
      for (final a in rawAuthors) {
        if (a is! Map) continue;
        final given = (a['given'] ?? '').toString().trim();
        final family = (a['family'] ?? '').toString().trim();
        final literal = (a['name'] ?? '').toString().trim();
        final full = [given, family].where((s) => s.isNotEmpty).join(' ').trim();
        if (full.isNotEmpty) {
          authors.add(full);
        } else if (literal.isNotEmpty) {
          authors.add(literal);
        }
      }
    }
    int? year;
    final issued = raw['issued'];
    if (issued is Map) {
      final parts = issued['date-parts'];
      if (parts is List && parts.isNotEmpty && parts.first is List && (parts.first as List).isNotEmpty) {
        final value = (parts.first as List).first;
        year = value is num ? value.toInt() : int.tryParse(value.toString());
      }
    }
    String firstString(Object? value) {
      if (value is List && value.isNotEmpty) return value.first.toString();
      return value?.toString() ?? '';
    }

    final doi = _cleanDoi((raw['DOI'] ?? '').toString());
    final url = (raw['URL'] ?? '').toString();
    papers.add(
      Paper(
        title: title,
        authors: authors,
        year: year,
        venue: firstString(raw['container-title']),
        doi: doi,
        url: url.isNotEmpty ? url : (doi.isNotEmpty ? 'https://doi.org/$doi' : ''),
        citedBy: (raw['is-referenced-by-count'] as num?)?.toInt() ?? 0,
        source: 'Crossref',
      ),
    );
  }
  return papers;
}

BibEntry bibEntryForPaper(Paper paper, {Set<String> taken = const {}}) {
  final author = paper.authors.isEmpty ? 'Anonymous' : paper.authors.join(' and ');
  final year = paper.year?.toString() ?? 'nd';
  final key = generateCitationKey(author: author, year: year, title: paper.title, taken: taken);
  final venue = paper.venue.trim();
  final fields = <String, String>{
    'author': escapeBibValue(author),
    'title': '{${escapeBibValue(paper.title)}}',
  };
  if (venue.isNotEmpty) {
    fields['journal'] = escapeBibValue(venue);
  } else {
    fields['howpublished'] = 'Preprint';
  }
  fields['year'] = year;
  if (paper.doi.trim().isNotEmpty) fields['doi'] = _cleanDoi(paper.doi);
  if (paper.url.trim().isNotEmpty) fields['url'] = paper.url.trim();
  return BibEntry(key: key, type: venue.isEmpty ? 'misc' : 'article', fields: fields);
}

String preferredBibPath(Project project) {
  final paths = project.files.values.where((f) => !f.isBinary && f.path.isBibFile).map((f) => f.path).toList();
  if (paths.isEmpty) return 'references.bib';
  final preferred = paths.where((p) => p == 'references.bib' || p == 'refs.bib').firstOrNull;
  return preferred ?? paths.first;
}

Project appendBibEntries(Project project, List<BibEntry> entries, {DateTime? now}) {
  if (entries.isEmpty) return project;
  final files = Map<String, ProjectFile>.from(project.files);
  final path = preferredBibPath(project);
  final existing = files[path];
  final formatted = entries.map(formatBibEntry).join('\n\n');
  if (existing == null) {
    files[path] = ProjectFile(path: path, content: '$formatted\n');
  } else {
    final base = existing.content.trimRight();
    files[path] = existing.copyWith(content: base.isEmpty ? '$formatted\n' : '$base\n\n$formatted\n');
  }
  return project.copyWith(files: files, updatedAt: (now ?? DateTime.now()).toUtc());
}
