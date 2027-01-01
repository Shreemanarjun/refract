import 'models.dart';

final _commentLine = RegExp(r'(?<!\\)%.*$');
final _command = RegExp(r'\\[A-Za-z@]+\*?(?:\[[^\]]*\])?');
final _environment = RegExp(r'\\(?:begin|end)\{[^}]+\}');
final _mathDelimiters = RegExp(r'\$\$?|\\[\[\]()]');
final _word = RegExp(r"[A-Za-z0-9]+(?:['’\-][A-Za-z0-9]+)*");

int countLatexWords(String source) {
  var body = source;
  final begin = body.indexOf(r'\begin{document}');
  if (begin != -1) body = body.substring(begin + r'\begin{document}'.length);
  final end = body.indexOf(r'\end{document}');
  if (end != -1) body = body.substring(0, end);
  final withoutRefs = RegExp(
    r'\\(?:cite[a-zA-Z]*|ref|eqref|autoref|pageref|label|includegraphics|bibliography|bibliographystyle)\*?(?:\[[^\]]*\])*\{[^}]*\}',
  );
  final cleaned = body
      .split('\n')
      .where((line) => !line.trimLeft().startsWith('%'))
      .map((line) => line.replaceAll(_commentLine, ''))
      .join('\n')
      .replaceAll(_environment, ' ')
      .replaceAll(withoutRefs, ' ')
      .replaceAll(_command, ' ')
      .replaceAll(_mathDelimiters, ' ')
      .replaceAll(RegExp(r'[{}&_^~]'), ' ');
  return _word.allMatches(cleaned).length;
}

int countProjectWords(Project project) {
  var total = 0;
  for (final file in project.files.values) {
    if (!file.isBinary && file.path.isTexFile) total += countLatexWords(file.content);
  }
  return total;
}

int countLines(String source) {
  if (source.isEmpty) return 1;
  var count = 1;
  for (final unit in source.codeUnits) {
    if (unit == 10) count += 1;
  }
  return count;
}

int cursorLine(String source, int offset) {
  final clamped = offset.clamp(0, source.length);
  var line = 1;
  for (var i = 0; i < clamped; i++) {
    if (source.codeUnitAt(i) == 10) line += 1;
  }
  return line;
}

int lineStartOffset(String source, int offset) {
  final clamped = offset.clamp(0, source.length);
  final previousNewline = clamped == 0 ? -1 : source.lastIndexOf('\n', clamped - 1);
  return previousNewline + 1;
}

String readingTime(int words) {
  final minutes = (words / 200).ceil();
  if (words == 0) return '0 min read';
  return '$minutes min read';
}

String timeAgo(DateTime time, {DateTime? now}) {
  final reference = (now ?? DateTime.now()).toUtc();
  final diff = reference.difference(time.toUtc());
  if (diff.isNegative || diff.inSeconds < 45) return 'just now';
  if (diff.inMinutes < 60) return '${diff.inMinutes.clamp(1, 59)}m ago';
  if (diff.inHours < 24) return '${diff.inHours}h ago';
  if (diff.inDays < 7) return '${diff.inDays}d ago';
  return formatDate(time);
}

String formatDate(DateTime time) {
  final local = time.toLocal();
  const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  return '${months[local.month - 1]} ${local.day}, ${local.year}';
}

String formatDateTime(DateTime time) {
  final local = time.toLocal();
  final hour = local.hour % 12 == 0 ? 12 : local.hour % 12;
  final minute = local.minute.toString().padLeft(2, '0');
  final period = local.hour >= 12 ? 'PM' : 'AM';
  return '${formatDate(time)} · $hour:$minute $period';
}

String formatClock(DateTime time) {
  final local = time.toLocal();
  final hour = local.hour % 12 == 0 ? 12 : local.hour % 12;
  final minute = local.minute.toString().padLeft(2, '0');
  final period = local.hour >= 12 ? 'PM' : 'AM';
  return '$hour:$minute $period';
}

String formatBytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(bytes < 10240 ? 1 : 0)} KB';
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
}

String initialsFor(String name) {
  final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
  if (parts.isEmpty) return 'R';
  if (parts.length == 1) return parts.first.substring(0, parts.first.length >= 2 ? 2 : 1).toUpperCase();
  return (parts.first[0] + parts.last[0]).toUpperCase();
}

String slugify(String value) {
  final slug = value.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '-').replaceAll(RegExp(r'^-+|-+$'), '');
  return slug.isEmpty ? 'project' : slug;
}
