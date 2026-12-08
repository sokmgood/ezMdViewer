import 'package:path/path.dart' as p;

bool isSvgMarkdownImage(Uri uri) =>
    uri.data?.mimeType == 'image/svg+xml' ||
    p.extension(uri.path).toLowerCase() == '.svg';
