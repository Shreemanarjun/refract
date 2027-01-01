import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../domain/literature.dart';

class LiteratureResult {
  const LiteratureResult({required this.papers, required this.source, this.notice = ''});

  final List<Paper> papers;
  final String source;
  final String notice;
}

class LiteratureException implements Exception {
  const LiteratureException(this.message);

  final String message;

  @override
  String toString() => message;
}

Uri openAlexUri(String query, int limit) => Uri.https('api.openalex.org', '/works', {
  'search': query,
  'per-page': '$limit',
  'select': 'id,doi,title,publication_year,authorships,primary_location,cited_by_count,open_access',
});

Uri crossrefUri(String query, int limit) => Uri.https('api.crossref.org', '/works', {
  'query': query,
  'rows': '$limit',
  'select': 'DOI,title,author,issued,container-title,URL,is-referenced-by-count',
});

Future<LiteratureResult> searchLiterature(String query, {int limit = 8, http.Client? client}) async {
  final cleaned = query.trim();
  if (cleaned.length < 2) throw const LiteratureException('Type at least two characters to search the literature.');
  final owned = client == null;
  final httpClient = client ?? http.Client();
  try {
    try {
      final response = await httpClient
          .get(openAlexUri(cleaned, limit), headers: {'Accept': 'application/json'})
          .timeout(const Duration(seconds: 20));
      if (response.statusCode == 200) {
        final decoded = jsonDecode(response.body);
        if (decoded is Map) {
          final papers = parseOpenAlexWorks(Map<String, dynamic>.from(decoded));
          if (papers.isNotEmpty) return LiteratureResult(papers: papers.take(limit).toList(), source: 'OpenAlex');
        }
      }
    } catch (_) {
      // Fall through to Crossref.
    }
    try {
      final response = await httpClient
          .get(crossrefUri(cleaned, limit), headers: {'Accept': 'application/json'})
          .timeout(const Duration(seconds: 20));
      if (response.statusCode == 200) {
        final decoded = jsonDecode(response.body);
        if (decoded is Map) {
          final papers = parseCrossrefWorks(Map<String, dynamic>.from(decoded));
          if (papers.isNotEmpty) {
            return LiteratureResult(
              papers: papers.take(limit).toList(),
              source: 'Crossref',
              notice: 'OpenAlex was unavailable, so these results come from Crossref.',
            );
          }
        }
      }
    } catch (_) {
      // Report one clear error below.
    }
    throw const LiteratureException('Literature search is unavailable right now. Check your connection and try again.');
  } on LiteratureException {
    rethrow;
  } catch (_) {
    throw const LiteratureException('Literature search is unavailable right now. Check your connection and try again.');
  } finally {
    if (owned) httpClient.close();
  }
}
