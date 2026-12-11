import 'dart:io';

import 'package:ez_md_viewer/file_tree.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets(
    'refresh preserves browsing and folder shortcuts can be saved and opened',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      await tester.runAsync(() async {
        final temporary = Directory.systemTemp.createTempSync('ezmd-tree-');
        addTearDown(() => temporary.deleteSync(recursive: true));
        final root = temporary.resolveSymbolicLinksSync();
        final openFolder = Directory(p.join(root, 'ezmd-open-folder'))
          ..createSync();
        final browsingFolder = Directory(p.join(root, 'ezmd-browsing-folder'))
          ..createSync();
        final selected = File(p.join(openFolder.path, 'ezmd-open.md'))
          ..writeAsStringSync('# Open');

        Future<void> waitFor(Finder finder) async {
          for (var attempt = 0; attempt < 60; attempt++) {
            await Future<void>.delayed(const Duration(milliseconds: 20));
            await tester.pump();
            if (finder.evaluate().isNotEmpty) return;
          }
          expect(finder, findsOneWidget);
        }

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 300,
                height: 320,
                child: FileTree(selectedPath: selected.path, onOpen: (_) {}),
              ),
            ),
          ),
        );

        final openFolderRow = find.text('ezmd-open-folder');
        final browsingFolderRow = find.text('ezmd-browsing-folder');
        final selectedRow = find.text('ezmd-open.md');
        await waitFor(selectedRow);
        await tester.ensureVisible(openFolderRow);
        await tester.tap(openFolderRow);
        await tester.pump();
        expect(selectedRow, findsNothing);

        final first = File(p.join(browsingFolder.path, 'ezmd-existing.md'))
          ..writeAsStringSync('# Existing');
        await tester.ensureVisible(browsingFolderRow);
        await tester.tap(browsingFolderRow);
        await tester.pump();
        await waitFor(find.text(p.basename(first.path)));

        final offset = tester
            .state<ScrollableState>(find.byType(Scrollable))
            .position;
        final previousOffset = offset.pixels;
        final added = File(p.join(browsingFolder.path, 'ezmd-new.md'))
          ..writeAsStringSync('# New');
        await tester.tap(find.byTooltip('폴더 새로 고침'));
        await waitFor(find.text(p.basename(added.path)));

        expect(selectedRow, findsNothing);
        expect(offset.pixels, previousOffset);

        await tester.ensureVisible(browsingFolderRow);
        await tester.tap(browsingFolderRow);
        await tester.pump();
        expect(find.text(p.basename(first.path)), findsNothing);
        await tester.tap(find.byTooltip('폴더 바로가기 추가'));
        await waitFor(find.byTooltip('바로가기 삭제'));
        final stored = await SharedPreferences.getInstance();
        expect(stored.getStringList('fileTreeShortcuts'), [
          browsingFolder.path,
        ]);

        final favorite = find.byKey(
          ValueKey(('shortcut', browsingFolder.path)),
        );
        await tester.tap(favorite);
        await waitFor(find.text(p.basename(first.path)));
        expect(selectedRow, findsNothing);

        await tester.tap(find.byTooltip('바로가기 삭제'));
        await tester.pump();
        expect(stored.getStringList('fileTreeShortcuts'), isEmpty);
        expect(browsingFolder.existsSync(), isTrue);
      });
    },
  );
}
