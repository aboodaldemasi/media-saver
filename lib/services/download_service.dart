import 'dart:io';
import 'package:dio/dio.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';

class DownloadService {
  final Dio _dio = Dio();

  Future<bool> requestPermissions() async {
    if (Platform.isAndroid) {
      // للأندرويد الحديث والقديم
      if (await Permission.storage.isDenied) {
        await Permission.storage.request();
      }
      if (await Permission.videos.isDenied) {
        await Permission.videos.request();
      }
      return true;
    }
    // iOS يحفظ داخل Sandbox التطبيق ولا يحتاج صلاحية تخزين خارجي
    return true;
  }

  Future<String> getSaveFilePath(String fileName) async {
    Directory? directory;
    if (Platform.isAndroid) {
      directory = Directory('/storage/emulated/0/Download');
      if (!await directory.exists()) {
        directory = await getExternalStorageDirectory();
      }
    } else {
      directory = await getApplicationDocumentsDirectory();
    }

    final cleanName = fileName.replaceAll(RegExp(r'[^\w\s\.-]'), '_');
    return '${directory!.path}/$cleanName';
  }

  Future<void> startDownload({
    required String url,
    required String savePath,
    required CancelToken cancelToken,
    required Function(double progress) onProgress,
    required Function() onCompleted,
    required Function(String error) onError,
  }) async {
    try {
      await _dio.download(
        url,
        savePath,
        cancelToken: cancelToken,
        onReceiveProgress: (received, total) {
          if (total != -1) {
            onProgress(received / total);
          }
        },
      );
      onCompleted();
    } catch (e) {
      if (CancelToken.isCancel(e as DioException)) {
        onError('تم إيقاف التحميل');
      } else {
        onError(e.toString());
      }
    }
  }
}