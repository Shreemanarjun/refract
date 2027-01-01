import 'package:refract/domain/edit_history.dart';
import 'package:refract/domain/models.dart';
import 'package:test/test.dart';

Project projectWith(String main, {String extra = ''}) => Project(
  id: 'prj_history',
  name: 'History',
  createdAt: DateTime.utc(2027),
  updatedAt: DateTime.utc(2027),
  mainFile: 'main.tex',
  files: {
    'main.tex': ProjectFile(path: 'main.tex', content: main),
    if (extra.isNotEmpty) 'refs.bib': ProjectFile(path: 'refs.bib', content: extra),
  },
);

Project edit(Project project, String content, {required String label, String? key, DateTime? now, String? newPath}) {
  final base = pushUndo(project, label: label, key: key, now: now);
  if (newPath != null) {
    final files = Map<String, ProjectFile>.from(base.files);
    final file = files.remove('main.tex')!;
    files[newPath] = file.copyWith(path: newPath, content: content);
    return base.copyWith(files: files, mainFile: newPath);
  }
  return base.copyWith(
    files: {
      ...base.files,
      'main.tex': ProjectFile(path: 'main.tex', content: content),
    },
  );
}

void main() {
  final t0 = DateTime.utc(2027, 1, 1, 12);

  test('pushUndo records a snapshot and undo/redo round-trip file contents', () {
    final original = projectWith('one');
    final edited = edit(original, 'two', label: 'Edit main.tex', now: t0);
    expect(edited.canUndo, isTrue);
    expect(edited.canRedo, isFalse);
    expect(edited.undoHistory.single.label, 'Edit main.tex');

    final undone = undoProject(edited, now: t0.add(const Duration(seconds: 5)));
    expect(undone.ok, isTrue);
    expect(undone.project.files['main.tex']!.content, 'one');
    expect(undone.project.canUndo, isFalse);
    expect(undone.project.canRedo, isTrue);
    expect(undone.label, 'Edit main.tex');

    final redone = redoProject(undone.project, now: t0.add(const Duration(seconds: 6)));
    expect(redone.ok, isTrue);
    expect(redone.project.files['main.tex']!.content, 'two');
    expect(redone.project.canUndo, isTrue);
    expect(redone.project.canRedo, isFalse);
  });

  test('typing coalesces inside the window and splits after a pause or key change', () {
    final original = projectWith('a');
    var current = edit(original, 'ab', label: 'Edit main.tex', key: 'type:main.tex', now: t0);
    expect(current.undoHistory.length, 1);
    current = edit(
      current,
      'abc',
      label: 'Edit main.tex',
      key: 'type:main.tex',
      now: t0.add(const Duration(seconds: 1)),
    );
    expect(current.undoHistory.length, 1, reason: 'typing burst shares one snapshot');
    current = edit(
      current,
      'abcd',
      label: 'Edit main.tex',
      key: 'type:main.tex',
      now: t0.add(const Duration(seconds: 10)),
    );
    expect(current.undoHistory.length, 2, reason: 'pause starts a new snapshot');
    current = edit(
      current,
      'abcd!',
      label: 'Edit refs.bib',
      key: 'type:refs.bib',
      now: t0.add(const Duration(seconds: 11)),
    );
    expect(current.undoHistory.length, 3, reason: 'different file splits');

    final undoOnce = undoProject(current).project;
    expect(undoOnce.files['main.tex']!.content, 'abcd');
    final undoTwice = undoProject(undoOnce).project;
    expect(undoTwice.files['main.tex']!.content, 'abc');
    final undoThrice = undoProject(undoTwice).project;
    expect(undoThrice.files['main.tex']!.content, 'a');
    expect(undoThrice.canUndo, isFalse);
  });

  test('a new edit after undo clears redo history', () {
    final edited = edit(projectWith('one'), 'two', label: 'First', now: t0);
    final undone = undoProject(edited).project;
    expect(undone.canRedo, isTrue);
    final branched = edit(undone, 'three', label: 'Second', now: t0.add(const Duration(seconds: 4)));
    expect(branched.canRedo, isFalse);
    expect(branched.files['main.tex']!.content, 'three');
    expect(undoProject(branched).project.files['main.tex']!.content, 'one');
  });

  test('typing immediately after undo does not coalesce into the pre-undo burst', () {
    var current = edit(projectWith('a'), 'ab', label: 'Typing', key: 'type:main.tex', now: t0);
    final undone = undoProject(current).project;
    expect(undone.files['main.tex']!.content, 'a');
    final typed = edit(
      undone,
      'ac',
      label: 'Typing',
      key: 'type:main.tex',
      now: t0.add(const Duration(milliseconds: 200)),
    );
    expect(typed.undoHistory.length, 1);
    expect(typed.canRedo, isFalse);
    expect(undoProject(typed).project.files['main.tex']!.content, 'a');
  });

  test('undo and redo restore the main-file pointer and handle missing files safely', () {
    final original = projectWith('root');
    final renamed = edit(original, 'root', label: 'Rename main.tex', newPath: 'paper.tex', now: t0);
    expect(renamed.mainFile, 'paper.tex');
    final undone = undoProject(renamed).project;
    expect(undone.mainFile, 'main.tex');
    expect(undone.files.containsKey('paper.tex'), isFalse);
    final redone = redoProject(undone).project;
    expect(redone.mainFile, 'paper.tex');
    expect(redone.files['paper.tex']!.content, 'root');
  });

  test('history respects entry and byte limits, keeping the newest snapshots', () {
    var current = projectWith('start');
    for (var i = 0; i < 6; i++) {
      current = edit(
        current,
        'state-$i',
        label: 'Edit $i',
        now: t0.add(Duration(seconds: i * 5)),
      );
    }
    expect(current.undoHistory.length, 6);
    final limited = pushUndo(current, label: 'Latest', maxEntries: 3, now: t0.add(const Duration(minutes: 1)));
    expect(limited.undoHistory.length, 3);
    expect(limited.undoHistory.map((h) => h.label), ['Edit 4', 'Edit 5', 'Latest']);

    var big = projectWith('x' * 500);
    big = pushUndo(big, label: 'A', now: t0);
    big = edit(big, 'y' * 500, label: 'B', now: t0.add(const Duration(seconds: 5)));
    big = edit(big, 'z' * 500, label: 'C', now: t0.add(const Duration(seconds: 10)));
    final trimmed = pushUndo(big, label: 'D', maxBytes: 1200, now: t0.add(const Duration(seconds: 15)));
    expect(trimmed.undoHistory.length, lessThanOrEqualTo(3));
    expect(trimmed.undoHistory.last.label, 'D');
    expect(trimmed.undoHistory.fold<int>(0, (sum, e) => sum + e.approxBytes), lessThanOrEqualTo(1200));
  });

  test('undo/redo on an empty stack reports clear errors without changing the project', () {
    final project = projectWith('one');
    final undo = undoProject(project);
    expect(undo.ok, isFalse);
    expect(undo.error, contains('Nothing to undo'));
    expect(undo.project, same(project));
    final redo = redoProject(project);
    expect(redo.ok, isFalse);
    expect(redo.error, contains('Nothing to redo'));
  });

  test('history round-trips through project JSON', () {
    final edited = edit(
      projectWith('one', extra: '@article{k, title={T}}'),
      'two',
      label: 'Edit main.tex',
      key: 'type:main.tex',
      now: t0,
    );
    final undone = undoProject(edited).project;
    final restored = Project.fromJson(
      edited.toJson()..['redoHistory'] = undone.redoHistory.map((h) => h.toJson()).toList(),
    );
    expect(restored.undoHistory.single.label, 'Edit main.tex');
    expect(restored.undoHistory.single.files['main.tex']!.content, 'one');
    expect(Project.fromJson(undone.toJson()).undoHistory, isEmpty);
  });

  test('withVersionSnapshot appends a named post-edit snapshot with independent files', () {
    final base = projectWith('original', extra: '@article{k, title={T}}');
    final edited = base.copyWith(
      files: {
        ...base.files,
        'main.tex': const ProjectFile(path: 'main.tex', content: 'changed'),
      },
    );
    final t = DateTime.utc(2027, 2, 2, 9, 30);
    final snapshot = withVersionSnapshot(edited, 'AI edit · main.tex', now: t);
    expect(snapshot.versions, hasLength(1));
    final version = snapshot.versions.single;
    expect(version.label, 'AI edit · main.tex');
    expect(version.createdAt, t);
    expect(version.mainFile, 'main.tex');
    expect(version.files['main.tex']!.content, 'changed');
    expect(version.files['refs.bib']!.content, '@article{k, title={T}}');

    // Mutating the project's live files later must not alter the snapshot.
    final later = snapshot.copyWith(
      files: {
        ...snapshot.files,
        'main.tex': const ProjectFile(path: 'main.tex', content: 'later edit'),
      },
    );
    expect(later.versions.single.files['main.tex']!.content, 'changed');
    final second = withVersionSnapshot(later, 'Second', now: t.add(const Duration(minutes: 1)));
    expect(second.versions.map((v) => v.label), ['AI edit · main.tex', 'Second']);
  });
}
