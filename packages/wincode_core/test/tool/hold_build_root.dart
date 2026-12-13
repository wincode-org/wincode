// Helper of build_root_test.dart: holds a build folder from another process until its standard input closes.
import 'dart:io';

import 'package:wincode_core/wincode_core.dart';

Future<void> main(List<String> args) async {
  final root = BuildRoot.acquire(args.single);
  stdout.writeln('held');
  await stdout.flush();
  await stdin.drain<void>();
  root.release();
}
