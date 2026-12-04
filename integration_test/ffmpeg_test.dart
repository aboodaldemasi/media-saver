import 'dart:io';

import 'package:ffmpeg_kit_flutter_new/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new/return_code.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';

import 'package:multi_downloader/services/muxer_service.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('ffmpeg merge and HLS download work on device', (tester) async {
    final dir = await getTemporaryDirectory();
    final work = Directory('${dir.path}/ffmpeg_it');
    if (await work.exists()) await work.delete(recursive: true);
    await work.create(recursive: true);

    final version = await FFmpegKit.execute('-version');
    expect(
      ReturnCode.isSuccess(await version.getReturnCode()),
      isTrue,
      reason: 'FFmpeg binary must load on this device',
    );

    final video = '${work.path}/video.mp4';
    final audio = '${work.path}/audio.m4a';
    final merged = '${work.path}/merged.mp4';

    var rc = await (await FFmpegKit.execute(
      '-y -f lavfi -i testsrc=duration=2:size=320x240:rate=15 '
      '-c:v mpeg4 $video',
    ))
        .getReturnCode();
    expect(ReturnCode.isSuccess(rc), isTrue, reason: 'video generation failed');

    rc = await (await FFmpegKit.execute(
      '-y -f lavfi -i sine=frequency=440:duration=2 -c:a aac $audio',
    ))
        .getReturnCode();
    expect(ReturnCode.isSuccess(rc), isTrue, reason: 'audio generation failed');

    final muxer = MuxerService();
    final ok = await muxer.mergeVideoAndAudio(

      taskId: 'it-merge',
      videoPath: video,
      audioPath: audio,
      outputPath: merged,
      totalDuration: const Duration(seconds: 2),
    );
    expect(ok, isTrue, reason: muxer.lastError ?? 'merge failed');
    final mergedFile = File(merged);
    expect(await mergedFile.exists(), isTrue);
    expect(await mergedFile.length(), greaterThan(1000));

    final hls = '${work.path}/hls.mp4';
    final hlsOk = await muxer.downloadHls(
      taskId: 'it-hls',
      url: 'https://test-streams.mux.dev/test_001/'
          'stream_110k_48k_416x234.m3u8',
      outputPath: hls,
    );
    expect(hlsOk, isTrue, reason: muxer.lastError ?? 'hls download failed');
    expect(await File(hls).length(), greaterThan(1000));

    await work.delete(recursive: true);
  }, timeout: const Timeout(Duration(minutes: 5)));
}
