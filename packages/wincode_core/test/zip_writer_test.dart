import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:test/test.dart';
import 'package:wincode_core/wincode_core.dart';

import 'zip_support.dart';

Uint8List text(String s) => Uint8List.fromList(s.codeUnits);

void main() {
  late Directory temp;
  late File file;
  setUp(() {
    temp = Directory.systemTemp.createTempSync('zip_writer_');
    file = File('${temp.path}/out.zip');
  });
  tearDown(() => temp.deleteSync(recursive: true));

  test('what is written is read back, entry by entry', () {
    final random = Random(3);
    final noise = Uint8List.fromList([
      for (var i = 0; i < 5000; i++) random.nextInt(256),
    ]);
    final repeated = text('abc' * 4000);
    final writer = ZipWriter(file)
      ..addFolder('dir/')
      ..addFile('dir/noise.bin', noise)
      ..addFile('dir/repeated.txt', repeated)
      ..addFile('empty', Uint8List(0))
      ..addFile('é/ü.txt', text('latin'))
      ..close();
    final zip = ZipArchive.open(file);
    addTearDown(zip.close);
    expect(zip.names, [
      'dir/',
      'dir/noise.bin',
      'dir/repeated.txt',
      'empty',
      'é/ü.txt',
    ]);
    expect(zip.read('dir/noise.bin'), noise);
    expect(zip.read('dir/repeated.txt'), repeated);
    expect(zip.read('empty'), isEmpty);
    expect(zip.read('é/ü.txt'), text('latin'));
    expect(writer.close, returnsNormally);
  });

  test('deflates what shrinks and stores what does not', () {
    final random = Random(4);
    ZipWriter(file)
      ..addFile(
        'noise',
        Uint8List.fromList([
          for (var i = 0; i < 4000; i++) random.nextInt(256),
        ]),
      )
      ..addFile('text', text('hello ' * 1000))
      ..addFile('empty', Uint8List(0))
      ..addFolder('dir/')
      ..close();
    final entries = centralDirectory(file);
    expect(entries['noise']!.method, 0);
    expect(entries['text']!.method, 8);
    expect(entries['empty']!.method, 0);
    expect(entries['dir/']!.method, 0);
    expect(file.lengthSync(), lessThan(4000 + 600));
  });

  test('every entry has the same time, no matter when it is written', () {
    ZipWriter(file)
      ..addFile('a', text('a'))
      ..addFolder('b/')
      ..close();
    for (final e in centralDirectory(file).values) {
      expect((e.date, e.time), (0x0021, 0), reason: '1980-01-01 00:00:00');
    }
  });

  test('modes: a file, an executable, a folder, made on Unix', () {
    ZipWriter(file)
      ..addFile('plain', text('x'))
      ..addFile('run', text('x'), mode: zipExecutableMode)
      ..addFolder('dir/')
      ..close();
    final entries = centralDirectory(file);
    expect(entries['plain']!.mode, 0x81A4); // regular file, 0644
    expect(entries['run']!.mode, 0x81ED); // regular file, 0755
    expect(entries['dir/']!.mode, 0x41ED); // folder, 0755
    expect(entries['plain']!.madeBy >> 8, 3);
  });

  test(
    'a name outside ASCII sets the UTF-8 flag, and an ASCII name does not',
    () {
      ZipWriter(file)
        ..addFile('plain', text('x'))
        ..addFile('é', text('x'))
        ..close();
      final entries = centralDirectory(file);
      expect(entries['plain']!.flags, 0);
      expect(entries['é']!.flags & 0x0800, 0x0800);
    },
  );

  test('the same entries give the same bytes', () {
    void write(File out) => ZipWriter(out)
      ..addFolder('d/')
      ..addFile('d/a', text('alpha ' * 500))
      ..addFile(
        'd/b',
        Uint8List.fromList(List.generate(3000, (i) => i * 7 % 251)),
      )
      ..close();
    final other = File('${temp.path}/other.zip');
    write(file);
    write(other);
    expect(other.readAsBytesSync(), file.readAsBytesSync());
  });

  test('a file of several megabytes is written and read back', () {
    final big = Uint8List.fromList(
      List.generate(6 << 20, (i) => (i * 31 + (i >> 9)) & 0xFF),
    );
    ZipWriter(file)
      ..addFile('big', big)
      ..close();
    final zip = ZipArchive.open(file);
    addTearDown(zip.close);
    expect(zip.sizeOf('big'), big.length);
    expect(zip.read('big'), big);
  });

  group('refuses', () {
    late ZipWriter writer;
    setUp(() => writer = ZipWriter(file));
    tearDown(() => writer.abort());

    for (final name in ['', '/abs', 'a/../b', '../b', './b', 'a//b', r'a\b']) {
      test('the file name "$name"', () {
        expect(() => writer.addFile(name, text('x')), throwsArgumentError);
      });
    }

    test('a folder name that does not end in /, and a file name that does', () {
      expect(() => writer.addFolder('dir'), throwsArgumentError);
      expect(() => writer.addFile('dir/', text('x')), throwsArgumentError);
      expect(() => writer.addFolder('/'), throwsArgumentError);
      expect(() => writer.addFolder('a/../'), throwsArgumentError);
    });

    test('the same name twice', () {
      writer.addFile('a', text('x'));
      expect(() => writer.addFile('a', text('y')), throwsArgumentError);
      writer.addFolder('d/');
      expect(() => writer.addFolder('d/'), throwsArgumentError);
    });

    test('an entry after close', () {
      writer.close();
      expect(() => writer.addFile('a', text('x')), throwsStateError);
    });
  });

  test('an aborted archive is not an archive', () {
    ZipWriter(file)
      ..addFile('a', text('x'))
      ..abort();
    expect(() => ZipArchive.open(file), throwsFormatException);
  });

  test('closing twice is harmless', () {
    final writer = ZipWriter(file)..addFile('a', text('x'));
    writer.close();
    writer.close();
    ZipArchive.open(file).close();
  });
}
