import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:test/test.dart';
import 'package:wincode_core/wincode_core.dart';

// The folder names are built from parts, so that a scan of the repository for personal paths does not take these
// fixtures for one.
const home = '/${'home'}/';
const users = '/${'Users'}/';
const winUsers = 'C:\\${'Users'}\\';

enum Form { utf8, utf16le, utf16be }

Uint8List encode(String text, Form form) => Uint8List.fromList(switch (form) {
  Form.utf8 => utf8.encode(text),
  Form.utf16le => [
    for (final u in text.codeUnits) ...[u & 0xFF, u >> 8],
  ],
  Form.utf16be => [
    for (final u in text.codeUnits) ...[u >> 8, u & 0xFF],
  ],
});

/// The bytes of a file that holds [text] in [form], among bytes that mean nothing.
Uint8List file(String text, [Form form = Form.utf8]) => Uint8List.fromList([
  0xFF, 0x00, 0x13, 0x7F, //
  ...encode(text, form),
  0x00, 0xFE, 0x01,
]);

PathLeakReport check(
  Map<String, Uint8List> files, {
  List<LeakWord> words = const [],
  List<String>? roots,
}) => checkPathLeaks(
  files.keys,
  (name) => files[name]!,
  words: words,
  buildRoots: roots ?? const [windowsBuildRoot, linuxBuildRoot],
);

/// What the text finds, as `kind:count` for every kind found, in one file.
String found(
  String text, {
  Form form = Form.utf8,
  List<LeakWord> words = const [],
}) => [
  for (final f in check({'f': file(text, form)}, words: words).findings)
    '${f.kind.name}:${f.count}',
].join(',');

void main() {
  group('home folders', () {
    for (final form in Form.values) {
      for (final text in [
        '${home}jdoe/projects',
        '${users}jane/Library/x',
        '${winUsers}jdoe\\Documents',
        'c:/users/jdoe/x',
        '/root/.cache/x',
        r'D:\USERS\JDOE\x',
        'file://${home}jdoe/x',
      ]) {
        test('$text in ${form.name}', () {
          expect(found(text, form: form), 'homeFolder:1');
        });
      }
    }

    for (final text in [
      '/home/',
      '${home}jdoe',
      '/home',
      '/homestead/x/',
      'package:app/modules/${'home'}/presentation/home_screen.dart',
      'package:app/modules/users/list/x.dart',
      '/mnt/c/${'Users'}/x',
    ]) {
      test('$text is not a home folder', () {
        expect(found(text), isNot(contains('homeFolder')));
      });
    }

    test('a name with a dot, a dash or a digit is one name', () {
      expect(found('${home}j.doe-2/x'), 'homeFolder:1');
    });

    test('each occurrence is counted', () {
      expect(found('${home}a1/x ${users}b2/y /root/c3/z'), 'homeFolder:3');
    });
  });

  group('mounted drives', () {
    for (final form in Form.values) {
      test('/mnt/c/ in ${form.name}', () {
        expect(
          found('/mnt/c/work/app', form: form),
          contains('mountedDrive:1'),
        );
      });
    }

    test('only a drive letter follows /mnt/', () {
      expect(found('/mnt/data/x'), isEmpty);
      expect(found('/mnt/cd/x'), isEmpty);
    });
  });

  group('drive paths', () {
    for (final form in Form.values) {
      for (final text in [
        r'D:\work\app',
        'file:///D:/src/app/x',
        r'e:\tmp\x',
      ]) {
        test('$text in ${form.name}', () {
          expect(found(text, form: form), 'drivePath:1');
        });
      }
    }

    test('the neutral build folder is no leak, and is counted', () {
      for (final text in [
        r'C:\build\app\lib',
        'c:/build/app/lib',
        'file:///C:/build/app/.dart_tool/flutter_build/x.dart',
        '/var/tmp/build/scratch/x',
      ]) {
        final report = check({'f': file(text)});
        expect(report.clean, isTrue, reason: text);
        expect(report.inBuildFolder, {'f': 1}, reason: text);
      }
    });

    test('the neutral folder is counted in each encoding', () {
      for (final form in Form.values) {
        final report = check({'f': file(r'C:\build\app\x', form)});
        expect(report.clean, isTrue);
        expect(report.inBuildFolder, {'f': 1}, reason: form.name);
      }
    });

    test('another build folder is neutral only when it is named', () {
      expect(check({'f': file(r'D:\wb\app\x')}).clean, isFalse);
      final report = check({'f': file(r'D:\wb\app\x')}, roots: [r'D:\wb']);
      expect(report.clean, isTrue);
      expect(report.inBuildFolder, {'f': 1});
      expect(
        check({'f': file(r'C:\build\app\x')}, roots: [r'D:\wb']).clean,
        isFalse,
      );
    });

    test('a path beside the neutral folder is a leak', () {
      expect(found(r'C:\builds\x\y'), 'drivePath:1');
      expect(found(r'C:\build-old\x\y'), 'drivePath:1');
    });

    for (final text in [
      'https://example.com/a/b',
      'http://example.com/a/b',
      'file:///etc/hosts',
      r'C:\x',
      r'C:\a\b',
      'ab:/cd/e',
      r'C:\',
    ]) {
      test('$text is not a drive path', () {
        expect(found(text), isEmpty);
      });
    }

    test('a drive path in a home folder is counted once, as a home folder', () {
      expect(found('${winUsers}jdoe\\x\\y'), 'homeFolder:1');
    });
  });

  group('words', () {
    for (final form in Form.values) {
      test('a word is found in ${form.name}, in any case', () {
        final words = [LeakWord(LeakKind.userName, 'JDoe')];
        expect(
          found('prefix jdoe suffix', form: form, words: words),
          'userName:1',
        );
        expect(found('PREFIX JDOE', form: form, words: words), 'userName:1');
      });
    }

    test('a word in each kind is reported as its kind, with its count', () {
      final words = [
        for (final kind in LeakKind.values.skip(3))
          LeakWord(kind, 'zz-${kind.name}'),
      ];
      final text = [for (final w in words) '${w.text} ${w.text}'].join(' / ');
      expect(
        found(text, words: words),
        [for (final kind in LeakKind.values.skip(3)) '${kind.name}:2']
            .join(','),
      );
    });

    test('several words of one kind add up', () {
      final words = [
        LeakWord(LeakKind.listedWord, 'alpha-one'),
        LeakWord(LeakKind.listedWord, 'beta-two'),
      ];
      expect(
        found('alpha-one beta-two alpha-one', words: words),
        'listedWord:3',
      );
    });

    test('a word that is listed twice is counted once', () {
      final words = [
        LeakWord(LeakKind.listedWord, 'dup-word'),
        LeakWord(LeakKind.listedWord, 'DUP-word'),
      ];
      expect(found('dup-word', words: words), 'listedWord:1');
    });

    test('a word outside ASCII is matched as it is', () {
      final words = [LeakWord(LeakKind.userName, 'josé')];
      final text = 'a josé b';
      for (final form in [Form.utf16le, Form.utf16be]) {
        expect(found(text, form: form, words: words), 'userName:1');
      }
      expect(found('a jose b', words: words), isEmpty);
    });

    test('no word and no shape means a clean report', () {
      final report = check({'a': file('nothing here'), 'b': file('/home/')});
      expect(report.clean, isTrue);
      expect(report.inBuildFolder, isEmpty);
    });

    test('a word that is not there finds nothing', () {
      expect(
        found('some text', words: [LeakWord(LeakKind.userName, 'absent-name')]),
        isEmpty,
      );
    });

    test('a word shorter than 3 characters is refused without its text', () {
      expect(
        () => LeakWord(LeakKind.userName, 'ab'),
        throwsA(
          isA<ArgumentError>().having(
            (e) => '$e',
            'message',
            allOf(contains('userName'), isNot(contains('ab '))),
          ),
        ),
      );
    });
  });

  group('the files', () {
    test('a finding names its file, and files come in the order given', () {
      final report = check({
        'Payload/A.app/clean': file('nothing'),
        'Payload/A.app/one': file('${home}jdoe/x'),
        'Payload/A.app/two': file(r'D:\work\app'),
      });
      expect(report.findings.map((f) => f.file), [
        'Payload/A.app/one',
        'Payload/A.app/two',
      ]);
      expect(report.findings.map((f) => '$f'), [
        'Payload/A.app/one: a home folder path',
        'Payload/A.app/two: a Windows drive path outside the build folder',
      ]);
    });

    test('bytes that mean nothing do not look like a path', () {
      final random = Random(7);
      final noise = Uint8List.fromList([
        for (var i = 0; i < 4 << 20; i++) random.nextInt(256),
      ]);
      expect(check({'noise': noise}).clean, isTrue);
    });

    test('a large file is scanned', () {
      final big = Uint8List(8 << 20);
      final planted = '${home}jdoe/here';
      big.setRange(5 << 20, (5 << 20) + planted.length, planted.codeUnits);
      expect(check({'big': big}).findings.single.kind, LeakKind.homeFolder);
    });
  });

  group('private text stays out of every output', () {
    const secret = 'zebrafish-4217';
    final words = [LeakWord(LeakKind.listedWord, secret)];
    final report = check({
      'Payload/A.app/x': file('a $secret b ${secret.toUpperCase()}'),
      'Payload/A.app/y': file('/home/$secret/z'),
    }, words: words);

    test('there are findings to hide', () {
      expect(report.findings.map((f) => f.kind), [
        LeakKind.listedWord,
        LeakKind.homeFolder,
        LeakKind.listedWord,
      ]);
    });

    test('in the findings, the report and the exception', () {
      final all = [
        ...report.findings.map((f) => '$f'),
        '${words.single}',
        PathLeakException(report).message,
        '${PathLeakException(report)}',
      ].join('\n').toLowerCase();
      expect(all, isNot(contains(secret)));
      expect(all, isNot(contains('jdoe')));
    });
  });

  // A file's own path can hold a word too, such as a framework named like the project's folder.
  group('a word in the path of a file is masked', () {
    PathLeakReport reportOf(String path, List<LeakWord> words) =>
        check({path: file('a zebrafish b')}, words: words);

    test('in any case, wherever it is', () {
      final report = reportOf(
        'Payload/A.app/ZebraFish.framework/zebrafish_ZEBRAFISH.txt',
        [LeakWord(LeakKind.projectName, 'zebrafish')],
      );
      expect(
        PathLeakException(report).message,
        endsWith(
          "\n  Payload/A.app/***.framework/***_***.txt: the project's folder name",
        ),
      );
    });

    test('whole, when one word is a part of another', () {
      final report = reportOf('A.app/zebrafish-4217.txt', [
        LeakWord(LeakKind.projectName, 'zebrafish'),
        LeakWord(LeakKind.remoteName, 'zebrafish-4217'),
      ]);
      expect(report.findings.single.file, 'A.app/***.txt');
    });

    test('and other paths stay as they are', () {
      final report = reportOf('A.app/x.y', [
        LeakWord(LeakKind.listedWord, 'zebrafish'),
        LeakWord(LeakKind.userName, 'x.z'),
      ]);
      expect(report.findings.single.file, 'A.app/x.y');
    });
  });

  group('requireNoPathLeaks', () {
    test('passes a clean report', () {
      requireNoPathLeaks(check({'f': file('clean')}));
    });

    test('stops, naming each file and kind', () {
      try {
        requireNoPathLeaks(
          check({'a': file('${home}jdoe/x'), 'b': file('ok')}),
        );
        fail('it did not stop');
      } on PathLeakException catch (e) {
        expect(e.message, contains('stops before signing'));
        expect(e.message, contains('  a: a home folder path'));
        expect(e.message, isNot(contains('  b:')));
        expect(e.report.findings, hasLength(1));
      }
    });

    test("says what to do, and where the remote's name may stay", () {
      String next(LeakKind kind) =>
          PathLeakException(PathLeakReport([LeakFinding('f', kind, 1)], {}))
              .next;
      for (final kind in LeakKind.values) {
        expect(next(kind), contains('take it out'), reason: kind.name);
      }
      const allowed = 'the bundle ID, the display name, the bundle name';
      expect(next(LeakKind.remoteName), contains(allowed));
      expect(next(LeakKind.projectName), contains(allowed));
      expect(next(LeakKind.userName), isNot(contains(allowed)));
    });

    test('lists 25 and counts the rest', () {
      final files = {
        for (var i = 0; i < 30; i++) 'file$i': file('${home}jdoe/x'),
      };
      final message = PathLeakException(check(files)).message;
      expect(message, contains('file24'));
      expect(message, isNot(contains('file25')));
      expect(message, endsWith('and 5 more'));
    });
  });

  group('words of the PC', () {
    test('make a word of each kind, and both kinds of slash', () {
      final words = pcLeakWords(
        windowsUser: 'jdoe',
        wslUser: 'jdoe-wsl',
        machineName: 'DESKTOP-ABC',
        projectPath: r'C:\Work\sample_app\',
        remoteName: 'sample-remote',
      );
      expect(words.map((w) => w.kind.name), [
        'userName',
        'userName',
        'machineName',
        'projectPath',
        'projectPath',
        'projectName',
        'remoteName',
      ]);
      expect(
        found(r'C:\Work\sample_app\x', words: words),
        contains('projectPath:1'),
      );
      expect(
        found('C:/Work/sample_app/x', words: words),
        contains('projectPath:1'),
      );
      expect(found('x sample_app y', words: words), 'projectName:1');
    });

    test('leave out what is missing or too short, and say one word once', () {
      expect(pcLeakWords(), isEmpty);
      expect(
        pcLeakWords(windowsUser: 'ab', machineName: '  ', remoteName: null),
        isEmpty,
      );
      expect(pcLeakWords(windowsUser: 'Jdoe', wslUser: 'jdoe'), hasLength(1));
    });
  });

  group('the word list', () {
    late Directory temp;
    setUp(() => temp = Directory.systemTemp.createTempSync('leak_words_'));
    tearDown(() => temp.deleteSync(recursive: true));

    File list(String text, [String? inside]) {
      final dir = Directory('${temp.path}/${inside ?? 'private'}')
        ..createSync(recursive: true);
      return File('${dir.path}/words.txt')..writeAsStringSync(text);
    }

    test('has a word to a line, and skips blanks and comments', () {
      final words = readLeakWordList(
        list('# names\n\nclient-one\n  client two  \r\n#x\nclient-three\n'),
      );
      expect(words.map((w) => w.kind), everyElement(LeakKind.listedWord));
      expect(
        found('client two and client-three', words: words),
        'listedWord:2',
      );
    });

    test(
      'is refused when a line is too short, by its number, not its text',
      () {
        try {
          readLeakWordList(list('fine-word\n\nxy\n'));
          fail('it was read');
        } on FormatException catch (e) {
          expect(e.message, contains('line 3'));
          expect(e.message, isNot(contains('xy')));
        }
      },
    );

    test('is refused inside a git working tree, ignored there or not', () {
      for (final marker in ['dir', 'file']) {
        final repo = Directory('${temp.path}/repo_$marker')..createSync();
        if (marker == 'dir') {
          Directory('${repo.path}/.git').createSync();
        } else {
          File('${repo.path}/.git').writeAsStringSync('gitdir: elsewhere');
        }
        final file = File('${repo.path}/deeper/words.txt')
          ..createSync(recursive: true)
          ..writeAsStringSync('secret-name\n');
        expect(
          () => readLeakWordList(file),
          throwsA(
            isA<FormatException>().having(
              (e) => e.message,
              'message',
              allOf(
                contains('git working tree'),
                isNot(contains('secret-name')),
              ),
            ),
          ),
          reason: marker,
        );
      }
    });

    test('is refused when it does not exist, without saying where', () {
      expect(
        () => readLeakWordList(File('${temp.path}/nowhere/words.txt')),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            allOf(contains('does not exist'), isNot(contains('nowhere'))),
          ),
        ),
      );
    });
  });

  test("a project folder or a remote named like the app's Dart package is the app's own name, not a leak", () {
    final own = pcLeakWords(
      projectPath: '/work/my_app',
      remoteName: 'My_App',
      appName: 'my_app',
    );
    expect(
      own.where(
        (w) => w.kind == LeakKind.projectName || w.kind == LeakKind.remoteName,
      ),
      isEmpty,
    );
    expect(own.where((w) => w.kind == LeakKind.projectPath), hasLength(2));
    final other = pcLeakWords(
      projectPath: '/work/client_folder',
      remoteName: 'client-repo',
      appName: 'my_app',
    );
    expect(
      [
        for (final w in other)
          if (w.kind != LeakKind.projectPath) w.text,
      ],
      ['client_folder', 'client-repo'],
    );
  });
}
