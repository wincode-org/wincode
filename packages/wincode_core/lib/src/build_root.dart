import 'dart:io';

/// The neutral build folder of a Windows host, and of a Linux host (ADR-0017, section 4). They are the folders that
/// builds 17 and 18 were made in, and no path in them names a person, a client or a project. Another name for a PC where
/// these are taken comes with the build command.
const windowsBuildRoot = r'C:\build';
const linuxBuildRoot = '/var/tmp/build';

/// The file that says winCode made a build folder, and may empty it. A user can make it by hand to hand a folder to
/// winCode; the folder is then emptied before every build.
const buildRootMarker = '.wincode-build-root';

/// The file that holds the operating system's lock for the build that is running.
const buildRootLock = '.wincode-build.lock';

enum BuildRootProblem {
  /// The folder exists and winCode did not make it, or it is not a folder. It is left as it is.
  notOwned,

  /// Another build holds the folder.
  busy,
}

class BuildRootException implements Exception {
  const BuildRootException(this.problem, this.message);

  final BuildRootProblem problem;
  final String message;

  @override
  String toString() => 'BuildRootException: $message';
}

/// A build folder that this process owns for the length of one build: nobody else builds in it, and it holds nothing but
/// what this build puts there.
///
/// [acquire] makes the folder when there is none. It stops, and touches nothing, when the folder exists without the
/// marker file ([BuildRootProblem.notOwned]), or when another build holds the lock ([BuildRootProblem.busy]). Otherwise
/// it takes the lock and then empties the folder, so a build that cannot start never empties one that is running.
class BuildRoot {
  BuildRoot._(this.path, this._key, this._lock);

  /// The folder.
  final String path;
  final String _key;
  final RandomAccessFile _lock;

  /// The folders held by this process: a record lock does not tell one holder in a process from another on Linux.
  static final _held = <String>{};

  static BuildRoot acquire(String path) {
    final folder = Directory(path).absolute;
    final key = Platform.isWindows ? folder.path.toLowerCase() : folder.path;
    if (_held.contains(key)) throw _busy(path);

    if (!requireOwned(path)) {
      folder.createSync(recursive: true);
      File('${folder.path}/$buildRootMarker').writeAsStringSync(
        'winCode made this folder (ADR-0017). It is emptied before every build.\n',
      );
    }

    // Append, so that opening a file another build has locked changes nothing in it.
    final lock = File('${folder.path}/$buildRootLock')
        .openSync(mode: FileMode.append);
    try {
      lock.lockSync();
    } on FileSystemException {
      lock.closeSync();
      throw _busy(path);
    }
    _held.add(key);
    final root = BuildRoot._(folder.path, key, lock);
    try {
      root._empty();
    } on Object {
      root.release();
      rethrow;
    }
    return root;
  }

  /// Whether [path] exists, as a folder that winCode may empty. Anything else that is there throws
  /// [BuildRootProblem.notOwned]. It only looks: nothing is made, locked or emptied.
  static bool requireOwned(String path) {
    final folder = Directory(path).absolute;
    switch (FileSystemEntity.typeSync(folder.path, followLinks: false)) {
      case FileSystemEntityType.notFound:
        return false;
      case FileSystemEntityType.directory:
        if (File('${folder.path}/$buildRootMarker').existsSync()) return true;
        throw BuildRootException(
          BuildRootProblem.notOwned,
          '$path exists, and winCode did not make it (it has no $buildRootMarker file), so winCode will not empty it. '
          'Move it away, or create an empty file named $buildRootMarker in it to hand it to winCode, which empties it '
          'before every build',
        );
      default:
        throw BuildRootException(
          BuildRootProblem.notOwned,
          '$path exists and is not a folder that winCode made (a file or a link): it is left alone',
        );
    }
  }

  /// Gives the folder up: the lock goes, and the contents stay for whoever reads the build's output.
  void release() {
    if (!_held.remove(_key)) return;
    _lock
      ..unlockSync()
      ..closeSync();
  }

  void _empty() {
    for (final entity in Directory(path).listSync(followLinks: false)) {
      final name = entity.path.split(RegExp(r'[\\/]')).last;
      if (name == buildRootMarker || name == buildRootLock) continue;
      entity.deleteSync(recursive: true);
    }
  }

  static BuildRootException _busy(String path) => BuildRootException(
    BuildRootProblem.busy,
    'another winCode build holds $path ($buildRootLock). Wait until it ends: the lock goes with its process, so '
    'a build that was killed leaves nothing to clean up',
  );
}
