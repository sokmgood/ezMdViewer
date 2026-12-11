import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:markdown/markdown.dart' as md;
import 'package:path/path.dart' as p;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pdf;
import 'package:markdown_quill/markdown_quill.dart';

import 'markdown_image.dart';
import 'markdown_link.dart';

md.Document markdownParser() => md.Document(
  encodeHtml: false,
  extensionSet: md.ExtensionSet.gitHubFlavored,
);

List<md.Node> parseMarkdown(String text) =>
    markdownParser().parseLines(const LineSplitter().convert(text));

Object markdownStructure(md.Node node) {
  if (node is md.Element) {
    final keys = node.attributes.keys.toList()..sort();
    return [
      node.tag,
      {for (final key in keys) key: node.attributes[key]},
      node.children?.map(markdownStructure).toList(),
    ];
  }
  return node.textContent;
}

Document? visualDocument(String source) {
  // Reference definitions, front matter, and raw HTML need the source editor.
  if (RegExp(
        r'^\s*\[[^\]]+\]:|^\s*<[/!a-zA-Z]|^\s*\[\^[^\]]+\]',
        multiLine: true,
      ).hasMatch(source) ||
      source.startsWith('---\n') ||
      source.startsWith('---\r\n')) {
    return null;
  }
  try {
    final nodes = parseMarkdown(source);
    final document = nodes.isEmpty
        ? Document()
        : Document.fromDelta(
            MarkdownToDelta(markdownDocument: markdownParser()).convert(source),
          );
    final converted = parseMarkdown(markdownFromVisual(document));
    if (jsonEncode(nodes.map(markdownStructure).toList()) !=
        jsonEncode(converted.map(markdownStructure).toList())) {
      return null;
    }
    return document;
  } catch (_) {
    return null;
  }
}

String markdownFromVisual(Document document) =>
    DeltaToMarkdown().convert(document.toDelta());

Future<void> exportMarkdownPdf(
  String text,
  String sourcePath,
  String destination,
) async {
  final font = pdf.Font.ttf(
    await rootBundle.load('assets/NanumGothic-Regular.ttf'),
  );
  final document = pdf.Document(
    title: p.basenameWithoutExtension(sourcePath),
    creator: 'hangsang md viewer',
  );
  final renderer = _PdfMarkdown(sourcePath, font);
  final blocks = parseMarkdown(text).expand(renderer.blocks).toList();
  document.addPage(
    pdf.MultiPage(
      maxPages: 1000,
      pageFormat: PdfPageFormat.a4,
      theme: pdf.ThemeData.withFont(
        base: font,
        bold: font,
        italic: font,
        boldItalic: font,
      ),
      margin: const pdf.EdgeInsets.all(42),
      footer: (context) => pdf.Align(
        alignment: pdf.Alignment.centerRight,
        child: pdf.Text(
          '${context.pageNumber} / ${context.pagesCount}',
          style: const pdf.TextStyle(fontSize: 9, color: PdfColors.grey600),
        ),
      ),
      build: (_) => blocks.isEmpty ? [pdf.SizedBox()] : blocks,
    ),
  );
  await File(destination).writeAsBytes(await document.save(), flush: true);
}

class _PdfMarkdown {
  _PdfMarkdown(this.documentPath, this.font);
  final String documentPath;
  final pdf.Font font;

  pdf.Widget paragraph(
    List<md.Node> children, {
    double size = 11,
    PdfColor color = PdfColors.grey900,
    double indent = 0,
    String prefix = '',
  }) {
    final style = pdf.TextStyle(fontSize: size, lineSpacing: 4, color: color);
    return pdf.Padding(
      padding: pdf.EdgeInsets.only(left: indent, bottom: 7),
      child: pdf.RichText(
        text: pdf.TextSpan(
          style: style,
          children: [
            if (prefix.isNotEmpty) pdf.TextSpan(text: prefix),
            ...children.map((node) => span(node, style)),
          ],
        ),
      ),
    );
  }

  pdf.InlineSpan span(md.Node node, pdf.TextStyle style) {
    if (node is! md.Element) {
      return pdf.TextSpan(text: node.textContent, style: style);
    }
    if (node.tag == 'br') return const pdf.TextSpan(text: '\n');
    if (node.tag == 'img') {
      final alt = node.attributes['alt'] ?? '';
      return pdf.TextSpan(
        text: alt.isEmpty ? '[이미지]' : '[이미지: $alt]',
        style: style,
      );
    }
    final decoration = switch (node.tag) {
      'del' => pdf.TextDecoration.lineThrough,
      'a' => pdf.TextDecoration.underline,
      _ => null,
    };
    final nextStyle = style.copyWith(
      color: switch (node.tag) {
        'a' => PdfColors.indigo700,
        'code' || 'strong' => PdfColors.indigo900,
        _ => null,
      },
      decoration: decoration,
    );
    return pdf.TextSpan(
      style: nextStyle,
      children: [
        for (final child in node.children ?? const <md.Node>[])
          span(child, nextStyle),
      ],
    );
  }

  Iterable<pdf.Widget> blocks(
    md.Node node, {
    double indent = 0,
    String prefix = '',
    PdfColor color = PdfColors.grey900,
  }) sync* {
    if (node is! md.Element) {
      yield paragraph([node], indent: indent, prefix: prefix, color: color);
      return;
    }
    final children = node.children ?? const <md.Node>[];
    final heading = int.tryParse(
      node.tag.startsWith('h') ? node.tag.substring(1) : '',
    );
    if (heading != null) {
      yield paragraph(
        children,
        size: 27 - heading * 2.5,
        indent: indent,
        prefix: prefix,
        color: PdfColors.indigo900,
      );
      return;
    }
    switch (node.tag) {
      case 'ul':
      case 'ol':
        var number = int.tryParse(node.attributes['start'] ?? '') ?? 1;
        for (final item in children.whereType<md.Element>()) {
          final itemNodes = item.children ?? const <md.Node>[];
          var marker = node.tag == 'ol' ? '${number++}.  ' : '•  ';
          final inline = <md.Node>[];
          for (final child in itemNodes) {
            if (child is md.Element && child.tag == 'input') {
              marker = child.attributes.containsKey('checked')
                  ? '[x]  '
                  : '[ ]  ';
            } else if (child is md.Element &&
                const {
                  'ul',
                  'ol',
                  'p',
                  'pre',
                  'blockquote',
                }.contains(child.tag)) {
              if (inline.isNotEmpty) {
                yield paragraph(
                  inline,
                  indent: indent + 12,
                  prefix: marker,
                  color: color,
                );
                inline.clear();
                marker = '';
              }
              yield* blocks(
                child,
                indent: indent + 12,
                prefix: marker,
                color: color,
              );
              marker = '';
            } else {
              inline.add(child);
            }
          }
          if (inline.isNotEmpty) {
            yield paragraph(
              inline,
              indent: indent + 12,
              prefix: marker,
              color: color,
            );
          }
        }
      case 'blockquote':
        for (final child in children) {
          yield* blocks(child, indent: indent + 15, color: PdfColors.indigo700);
        }
      case 'pre':
        for (final line in const LineSplitter().convert(node.textContent)) {
          yield pdf.Container(
            color: PdfColors.grey100,
            padding: pdf.EdgeInsets.fromLTRB(indent + 8, 2, 8, 2),
            child: pdf.Text(line, style: const pdf.TextStyle(fontSize: 9)),
          );
        }
        yield pdf.SizedBox(height: 8);
      case 'table':
        final rows = [
          for (final section in children.whereType<md.Element>())
            for (final row
                in (section.children ?? const <md.Node>[])
                    .whereType<md.Element>())
              pdf.TableRow(
                repeat: section.tag == 'thead',
                decoration: section.tag == 'thead'
                    ? const pdf.BoxDecoration(color: PdfColors.grey200)
                    : null,
                children: [
                  for (final cell
                      in (row.children ?? const <md.Node>[])
                          .whereType<md.Element>())
                    pdf.Padding(
                      padding: const pdf.EdgeInsets.all(6),
                      child: pdf.RichText(
                        text: span(cell, const pdf.TextStyle(fontSize: 9)),
                      ),
                    ),
                ],
              ),
        ];
        if (rows.isNotEmpty) {
          yield pdf.Table(
            border: pdf.TableBorder.all(color: PdfColors.grey400, width: .5),
            children: rows,
          );
        }
        yield pdf.SizedBox(height: 8);
      case 'hr':
        yield pdf.Divider(color: PdfColors.grey400);
      default:
        final inline = <md.Node>[];
        for (final child in children) {
          final image = child is md.Element && child.tag == 'img'
              ? imageFor(child)
              : null;
          if (image == null) {
            inline.add(child);
          } else {
            if (inline.isNotEmpty) {
              yield paragraph(
                inline,
                indent: indent,
                prefix: prefix,
                color: color,
              );
              inline.clear();
              prefix = '';
            }
            yield pdf.Padding(
              padding: const pdf.EdgeInsets.only(bottom: 8),
              child: image,
            );
          }
        }
        if (inline.isNotEmpty) {
          // Individual paragraphs may span a page when broken into smaller runs.
          for (final run in paragraphRuns(inline)) {
            yield paragraph(run, indent: indent, prefix: prefix, color: color);
            prefix = '';
          }
        }
    }
  }

  Iterable<List<md.Node>> paragraphRuns(List<md.Node> nodes) sync* {
    var run = <md.Node>[];
    var length = 0;
    for (final node in nodes) {
      if (node is md.Text && node.text.length > 1800) {
        if (run.isNotEmpty) yield run;
        run = [];
        length = 0;
        final pieces = node.text.runes.toList();
        for (var start = 0; start < pieces.length; start += 1800) {
          yield [md.Text(String.fromCharCodes(pieces.skip(start).take(1800)))];
        }
      } else {
        if (run.isNotEmpty && length + node.textContent.length > 1800) {
          yield run;
          run = [];
          length = 0;
        }
        run.add(node);
        length += node.textContent.length;
      }
    }
    if (run.isNotEmpty) yield run;
  }

  pdf.Widget? imageFor(md.Element node) {
    final uri = Uri.tryParse(node.attributes['src'] ?? '');
    if (uri == null) return null;
    try {
      final data = uri.data;
      final file = localMarkdownFile(uri, documentPath);
      const maximumBytes = 25 * 1024 * 1024;
      final Uint8List bytes;
      if (data != null && data.mimeType.startsWith('image/')) {
        if (uri.toString().length > maximumBytes) return null;
        bytes = data.contentAsBytes();
      } else if (file != null &&
          file.existsSync() &&
          file.lengthSync() <= maximumBytes) {
        bytes = file.readAsBytesSync();
      } else {
        return null;
      }
      if (isSvgMarkdownImage(uri)) {
        return pdf.SvgImage(
          svg: utf8.decode(bytes),
          width: 450,
          height: 280,
          customFontLookup: (_, _, _) => font,
        );
      }
      return pdf.Image(
        pdf.MemoryImage(bytes),
        fit: pdf.BoxFit.contain,
        width: 450,
        height: 280,
      );
    } catch (_) {
      return null;
    }
  }
}
