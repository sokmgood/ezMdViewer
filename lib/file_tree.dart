import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

bool isMarkdownPath(String path) => const {
  '.md',
  '.markdown',
  '.mdown',
  '.mkd',
}.contains(p.extension(path).toLowerCase());

List<String> filesystemRoots() {
  if (!Platform.isWindows) return ['/'];
  return [
    for (var letter = 65; letter <= 90; letter++)
      if (Directory('${String.fromCharCode(letter)}:\\').existsSync())
        '${String.fromCharCode(letter)}:\\',
  ];
}

class FileTree extends StatefulWidget {
  const FileTree({super.key, required this.selectedPath, required this.onOpen});

  final String? selectedPath;
  final ValueChanged<String> onOpen;

  @override
  State<FileTree> createState() => _FileTreeState();
}

class _FileTreeState extends State<FileTree> {
  late List<String> roots = filesystemRoots();
  final expanded = <String>{};
  final children = <String, Future<List<FileSystemEntity>>>{};
  final selectedKey = GlobalKey();
  int revealGeneration = 0;
  bool revealPending = false;

  @override
  void initState() {
    super.initState();
    reveal();
  }

  @override
  void didUpdateWidget(FileTree oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selectedPath != widget.selectedPath) reveal();
  }

  Future<List<FileSystemEntity>> list(String path) async {
    final entries = await Directory(path).list(followLinks: false).toList();
    entries.sort((a, b) {
      final aDirectory = a is Directory;
      final bDirectory = b is Directory;
      if (aDirectory != bDirectory) return aDirectory ? -1 : 1;
      return p
          .basename(a.path)
          .toLowerCase()
          .compareTo(p.basename(b.path).toLowerCase());
    });
    return entries;
  }

  void reveal() {
    final selected = widget.selectedPath;
    revealGeneration++;
    revealPending = selected != null;
    if (selected == null) return;
    includeSelectedRoot();
    var folder = p.dirname(selected);
    while (true) {
      expanded.add(keyFor(folder));
      final parent = p.dirname(folder);
      if (parent == folder) break;
      folder = parent;
    }
  }

  void includeSelectedRoot() {
    final selected = widget.selectedPath;
    if (selected == null) return;
    final root = p.rootPrefix(selected);
    if (!roots.any((value) => samePath(value, root))) roots = [...roots, root];
  }

  void refresh() {
    setState(() {
      revealPending = false;
      roots = filesystemRoots();
      includeSelectedRoot();
      children.clear();
    });
  }

  void scrollToFile(int generation) {
    final target = selectedKey.currentContext;
    if (mounted &&
        revealPending &&
        generation == revealGeneration &&
        target != null) {
      revealPending = false;
      Scrollable.ensureVisible(target, alignment: .5);
    }
  }

  String keyFor(String path) => Platform.isWindows ? path.toLowerCase() : path;
  bool samePath(String a, String b) => keyFor(a) == keyFor(b);

  Widget row(
    String path,
    int depth, {
    required bool directory,
    bool symbolic = false,
  }) {
    final key = keyFor(path);
    final open = directory && expanded.contains(key);
    final selected =
        widget.selectedPath != null && samePath(path, widget.selectedPath!);
    final markdown = !directory && isMarkdownPath(path);
    final scheme = Theme.of(context).colorScheme;
    final label = depth == 0 && path == '/'
        ? 'Macintosh HD  /'
        : p.basename(path);
    final tile = Tooltip(
      key: ValueKey(key),
      message: path,
      child: Material(
        key: selected ? selectedKey : null,
        color: selected
            ? scheme.primary.withValues(alpha: .15)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(9),
        child: ListTile(
          dense: true,
          visualDensity: VisualDensity.compact,
          minTileHeight: 32,
          minLeadingWidth: 0,
          horizontalTitleGap: 8,
          contentPadding: EdgeInsets.only(
            left: 8.0 + (depth * 13).clamp(0, 115),
            right: 8,
          ),
          leading: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: 14,
                child: directory
                    ? Icon(
                        open ? Icons.keyboard_arrow_down : Icons.chevron_right,
                        size: 14,
                      )
                    : null,
              ),
              Icon(
                directory
                    ? (open ? Icons.folder_open_rounded : Icons.folder_outlined)
                    : (markdown
                          ? Icons.description_outlined
                          : symbolic
                          ? Icons.link
                          : Icons.insert_drive_file_outlined),
                size: 17,
                color: selected || markdown
                    ? scheme.primary
                    : scheme.onSurfaceVariant,
              ),
            ],
          ),
          title: Text(
            label.isEmpty ? path : label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          onTap: directory
              ? () => setState(() {
                  revealPending = false;
                  if (!expanded.remove(key)) expanded.add(key);
                })
              : markdown
              ? () => widget.onOpen(path)
              : null,
        ),
      ),
    );
    if (selected && revealPending) {
      final generation = revealGeneration;
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => scrollToFile(generation),
      );
    }
    if (!open) return tile;
    return Column(
      key: ValueKey(key),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        tile,
        FutureBuilder(
          future: children.putIfAbsent(key, () => list(path)),
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 26,
                  vertical: 6,
                ),
                child: Text(
                  '폴더에 접근할 수 없습니다',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              );
            }
            if (!snapshot.hasData) {
              return const Padding(
                padding: EdgeInsets.symmetric(horizontal: 28, vertical: 8),
                child: LinearProgressIndicator(minHeight: 2),
              );
            }
            final entries = snapshot.data!;
            return Column(
              children: [
                for (final entry in entries)
                  row(
                    entry.path,
                    depth + 1,
                    directory: entry is Directory,
                    symbolic: entry is Link,
                  ),
              ],
            );
          },
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(17, 9, 8, 8),
          child: Row(
            children: [
              const Icon(Icons.account_tree_outlined, size: 18),
              const SizedBox(width: 9),
              Text('파일 탐색기', style: Theme.of(context).textTheme.titleSmall),
              const Spacer(),
              IconButton(
                tooltip: '폴더 새로 고침',
                onPressed: refresh,
                icon: const Icon(Icons.refresh_rounded, size: 18),
              ),
            ],
          ),
        ),
        Expanded(
          child: Scrollbar(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
              child: Column(
                children: [
                  for (final root in roots) row(root, 0, directory: true),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}
