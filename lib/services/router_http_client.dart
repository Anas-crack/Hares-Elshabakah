import 'dart:io';
import 'package:cookie_jar/cookie_jar.dart';
import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:dio_cookie_manager/dio_cookie_manager.dart';

class RouterHttpClient {
  static Dio createDio(String baseUrl, CookieJar cookieJar) {
    final dio = Dio(BaseOptions(
      baseUrl: baseUrl,
      connectTimeout: const Duration(seconds: 7),
      receiveTimeout: const Duration(seconds: 8),
      followRedirects: true,
      maxRedirects: 5,
      headers: {
        'User-Agent': 'Mozilla/5.0 (Linux; Android 13) AppleWebKit/537.36 Chrome/120.0.0.0 Mobile Safari/537.36',
        'Referer': '$baseUrl/',
        'Origin': baseUrl,
      },
      validateStatus: (status) => status != null && status < 500,
    ));

    // مهم جداً: راوترات WE و ZTE و Huawei الحديثة تستخدم شهادة HTTPS ذاتية التوقيع
    dio.httpClientAdapter = IOHttpClientAdapter(
      createHttpClient: () {
        final client = HttpClient();
        client.badCertificateCallback = (X509Certificate cert, String host, int port) => true;
        client.connectionTimeout = const Duration(seconds: 7);
        return client;
      },
    );

    dio.interceptors.add(CookieManager(cookieJar));
    return dio;
  }

  /// يجرب HTTP ثم HTTPS تلقائياً للوصول الفعلي للراوتر
  static Future<({String baseUrl, String html, String serverHeader})?> probeRouter(String cleanIp) async {
    for (final scheme in ['http', 'https']) {
      final url = '$scheme://$cleanIp';
      final jar = CookieJar();
      final dio = createDio(url, jar);
      try {
        final res = await dio.get<String>('/');
        if (res.statusCode != null && res.statusCode! < 500) {
          final finalUri = res.realUri;
          final resolvedBase = '${finalUri.scheme}://${finalUri.host}${finalUri.hasPort ? ':${finalUri.port}' : ''}';
          return (
            baseUrl: resolvedBase,
            html: res.data ?? '',
            serverHeader: res.headers.value('server') ?? '',
          );
        }
      } catch (_) {
        continue;
      }
    }
    return null;
  }
}
