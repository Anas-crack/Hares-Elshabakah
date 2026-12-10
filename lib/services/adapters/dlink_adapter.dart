import 'dart:convert';
import 'package:cookie_jar/cookie_jar.dart';
import 'package:dio/dio.dart';
import 'package:dio_cookie_manager/dio_cookie_manager.dart';
import '../../models/router_models.dart';
import '../router_adapter.dart';

/// محوّل راوترات D-Link (DSL-2750U / DIR Series)
class DLinkAdapter extends RouterAdapter {
  late final Dio _dio;
  late final CookieJar _cookieJar;

  DLinkAdapter(super.credentials) {
    _cookieJar = CookieJar();
    _dio = Dio(BaseOptions(
      baseUrl: credentials.baseUrl,
      connectTimeout: const Duration(seconds: 8),
      receiveTimeout: const Duration(seconds: 8),
      validateStatus: (status) => status != null && status < 500,
    ));
    _dio.interceptors.add(CookieManager(_cookieJar));
  }

  @override
  Future<bool> login() async {
    final auth = base64Encode(utf8.encode('${credentials.username}:${credentials.password}'));
    final res = await _dio.get(
      '/',
      options: Options(headers: {'Authorization': 'Basic $auth'}),
    );
    return res.statusCode == 200;
  }

  @override
  Future<RouterStatus> fetchStatus() async {
    return RouterStatus(
      modelName: 'D-Link Router',
      routerIp: credentials.ipAddress,
      connectedDevices: const [],
      blockedDevices: const [],
      wifiConfig: const WifiConfig(
        band24: WifiBandConfig(enabled: true, ssid: 'D-Link_2.4G', password: '', maxClients: 32),
        band5: WifiBandConfig(enabled: true, ssid: 'D-Link_5G', password: '', maxClients: 32),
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
