import 'dart:io';
import 'package:dio/dio.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
import '../models/router_models.dart';

class OtaUpdateService {
  // يتم حقن اسم المستودع ورقم الإصدار تلقائياً أثناء البناء على GitHub Actions
  static const String githubRepo = String.fromEnvironment('GITHUB_REPO', defaultValue: '');
  static const String currentVersion = String.fromEnvironment('APP_VERSION', defaultValue: '1.0.2');

  static bool get isConfigured => githubRepo.trim().isNotEmpty && githubRepo.contains('/');

  static Future<OtaReleaseInfo?> checkForUpdate() async {
    if (!isConfigured) return null;

    final dio = Dio(BaseOptions(
      connectTimeout: const Duration(seconds: 10),
      receiveTimeout: const Duration(seconds: 10),
      headers: {'Accept': 'application/vnd.github+json'},
    ));

    final res = await dio.get<Map<String, dynamic>>(
      'https://api.github.com/repos/$githubRepo/releases/latest',
    );

    final data = res.data;
    if (data == null) return null;

    final rawTag = (data['tag_name'] ?? '').toString().trim();
    final latestVer = rawTag.replaceFirst(RegExp(r'^[vV]'), '');
    if (!_isNewerVersion(latestVer, currentVersion)) {
      return null;
    }

    final assets = (data['assets'] as List?) ?? const [];
    String? apkUrl;
    String apkName = 'Hares-AlShabaka-$rawTag.apk';

    for (final item in assets) {
      if (item is Map && (item['name']?.toString().toLowerCase().endsWith('.apk') ?? false)) {
        apkUrl = item['browser_download_url']?.toString();
        apkName = item['name'].toString();
        break;
      }
    }

    if (apkUrl == null || apkUrl.isEmpty) return null;

    return OtaReleaseInfo(
      latestVersion: latestVer,
      releaseNotes: (data['body'] ?? 'تحديث جديد متاح لتطبيق حارس الشبكة.').toString(),
      downloadUrl: apkUrl,
      assetName: apkName,
    );
  }

  static Future<void> downloadAndInstall(
    OtaReleaseInfo release, {
    required void Function(double progress) onProgress,
  }) async {
    final dir = await getTemporaryDirectory();
    final savePath = '${dir.path}/${release.assetName}';
    final file = File(savePath);
    if (await file.exists()) {
      await file.delete();
    }

    final dio = Dio();
    await dio.download(
      release.downloadUrl,
      savePath,
      onReceiveProgress: (received, total) {
        if (total > 0) {
          onProgress(received / total);
        }
      },
    );

    await OpenFilex.open(savePath, type: 'application/vnd.android.package-archive');
  }

  static bool _isNewerVersion(String latest, String current) {
    final lParts = latest.split('.').map((e) => int.tryParse(e) ?? 0).toList();
    final cParts = current.split('.').map((e) => int.tryParse(e) ?? 0).toList();
    final maxLen = lParts.length > cParts.length ? lParts.length : cParts.length;
    for (var i = 0; i < maxLen; i++) {
      final l = i < lParts.length ? lParts[i] : 0;
      final c = i < cParts.length ? cParts[i] : 0;
      if (l > c) return true;
      if (l < c) return false;
    }
    return false;
  }
}
