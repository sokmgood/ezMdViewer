import 'dart:io';

import 'package:path/path.dart' as p;

bool isAudioFile(String path) => const {
  '.aac',
  '.aif',
  '.aiff',
  '.alac',
  '.amr',
  '.caf',
  '.flac',
  '.m4a',
  '.m4b',
  '.mp3',
  '.oga',
  '.ogg',
  '.opus',
  '.wav',
  '.wave',
  '.wma',
}.contains(p.extension(path).toLowerCase());

File? localMarkdownFile(Uri uri, String documentPath) {
  try {
    if (uri.scheme == 'file') return File.fromUri(uri);
    if (uri.hasScheme || uri.hasAuthority || uri.path.isEmpty) return null;
    final relativeUri = Uri.parse(uri.toString().split(RegExp(r'[?#]')).first);
    final path = relativeUri.toFilePath();
    return File(p.normalize(p.join(p.dirname(documentPath), path)));
  } on UnsupportedError {
    return null;
  } on ArgumentError {
    return null;
  }
}
