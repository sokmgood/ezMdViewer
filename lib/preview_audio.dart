import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';

class PreviewAudio extends StatefulWidget {
  const PreviewAudio({
    super.key,
    required this.uri,
    required this.title,
    required this.onClose,
  });

  final Uri uri;
  final String title;
  final VoidCallback onClose;

  @override
  State<PreviewAudio> createState() => _PreviewAudioState();
}

class _PreviewAudioState extends State<PreviewAudio> {
  final player = AudioPlayer();
  late final StreamSubscription<PlayerState> stateSubscription;
  late final StreamSubscription<AudioEvent> eventSubscription;
  bool working = true;
  bool failed = false;

  @override
  void initState() {
    super.initState();
    stateSubscription = player.onPlayerStateChanged.listen((_) {
      if (mounted) setState(() {});
    });
    eventSubscription = player.eventStream.listen(
      (_) {},
      onError: (_) {
        if (mounted) setState(() => failed = true);
      },
    );
    unawaited(control());
  }

  Future<void> control() async {
    setState(() {
      working = true;
      failed = false;
    });
    try {
      switch (player.state) {
        case PlayerState.playing:
          await player.pause();
        case PlayerState.paused:
          await player.resume();
        default:
          final uri = widget.uri;
          await player.play(
            uri.scheme == 'file'
                ? DeviceFileSource(uri.toFilePath())
                : UrlSource(uri.toString()),
          );
      }
    } catch (_) {
      if (mounted) setState(() => failed = true);
    } finally {
      if (mounted) setState(() => working = false);
    }
  }

  @override
  void dispose() {
    unawaited(stateSubscription.cancel());
    unawaited(eventSubscription.cancel());
    unawaited(player.dispose().catchError((Object _) {}));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final playing = player.state == PlayerState.playing && !failed;
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surfaceContainer,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
        child: Row(
          children: [
            IconButton.filledTonal(
              tooltip: playing ? '일시정지' : '재생',
              onPressed: working ? null : control,
              icon: working
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Icon(
                      playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                    ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    widget.title,
                    overflow: TextOverflow.ellipsis,
                    maxLines: 1,
                  ),
                  if (failed)
                    Text(
                      '음원을 재생할 수 없습니다. 파일 형식이나 주소를 확인해 주세요.',
                      style: Theme.of(context).textTheme.bodySmall
                          ?.copyWith(color: scheme.error),
                    ),
                ],
              ),
            ),
            IconButton(
              tooltip: '플레이어 닫기',
              onPressed: widget.onClose,
              icon: const Icon(Icons.close),
            ),
          ],
        ),
      ),
    );
  }
}
