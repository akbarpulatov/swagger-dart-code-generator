import 'package:swagger_dart_code_generator/src/extensions/string_extension.dart';

/// Files of `input_folder` that are read as specs end with one of these.
const inputFileExtensions = ['.swagger', '.json', '.yaml'];

String getClassNameFromFileName(String file) {
  final name = removeFileExtension(file).replaceAll('-', '_');
  final result = name.split('_').map((String e) => e.capitalize);
  return result.join();
}

String removeFileExtension(String file) {
  return file.split('.').first;
}

String getFileNameBase(String filePath) {
  return filePath.split(RegExp(r'\\|\/')).last.replaceAll('-', '_');
}
