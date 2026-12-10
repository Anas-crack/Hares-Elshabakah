import 'dart:convert';
import 'package:cookie_jar/cookie_jar.dart';
import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import '../../models/router_models.dart';
import '../lan_scanner_service.dart';
import '../router_adapter.dart';
import '../router_http_client.dart';

class ZteWeAdapter extends RouterAdapter {
  late final Dio _dio;
  late final CookieJar _cookieJar;
  String _sessionToken = '';

  ZteWeAdapter(super.credentials, super.resolvedBaseUrl) {
    _cookieJar = CookieJar();
    _dio = RouterHttpClient.createDio(resolvedBaseUrl, _cookieJar);
  }

  @override
  Future<RouterLoginResult> login() async {
    // المحاولة 1: نظام ZTE الحديث (WE H168N V3.1/V3.5, H188A, F670L)
    try {
      final tokenRes = await _dio.get<String>('/?_type=loginData&_tag=login_token');
      final tokenXml = tokenRes.data ?? '';
      final tokenMatch = RegExp(r'<ajax_response_xml_root>(.*?)</ajax_response_xml_root>').firstMatch(tokenXml);
      final loginToken = tokenMatch?.group(1)?.trim() ?? '';

      if (loginToken.isNotEmpty) {
        final hashedPassword = sha256.convert(utf8.encode('${credentials.password}$loginToken')).toString();
        final loginRes = await _dio.post<String>(
          '/?_type=loginData&_tag=login_entry',
          data: {
            'action': 'login',
            'Username': credentials.username,
            'Password': hashedPassword,
            'Frm_Logintoken': loginToken,
          },
          options: Options(contentType: Headers.formUrlEncodedContentType),
        );

        final body = (loginRes.data ?? '').toLowerCase();
        final hasErr = body.contains('incorrect') || body.contains('invalid') || body.contains('loginerrmsg":"1') || body.contains('error');
        if (!hasErr && (body.contains('login_need_refresh') || body.contains('""') || loginRes.statusCode == 200)) {
          final mainPage = await _dio.get<String>('/');
          final sessionMatch = RegExp(r'_sessionTmpToken\s*=\s*"([^"]+)"').firstMatch(mainPage.data ?? '');
          _sessionToken = sessionMatch?.group(1) ?? '';
          return const RouterLoginResult(success: true);
        }
      }
    } catch (_) {}

    // المحاولة 2: نظام ZTE الكلاسيكي (H108N / H168N V2)
    try {
      final homeRes = await _dio.get<String>('/');
      final html = homeRes.data ?? '';
      final randNum = RegExp(r'Frm_Logintoken["\x27]\s*,\s*["\x27](\d+)["\x27]').firstMatch(html)?.group(1) ?? '';

      final loginRes = await _dio.post<String>(
        '/',
        data: {
          'action': 'login',
          'Username': credentials.username,
          'Password': credentials.password,
          if (randNum.isNotEmpty) 'Frm_Logintoken': randNum,
        },
        options: Options(contentType: Headers.formUrlEncodedContentType),
      );
      final body = (loginRes.data ?? '').toLowerCase();
      if (loginRes.statusCode == 200 && !body.contains('frm_password') && !body.contains('incorrect')) {
        return const RouterLoginResult(success: true);
      }
    } catch (_) {}

    return const RouterLoginResult(
      success: false,
      allowBridgeFallback: true,
      errorDetails: 'إصدار السوفتوير لهذا الراوتر (ZTE/WE) يستخدم تشفير دخول مخصص. تأكد من صحة البيانات أو افتح "التحكم المباشر بالراوتر" للتحكم الفوري.',
    );
  }

  @override
  Future<RouterStatus> fetchStatus() async {
    final devices = <ConnectedDevice>[];
    final blocked = <ConnectedDevice>[];

    try {
      final hostsRes = await _dio.get<String>('/?_type=menuData&_tag=accessdev_landev_lua.lua');
      final xml = hostsRes.data ?? '';
      final hostBlocks = RegExp(r'<Instance>(.*?)</Instance>', dotAll: true).allMatches(xml);

      for (final block in hostBlocks) {
        final content = block.group(1) ?? '';
        final name = _extractXmlParam(content, 'HostName') ?? 'جهاز متصل';
        final ip = _extractXmlParam(content, 'IPAddress') ?? '-';
        final mac = _extractXmlParam(content, 'MACAddress') ?? '';
        final interfaceType = _extractXmlParam(content, 'InterfaceType') ?? '2.4GHz';
        if (mac.isNotEmpty) {
          devices.add(ConnectedDevice(
            name: name.isEmpty ? 'جهاز متصل' : name,
            ipAddress: ip,
            macAddress: mac.toUpperCase(),
            band: interfaceType.contains('5') ? '5GHz' : (interfaceType.contains('Ethernet') ? 'Ethernet (LAN)' : '2.4GHz'),
          ));
        }
      }
    } catch (_) {}

    if (devices.isEmpty) {
      devices.addAll(await LanScannerService.scanLocalSubnet(credentials.cleanIp));
    }

    try {
      final macRes = await _dio.get<String>('/?_type=menuData&_tag=wlan_macfilter_lua.lua');
      final xml = macRes.data ?? '';
      final macBlocks = RegExp(r'<Instance>(.*?)</Instance>', dotAll: true).allMatches(xml);
      for (final block in macBlocks) {
        final content = block.group(1) ?? '';
        final mac = _extractXmlParam(content, 'MACAddress') ?? '';
        final name = _extractXmlParam(content, 'Name') ?? 'جهاز محظور';
        if (mac.isNotEmpty) {
          blocked.add(ConnectedDevice(
            name: name,
            ipAddress: 'محظور',
            macAddress: mac.toUpperCase(),
            band: 'MAC Filter',
            isBlocked: true,
          ));
        }
      }
    } catch (_) {}

    return RouterStatus(
      modelName: 'WE / ZTE Router',
      routerIp: credentials.cleanIp,
      resolvedBaseUrl: resolvedBaseUrl,
      connectedDevices: devices,
      blockedDevices: blocked,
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
      '/?_type=menuData&_tag=wlan_macfilter_lua.lua',
      data: {
        'IF_ACTION': 'Apply',
        'Enable': '1',
        'Policy': 'Discard',
        'MACAddress': macAddress.toUpperCase(),
        'Name': deviceName ?? 'BlockedDevice',
        '_sessionTOKEN': _sessionToken,
      },
      options: Options(contentType: Headers.formUrlEncodedContentType),
    );
  }

  @override
  Future<void> unblockDeviceByMac(String macAddress) async {
    await _dio.post(
      '/?_type=menuData&_tag=wlan_macfilter_lua.lua',
      data: {
        'IF_ACTION': 'Delete',
        'MACAddress': macAddress.toUpperCase(),
        '_sessionTOKEN': _sessionToken,
      },
      options: Options(contentType: Headers.formUrlEncodedContentType),
    );
  }

  @override
  Future<void> updateWifiConfig(WifiConfig config) async {
    await _dio.post(
      '/?_type=menuData&_tag=wlan_wlanbasicadconf_lua.lua',
      data: {
        'IF_ACTION': 'Apply',
        'InstId': 'IGD.LD1.WLAN1',
        'Enable': config.band24.enabled ? '1' : '0',
        if (config.band24.ssid.isNotEmpty) 'ESSID': config.band24.ssid,
        if (config.band24.password.isNotEmpty) 'KeyPassphrase': config.band24.password,
        'MaxUserNum': config.band24.maxClients.toString(),
        '_sessionTOKEN': _sessionToken,
      },
      options: Options(contentType: Headers.formUrlEncodedContentType),
    );

    await _dio.post(
      '/?_type=menuData&_tag=wlan_wlanbasicadconf_lua.lua',
      data: {
        'IF_ACTION': 'Apply',
        'InstId': 'IGD.LD1.WLAN5',
        'Enable': config.band5.enabled ? '1' : '0',
        if (config.band5.ssid.isNotEmpty) 'ESSID': config.band5.ssid,
        if (config.band5.password.isNotEmpty) 'KeyPassphrase': config.band5.password,
        'MaxUserNum': config.band5.maxClients.toString(),
        '_sessionTOKEN': _sessionToken,
      },
      options: Options(contentType: Headers.formUrlEncodedContentType),
    );
  }

  @override
  Future<void> applyDnsFilter(DnsFilterProfile profile) async {
    await _dio.post(
      '/?_type=menuData&_tag=localnet_lan_dhcp_lua.lua',
      data: {
        'IF_ACTION': 'Apply',
        'DnsServerSource': profile.blocksAdultContent ? '1' : '0',
        'DNSServer1': profile.primaryDns,
        'DNSServer2': profile.secondaryDns,
        '_sessionTOKEN': _sessionToken,
      },
      options: Options(contentType: Headers.formUrlEncodedContentType),
    );
  }

  @override
  Future<void> logout() async {
    try {
      await _dio.post('/?_type=loginData&_tag=logout_entry', data: {'IF_LogOff': '1'});
    } catch (_) {}
  }

  String? _extractXmlParam(String xml, String paramName) {
    final regex = RegExp('<ParaName>$paramName</ParaName>\\s*<ParaValue>(.*?)</ParaValue>');
    return regex.firstMatch(xml)?.group(1);
  }
}
