import 'dart:convert';
import 'package:cookie_jar/cookie_jar.dart';
import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import '../../models/router_models.dart';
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
        if (res.statusCode == 200 && (!bodyStr.contains('errcode') || bodyStr.contains('"errcode":0') || bodyStr.contains('errorCategory":"ok'))) {
          await _fetchCsrfTokens();
          // تحقق فعلي من إمكانية قراءة بيانات الراوتر
          final testHost = await _dio.get('/api/system/HostInfo');
          final testWifi = await _dio.get('/api/ntwk/WlanBasic');
          final okHost = testHost.statusCode == 200 && testHost.data is List;
          final okWifi = testWifi.statusCode == 200 && testWifi.data != null && !testWifi.data.toString().contains('user_login');
          if (okHost || okWifi) {
            return const RouterLoginResult(success: true);
          }
        }
      }
    } catch (_) {}

    return const RouterLoginResult(
      success: false,
      errorDetails: 'فشل تسجيل الدخول إلى راوتر Huawei/WE. تأكد من كلمة المرور الموجودة خلف الراوتر، أو استخدم "التحكم المباشر بالراوتر".',
    );
  }

  @override
  Future<RouterStatus> fetchStatus() async {
    final devices = <ConnectedDevice>[];
    final blocked = <ConnectedDevice>[];

    // 1. قراءة الأجهزة المتصلة الحقيقية (Wi-Fi + LAN/Ethernet)
    try {
      final res = await _dio.get('/api/system/HostInfo');
      final raw = res.data;
      if (raw is List) {
        for (final item in raw) {
          if (item is Map) {
            final isActive = item['Active'] == true || item['Active'] == 1;
            final mac = (item['MACAddress'] ?? '').toString().toUpperCase();
            final iface = (item['Layer2Interface'] ?? '').toString();
            if (isActive && mac.isNotEmpty) {
              String band = '2.4GHz';
              if (iface.contains('5') || iface.toLowerCase().contains('wlan5')) {
                band = '5GHz';
              } else if (iface.toLowerCase().contains('eth') || iface.toLowerCase().contains('lan')) {
                band = 'Ethernet (LAN)';
              }
              devices.add(ConnectedDevice(
                name: (item['HostName'] ?? 'جهاز متصل').toString(),
                ipAddress: (item['IPAddress'] ?? '-').toString(),
                macAddress: mac,
                band: band,
              ));
            }
          }
        }
      }
    } catch (_) {}

    // 2. قراءة قائمة المحظورين
    try {
      final macRes = await _dio.get('/api/ntwk/macfilter');
      if (macRes.data is List) {
        for (final item in macRes.data as List) {
          if (item is Map) {
            final mac = (item['MACAddress'] ?? '').toString().toUpperCase();
            if (mac.isNotEmpty) {
              blocked.add(ConnectedDevice(
                name: (item['HostName'] ?? 'جهاز محظور').toString(),
                ipAddress: 'محظور',
                macAddress: mac,
                band: 'MAC Filter',
                isBlocked: true,
              ));
            }
          }
        }
      }
    } catch (_) {}

    // 3. قراءة إعدادات الواي فاي الحقيقية (SSID + Password + Enable + MaxClients)
    var band24 = const WifiBandConfig(enabled: true, ssid: '', password: '', maxClients: 32);
    var band5 = const WifiBandConfig(enabled: false, ssid: '', password: '', maxClients: 32);
    var has5G = false;

    try {
      final wifiRes = await _dio.get('/api/ntwk/WlanBasic');
      final rawWifi = wifiRes.data;
      final list = rawWifi is List ? rawWifi : (rawWifi is Map && rawWifi['WlanList'] is List ? rawWifi['WlanList'] as List : []);

      for (var i = 0; i < list.length; i++) {
        final item = list[i];
        if (item is! Map) continue;
        final id = (item['ID'] ?? '').toString();
        final ssid = (item['SSID'] ?? '').toString();
        final enabled = item['Enable'] == true || item['Enable'] == 1 || item['Enable'] == '1';
        final pass = (item['KeyPassphrase'] ?? item['PreSharedKey'] ?? '').toString();
        final maxClients = int.tryParse((item['MaxAssociateNum'] ?? item['X_AssociateDeviceNum'] ?? '32').toString()) ?? 32;

        final cfg = WifiBandConfig(
          enabled: enabled,
          ssid: ssid,
          password: pass,
          maxClients: maxClients,
        );

        if (id.contains('.5.') || (item['Frequency']?.toString().contains('5') ?? false)) {
          has5G = true;
          band5 = cfg;
        } else if (i == 0 || id.contains('.1.')) {
          band24 = cfg;
        }
      }
    } catch (_) {}

    // 4. قراءة DNS الحالي
    var activeDns = DnsFilterProfile.presets.last;
    try {
      final lanRes = await _dio.get('/api/ntwk/lan_host');
      final dnsStr = (lanRes.data is Map ? (lanRes.data['DNSServers'] ?? '') : '').toString();
      for (final p in DnsFilterProfile.presets) {
        if (p.blocksAdultContent && dnsStr.contains(p.primaryDns)) {
          activeDns = p;
          break;
        }
      }
    } catch (_) {}

    return RouterStatus(
      modelName: 'WE / Huawei Router',
      routerIp: credentials.cleanIp,
      resolvedBaseUrl: resolvedBaseUrl,
      connectedDevices: devices,
      blockedDevices: blocked,
      wifiConfig: WifiConfig(band24: band24, band5: band5, hasBand5Support: has5G),
      activeDnsProfile: activeDns,
    );
  }

  @override
  Future<bool> blockDeviceByMac(String macAddress, {String? deviceName}) async {
    await _fetchCsrfTokens();
    final res = await _dio.post(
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
    return res.statusCode == 200;
  }

  @override
  Future<bool> unblockDeviceByMac(String macAddress) async {
    await _fetchCsrfTokens();
    final res = await _dio.post(
      '/api/ntwk/macfilter',
      data: {
        'csrf': {'csrf_param': _csrfParam, 'csrf_token': _csrfToken},
        'action': 'delete',
        'data': {'MACAddress': macAddress.toUpperCase()},
      },
      options: Options(contentType: Headers.jsonContentType),
    );
    return res.statusCode == 200;
  }

  @override
  Future<bool> updateWifiConfig(WifiConfig config) async {
    await _fetchCsrfTokens();
    final payload = <Map<String, dynamic>>[
      {
        'ID': 'InternetGatewayDevice.LANDevice.1.WLANConfiguration.1.',
        'Enable': config.band24.enabled,
        if (config.band24.ssid.isNotEmpty) 'SSID': config.band24.ssid,
        if (config.band24.password.isNotEmpty) 'KeyPassphrase': config.band24.password,
      },
      if (config.hasBand5Support)
        {
          'ID': 'InternetGatewayDevice.LANDevice.1.WLANConfiguration.5.',
          'Enable': config.band5.enabled,
          if (config.band5.ssid.isNotEmpty) 'SSID': config.band5.ssid,
          if (config.band5.password.isNotEmpty) 'KeyPassphrase': config.band5.password,
        },
    ];

    final res = await _dio.post(
      '/api/ntwk/WlanBasic',
      data: {
        'csrf': {'csrf_param': _csrfParam, 'csrf_token': _csrfToken},
        'data': payload,
      },
      options: Options(contentType: Headers.jsonContentType),
    );
    return res.statusCode == 200;
  }

  @override
  Future<bool> applyDnsFilter(DnsFilterProfile profile) async {
    await _fetchCsrfTokens();
    final res = await _dio.post(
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
    return res.statusCode == 200;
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
