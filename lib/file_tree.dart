import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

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
  static const shortcutsPreference = 'fileTreeShortcuts';
  final revealKey = GlobalKey();
  int revealGeneration = 0;
  String? revealPath;
  String? activeFolder;
  SharedPreferences? preferences;
  List<String> shortcuts = [];
  bool updatingShortcuts = false;
  int shortcutNavigation = 0;

  @override
  void initState() {
    super.initState();
    revealSelected();
    loadShortcuts();
  }

  @override
  void didUpdateWidget(FileTree oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selectedPath != widget.selectedPath) {
      shortcutNavigation++;
      revealSelected();
    }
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

  void revealSelected() {
    final selected = widget.selectedPath;
    revealPath = null;
    if (selected != null) {
      final folder = p.dirname(selected);
      activeFolder = folder;
      reveal(selected, folder);
    }
  }

  void reveal(String target, String folder) {
    revealGeneration++;
    revealPath = target;
    includeRoot(target);
    while (true) {
      expanded.add(keyFor(folder));
      final parent = p.dirname(folder);
      if (parent == folder) break;
      folder = parent;
    }
  }

  void includeRoot(String path) {
    final root = p.rootPrefix(path);
    if (!roots.any((value) => samePath(value, root))) roots = [...roots, root];
  }

  void refresh() {
    setState(() {
      shortcutNavigation++;
      revealPath = null;
      roots = filesystemRoots();
      if (widget.selectedPath case final selected?) includeRoot(selected);
      for (final shortcut in shortcuts) {
        includeRoot(shortcut);
      }
      children.clear();
    });
  }

  void scrollToEntry(int generation) {
    final target = revealKey.currentContext;
    if (mounted &&
        revealPath != null &&
        generation == revealGeneration &&
        target != null) {
      revealPath = null;
      Scrollable.ensureVisible(target, alignment: .5);
    }
  }

  Future<void> loadShortcuts() async {
    try {
      final stored = await SharedPreferences.getInstance();
      if (!mounted) return;
      setState(() {
        preferences = stored;
        shortcuts = stored.getStringList(shortcutsPreference) ?? [];
      });
    } catch (_) {
      notify('바로가기를 불러올 수 없습니다.');
    }
  }

  void notify(String message) {
    if (mounted) {
      ScaffoldMessenger.maybeOf(context)
          ?.showSnackBar(SnackBar(content: Text(message)));
    }
  }

  Future<void> updateShortcuts(Future<List<String>?> Function() change) async {
    final stored = preferences;
    if (stored == null || updatingShortcuts) return;
    setState(() => updatingShortcuts = true);
    try {
      final updated = await change();
      if (updated == null || !mounted) return;
      if (!await stored.setStringList(shortcutsPreference, updated)) {
        throw const FileSystemException('Could not persist folder shortcuts');
      }
      if (mounted) setState(() => shortcuts = updated);
    } catch (_) {
      notify('바로가기를 변경할 수 없습니다.');
    } finally {
      if (mounted) setState(() => updatingShortcuts = false);
    }
  }

  Future<void> addShortcut() => updateShortcuts(() async {
    final folder = activeFolder;
    if (folder == null) return null;
    if (shortcuts.any((value) => samePath(value, folder))) {
      notify('이미 등록된 폴더입니다.');
      return null;
    }
    return [...shortcuts, folder];
  });

  Future<void> openShortcut(String path) async {
    final navigation = ++shortcutNavigation;
    try {
      final folder = p.normalize(await Directory(path).resolveSymbolicLinks());
      if (!mounted || navigation != shortcutNavigation) return;
      setState(() {
        activeFolder = folder;
        reveal(folder, folder);
      });
    } on FileSystemException {
      if (navigation == shortcutNavigation) notify('바로가기 폴더를 찾을 수 없습니다.');
    }
  }

  Widget shortcutSection() {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(17, 8, 8, 0),
          child: Row(
            children: [
              Icon(Icons.star_outline_rounded, size: 19, color: scheme.primary),
              const SizedBox(width: 9),
              Text('바로가기', style: Theme.of(context).textTheme.titleSmall),
              const Spacer(),
              IconButton(
                tooltip: '폴더 바로가기 추가',
                icon: const Icon(Icons.add_rounded, size: 20),
                onPressed:
                    preferences == null ||
                        updatingShortcuts ||
                        activeFolder == null
                    ? null
                    : addShortcut,
              ),
            ],
          ),
        ),
        if (shortcuts.isEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(17, 0, 17, 12),
            child: Text(
              '아래에서 폴더를 선택한 뒤 +를 누르세요.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          )
        else
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 140),
            child: ListView(
              primary: false,
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
              children: [
                for (final folder in shortcuts)
                  ListTile(
                    key: ValueKey(('shortcut', folder)),
                    dense: true,
                    visualDensity: VisualDensity.compact,
                    minTileHeight: 32,
                    minLeadingWidth: 0,
                    horizontalTitleGap: 8,
                    contentPadding: const EdgeInsets.only(left: 9, right: 0),
                    leading: Icon(
                      Icons.folder_outlined,
                      size: 17,
                      color: scheme.primary,
                    ),
                    title: Text(
                      p.basename(folder).isEmpty ? folder : p.basename(folder),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    onTap: () => openShortcut(folder),
                    trailing: IconButton(
                      tooltip: '바로가기 삭제',
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.close, size: 15),
                      onPressed: updatingShortcuts
                          ? null
                          : () => updateShortcuts(
                              () async => shortcuts
                                  .where((value) => !samePath(value, folder))
                                  .toList(),
                            ),
                    ),
                  ),
              ],
            ),
          ),
        const Divider(height: 1),
      ],
    );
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
    final active =
        directory && activeFolder != null && samePath(path, activeFolder!);
    final shouldReveal = revealPath != null && samePath(path, revealPath!);
    final markdown = !directory && isMarkdownPath(path);
    final scheme = Theme.of(context).colorScheme;
    final label = depth == 0 && path == '/'
        ? 'Macintosh HD  /'
        : p.basename(path);
    final content = Material(
      key: shouldReveal ? revealKey : null,
      color: selected || active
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
                shortcutNavigation++;
                revealPath = null;
                activeFolder = path;
                if (!expanded.remove(key)) expanded.add(key);
              })
            : markdown
            ? () => widget.onOpen(path)
            : null,
      ),
    );
    final tile = directory
        ? KeyedSubtree(key: ValueKey(key), child: content)
        : Tooltip(key: ValueKey(key), message: path, child: content);
    if (shouldReveal) {
      final generation = revealGeneration;
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => scrollToEntry(generation),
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
        shortcutSection(),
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
