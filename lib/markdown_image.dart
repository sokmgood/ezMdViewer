import 'dart:io';

import 'package:path/path.dart' as p;

bool isSvgMarkdownImage(Uri uri) =>
    uri.data?.mimeType == 'image/svg+xml' ||
    p.extension(uri.path).toLowerCase() == '.svg';

File? localMarkdownImage(Uri uri, String documentPath) {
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
