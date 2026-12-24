import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'build_root.dart';

/// What kind of private text a [LeakFinding] is. A report names the kind and never the text that matched.
enum LeakKind {
  homeFolder('a home folder path'),
  mountedDrive('a mounted Windows drive path'),
  drivePath('a Windows drive path outside the build folder'),
  userName('a user name'),
  machineName("the PC's name"),
  projectPath("the project's own path"),
  projectName("the project's folder name"),
  remoteName("the project's git remote name"),
  listedWord('a word of the list');

  const LeakKind(this.label);

  final String label;
}

/// A word to look for in the files of a build: a name that must not be in them. Its text is private. It is never written
/// to a message, a log or a report, and [toString] gives the kind only.
class LeakWord {
  /// Throws an [ArgumentError] that names the kind, not the text, for a word shorter than 3 characters: it would match
  /// by chance in any binary.
  LeakWord(this.kind, this.text, {this.onlyInPath = false}) {
    if (text.trim().length < 3) {
      throw ArgumentError(
        'a word of kind ${kind.name} is shorter than 3 characters',
      );
    }
  }

  final LeakKind kind;
  final String text;

  /// Whether it is looked for only where it is part of a path or of a repository's address: next to a slash or a
  /// backslash, before `.git`, or in what follows `git@` or `user@host:`.
  final bool onlyInPath;

  @override
  String toString() => 'LeakWord(${kind.name})';
}

/// One kind of private text found in one file, and how many times.
class LeakFinding {
  const LeakFinding(
    this.file,
    this.kind,
    this.count, {
    this.onlyInPath = false,
  });

  /// The file as the caller named it, such as `Payload/Runner.app/Runner`, with `***` for each word that is in it.
  final String file;
  final LeakKind kind;
  final int count;

  /// Whether it is of a word that was looked for only in paths and addresses ([LeakWord.onlyInPath]).
  final bool onlyInPath;

  @override
  String toString() =>
      '$file: ${kind.label}${onlyInPath ? ', in a path or an address' : ''}'
      '${count > 1 ? ' ($count times)' : ''}';
}

/// What [checkPathLeaks] found: [findings] fail the build, and [inBuildFolder] is only counted.
class PathLeakReport {
  const PathLeakReport(
    this.findings,
    this.inBuildFolder, {
    this.onlyRepositoryName = false,
  });

  final List<LeakFinding> findings;

  /// For each file that has any: how many times it names a path under the neutral build folder, which is what that
  /// folder is for and is no leak.
  final Map<String, int> inBuildFolder;

  /// Whether all that was found is the name of the project's repository as a word, so that `public_repository_name: true`
  /// in `wincode.yaml` would leave no finding.
  final bool onlyRepositoryName;

  bool get clean => findings.isEmpty;
}

/// The build holds private text. It carries the report, which holds files and kinds only.
class PathLeakException implements Exception {
  PathLeakException(this.report);

  final PathLeakReport report;

  String get message {
    final lines = [for (final f in report.findings.take(25)) '  $f'];
    final more = report.findings.length - lines.length;
    return 'the build holds paths or names that identify the person or the project, so it stops before signing:\n'
        '${lines.join('\n')}${more > 0 ? '\n  and $more more' : ''}';
  }

  /// What the user can do about it.
  String get next => [
    'find what puts it in each file listed, such as a path, an address or a text in the code, in a package or in '
        'ios/Runner/Info.plist, and take it out.',
    if (report.findings.any((f) => f.onlyInPath))
      'public_repository_name covers the name on its own, and not in a path or an address.'
    else if (report.findings.any(
      (f) => f.kind == LeakKind.remoteName || f.kind == LeakKind.projectName,
    ))
      "The name of the git remote may stay in the app's own names: the bundle ID, the display name, the bundle name and "
          'the URL types of Info.plist, and the Dart package name.',
    if (report.onlyRepositoryName)
      "If the repository's name is public, say so with public_repository_name: true in wincode.yaml: then it may stay "
          'wherever it stands on its own.',
  ].join(' ');

  @override
  String toString() => 'PathLeakException: $message';
}

/// Throws a [PathLeakException] unless [report] is clean. Called before the IPA is signed.
void requireNoPathLeaks(PathLeakReport report) {
  if (!report.clean) throw PathLeakException(report);
}

/// Looks in each of [files], read through [read] by name, for private text (ADR-0017, section 4), and counts the paths
/// that lie under [buildRoots], the neutral build folders.
///
/// - **Shapes**, found with no word: a home folder (`C:\Users\<name>\`, `/home/<name>/`, `/Users/<name>/`,
///   `/root/<name>/`), a mounted Windows drive (`/mnt/<letter>/`), and a Windows drive path (`<letter>:\<name>`) that is
///   not under a neutral folder. A drive letter must not follow another letter, so `https://` is not one.
/// - **Words**, from [words]: each searched as it is, in UTF-8, in UTF-16 little endian and in UTF-16 big endian.
///
/// ASCII letters are matched without regard to case; other characters exactly. Text inside compressed data is not seen.
///
/// A file's own path is not searched. A finding shows it without the words, since a file can be named after one.
PathLeakReport checkPathLeaks(
  Iterable<String> files,
  Uint8List Function(String name) read, {
  List<LeakWord> words = const [],
  List<String> buildRoots = const [windowsBuildRoot, linuxBuildRoot],
}) {
  final checker = _Checker(words, buildRoots);
  // The longest first, so that a word that holds another is masked whole.
  final texts = [for (final word in words) RegExp.escape(word.text.trim())]
    ..sort((a, b) => b.length - a.length);
  final private = RegExp(texts.join('|'), caseSensitive: false);
  String shown(String file) =>
      texts.isEmpty ? file : file.replaceAll(private, '***');
  final findings = <LeakFinding>[];
  final neutral = <String, int>{};
  for (final file in files) {
    final result = checker.scan(file, read(file));
    findings.addAll([
      for (final f in result.findings)
        LeakFinding(shown(file), f.kind, f.count, onlyInPath: f.onlyInPath),
    ]);
    if (result.inBuildFolder > 0) neutral[file] = result.inBuildFolder;
  }
  return PathLeakReport(findings, neutral);
}

/// The words that are computed on the PC at build time (ADR-0017, section 4), from what the caller knows of it: the user
/// names of Windows and of WSL2, the PC's name, the real path of the app's project and the name of its git remote. A
/// value that is missing or shorter than 3 characters gives no word, and neither does a project folder or a remote named
/// like [appName], the app's Dart package name, which is the app's own. The path gives its folder's name too, and both
/// kinds of slash. The home folders need no word: the shapes find them.
List<LeakWord> pcLeakWords({
  String? windowsUser,
  String? wslUser,
  String? machineName,
  String? projectPath,
  String? remoteName,
  String? appName,
}) {
  final words = <LeakWord>[];
  final seen = <String>{};
  void add(LeakKind kind, String? text) {
    final value = text?.trim();
    if (value == null || value.length < 3) return;
    // The app's own name is the app's, in Xcode's build too (ADR-0017, section 4): a project folder or a repository
    // named like the app's Dart package is not a leak.
    if ((kind == LeakKind.projectName || kind == LeakKind.remoteName) &&
        value.toLowerCase() == appName?.trim().toLowerCase()) {
      return;
    }
    if (seen.add('${kind.name}\u0000${value.toLowerCase()}')) {
      words.add(LeakWord(kind, value));
    }
  }

  add(LeakKind.userName, windowsUser);
  add(LeakKind.userName, wslUser);
  add(LeakKind.machineName, machineName);
  if (projectPath != null) {
    final path = projectPath.replaceFirst(RegExp(r'[\\/]+$'), '');
    add(LeakKind.projectPath, path.replaceAll(r'\', '/'));
    add(LeakKind.projectPath, path.replaceAll('/', r'\'));
    add(LeakKind.projectName, path.split(RegExp(r'[\\/]')).last);
  }
  add(LeakKind.remoteName, remoteName);
  return words;
}

/// The words of [file], one to a line (blank lines and lines that start with `#` are skipped), for names that only the
/// maintainer knows, such as a client's. They are [LeakKind.listedWord] words.
///
/// The list is private, so it must lie outside every git working tree, ignored there or not: a [FormatException] says
/// so otherwise. No message holds a word or the file's path, only a line number.
List<LeakWord> readLeakWordList(File file) {
  if (!file.existsSync()) {
    throw const FormatException('the word list does not exist');
  }
  _requireOutsideGit(file.resolveSymbolicLinksSync());
  final words = <LeakWord>[];
  final lines = const LineSplitter().convert(file.readAsStringSync());
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i].trim();
    if (line.isEmpty || line.startsWith('#')) continue;
    if (line.length < 3) {
      throw FormatException(
        'the word list: line ${i + 1} is shorter than 3 characters, which would match by chance',
      );
    }
    words.add(LeakWord(LeakKind.listedWord, line));
  }
  return words;
}

void _requireOutsideGit(String path) {
  for (var dir = File(path).parent; ; dir = dir.parent) {
    if (FileSystemEntity.typeSync('${dir.path}/.git') !=
        FileSystemEntityType.notFound) {
      throw const FormatException(
        'the word list is inside a git working tree. It is private: keep it outside every repository',
      );
    }
    if (dir.parent.path == dir.path) return;
  }
}

enum _Encoding { utf8, utf16le, utf16be }

/// The bytes of [text] in [encoding], as a string with one character for each byte (Latin-1), so that the file can be
/// searched as a string of the same kind.
String _bytes(String text, _Encoding encoding) {
  final bytes = switch (encoding) {
    _Encoding.utf8 => utf8.encode(text),
    _Encoding.utf16le => [
      for (final unit in text.codeUnits) ...[unit & 0xFF, unit >> 8],
    ],
    _Encoding.utf16be => [
      for (final unit in text.codeUnits) ...[unit >> 8, unit & 0xFF],
    ],
  };
  return latin1.decode(bytes);
}

String _lowerAscii(String text) =>
    text.replaceAllMapped(RegExp('[A-Z]'), (m) => m.group(0)!.toLowerCase());

/// A pattern for one character that [atom] matches, in [encoding].
String _one(String atom, _Encoding encoding) => switch (encoding) {
  _Encoding.utf8 => '(?:$atom)',
  _Encoding.utf16le => '(?:$atom)\\x00',
  _Encoding.utf16be => '\\x00(?:$atom)',
};

String _literal(String text, _Encoding encoding) =>
    [for (final c in text.split('')) _one(RegExp.escape(c), encoding)].join();

const _letter = '[a-z]';
const _separator = r'[\\/]';
const _nameCharacter = '[a-z0-9._-]';

class _Shapes {
  _Shapes(_Encoding e)
    : home = RegExp(
        // A start of `/home/`, `/users/` or `/root/` must start a path: `modules/home/` is a folder of a package.
        '(?:(?<!${_one(_nameCharacter, e)})(?:${_literal('/home/', e)}|${_literal('/users/', e)}|${_literal('/root/', e)})'
        '|(?<!${_one(_letter, e)})${_one(_letter, e)}${_literal(':', e)}${_one(_separator, e)}'
        '${_literal('users', e)}${_one(_separator, e)})'
        '(?:${_one(_nameCharacter, e)})+${_one(_separator, e)}',
      ),
      mount = RegExp(
        '${_literal('/mnt/', e)}${_one(_letter, e)}${_literal('/', e)}',
      ),
      // Two folders at least, so that the bytes of an image or a font do not look like a path by chance.
      drive = RegExp(
        '(?<!${_one(_letter, e)})${_one(_letter, e)}${_literal(':', e)}${_one(_separator, e)}'
        '(?!${_literal('users', e)}${_one(_separator, e)})'
        '(?:${_one(_nameCharacter, e)}){2,}${_one(_separator, e)}${_one(_nameCharacter, e)}',
      );

  /// A home folder: a name and a separator after one of the starts.
  final RegExp home;
  final RegExp mount;

  /// A drive path other than a user's home, which [home] counts.
  final RegExp drive;
}

/// [name], a repository's name as bytes of [e] in lower case, where it is part of a path or of an address. A segment is
/// what a path has between two separators, and the name may be a part of one.
///
/// Two places look like a path and are none: the host of a web address (`https://myapp.com/terms`), and a line break or a
/// tab that a text file writes as an escape (`\nMyApp`).
RegExp _inPath(String name, _Encoding e) {
  String text(String t) => _literal(t, e);
  final word = RegExp.escape(name);
  final segment = '(?:${_one(r'[a-z0-9._~%+\x80-\xff-]', e)})*';
  final separator = _one(_separator, e);
  final backslash = _one(r'\\', e);
  final host = '${text('http')}(?:${text('s')})?${text('://')}$segment';
  final escape = '(?<!$backslash)$backslash${_one('[nrt]', e)}';
  return RegExp(
    '(?<=(?:${text('git@')}|${text('@')}$segment${text(':')})$segment)$word'
    '|(?<=$separator$segment)(?<!$host)(?<!$escape)$word'
    '|(?<!$host)$word(?=$segment$separator)'
    '|$word(?=$segment${text('.git')}(?!${_one('[a-z0-9]', e)}))',
  );
}

class _Checker {
  _Checker(List<LeakWord> words, List<String> buildRoots) {
    for (final word in words) {
      final text = _lowerAscii(word.text.trim());
      for (final e in _Encoding.values) {
        final needle = _bytes(text, e);
        (_words[(word.kind, word.onlyInPath)] ??= {})[needle] = word.onlyInPath
            ? _inPath(needle, e)
            : null;
      }
    }
    for (final root in buildRoots) {
      final text = _lowerAscii(root).replaceFirst(RegExp(r'[\\/]+$'), '');
      for (final style in ['/', r'\']) {
        final needle = '${text.replaceAll(RegExp(r'[\\/]'), style)}$style';
        for (final e in _Encoding.values) {
          _neutral[e]!.add(_bytes(needle, e));
        }
      }
    }
  }

  /// The needles of each kind of word, and of those that are looked for only in paths: each with the pattern of such a
  /// place, or null.
  final _words = <(LeakKind, bool), Map<String, RegExp?>>{};
  final _neutral = {for (final e in _Encoding.values) e: <String>{}};
  final _shapes = {for (final e in _Encoding.values) e: _Shapes(e)};

  ({List<LeakFinding> findings, int inBuildFolder}) scan(
    String file,
    Uint8List bytes,
  ) {
    final folded = Uint8List.fromList(bytes);
    for (var i = 0; i < folded.length; i++) {
      final b = folded[i];
      if (b >= 0x41 && b <= 0x5A) folded[i] = b | 0x20;
    }
    final text = latin1.decode(folded);

    // Where each kind was found. ASCII text in UTF-16 little endian reads, one byte on, as the same text in UTF-16 big
    // endian (without its first character), so one string is found twice: the spans that overlap count as one.
    final spans = <(LeakKind, bool), List<(int, int)>>{};
    final neutral = <(int, int)>[];
    void add(
      LeakKind kind,
      Iterable<(int, int)> found, {
      bool onlyInPath = false,
    }) => (spans[(kind, onlyInPath)] ??= []).addAll(found);
    Iterable<(int, int)> of(Iterable<RegExpMatch> matches) => [
      for (final m in matches) (m.start, m.end),
    ];

    for (final e in _Encoding.values) {
      final shapes = _shapes[e]!;
      add(LeakKind.homeFolder, of(shapes.home.allMatches(text)));
      add(LeakKind.mountedDrive, of(shapes.mount.allMatches(text)));
      add(
        LeakKind.drivePath,
        of(
          shapes.drive
              .allMatches(text)
              .where(
                (m) => !_neutral[e]!.any((n) => text.startsWith(n, m.start)),
              ),
        ),
      );
      for (final needle in _neutral[e]!) {
        neutral.addAll(_spans(text, needle));
      }
    }
    for (final MapEntry(key: (kind, onlyInPath), value: needles)
        in _words.entries) {
      for (final MapEntry(key: needle, value: place) in needles.entries) {
        add(
          kind,
          _spans(text, needle).where(
            (s) => place == null || place.matchAsPrefix(text, s.$1) != null,
          ),
          onlyInPath: onlyInPath,
        );
      }
    }
    return (
      findings: [
        for (final kind in LeakKind.values)
          for (final onlyInPath in const [false, true])
            if (_clusters(spans[(kind, onlyInPath)] ?? const []) case final n
                when n > 0)
              LeakFinding(file, kind, n, onlyInPath: onlyInPath),
      ],
      inBuildFolder: _clusters(neutral),
    );
  }

  /// Where [needle] is in [text], one span for each occurrence.
  static Iterable<(int, int)> _spans(String text, String needle) sync* {
    for (
      var at = text.indexOf(needle);
      at >= 0;
      at = text.indexOf(needle, at + needle.length)
    ) {
      yield (at, at + needle.length);
    }
  }

  /// How many groups of overlapping spans there are.
  static int _clusters(List<(int, int)> spans) {
    final sorted = [...spans]..sort((a, b) => a.$1.compareTo(b.$1));
    var count = 0;
    var end = -1;
    for (final (start, stop) in sorted) {
      if (start >= end) count++;
      if (stop > end) end = stop;
    }
    return count;
  }
}
