import 'dart:io';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:ez_md_viewer/workspace.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  testWidgets(
    'file drop opens Markdown with inline audio and protects unsaved edits',
    (tester) async {
      final directory = Directory.systemTemp.createTempSync('ezmd-drop-');
      addTearDown(() => directory.deleteSync(recursive: true));
      final recording = File('${directory.path}/회의 녹음.MP3')
        ..writeAsStringSync('test recording');
      final first = File('${directory.path}/first.md')
        ..writeAsStringSync(
          '# First\n\n'
          '[로컬 음원](%ED%9A%8C%EC%9D%98%20%EB%85%B9%EC%9D%8C.MP3)\n\n'
          '[웹 음원](https://example.com/recording.mp3?id=42)\n\n'
          '[일반 웹 링크](https://example.com/listen?id=42)\n\n'
          '[누락 음원](missing.wav)',
        );
      final second = File('${directory.path}/second.MD')
        ..writeAsStringSync('# Second');
      final messages = tester.binding.defaultBinaryMessenger;
      messages.setMockMethodCallHandler(
        const MethodChannel('ezMdViewer/open'),
        (_) async => null,
      );
      final launchedUrls = <String>[];
      messages.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/url_launcher'),
        (call) async {
          launchedUrls.add(call.arguments['url'] as String);
          return true;
        },
      );
      final playback = <MethodCall>[];
      const codec = StandardMethodCodec();
      messages.setMockMethodCallHandler(
        const MethodChannel('xyz.luan/audioplayers.global'),
        (_) async => null,
      );
      messages.setMockMethodCallHandler(
        const MethodChannel('xyz.luan/audioplayers.global/events'),
        (_) async => null,
      );
      messages.setMockMethodCallHandler(
        const MethodChannel('xyz.luan/audioplayers'),
        (call) async {
          playback.add(call);
          final channel =
              'xyz.luan/audioplayers/events/${call.arguments['playerId']}';
          if (call.method == 'create') {
            messages.setMockMethodCallHandler(
              MethodChannel(channel),
              (_) async => null,
            );
          }
          if (call.method == 'getCurrentPosition') return 12000;
          if (call.method == 'setSourceUrl') {
            await messages.handlePlatformMessage(
              channel,
              codec.encodeSuccessEnvelope({
                'event': 'audio.onPrepared',
                'value': true,
              }),
              null,
            );
            await messages.handlePlatformMessage(
              channel,
              codec.encodeSuccessEnvelope({
                'event': 'audio.onDuration',
                'value': 132000,
              }),
              null,
            );
          }
          return null;
        },
      );
      tester.view.physicalSize = const Size(1220, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: Workspace.localizationsDelegates,
          home: Workspace(version: 'test', dark: true, onThemeChanged: (_) {}),
        ),
      );

      final target = tester.widget<DropTarget>(find.byType(DropTarget));
      target.onDragEntered!(
        DropEventDetails(
          localPosition: Offset.zero,
          globalPosition: Offset.zero,
        ),
      );
      await tester.pump();
      expect(find.text('Markdown 파일을 놓아 열기'), findsOneWidget);

      Future<void> drop(String path) async {
        await tester.runAsync(() async {
          // The handler completes after the filesystem operations and any prompt.
          await (target.onDragDone! as Future<void> Function(DropDoneDetails))(
            DropDoneDetails(
              files: [
                DropItemFile('${directory.path}/ignored.txt'),
                DropItemFile(path),
              ],
              localPosition: Offset.zero,
              globalPosition: Offset.zero,
            ),
          );
        });
        await tester.pump();
      }

      await drop(first.path);
      expect(find.text('first.md'), findsWidgets);
      expect(find.text('Markdown 파일을 놓아 열기'), findsNothing);
      await tester.runAsync(() async {
        await tester.tap(find.text('로컬 음원', findRichText: true));
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pump();
      await tester.pump();
      expect(
        playback
            .where((call) => call.method == 'setSourceUrl')
            .single
            .arguments['url'],
        recording.absolute.path,
      );
      expect(find.byTooltip('일시정지'), findsOneWidget);
      await tester.tap(find.byTooltip('일시정지'));
      await tester.pump();
      expect(playback.any((call) => call.method == 'pause'), isTrue);
      expect(find.byTooltip('재생'), findsOneWidget);
      expect(find.text('0:12 / 2:12'), findsOneWidget);
      await tester.tap(find.byTooltip('재생'));
      await tester.pump();
      expect(playback.where((call) => call.method == 'resume'), hasLength(2));

      await tester.tap(find.text('웹 음원', findRichText: true));
      await tester.pump();
      await tester.pump();
      expect(
        playback
            .where((call) => call.method == 'setSourceUrl')
            .last
            .arguments['url'],
        'https://example.com/recording.mp3?id=42',
      );
      expect(launchedUrls, isEmpty);
      await tester.tap(find.text('일반 웹 링크', findRichText: true));
      await tester.runAsync(() async {
        await tester.tap(find.text('누락 음원', findRichText: true));
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pump();
      expect(launchedUrls, ['https://example.com/listen?id=42']);
      expect(find.textContaining('음원 파일을 찾을 수 없습니다'), findsOneWidget);

      await tester.tap(find.text('코드 수정'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byTooltip('플레이어 닫기'), findsNothing);
      expect(playback.where((call) => call.method == 'release'), hasLength(2));
      await tester.enterText(find.byType(TextField), '# Pending edit');
      await tester.pump();

      target.onDragDone!(
        DropDoneDetails(
          files: [DropItemFile(second.path)],
          localPosition: Offset.zero,
          globalPosition: Offset.zero,
        ),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('변경 사항을 저장할까요?'), findsOneWidget);
      await tester.tap(find.text('취소'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('# Pending edit'), findsOneWidget);
    },
  );
}
