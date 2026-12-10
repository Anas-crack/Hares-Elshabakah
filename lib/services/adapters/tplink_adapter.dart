import 'dart:convert';
import 'package:cookie_jar/cookie_jar.dart';
import 'package:dio/dio.dart';
import 'package:dio_cookie_manager/dio_cookie_manager.dart';
import '../../models/router_models.dart';
import '../router_adapter.dart';

/// محوّل راوترات TP-Link (Archer VR300 / VR400 / VR600 / TD-W8961N / Archer C)
class TpLinkAdapter extends RouterAdapter {
  late final Dio _dio;
  late final CookieJar _cookieJar;

  TpLinkAdapter(super.credentials) {
    _cookieJar = CookieJar();
    _dio = Dio(BaseOptions(
      baseUrl: credentials.baseUrl,
      connectTimeout: const Duration(seconds: 8),
      receiveTimeout: const Duration(seconds: 8),
      headers: {'Referer': '${credentials.baseUrl}/'},
      validateStatus: (status) => status != null && status < 500,
    ));
    _dio.interceptors.add(CookieManager(_cookieJar));
  }

  @override
  Future<bool> login() async {
    final encodedAuth = base64Encode(utf8.encode('${credentials.username}:${credentials.password}'));
    final res = await _dio.post(
      '/cgi/login',
      queryParameters: {
        'UserName': credentials.username,
        'Passwd': base64Encode(utf8.encode(credentials.password)),
        'Action': '1',
        'LoginStatus': '0',
      },
      options: Options(headers: {'Cookie': 'Authorization=Basic $encodedAuth'}),
    );
    return res.statusCode == 200;
  }

  @override
  Future<RouterStatus> fetchStatus() async {
    final devices = <ConnectedDevice>[];
    try {
      final res = await _dio.post<String>(
        '/cgi?5',
        data: '[LAN_HOST_ENTRY#0,0,0,0,0,0#0,0,0,0,0,0]0,4\r\nIPAddress\r\nMACAddress\r\nhostName\r\nactive\r\n',
        options: Options(contentType: 'text/plain'),
      );
      final text = res.data ?? '';
      final entries = text.split('[');
      for (final entry in entries) {
        final mac = RegExp(r'MACAddress=([0-9A-Fa-f:]+)').firstMatch(entry)?.group(1);
        final ip = RegExp(r'IPAddress=([0-9.]+)').firstMatch(entry)?.group(1);
        final name = RegExp(r'hostName=(.+)').firstMatch(entry)?.group(1)?.trim();
        if (mac != null && ip != null) {
          devices.add(ConnectedDevice(
            name: (name == null || name.isEmpty) ? 'جهاز متصل' : name,
            ipAddress: ip,
            macAddress: mac.toUpperCase(),
            band: '2.4GHz / 5GHz',
          ));
        }
      }
    } catch (_) {}

    return RouterStatus(
      modelName: 'TP-Link Router',
      routerIp: credentials.ipAddress,
      connectedDevices: devices,
      blockedDevices: const [],
      wifiConfig: const WifiConfig(
        band24: WifiBandConfig(enabled: true, ssid: 'TP-Link_2.4G', password: '', maxClients: 32),
        band5: WifiBandConfig(enabled: true, ssid: 'TP-Link_5G', password: '', maxClients: 32),
      ),
      activeDnsProfile: DnsFilterProfile.presets.last,
    );
  }

  @override
  Future<void> blockDeviceByMac(String macAddress, {String? deviceName}) async {
    await _dio.post(
      '/cgi?3',
      data: '[LAN_WLAN_MACTABLEENTRY#0,0,0,0,0,0#1,1,0,0,0,0]0,3\r\nenabled=1\r\nMACAddress=${macAddress.toUpperCase()}\r\ndescription=${deviceName ?? "Blocked"}\r\n',
      options: Options(contentType: 'text/plain'),
    );
  }

  @override
  Future<void> unblockDeviceByMac(String macAddress) async {
    await _dio.post(
      '/cgi?4',
      data: '[LAN_WLAN_MACTABLEENTRY#0,0,0,0,0,0#1,1,0,0,0,0]0,1\r\nMACAddress=${macAddress.toUpperCase()}\r\n',
      options: Options(contentType: 'text/plain'),
    );
  }

  @override
  Future<void> updateWifiConfig(WifiConfig config) async {
    await _dio.post(
      '/cgi?2',
      data: '[LAN_WLAN#1,1,0,0,0,0#0,0,0,0,0,0]0,4\r\nenable=${config.band24.enabled ? 1 : 0}\r\nSSID=${config.band24.ssid}\r\nX_TP_PreSharedKey=${config.band24.password}\r\nmaxBitRate=${config.band24.maxClients}\r\n',
      options: Options(contentType: 'text/plain'),
    );
  }

  @override
  Future<void> applyDnsFilter(DnsFilterProfile profile) async {
    final dnsValue = profile.blocksAdultContent ? '${profile.primaryDns},${profile.secondaryDns}' : '0.0.0.0,0.0.0.0';
    await _dio.post(
      '/cgi?2',
      data: '[LAN_HOST_CFG#1,0,0,0,0,0#0,0,0,0,0,0]0,1\r\nDNSServers=$dnsValue\r\n',
      options: Options(contentType: 'text/plain'),
    );
  }

  @override
  Future<void> logout() async {
    try {
      await _dio.post('/cgi/logout');
    } catch (_) {}
  }
}
