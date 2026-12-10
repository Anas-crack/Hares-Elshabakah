import 'dart:convert';
import 'package:cookie_jar/cookie_jar.dart';
import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import '../../models/router_models.dart';
import '../lan_scanner_service.dart';
import '../router_adapter.dart';
import '../router_http_client.dart';

class HuaweiWeAdapter extends RouterAdapter {
  late final Dio _dio;
  late final CookieJar _cookieJar;
  String _csrfParam = '';
  String _csrfToken = '';

  HuaweiWeAdapter(super.credentials, super.resolvedBaseUrl) {
    _cookieJar = CookieJar();
    _dio = RouterHttpClient.createDio(resolvedBaseUrl, _cookieJar);
  }

  Future<void> _fetchCsrfTokens() async {
    final res = await _dio.get<String>('/');
    final html = res.data ?? '';
    _csrfParam = RegExp(r'name="csrf_param"\s+content="([^"]+)"').firstMatch(html)?.group(1) ?? '';
    _csrfToken = RegExp(r'name="csrf_token"\s+content="([^"]+)"').firstMatch(html)?.group(1) ?? '';
  }

  @override
  Future<RouterLoginResult> login() async {
    try {
      await _fetchCsrfTokens();

      if (_csrfToken.isNotEmpty) {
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

        final bodyStr = res.data.toString();
        if (res.statusCode == 200 && (!bodyStr.contains('errcode') || bodyStr.contains('"errcode":0'))) {
          await _fetchCsrfTokens();
          return const RouterLoginResult(success: true);
        }
      }
    } catch (_) {}

    return const RouterLoginResult(
      success: false,
      allowBridgeFallback: true,
      errorDetails: 'لم يقبل راوتر Huawei/WE تسجيل الدخول التلقائي. تأكد من كلمة المرور أو استخدم "التحكم المباشر بالراوتر".',
    );
  }

  @override
  Future<RouterStatus> fetchStatus() async {
    final devices = <ConnectedDevice>[];

    try {
      final res = await _dio.get('/api/system/HostInfo');
      final raw = res.data;
      if (raw is List) {
        for (final item in raw) {
          if (item is Map) {
            final isActive = item['Active'] == true || item['Active'] == 1;
            final dev = ConnectedDevice(
              name: (item['HostName'] ?? 'جهاز متصل').toString(),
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

    if (devices.isEmpty) {
      devices.addAll(await LanScannerService.scanLocalSubnet(credentials.cleanIp));
    }

    return RouterStatus(
      modelName: 'WE / Huawei Router',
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
            if (config.band24.ssid.isNotEmpty) 'SSID': config.band24.ssid,
            if (config.band24.password.isNotEmpty) 'KeyPassphrase': config.band24.password,
          },
          {
            'ID': 'InternetGatewayDevice.LANDevice.1.WLANConfiguration.5.',
            'Enable': config.band5.enabled,
            if (config.band5.ssid.isNotEmpty) 'SSID': config.band5.ssid,
            if (config.band5.password.isNotEmpty) 'KeyPassphrase': config.band5.password,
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
          'DNSServers': profile.blocksAdultContent ? '${profile.primaryDns},${profile.secondaryDns}' : '',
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
