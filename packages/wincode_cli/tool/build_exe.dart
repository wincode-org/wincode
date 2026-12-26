// Builds wincode.exe on Windows from a clean checkout, with the notices of the third-party code in it beside it
// (ADR-0020):
//
//   dart tool/build_exe.dart [<output folder>]
//
// Run it from packages/wincode_cli. The output folder is build/wincode at the root of the repository by default, which
// git ignores: the exe is never committed. test/build_exe_test.dart builds one and starts it.
import 'dart:convert';
import 'dart:io';

const exeName = 'wincode.exe';
const noticesName = 'THIRD_PARTY_NOTICES.txt';

class BuildExeException implements Exception {
  const BuildExeException(this.message);

  final String message;

  @override
  String toString() => message;
}

Future<void> main(List<String> args) async {
  final cli = File.fromUri(Platform.script).parent.parent;
  final repository = cli.parent.parent;
  try {
    if (!Platform.isWindows) {
      throw const BuildExeException(
        'this builds a Windows program: run it on Windows',
      );
    }
    final commit = await cleanCommit(repository);
    await _run(_dart, ['pub', 'get'], cli);
    final into = Directory(
      args.firstOrNull ?? '${repository.path}/build/wincode',
    ).absolute;
    await buildExe(
      repository: repository,
      into: into,
      version: releasedVersion(repository),
      commit: commit,
    );
    stdout.write(
      await _run('${into.path}/$exeName', ['--version'], repository),
    );
    stdout.writeln('${into.path}: $exeName, $noticesName, LICENSE');
  } on BuildExeException catch (e) {
    stderr.writeln('build_exe: $e');
    exitCode = 1;
  }
}

/// The version that release-please keeps for the whole [repository].
String releasedVersion(Directory repository) =>
    (jsonDecode(
          File('${repository.path}/.release-please-manifest.json')
              .readAsStringSync(),
        ) as Map<String, Object?>)['.']!
        as String;

/// The commit that is checked out in [repository]. A tracked file that differs from it stops the build, since the commit
/// that the exe prints would not say what is in it.
Future<String> cleanCommit(Directory repository) async {
  final changed = await _run('git', [
    'status',
    '--porcelain',
    '--untracked-files=no',
  ], repository);
  if (changed.trim().isNotEmpty) {
    throw const BuildExeException(
      'tracked files differ from the commit: commit or undo the changes first',
    );
  }
  return (await _run('git', ['rev-parse', 'HEAD'], repository)).trim();
}

/// Compiles the packages of [repository], as `dart pub get` left them, into [into]: [exeName], [noticesName] and
/// winCode's own LICENSE.
Future<void> buildExe({
  required Directory repository,
  required Directory into,
  required String version,
  required String commit,
}) async {
  final cli = Directory('${repository.path}/packages/wincode_cli');
  into.createSync(recursive: true);
  final temp = Directory.systemTemp.createTempSync('wincode_exe_');
  try {
    final sources = File('${temp.path}/sources.d');
    await _run(_dart, [
      ...['compile', 'exe', 'bin/wincode.dart'],
      ...['-o', File('${into.path}/$exeName').absolute.path],
      ...['--depfile', sources.path],
      '-DWINCODE_VERSION=$version',
      '-DWINCODE_COMMIT=$commit',
    ], cli);
    File('${into.path}/$noticesName').writeAsStringSync(
      _notices(cli: cli, sources: _sourcesIn(sources.readAsStringSync())),
    );
    File('${repository.path}/LICENSE').copySync('${into.path}/LICENSE');
  } finally {
    temp.deleteSync(recursive: true);
  }
}

String get _dart => Platform.resolvedExecutable;

/// The files that [depfile] lists: what the compiler read, in the format of Ninja, where a space in a path is escaped.
List<String> _sourcesIn(String depfile) => [
  for (final path
      in depfile
          .substring(depfile.indexOf(': ') + 2)
          .trim()
          .split(RegExp(r'(?<!\\) ')))
    path.replaceAll(r'\ ', ' ').replaceAll(r'\\', r'\'),
];

/// The notices of everything in the exe that is not winCode's: the Dart SDK, whose runtime and core libraries every
/// compiled program holds; the third-party code in winCode's own files, which have its notice at their head; and each
/// package with a file in [sources].
String _notices({required Directory cli, required List<String> sources}) {
  final config = File('${cli.path}/.dart_tool/package_config.json').absolute;
  final entries = [
    for (final p
        in (jsonDecode(config.readAsStringSync()) as Map)['packages'] as List)
      Directory.fromUri(config.uri.resolve('${(p as Map)['rootUri']}/')),
  ];
  // Windows paths differ in case and in slashes between the compiler and pub.
  String plain(String path) => path.replaceAll(r'\', '/').toLowerCase();
  final own = plain(cli.parent.absolute.uri.toFilePath());
  final parts = <(String, String)>[
    (
      'Dart SDK ${Platform.version.split(' ').first}, its runtime and core libraries',
      File('${File(_dart).parent.parent.path}/LICENSE').readAsStringSync(),
    ),
  ];
  final ownNotices = <String, (List<String>, String)>{};
  for (final root in entries) {
    final files = [
      for (final s in sources)
        if (plain(s).startsWith(plain(root.path))) s,
    ];
    if (files.isEmpty) continue;
    if (plain(root.path).startsWith(own)) {
      for (final file in files) {
        final head = [
          for (final line in File(
            file,
          ).readAsLinesSync().takeWhile((l) => l.startsWith('//')))
            line.replaceFirst(RegExp('^// ?'), ''),
        ].join('\n');
        final at = head.indexOf('Copyright');
        if (at < 0) continue;
        ownNotices
            .putIfAbsent(head.substring(at), () => ([], head))
            .$1
            .add(file.split(RegExp(r'[\\/]')).last);
      }
      continue;
    }
    final name = root.uri.pathSegments.lastWhere((s) => s.isNotEmpty);
    final licences = [
      File('${root.path}/LICENSE'),
      if (Directory('${root.path}/licenses') case final more
          when more.existsSync())
        ...more.listSync().whereType<File>(),
    ];
    if (!licences.first.existsSync()) {
      throw BuildExeException('the package $name has no LICENSE file');
    }
    final dash = name.indexOf('-');
    parts.add((
      '${name.substring(0, dash)} ${name.substring(dash + 1)}, https://pub.dev/packages/${name.substring(0, dash)}',
      [for (final f in licences) f.readAsStringSync().trim()].join('\n\n'),
    ));
  }
  parts.insertAll(1, [
    for (final (files, head) in ownNotices.values)
      ('In ${files.join(', ')} of winCode', head),
  ]);
  final line = '=' * 100;
  return '''
Third-party notices of $exeName

winCode's own licence is in the file LICENSE. It does not cover the code below, which is compiled into $exeName and
stays under its own licences.

${[for (final (what, text) in parts) '$line\n$what\n$line\n\n${text.trim()}\n'].join('\n')}''';
}

Future<String> _run(
  String executable,
  List<String> arguments,
  Directory folder,
) async {
  final r = await Process.run(
    executable,
    arguments,
    workingDirectory: folder.path,
  );
  if (r.exitCode != 0) {
    throw BuildExeException(
      '$executable ${arguments.first} failed (exit code ${r.exitCode}): ${'${r.stdout}\n${r.stderr}'.trim()}',
    );
  }
  return '${r.stdout}';
}
