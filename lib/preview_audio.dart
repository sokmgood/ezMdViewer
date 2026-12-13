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
  late final StreamSubscription<Duration> positionSubscription;
  Duration position = Duration.zero;
  Duration? duration;
  bool working = true;
  bool failed = false;

  @override
  void initState() {
    super.initState();
    stateSubscription = player.onPlayerStateChanged.listen((_) {
      if (mounted) setState(() {});
    });
    positionSubscription = player.onPositionChanged.listen((value) {
      if (mounted && position.inSeconds != value.inSeconds) {
        setState(() => position = value);
      }
    });
    eventSubscription = player.eventStream.listen(
      (event) {
        final value = event.duration;
        if (mounted && value != null && value > Duration.zero) {
          setState(() => duration = value);
        }
      },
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
          setState(() => position = Duration.zero);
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
    unawaited(positionSubscription.cancel());
    unawaited(player.dispose().catchError((Object _) {}));
    super.dispose();
  }

  String formatTime(Duration time) {
    final hours = time.inHours;
    final minutes = hours > 0 ? time.inMinutes.remainder(60) : time.inMinutes;
    final seconds = time.inSeconds.remainder(60).toString().padLeft(2, '0');
    return hours > 0
        ? "$hours:${minutes.toString().padLeft(2, '0')}:$seconds"
        : "$minutes:$seconds";
  }

  @override
  Widget build(BuildContext context) {
    final playing = player.state == PlayerState.playing && !failed;
    final scheme = Theme.of(context).colorScheme;
    final dark = scheme.brightness == Brightness.dark;
    final total = duration;
    final elapsed = player.state == PlayerState.completed && total != null
        ? total
        : position;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: dark
              ? const [Color(0xff3f3659), Color(0xff303e58), Color(0xff2b494e)]
              : const [Color(0xfff3e4ff), Color(0xffe5edff), Color(0xffdff5ee)],
        ),
      ),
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
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: LinearProgressIndicator(
                      value: total == null
                          ? 0
                          : (elapsed.inMilliseconds / total.inMilliseconds)
                                .clamp(0.0, 1.0),
                      minHeight: 4,
                      borderRadius: BorderRadius.circular(4),
                      semanticsLabel: '오디오 재생 진행률',
                    ),
                  ),
                  Text(
                    "${formatTime(elapsed)} / ${total == null ? '--:--' : formatTime(total)}",
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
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
