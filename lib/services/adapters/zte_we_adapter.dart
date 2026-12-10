import 'dart:convert';
import 'package:cookie_jar/cookie_jar.dart';
import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import '../../models/router_models.dart';
import '../router_adapter.dart';
import '../router_http_client.dart';

class ZteWeAdapter extends RouterAdapter {
  late final Dio _dio;
  late final CookieJar _cookieJar;
  String _sessionToken = '';
  bool _isClassicFirmware = false;

  ZteWeAdapter(super.credentials, super.resolvedBaseUrl) {
    _cookieJar = CookieJar();
    _dio = RouterHttpClient.createDio(resolvedBaseUrl, _cookieJar);
  }

  Future<bool> _verifyAuthenticatedSession() async {
    try {
      final testRes = await _dio.get<String>('/?_type=menuData&_tag=wlan_wlanbasicadconf_lua.lua');
      final body = testRes.data ?? '';
      if (body.contains('<ParaName>ESSID</ParaName>') ||
          body.contains('<ParaName>Enable</ParaName>') ||
          body.contains('ajax_response_xml_root')) {
        if (!body.contains('login_token') && !body.contains('Frm_Username')) {
          return true;
        }
      }
    } catch (_) {}
    return false;
  }

  @override
  Future<RouterLoginResult> login() async {
    // 1. محاولة الدخول لراوترات ZTE / WE الحديثة (H168N V3.1/V3.5, H188A, F670L)
    try {
      final tokenRes = await _dio.get<String>('/?_type=loginData&_tag=login_token');
      final tokenXml = tokenRes.data ?? '';
      final tokenMatch = RegExp(r'<ajax_response_xml_root>(.*?)</ajax_response_xml_root>').firstMatch(tokenXml);
      final loginToken = tokenMatch?.group(1)?.trim() ?? '';

      if (loginToken.isNotEmpty) {
        // بعض الإصدارات تقبل SHA256(password + token) وبعضها SHA256(password) أو النص الصريح
        final candidates = [
          sha256.convert(utf8.encode('${credentials.password}$loginToken')).toString(),
          credentials.password,
        ];

        for (final pwdPayload in candidates) {
          final loginRes = await _dio.post<String>(
            '/?_type=loginData&_tag=login_entry',
            data: {
              'action': 'login',
              'Username': credentials.username,
              'Password': pwdPayload,
              'Frm_Logintoken': loginToken,
            },
            options: Options(contentType: Headers.formUrlEncodedContentType),
          );

          final body = (loginRes.data ?? '').toLowerCase();
          if (body.contains('incorrect') || body.contains('invalid') || body.contains('locked')) {
            return const RouterLoginResult(
              success: false,
              errorDetails: 'اسم المستخدم أو كلمة مرور الراوتر غير صحيحة.',
            );
          }

          // التحقق الفعلي من الجلسة بقراءة صفحة محمية داخل الراوتر
          if (await _verifyAuthenticatedSession()) {
            final mainPage = await _dio.get<String>('/');
            final sessionMatch = RegExp(r'_sessionTmpToken\s*=\s*"([^"]+)"').firstMatch(mainPage.data ?? '');
            _sessionToken = sessionMatch?.group(1) ?? '';
            return const RouterLoginResult(success: true);
          }
        }
      }
    } catch (_) {}

    // 2. محاولة الدخول لراوترات ZTE الكلاسيكية (H108N V2.5 / H168N V2)
    try {
      final homeRes = await _dio.get<String>('/');
      final html = homeRes.data ?? '';
      final randNum = RegExp(r'Frm_Logintoken["\x27]\s*,\s*["\x27](\d+)["\x27]').firstMatch(html)?.group(1) ?? '';

      await _dio.post<String>(
        '/',
        data: {
          'action': 'login',
          'Username': credentials.username,
          'Password': credentials.password,
          if (randNum.isNotEmpty) 'Frm_Logintoken': randNum,
        },
        options: Options(contentType: Headers.formUrlEncodedContentType),
      );

      final checkHome = await _dio.get<String>('/status_dev_info_t.gch');
      final checkBody = checkHome.data ?? '';
      if (checkHome.statusCode == 200 && checkBody.contains('Transfer_meaning') && !checkBody.contains('Frm_Password')) {
        _isClassicFirmware = true;
        return const RouterLoginResult(success: true);
      }
    } catch (_) {}

    return const RouterLoginResult(
      success: false,
      errorDetails: 'لم ينجح تسجيل الدخول للراوتر (ZTE/WE). تأكد من اسم المستخدم وكلمة المرور الموجودة خلف الراوتر، أو افتح "التحكم المباشر بالراوتر".',
    );
  }

  @override
  Future<RouterStatus> fetchStatus() async {
    final devicesMap = <String, ConnectedDevice>{};
    final blocked = <ConnectedDevice>[];

    // 1. قراءة الأجهزة المتصلة من عدة مسارات ZTE لضمان ظهور كل الأجهزة (Wi-Fi + Ethernet)
    for (final tag in ['accessdev_landev_lua.lua', 'home_wlan_assoc_lua.lua', 'wlan_assoc_lua.lua']) {
      try {
        final hostsRes = await _dio.get<String>('/?_type=menuData&_tag=$tag');
        final xml = hostsRes.data ?? '';
        final hostBlocks = RegExp(r'<Instance>(.*?)</Instance>', dotAll: true).allMatches(xml);

        for (final block in hostBlocks) {
          final content = block.group(1) ?? '';
          final mac = (_extractXmlParam(content, 'MACAddress') ?? _extractXmlParam(content, 'MacAddr') ?? '').trim().toUpperCase();
          if (mac.isEmpty || mac == '00:00:00:00:00:00') continue;

          final name = (_extractXmlParam(content, 'HostName') ?? _extractXmlParam(content, 'DeviceName') ?? '').trim();
          final ip = (_extractXmlParam(content, 'IPAddress') ?? _extractXmlParam(content, 'IpAddr') ?? '-').trim();
          final iface = (_extractXmlParam(content, 'InterfaceType') ?? _extractXmlParam(content, 'AliasName') ?? '').trim();
          final active = (_extractXmlParam(content, 'Active') ?? '1').trim();

          if (active == '0') continue;

          String band = '2.4GHz';
          if (iface.contains('5') || iface.toLowerCase().contains('wlan5') || iface.toLowerCase().contains('ac')) {
            band = '5GHz';
          } else if (iface.toLowerCase().contains('lan') || iface.toLowerCase().contains('eth')) {
            band = 'Ethernet (LAN)';
          }

          devicesMap[mac] = ConnectedDevice(
            name: name.isEmpty ? 'جهاز متصل ($mac)' : name,
            ipAddress: ip.isEmpty ? '-' : ip,
            macAddress: mac,
            band: band,
          );
        }
      } catch (_) {}
    }

    // 2. قراءة قائمة الأجهزة المحظورة من MAC Filter
    try {
      final macRes = await _dio.get<String>('/?_type=menuData&_tag=wlan_macfilter_lua.lua');
      final xml = macRes.data ?? '';
      final macBlocks = RegExp(r'<Instance>(.*?)</Instance>', dotAll: true).allMatches(xml);
      for (final block in macBlocks) {
        final content = block.group(1) ?? '';
        final mac = (_extractXmlParam(content, 'MACAddress') ?? '').trim().toUpperCase();
        final name = (_extractXmlParam(content, 'Name') ?? 'جهاز محظور').trim();
        if (mac.isNotEmpty) {
          blocked.add(ConnectedDevice(
            name: name.isEmpty ? 'جهاز محظور' : name,
            ipAddress: 'محظور',
            macAddress: mac,
            band: 'MAC Filter',
            isBlocked: true,
          ));
        }
      }
    } catch (_) {}

    // 3. قراءة إعدادات الواي فاي الحقيقية (2.4GHz و 5GHz: الاسم، الباسورد، التفعيل، الحد الأقصى)
    var band24 = const WifiBandConfig(enabled: true, ssid: '', password: '', maxClients: 32);
    var band5 = const WifiBandConfig(enabled: false, ssid: '', password: '', maxClients: 32);
    var has5G = false;

    try {
      final wifiRes = await _dio.get<String>('/?_type=menuData&_tag=wlan_wlanbasicadconf_lua.lua');
      final secRes = await _dio.get<String>('/?_type=menuData&_tag=wlan_wlansecurity_lua.lua');
      final wifiXml = wifiRes.data ?? '';
      final secXml = secRes.data ?? '';

      final wifiBlocks = RegExp(r'<Instance>(.*?)</Instance>', dotAll: true).allMatches(wifiXml).toList();
      final secBlocks = RegExp(r'<Instance>(.*?)</Instance>', dotAll: true).allMatches(secXml).toList();

      for (var i = 0; i < wifiBlocks.length; i++) {
        final content = wifiBlocks[i].group(1) ?? '';
        final secContent = i < secBlocks.length ? (secBlocks[i].group(1) ?? '') : '';

        final instId = _extractXmlParam(content, '_InstID') ?? _extractXmlParam(content, 'InstId') ?? '';
        final ssid = (_extractXmlParam(content, 'ESSID') ?? _extractXmlParam(content, 'SSID') ?? '').trim();
        final enabledStr = (_extractXmlParam(content, 'Enable') ?? '1').trim();
        final maxStr = (_extractXmlParam(content, 'MaxUserNum') ?? '32').trim();
        final pass = (_extractXmlParam(secContent, 'KeyPassphrase') ??
                _extractXmlParam(content, 'KeyPassphrase') ??
                _extractXmlParam(secContent, 'WPAPassphrase') ??
                '')
            .trim();

        final cfg = WifiBandConfig(
          enabled: enabledStr == '1' || enabledStr.toLowerCase() == 'true',
          ssid: ssid,
          password: pass,
          maxClients: int.tryParse(maxStr) ?? 32,
        );

        if (instId.contains('WLAN5') || instId.contains('WLAN6') || i == 4 || (i > 0 && ssid.contains('5G'))) {
          has5G = true;
          band5 = cfg;
        } else if (i == 0 || instId.contains('WLAN1')) {
          band24 = cfg;
        }
      }
    } catch (_) {}

    // 4. قراءة حالة DNS الحالية
    var activeDns = DnsFilterProfile.presets.last;
    try {
      final dhcpRes = await _dio.get<String>('/?_type=menuData&_tag=localnet_lan_dhcp_lua.lua');
      final xml = dhcpRes.data ?? '';
      final dns1 = (_extractXmlParam(xml, 'DNSServer1') ?? '').trim();
      for (final p in DnsFilterProfile.presets) {
        if (p.primaryDns == dns1 && p.blocksAdultContent) {
          activeDns = p;
          break;
        }
      }
    } catch (_) {}

    return RouterStatus(
      modelName: _isClassicFirmware ? 'WE / ZTE (Classic)' : 'WE / ZTE Router',
      routerIp: credentials.cleanIp,
      resolvedBaseUrl: resolvedBaseUrl,
      connectedDevices: devicesMap.values.toList(),
      blockedDevices: blocked,
      wifiConfig: WifiConfig(band24: band24, band5: band5, hasBand5Support: has5G),
      activeDnsProfile: activeDns,
    );
  }

  @override
  Future<bool> blockDeviceByMac(String macAddress, {String? deviceName}) async {
    final res = await _dio.post<String>(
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
    final body = res.data ?? '';
    return res.statusCode == 200 && !body.contains('IF_ERRORSTR>FAIL');
  }

  @override
  Future<bool> unblockDeviceByMac(String macAddress) async {
    final res = await _dio.post<String>(
      '/?_type=menuData&_tag=wlan_macfilter_lua.lua',
      data: {
        'IF_ACTION': 'Delete',
        'MACAddress': macAddress.toUpperCase(),
        '_sessionTOKEN': _sessionToken,
      },
      options: Options(contentType: Headers.formUrlEncodedContentType),
    );
    return res.statusCode == 200;
  }

  @override
  Future<bool> updateWifiConfig(WifiConfig config) async {
    final res24 = await _dio.post<String>(
      '/?_type=menuData&_tag=wlan_wlanbasicadconf_lua.lua',
      data: {
        'IF_ACTION': 'Apply',
        'InstId': 'IGD.LD1.WLAN1',
        'Enable': config.band24.enabled ? '1' : '0',
        if (config.band24.ssid.isNotEmpty) 'ESSID': config.band24.ssid,
        'MaxUserNum': config.band24.maxClients.toString(),
        '_sessionTOKEN': _sessionToken,
      },
      options: Options(contentType: Headers.formUrlEncodedContentType),
    );

    if (config.band24.password.isNotEmpty) {
      await _dio.post<String>(
        '/?_type=menuData&_tag=wlan_wlansecurity_lua.lua',
        data: {
          'IF_ACTION': 'Apply',
          'InstId': 'IGD.LD1.WLAN1',
          'KeyPassphrase': config.band24.password,
          '_sessionTOKEN': _sessionToken,
        },
        options: Options(contentType: Headers.formUrlEncodedContentType),
      );
    }

    if (config.hasBand5Support) {
      await _dio.post<String>(
        '/?_type=menuData&_tag=wlan_wlanbasicadconf_lua.lua',
        data: {
          'IF_ACTION': 'Apply',
          'InstId': 'IGD.LD1.WLAN5',
          'Enable': config.band5.enabled ? '1' : '0',
          if (config.band5.ssid.isNotEmpty) 'ESSID': config.band5.ssid,
          'MaxUserNum': config.band5.maxClients.toString(),
          '_sessionTOKEN': _sessionToken,
        },
        options: Options(contentType: Headers.formUrlEncodedContentType),
      );

      if (config.band5.password.isNotEmpty) {
        await _dio.post<String>(
          '/?_type=menuData&_tag=wlan_wlansecurity_lua.lua',
          data: {
            'IF_ACTION': 'Apply',
            'InstId': 'IGD.LD1.WLAN5',
            'KeyPassphrase': config.band5.password,
            '_sessionTOKEN': _sessionToken,
          },
          options: Options(contentType: Headers.formUrlEncodedContentType),
        );
      }
    }

    return res24.statusCode == 200;
  }

  @override
  Future<bool> applyDnsFilter(DnsFilterProfile profile) async {
    final res = await _dio.post<String>(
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
    return res.statusCode == 200;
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
