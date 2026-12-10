import 'dart:convert';
import 'package:cookie_jar/cookie_jar.dart';
import 'package:dio/dio.dart';
import '../../models/router_models.dart';
import '../lan_scanner_service.dart';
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
      final res = await _dio.get(
        '/',
        options: Options(headers: {'Authorization': 'Basic $auth'}),
      );
      if (res.statusCode == 200) {
        return const RouterLoginResult(success: true);
      }
    } catch (_) {}

    return const RouterLoginResult(
      success: false,
      allowBridgeFallback: true,
      errorDetails: 'تعذر الدخول التلقائي لراوتر D-Link. استخدم "التحكم المباشر بالراوتر".',
    );
  }

  @override
  Future<RouterStatus> fetchStatus() async {
    final devices = await LanScannerService.scanLocalSubnet(credentials.cleanIp);
    return RouterStatus(
      modelName: 'D-Link Router',
      routerIp: credentials.cleanIp,
      resolvedBaseUrl: resolvedBaseUrl,
      connectedDevices: devices,
      blockedDevices: const [],
      wifiConfig: const WifiConfig(
        band24: WifiBandConfig(enabled: true, ssid: '', password: '', maxClients: 32),
        band5: WifiBandConfig(enabled: true, ssid: '', password: '', maxClients: 32),
      ),
      activeDnsProfile: DnsFilterProfile.presets.last,
    );
  }

  @override
  Future<void> blockDeviceByMac(String macAddress, {String? deviceName}) async {
    await _dio.post(
      '/wlmacflt.cmd',
      queryParameters: {'action': 'add', 'wlFltMacAddr': macAddress.toUpperCase()},
    );
  }

  @override
  Future<void> unblockDeviceByMac(String macAddress) async {
    await _dio.post(
      '/wlmacflt.cmd',
      queryParameters: {'action': 'remove', 'rmLst': macAddress.toUpperCase()},
    );
  }

  @override
  Future<void> updateWifiConfig(WifiConfig config) async {
    await _dio.post(
      '/wlcfg.wl',
      queryParameters: {
        'wlEnbl': config.band24.enabled ? '1' : '0',
        'wlSsid': config.band24.ssid,
        if (config.band24.password.isNotEmpty) 'wlWpaPsk': config.band24.password,
      },
    );
  }

  @override
  Future<void> applyDnsFilter(DnsFilterProfile profile) async {
    await _dio.post(
      '/dnscfg.cgi',
      queryParameters: {
        'dnsPrimary': profile.primaryDns,
        'dnsSecondary': profile.secondaryDns,
      },
    );
  }

  @override
  Future<void> logout() async {}
}
