import 'dart:convert';
import 'package:cookie_jar/cookie_jar.dart';
import 'package:dio/dio.dart';
import '../../models/router_models.dart';
import '../router_adapter.dart';
import '../router_http_client.dart';

class DLinkAdapter extends RouterAdapter {
  late final Dio _dio;
  late final CookieJar _cookieJar;

  DLinkAdapter(super.credentials, super.resolvedBaseUrl) {
    _cookieJar = CookieJar();
    _dio = RouterHttpClient.createDio(resolvedBaseUrl, _cookieJar);
  }

  @override
  Future<RouterLoginResult> login() async {
    try {
      final auth = base64Encode(utf8.encode('${credentials.username}:${credentials.password}'));
      final res = await _dio.get<String>(
        '/wlcfg.wl',
        options: Options(headers: {'Authorization': 'Basic $auth'}),
      );
      if (res.statusCode == 200 && !(res.data ?? '').toLowerCase().contains('unauthorized')) {
        return const RouterLoginResult(success: true);
      }
    } catch (_) {}

    return const RouterLoginResult(
      success: false,
      errorDetails: 'تعذر الدخول التلقائي لراوتر D-Link. تأكد من كلمة المرور أو استخدم "التحكم المباشر بالراوتر".',
    );
  }

  @override
  Future<RouterStatus> fetchStatus() async {
    return RouterStatus(
      modelName: 'D-Link Router',
      routerIp: credentials.cleanIp,
      resolvedBaseUrl: resolvedBaseUrl,
      connectedDevices: const [],
      blockedDevices: const [],
      wifiConfig: const WifiConfig(
        band24: WifiBandConfig(enabled: true, ssid: '', password: '', maxClients: 32),
        band5: WifiBandConfig(enabled: false, ssid: '', password: '', maxClients: 32),
        hasBand5Support: false,
      ),
      activeDnsProfile: DnsFilterProfile.presets.last,
    );
  }

  @override
  Future<bool> blockDeviceByMac(String macAddress, {String? deviceName}) async {
    final res = await _dio.post(
      '/wlmacflt.cmd',
      queryParameters: {'action': 'add', 'wlFltMacAddr': macAddress.toUpperCase()},
    );
    return res.statusCode == 200;
  }

  @override
  Future<bool> unblockDeviceByMac(String macAddress) async {
    final res = await _dio.post(
      '/wlmacflt.cmd',
      queryParameters: {'action': 'remove', 'rmLst': macAddress.toUpperCase()},
    );
    return res.statusCode == 200;
  }

  @override
  Future<bool> updateWifiConfig(WifiConfig config) async {
    final res = await _dio.post(
      '/wlcfg.wl',
      queryParameters: {
        'wlEnbl': config.band24.enabled ? '1' : '0',
        'wlSsid': config.band24.ssid,
        if (config.band24.password.isNotEmpty) 'wlWpaPsk': config.band24.password,
      },
    );
    return res.statusCode == 200;
  }

  @override
  Future<bool> applyDnsFilter(DnsFilterProfile profile) async {
    final res = await _dio.post(
      '/dnscfg.cgi',
      queryParameters: {
        'dnsPrimary': profile.primaryDns,
        'dnsSecondary': profile.secondaryDns,
      },
    );
    return res.statusCode == 200;
  }

  @override
  Future<void> logout() async {}
}
