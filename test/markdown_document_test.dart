import 'dart:io';

import 'package:ez_md_viewer/markdown_document.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('visual editing accepts common Markdown with Korean text', () {
    const source =
        '# 제목\n\n본문 **굵게** 및 [링크](https://example.com).\n\n- 첫째\n- 둘째\n';
    final document = visualDocument(source);
    expect(document, isNotNull);
    expect(markdownFromVisual(document!), contains('**굵게**'));
  });

  test(
    'visual editing protects Markdown that would lose structural information',
    () {
      expect(visualDocument('| Name |\n| --- |\n| Markdown |\n'), isNull);
      expect(visualDocument('![대체 텍스트](photo.png)'), isNull);
      expect(visualDocument('---\ntitle: Notes\n---\n\nHello'), isNull);
      expect(visualDocument('[home]: https://example.com\n\n[home]'), isNull);
    },
  );

  test('PDF exports a formatted Korean Markdown document', () async {
    final directory = await Directory.systemTemp.createTemp('ezmd-pdf-');
    addTearDown(() => directory.delete(recursive: true));
    final file = File('${directory.path}/example.pdf');
    await exportMarkdownPdf(
      '# 한글 제목\n\n**굵게**와 링크\n\n- [x] 확인\n\n| 열 |\n| --- |\n| 내용 |\n',
      '${directory.path}/example.md',
      file.path,
    );
    final bytes = await file.readAsBytes();
    expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
    expect(bytes.length, greaterThan(1000));
  });
}
