import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';

import 'package:multi_downloader/services/bandwidth_limiter.dart';
import 'package:multi_downloader/services/chunk_downloader_service.dart';
import 'package:multi_downloader/services/storage_service.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  const url = 'https://download.samplelib.com/mp4/sample-5s.mp4';
  const expectedBytes = 2848208;

  testWidgets('multi-connection download, pause, resume and publish',
      (tester) async {
    final temp = await getTemporaryDirectory();
    final dest = '${temp.path}/int_test_resume.mp4';
    final parts = Directory('$dest.parts');
    final destFile = File(dest);
    if (await parts.exists()) await parts.delete(recursive: true);
    if (await destFile.exists()) await destFile.delete();

    final limiter = BandwidthLimiter()..setLimitKBps(1024);

    // ---- first attempt: stop around 15% -------------------------------
    final firstToken = CancelToken();
    var cancelled = false;
    final first = ChunkDownloaderService(limiter: limiter, connections: 4);
    try {
      await first.download(
        url: url,
        destPath: dest,
        cancelToken: firstToken,
        onProgress: (t) {
          if (!cancelled && t.progress >= 0.15 && t.total == expectedBytes) {
            cancelled = true;
            firstToken.cancel('test pause');
          }
        },
      );
    } catch (_) {}

    expect(cancelled, isTrue, reason: 'download should be paused mid-way');
    expect(await parts.exists(), isTrue,
        reason: 'partial chunk files must be kept for resume');
    expect(await destFile.exists(), isFalse,
        reason: 'final file must not exist while paused');

    final partial = (await parts
            .list()
            .where((e) => e.path.endsWith('.part'))
            .toList())
        .length;
    expect(partial, greaterThan(0));

    // ---- resume: must continue from the partial chunks ----------------
    final second = ChunkDownloaderService(limiter: limiter, connections: 4);
    var resumeStart = 0;
    await second.download(
      url: url,
      destPath: dest,
      cancelToken: CancelToken(),
      onProgress: (t) {
        if (resumeStart == 0 && t.downloaded > 0) resumeStart = t.downloaded;
      },
    );

    expect(resumeStart, greaterThan(0),
        reason: 'resume should reuse already downloaded bytes');
    expect(await destFile.exists(), isTrue);
    expect(await destFile.length(), expectedBytes,
        reason: 'final file must have the exact remote size');

    // ---- publish to the public Downloads folder -----------------------
    final saved = await StorageService().publishFile(
      source: destFile,
      fileName: 'MediaSaver_test.mp4',
      preferPublicFolder: true,
    );
    expect(saved.displayPath, isNotEmpty);
    if (Platform.isAndroid) {
      expect(saved.uri, isNotNull,
          reason: 'MediaStore results must expose a content URI');
    }
    // ignore: avoid_print
    print('Published to: ${saved.displayPath} (${saved.uri})');
  });
}
