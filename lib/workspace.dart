import 'dart:io';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:path/path.dart' as p;
import 'package:url_launcher/url_launcher.dart';
import 'package:window_manager/window_manager.dart';

import 'file_tree.dart';
import 'markdown_document.dart';
import 'markdown_image.dart';
import 'markdown_link.dart';
import 'preview_audio.dart';

export 'file_tree.dart' show isMarkdownPath;

enum EditorMode { preview, visual, source }

class Workspace extends StatefulWidget {
  const Workspace({
    super.key,
    required this.version,
    required this.dark,
    required this.onThemeChanged,
    this.initialPath,
  });

  static const localizationsDelegates = [FlutterQuillLocalizations.delegate];

  final String? initialPath;
  final String version;
  final bool dark;
  final ValueChanged<bool> onThemeChanged;

  @override
  State<Workspace> createState() => _WorkspaceState();
}

class _WorkspaceState extends State<Workspace> with WindowListener {
  static const openChannel = MethodChannel('ezMdViewer/open');
  final source = TextEditingController();
  final visualFocus = FocusNode();
  QuillController? visual;
  String? path;
  String saved = '';
  String? visualBaseline;
  String? visualNotice;
  var mode = EditorMode.preview;
  var busy = false;
  var draggingFile = false;
  var treeWidth = 267.0;
  ({Uri uri, String title})? audio;
  int linkRequest = 0;

  bool get dirty => source.text != saved;

  @override
  void initState() {
    super.initState();
    windowManager.addListener(this);
    source.addListener(sourceChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      if (Platform.isMacOS) {
        openChannel.setMethodCallHandler((call) async {
          if (call.method == 'open' && mounted) {
            await open(call.arguments as String);
          }
        });
        final pending = await openChannel.invokeMethod<String>('takePending');
        if (pending != null && mounted) await open(pending);
      }
      final initial = widget.initialPath;
      if (initial != null && mounted) await open(initial);
    });
  }

  @override
  void dispose() {
    if (Platform.isMacOS) openChannel.setMethodCallHandler(null);
    windowManager.removeListener(this);
    source.dispose();
    visualFocus.dispose();
    visual?.dispose();
    super.dispose();
  }

  void sourceChanged() => setState(() {});

  void notify(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> perform(Future<void> Function() action) async {
    if (busy) return;
    setState(() {
      busy = true;
      draggingFile = false;
    });
    try {
      await action();
    } catch (error) {
      notify('작업을 완료할 수 없습니다. $error');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<bool> confirmChanges() async {
    if (!dirty) return true;
    final choice = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('변경 사항을 저장할까요?'),
        content: Text(p.basename(path ?? 'Markdown 문서')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('취소'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, 'discard'),
            child: const Text('저장 안 함'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, 'save'),
            child: const Text('저장'),
          ),
        ],
      ),
    );
    if (choice == 'save') {
      await write();
      return true;
    }
    return choice == 'discard';
  }

  @override
  void onWindowClose() => perform(() async {
    if (await confirmChanges()) await windowManager.destroy();
  });

  Future<void> pick() => perform(() async {
    final file = await openFile(
      initialDirectory: path == null ? null : p.dirname(path!),
      acceptedTypeGroups: const [
        XTypeGroup(
          label: 'Markdown',
          extensions: ['md', 'markdown', 'mdown', 'mkd'],
        ),
      ],
    );
    if (file != null) await load(file.path);
  });

  Future<void> open(String selected) => perform(() => load(selected));

  Future<void> dropFiles(DropDoneDetails details) async {
    await perform(() async {
      for (final item in details.files.whereType<DropItemFile>()) {
        if (isMarkdownPath(item.path) && await File(item.path).exists()) {
          await load(item.path);
          return;
        }
      }
      notify('열 수 있는 Markdown 파일이 없습니다');
    });
  }

  Widget fileDropTarget(Widget child) {
    final scheme = Theme.of(context).colorScheme;
    return DropTarget(
      onDragEntered: (_) {
        if (!busy) setState(() => draggingFile = true);
      },
      onDragExited: (_) => setState(() => draggingFile = false),
      onDragDone: dropFiles,
      child: Stack(
        fit: StackFit.expand,
        children: [
          child,
          if (draggingFile && !busy)
            IgnorePointer(
              child: Container(
                margin: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: scheme.surface.withValues(alpha: .92),
                  border: Border.all(color: scheme.primary, width: 2),
                  borderRadius: BorderRadius.circular(23),
                ),
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.file_open_outlined,
                        size: 42,
                        color: scheme.primary,
                      ),
                      const SizedBox(height: 12),
                      const Text('Markdown 파일을 놓아 열기'),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> load(String selected) async {
    final nextPath = p.normalize(p.absolute(selected));
    if (nextPath == path ||
        !isMarkdownPath(nextPath) ||
        !await confirmChanges()) {
      return;
    }
    final text = await File(nextPath).readAsString();
    if (!mounted) return;
    clearVisual();
    setState(() {
      saved = text;
      path = nextPath;
      linkRequest++;
      audio = null;
      mode = EditorMode.preview;
      source.text = text;
    });
  }

  void clearVisual() {
    final previous = visual;
    if (previous != null) {
      previous.removeListener(visualChanged);
      WidgetsBinding.instance.addPostFrameCallback((_) => previous.dispose());
    }
    visual = null;
    visualBaseline = null;
    visualNotice = null;
  }

  void changeMode(EditorMode next) {
    if (next == mode || path == null) return;
    clearVisual();
    if (next == EditorMode.visual) {
      final document = visualDocument(source.text);
      if (document == null) {
        visualNotice = '이 문서의 일부 서식은 코드 수정에서 편집할 수 있습니다.';
      } else {
        visual = QuillController(
          document: document,
          selection: const TextSelection.collapsed(offset: 0),
        );
        visualBaseline = markdownFromVisual(document);
        visual!.addListener(visualChanged);
      }
    }
    setState(() {
      mode = next;
      linkRequest++;
      audio = null;
    });
  }

  void visualChanged() {
    final document = visual!.document;
    final markdown = markdownFromVisual(document);
    final original = visualBaseline;
    if (markdown == original && source.text != visualStartText) {
      source.text = visualStartText;
    } else if (markdown != original && markdown != source.text) {
      source.text = markdown;
    }
  }

  String visualStartText = '';

  Future<void> write() async {
    final target = path;
    if (target == null || !dirty) return;
    final content = source.text;
    final current = await File(target).readAsString();
    if (current != saved && current != content) {
      throw const FileSystemException(
        '파일이 다른 앱에서 변경되었습니다. 편집 내용을 복사한 뒤 파일을 다시 열어 주세요.',
      );
    }
    await File(target).writeAsString(content, flush: true);
    if (mounted) setState(() => saved = content);
    notify('저장했습니다');
  }

  Future<void> save() => perform(write);

  Future<void> export() => perform(() async {
    final current = path;
    if (current == null) return;
    final text = source.text;
    final output = await getSaveLocation(
      initialDirectory: p.dirname(current),
      suggestedName: '${p.basenameWithoutExtension(current)}.pdf',
      acceptedTypeGroups: const [
        XTypeGroup(label: 'PDF', extensions: ['pdf']),
      ],
    );
    if (output == null) return;
    final destination = output.path.toLowerCase().endsWith('.pdf')
        ? output.path
        : '${output.path}.pdf';
    await exportMarkdownPdf(text, current, destination);
    notify('PDF를 내보냈습니다');
  });

  Widget workspaceBackground(Widget child) {
    final dark = widget.dark;
    final highlight = dark ? const Color(0xff83a7ce) : const Color(0xffffdcd9);
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          stops: const [0, .52, 1],
          colors: dark
              ? const [Color(0xff33355c), Color(0xff171d39), Color(0xff382e50)]
              : const [Color(0xffe7dcf8), Color(0xffeaf0ff), Color(0xffe0f3ef)],
        ),
      ),
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: RadialGradient(
            center: const Alignment(.9, -.92),
            radius: .95,
            colors: [
              highlight.withValues(alpha: dark ? .22 : .68),
              highlight.withValues(alpha: 0),
            ],
          ),
        ),
        child: child,
      ),
    );
  }

  Widget panel(Widget child, {bool document = false}) {
    final dark = widget.dark;
    final scheme = Theme.of(context).colorScheme;
    final colors = switch ((dark, document)) {
      (true, true) => const [
        Color(0xff272c4a),
        Color(0xff1c223e),
        Color(0xff302945),
      ],
      (true, false) => const [
        Color(0xff383659),
        Color(0xff262e4a),
        Color(0xff253a52),
      ],
      (false, true) => const [
        Color(0xfffffdff),
        Color(0xfffafaff),
        Color(0xffedf5fd),
      ],
      (false, false) => const [
        Color(0xfff5edff),
        Color(0xfff3f5ff),
        Color(0xffe7f5f5),
      ],
    };
    final radius = BorderRadius.circular(23);
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: colors,
        ),
        borderRadius: radius,
        border: Border.all(color: scheme.outlineVariant),
        boxShadow: [
          BoxShadow(
            color: const Color(0xff202344).withValues(alpha: dark ? .22 : .09),
            offset: const Offset(0, 8),
            blurRadius: 25,
          ),
        ],
      ),
      child: ClipRRect(borderRadius: radius, child: child),
    );
  }

  Widget topBar() {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(25, 17, 25, 17),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xffeadcff), Color(0xffc5d9fb)],
              ),
              borderRadius: BorderRadius.circular(14),
            ),
            child: const Icon(
              Icons.article_outlined,
              color: Color(0xff333057),
              size: 24,
            ),
          ),
          const SizedBox(width: 11),
          const Text(
            'hangsang md viewer',
            style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
          ),
          const Spacer(),
          SegmentedButton<bool>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(
                value: false,
                icon: Icon(Icons.light_mode_outlined, size: 16),
                label: Text('화이트'),
              ),
              ButtonSegment(
                value: true,
                icon: Icon(Icons.dark_mode_outlined, size: 16),
                label: Text('다크'),
              ),
            ],
            selected: {widget.dark},
            onSelectionChanged: (selection) =>
                widget.onThemeChanged(selection.single),
          ),
          const SizedBox(width: 17),
          Text(
            'v${widget.version}',
            style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12),
          ),
        ],
      ),
    );
  }

  Widget documentHeader() {
    final current = path;
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(22, 16, 17, 12),
      child: Row(
        children: [
          Icon(Icons.description_outlined, color: scheme.primary),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  current == null ? 'Markdown 문서' : p.basename(current),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.w700),
                ),
                if (current != null)
                  Tooltip(
                    message: current,
                    child: Text(
                      p.dirname(current),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: scheme.onSurfaceVariant,
                        fontSize: 12,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          OutlinedButton.icon(
            onPressed: busy || current == null ? null : export,
            icon: const Icon(Icons.picture_as_pdf_outlined, size: 17),
            label: const Text('PDF 내보내기'),
          ),
          const SizedBox(width: 8),
          FilledButton.icon(
            onPressed: busy || !dirty ? null : save,
            icon: const Icon(Icons.save_outlined, size: 17),
            label: const Text('저장'),
          ),
        ],
      ),
    );
  }

  Widget previewImage(Uri uri, String? title, String? alt) {
    Widget fallback() =>
        Text(alt?.isNotEmpty == true ? alt! : '이미지를 불러올 수 없습니다');
    final svg = isSvgMarkdownImage(uri);
    final data = uri.data;
    if (data != null && data.mimeType.startsWith('image/')) {
      final bytes = data.contentAsBytes();
      return svg
          ? SvgPicture.memory(
              bytes,
              semanticsLabel: alt,
              errorBuilder: (_, _, _) => fallback(),
            )
          : Image.memory(
              bytes,
              semanticLabel: alt,
              errorBuilder: (_, _, _) => fallback(),
            );
    }
    if (uri.scheme == 'https' || uri.scheme == 'http') {
      return svg
          ? SvgPicture.network(
              uri.toString(),
              semanticsLabel: alt,
              errorBuilder: (_, _, _) => fallback(),
            )
          : Image.network(
              uri.toString(),
              semanticLabel: alt,
              errorBuilder: (_, _, _) => fallback(),
            );
    }
    final currentPath = path;
    final file = currentPath == null
        ? null
        : localMarkdownFile(uri, currentPath);
    if (file == null) return fallback();
    return svg
        ? SvgPicture.file(
            file,
            semanticsLabel: alt,
            errorBuilder: (_, _, _) => fallback(),
          )
        : Image.file(
            file,
            semanticLabel: alt,
            errorBuilder: (_, _, _) => fallback(),
          );
  }

  Future<void> followLink(String label, String? href) async {
    final request = ++linkRequest;
    final documentPath = path;
    final uri = href == null ? null : Uri.tryParse(href);
    if (uri == null || documentPath == null) return;
    if ((uri.scheme == 'https' || uri.scheme == 'http') &&
        uri.host.isNotEmpty) {
      if (isAudioFile(uri.path) || uri.fragment == 'audio') {
        showAudio(uri.removeFragment(), label, uri.host);
      } else {
        await openExternalLink(uri);
      }
      return;
    }
    final file = localMarkdownFile(uri, documentPath);
    if (file == null) return;
    if (isMarkdownPath(file.path)) {
      await open(file.path);
    } else if (isAudioFile(file.path)) {
      final exists = await file.exists();
      if (!mounted || request != linkRequest) return;
      if (exists) {
        showAudio(file.absolute.uri, label, p.basename(file.path));
      } else {
        notify('음원 파일을 찾을 수 없습니다. ${file.path}');
      }
    }
  }

  void showAudio(Uri uri, String label, String fallback) {
    setState(() {
      audio = (uri: uri, title: label.trim().isEmpty ? fallback : label.trim());
    });
  }

  Future<void> openExternalLink(Uri uri) async {
    try {
      if (await launchUrl(uri, mode: LaunchMode.externalApplication)) return;
    } catch (_) {
      // The system can reject a URL when there is no associated application.
    }
    notify('링크를 열 수 없습니다. 기본 브라우저를 확인해 주세요.');
  }

  Widget preview() {
    final markdown = SelectionArea(
      child: Markdown(
        key: ValueKey(path),
        data: source.text,
        imageBuilder: previewImage,
        onTapLink: (label, href, _) => followLink(label, href),
        padding: const EdgeInsets.symmetric(horizontal: 33, vertical: 24),
        styleSheet: MarkdownStyleSheet.fromTheme(Theme.of(context)).copyWith(
          p: Theme.of(context).textTheme.bodyLarge?.copyWith(height: 1.6),
          blockSpacing: 16,
        ),
      ),
    );
    final currentAudio = audio;
    return Column(
      children: [
        if (currentAudio != null)
          PreviewAudio(
            key: ValueKey(currentAudio.uri),
            uri: currentAudio.uri,
            title: currentAudio.title,
            onClose: () => setState(() {
              linkRequest++;
              audio = null;
            }),
          ),
        Expanded(child: markdown),
      ],
    );
  }

  Widget visualEditor(QuillController controller) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        QuillSimpleToolbar(
          controller: controller,
          config: const QuillSimpleToolbarConfig(
            showFontFamily: false,
            showFontSize: false,
            showSmallButton: false,
            showUnderLineButton: false,
            showColorButton: false,
            showBackgroundColorButton: false,
            showAlignmentButtons: false,
            showDirection: false,
            showSubscript: false,
            showSuperscript: false,
            showSearchButton: false,
            showLineHeightButton: false,
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: QuillEditor.basic(
            controller: controller,
            focusNode: visualFocus,
            config: const QuillEditorConfig(
              padding: EdgeInsets.symmetric(horizontal: 32, vertical: 22),
            ),
          ),
        ),
      ],
    );
  }

  Widget editor() {
    if (path == null) {
      final scheme = Theme.of(context).colorScheme;
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 81,
              height: 81,
              decoration: BoxDecoration(
                color: scheme.primary.withValues(alpha: .12),
                borderRadius: BorderRadius.circular(26),
                border: Border.all(color: scheme.outlineVariant),
              ),
              child: Icon(
                Icons.description_outlined,
                size: 37,
                color: scheme.primary,
              ),
            ),
            const SizedBox(height: 20),
            Text(
              'Markdown 파일 열기',
              style: Theme.of(context).textTheme.headlineSmall
                  ?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            Text(
              'Markdown 파일을 이 창에 끌어다 놓거나 파일 열기를 선택하세요.',
              style: TextStyle(color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 21),
            FilledButton.icon(
              onPressed: busy ? null : pick,
              icon: const Icon(Icons.folder_open),
              label: const Text('파일 열기'),
            ),
          ],
        ),
      );
    }
    if (mode == EditorMode.source) {
      return TextField(
        key: ValueKey(path),
        controller: source,
        expands: true,
        maxLines: null,
        autocorrect: false,
        enableSuggestions: false,
        readOnly: busy,
        textAlignVertical: TextAlignVertical.top,
        style: TextStyle(
          fontFamily: Platform.isMacOS ? 'Menlo' : 'Consolas',
          height: 1.55,
          fontSize: 14,
        ),
        decoration: const InputDecoration(
          border: InputBorder.none,
          contentPadding: EdgeInsets.all(24),
        ),
      );
    }
    if (mode == EditorMode.visual && visual != null) {
      return IgnorePointer(ignoring: busy, child: visualEditor(visual!));
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (visualNotice case final message?)
          Padding(
            padding: const EdgeInsets.fromLTRB(22, 10, 22, 0),
            child: Text(
              message,
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        Expanded(child: preview()),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final workspace = CallbackShortcuts(
      bindings: {
        SingleActivator(
          LogicalKeyboardKey.keyO,
          meta: Platform.isMacOS,
          control: !Platform.isMacOS,
        ): pick,
        SingleActivator(
          LogicalKeyboardKey.keyS,
          meta: Platform.isMacOS,
          control: !Platform.isMacOS,
        ): save,
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          backgroundColor: Colors.transparent,
          body: Column(
            children: [
              topBar(),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 14),
                  child: Row(
                    children: [
                      SizedBox(
                        width: treeWidth,
                        child: panel(
                          Column(
                            children: [
                              Expanded(
                                child: FileTree(
                                  selectedPath: path,
                                  onOpen: open,
                                ),
                              ),
                              const Divider(height: 1),
                              Padding(
                                padding: const EdgeInsets.all(12),
                                child: OutlinedButton.icon(
                                  onPressed: busy ? null : pick,
                                  icon: const Icon(Icons.folder_open, size: 17),
                                  label: const Text('파일 열기'),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      MouseRegion(
                        cursor: SystemMouseCursors.resizeColumn,
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onHorizontalDragUpdate: (event) => setState(() {
                            treeWidth = (treeWidth + event.delta.dx).clamp(
                              185,
                              350,
                            );
                          }),
                          child: const SizedBox(
                            width: 14,
                            height: double.infinity,
                          ),
                        ),
                      ),
                      Expanded(
                        child: panel(
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              documentHeader(),
                              if (path != null)
                                Padding(
                                  padding: const EdgeInsets.fromLTRB(
                                    21,
                                    0,
                                    15,
                                    9,
                                  ),
                                  child: Align(
                                    alignment: Alignment.centerLeft,
                                    child: SegmentedButton<EditorMode>(
                                      showSelectedIcon: false,
                                      segments: const [
                                        ButtonSegment(
                                          value: EditorMode.preview,
                                          icon: Icon(
                                            Icons.visibility_outlined,
                                            size: 17,
                                          ),
                                          label: Text('미리보기'),
                                        ),
                                        ButtonSegment(
                                          value: EditorMode.visual,
                                          icon: Icon(
                                            Icons.edit_outlined,
                                            size: 17,
                                          ),
                                          label: Text('그냥 수정'),
                                        ),
                                        ButtonSegment(
                                          value: EditorMode.source,
                                          icon: Icon(Icons.code, size: 17),
                                          label: Text('코드 수정'),
                                        ),
                                      ],
                                      selected: {mode},
                                      onSelectionChanged: busy
                                          ? null
                                          : (selection) {
                                              visualStartText = source.text;
                                              changeMode(selection.single);
                                            },
                                    ),
                                  ),
                                ),
                              if (busy)
                                const LinearProgressIndicator(minHeight: 1)
                              else
                                const Divider(height: 1),
                              Expanded(child: editor()),
                            ],
                          ),
                          document: true,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (path != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
                  child: Row(
                    children: [
                      Icon(
                        dirty ? Icons.circle : Icons.check_circle_outline,
                        size: 12,
                        color: scheme.primary,
                      ),
                      const SizedBox(width: 7),
                      Text(
                        dirty ? '저장되지 않은 변경 사항' : '저장됨',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      const Spacer(),
                      const Text(
                        'UTF-8 · Markdown',
                        style: TextStyle(fontSize: 11),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    return fileDropTarget(workspaceBackground(workspace));
  }
}
