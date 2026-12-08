import 'dart:io';

import 'package:ez_md_viewer/markdown_document.dart';
import 'package:ez_md_viewer/markdown_image.dart';
import 'package:ez_md_viewer/markdown_link.dart';
import 'package:path/path.dart' as p;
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

  test('relative SVG report graph resolves and is drawn in the PDF', () async {
    final directory = await Directory.systemTemp.createTemp('ezmd-graph-');
    addTearDown(() => directory.delete(recursive: true));
    final graph = File(p.join(directory.path, 'assets', 'sales 2026.svg'));
    await graph.create(recursive: true);
    await graph.writeAsString(
      '<svg xmlns="http://www.w3.org/2000/svg" width="320" height="180">'
      '<rect x="20" y="70" width="55" height="80" fill="#4944a3"/>'
      '<rect x="100" y="25" width="55" height="125" fill="#4944a3"/>'
      '<text x="10" y="17">매출</text></svg>',
    );
    final report = p.join(directory.path, '보고서.md');
    final image = Uri.parse('assets/sales%202026.svg?size=large#chart');
    expect(localMarkdownFile(image, report)?.path, graph.path);
    expect(isSvgMarkdownImage(image), isTrue);

    final output = p.join(directory.path, 'report.pdf');
    await exportMarkdownPdf(
      '# Report\n\n![분기 매출](assets/sales%202026.svg)',
      report,
      output,
    );
    final withGraph = await File(output).readAsBytes();
    await graph.delete();
    await exportMarkdownPdf(
      '# Report\n\n![분기 매출](assets/sales%202026.svg)',
      report,
      output,
    );
    final missingGraph = await File(output).readAsBytes();
    expect(withGraph.length, isNot(missingGraph.length));
  });
}
