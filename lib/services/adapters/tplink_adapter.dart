import 'dart:convert';
import 'package:cookie_jar/cookie_jar.dart';
import 'package:dio/dio.dart';
import '../../models/router_models.dart';
import '../lan_scanner_service.dart';
import '../router_adapter.dart';
import '../router_http_client.dart';

class TpLinkAdapter extends RouterAdapter {
  late final Dio _dio;
  late final CookieJar _cookieJar;

  TpLinkAdapter(super.credentials, super.resolvedBaseUrl) {
    _cookieJar = CookieJar();
    _dio = RouterHttpClient.createDio(resolvedBaseUrl, _cookieJar);
  }

  String _lines(List<String> items) => '${items.join('\r\n')}\r\n';

  @override
  Future<RouterLoginResult> login() async {
    try {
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
      if (res.statusCode == 200) {
        return const RouterLoginResult(success: true);
      }
    } catch (_) {}

    return const RouterLoginResult(
      success: false,
      allowBridgeFallback: true,
      errorDetails: 'تعذر تسجيل الدخول التلقائي لراوتر TP-Link. يمكنك الدخول مباشرة عبر "التحكم المباشر بالراوتر".',
    );
  }

  @override
  Future<RouterStatus> fetchStatus() async {
    final devices = <ConnectedDevice>[];
    try {
      final res = await _dio.post<String>(
        '/cgi?5',
        data: _lines([
          '[LAN_HOST_ENTRY#0,0,0,0,0,0#0,0,0,0,0,0]0,4',
          'IPAddress',
          'MACAddress',
          'hostName',
          'active',
        ]),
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

    if (devices.isEmpty) {
      devices.addAll(await LanScannerService.scanLocalSubnet(credentials.cleanIp));
    }

    return RouterStatus(
      modelName: 'TP-Link Router',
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
      '/cgi?3',
      data: _lines([
        '[LAN_WLAN_MACTABLEENTRY#0,0,0,0,0,0#1,1,0,0,0,0]0,3',
        'enabled=1',
        'MACAddress=${macAddress.toUpperCase()}',
        'description=${deviceName ?? "Blocked"}',
      ]),
      options: Options(contentType: 'text/plain'),
    );
  }

  @override
  Future<void> unblockDeviceByMac(String macAddress) async {
    await _dio.post(
      '/cgi?4',
      data: _lines([
        '[LAN_WLAN_MACTABLEENTRY#0,0,0,0,0,0#1,1,0,0,0,0]0,1',
        'MACAddress=${macAddress.toUpperCase()}',
      ]),
      options: Options(contentType: 'text/plain'),
    );
  }

  @override
  Future<void> updateWifiConfig(WifiConfig config) async {
    await _dio.post(
      '/cgi?2',
      data: _lines([
        '[LAN_WLAN#1,1,0,0,0,0#0,0,0,0,0,0]0,4',
        'enable=${config.band24.enabled ? 1 : 0}',
        'SSID=${config.band24.ssid}',
        'X_TP_PreSharedKey=${config.band24.password}',
        'maxBitRate=${config.band24.maxClients}',
      ]),
      options: Options(contentType: 'text/plain'),
    );
  }

  @override
  Future<void> applyDnsFilter(DnsFilterProfile profile) async {
    final dnsValue = profile.blocksAdultContent ? '${profile.primaryDns},${profile.secondaryDns}' : '0.0.0.0,0.0.0.0';
    await _dio.post(
      '/cgi?2',
      data: _lines([
        '[LAN_HOST_CFG#1,0,0,0,0,0#0,0,0,0,0,0]0,1',
        'DNSServers=$dnsValue',
      ]),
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
