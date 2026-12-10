import 'dart:convert';
import 'package:cookie_jar/cookie_jar.dart';
import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:dio_cookie_manager/dio_cookie_manager.dart';
import '../../models/router_models.dart';
import '../router_adapter.dart';

/// محوّل راوترات WE و Huawei المنتشرة في مصر:
/// Huawei HG630 V2, HG633, DG8045, DN8245V, HG8145V5
class HuaweiWeAdapter extends RouterAdapter {
  late final Dio _dio;
  late final CookieJar _cookieJar;
  String _csrfParam = '';
  String _csrfToken = '';

  HuaweiWeAdapter(super.credentials) {
    _cookieJar = CookieJar();
    _dio = Dio(BaseOptions(
      baseUrl: credentials.baseUrl,
      connectTimeout: const Duration(seconds: 8),
      receiveTimeout: const Duration(seconds: 8),
      headers: {
        'User-Agent': 'Mozilla/5.0 (HaresAlShabaka/1.0)',
        'X-Requested-With': 'XMLHttpRequest',
      },
      validateStatus: (status) => status != null && status < 500,
    ));
    _dio.interceptors.add(CookieManager(_cookieJar));
  }

  Future<void> _fetchCsrfTokens() async {
    final res = await _dio.get<String>('/');
    final html = res.data ?? '';
    _csrfParam = RegExp(r'name="csrf_param"\s+content="([^"]+)"').firstMatch(html)?.group(1) ?? '';
    _csrfToken = RegExp(r'name="csrf_token"\s+content="([^"]+)"').firstMatch(html)?.group(1) ?? '';
  }

  @override
  Future<bool> login() async {
    await _fetchCsrfTokens();

    // تشفير Huawei القياسي: SHA256(username + base64(SHA256(password)) + csrf_param + csrf_token)
    final passHash = sha256.convert(utf8.encode(credentials.password)).toString();
    final passB64 = base64Encode(utf8.encode(passHash));
    final finalPassword = sha256
        .convert(utf8.encode('${credentials.username}$passB64$_csrfParam$_csrfToken'))
        .toString();

    final res = await _dio.post(
      '/api/system/user_login',
      data: {
        'csrf': {'csrf_param': _csrfParam, 'csrf_token': _csrfToken},
        'data': {
          'UserName': credentials.username,
          'Password': finalPassword,
        },
      },
      options: Options(contentType: Headers.jsonContentType),
    );

    if (res.statusCode == 200) {
      await _fetchCsrfTokens();
      final bodyStr = res.data.toString();
      return !bodyStr.contains('errcode') || bodyStr.contains('"errcode":0');
    }
    return false;
  }

  @override
  Future<RouterStatus> fetchStatus() async {
    final devices = <ConnectedDevice>[];
    final blocked = <ConnectedDevice>[];

    try {
      final res = await _dio.get('/api/system/HostInfo');
      final raw = res.data;
      if (raw is List) {
        for (final item in raw) {
          if (item is Map) {
            final isActive = item['Active'] == true || item['Active'] == 1;
            final dev = ConnectedDevice(
              name: (item['HostName'] ?? 'جهاز Huawei').toString(),
              ipAddress: (item['IPAddress'] ?? '-').toString(),
              macAddress: (item['MACAddress'] ?? '').toString().toUpperCase(),
              band: (item['Layer2Interface'] ?? '').toString().contains('5') ? '5GHz' : '2.4GHz',
            );
            if (isActive && dev.macAddress.isNotEmpty) {
              devices.add(dev);
            }
          }
        }
      }
    } catch (_) {}

    return RouterStatus(
      modelName: 'WE / Huawei Router',
      routerIp: credentials.ipAddress,
      connectedDevices: devices,
      blockedDevices: blocked,
      wifiConfig: const WifiConfig(
        band24: WifiBandConfig(enabled: true, ssid: 'WE_Huawei_2.4G', password: '', maxClients: 32),
        band5: WifiBandConfig(enabled: true, ssid: 'WE_Huawei_5G', password: '', maxClients: 32),
      ),
      activeDnsProfile: DnsFilterProfile.presets.last,
    );
  }

  @override
  Future<void> blockDeviceByMac(String macAddress, {String? deviceName}) async {
    await _fetchCsrfTokens();
    await _dio.post(
      '/api/ntwk/macfilter',
      data: {
        'csrf': {'csrf_param': _csrfParam, 'csrf_token': _csrfToken},
        'data': {
          'Enable': true,
          'Policy': 'Blacklist',
          'MACAddress': macAddress.toUpperCase(),
          'HostName': deviceName ?? 'BlockedDevice',
        },
      },
      options: Options(contentType: Headers.jsonContentType),
    );
  }

  @override
  Future<void> unblockDeviceByMac(String macAddress) async {
    await _fetchCsrfTokens();
    await _dio.post(
      '/api/ntwk/macfilter',
      data: {
        'csrf': {'csrf_param': _csrfParam, 'csrf_token': _csrfToken},
        'action': 'delete',
        'data': {'MACAddress': macAddress.toUpperCase()},
      },
      options: Options(contentType: Headers.jsonContentType),
    );
  }

  @override
  Future<void> updateWifiConfig(WifiConfig config) async {
    await _fetchCsrfTokens();
    await _dio.post(
      '/api/ntwk/WlanBasic',
      data: {
        'csrf': {'csrf_param': _csrfParam, 'csrf_token': _csrfToken},
        'data': [
          {
            'ID': 'InternetGatewayDevice.LANDevice.1.WLANConfiguration.1.',
            'Enable': config.band24.enabled,
            'SSID': config.band24.ssid,
            if (config.band24.password.isNotEmpty) 'KeyPassphrase': config.band24.password,
            'MaxBitRate': config.band24.maxClients,
          },
          {
            'ID': 'InternetGatewayDevice.LANDevice.1.WLANConfiguration.5.',
            'Enable': config.band5.enabled,
            'SSID': config.band5.ssid,
            if (config.band5.password.isNotEmpty) 'KeyPassphrase': config.band5.password,
            'MaxBitRate': config.band5.maxClients,
          },
        ],
      },
      options: Options(contentType: Headers.jsonContentType),
    );
  }

  @override
  Future<void> applyDnsFilter(DnsFilterProfile profile) async {
    await _fetchCsrfTokens();
    await _dio.post(
      '/api/ntwk/lan_host',
      data: {
        'csrf': {'csrf_param': _csrfParam, 'csrf_token': _csrfToken},
        'data': {
          'DNSServers': profile.blocksAdultContent
              ? '${profile.primaryDns},${profile.secondaryDns}'
              : '',
          'DnsRelayEnable': !profile.blocksAdultContent,
        },
      },
      options: Options(contentType: Headers.jsonContentType),
    );
  }

  @override
  Future<void> logout() async {
    try {
      await _fetchCsrfTokens();
      await _dio.post('/api/system/user_logout', data: {
        'csrf': {'csrf_param': _csrfParam, 'csrf_token': _csrfToken},
      });
    } catch (_) {}
  }
}
