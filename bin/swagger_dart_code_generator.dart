import 'dart:io';

import 'package:swagger_dart_code_generator/src/command_line.dart';

Future<void> main(List<String> arguments) async {
  exitCode = await runCommandLine(arguments);
}
