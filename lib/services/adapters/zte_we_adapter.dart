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
  bool _isClassicGch = false;

  ZteWeAdapter(super.credentials, super.resolvedBaseUrl) {
    _cookieJar = CookieJar();
    _dio = RouterHttpClient.createDio(resolvedBaseUrl, _cookieJar);
  }

  Future<void> _seedZteCookies() async {
    try {
      final uri = Uri.parse(resolvedBaseUrl);
      await _cookieJar.saveFromResponse(uri, [
        Cookie('_TESTCOOKIESUPPORT', '1'),
      ]);
      await _dio.get<String>('/');
    } catch (_) {}
  }

  Future<bool> _verifyLuaSession() async {
    for (final tag in ['wlan_wlanbasicadconf_lua.lua', 'accessdev_landev_lua.lua', 'home_wlan_assoc_lua.lua']) {
      try {
        final res = await _dio.get<String>(
          '/?_type=menuData&_tag=$tag',
          options: Options(headers: {'X-Requested-With': 'XMLHttpRequest'}),
        );
        final body = res.data ?? '';
        if (body.contains('<ParaName>') && !body.contains('Frm_Username') && !body.contains('login_token')) {
          return true;
        }
      } catch (_) {}
    }
    return false;
  }

  @override
  Future<RouterLoginResult> login() async {
    await _seedZteCookies();
    String diag = '';

    // 1) نظام ZTE الحديث (WE H188A / H168N V3.5 / F670L / H1600) — Lua + _TESTCOOKIESUPPORT=1
    try {
      final tokenRes = await _dio.get<String>(
        '/?_type=loginData&_tag=login_token',
        options: Options(headers: {'X-Requested-With': 'XMLHttpRequest'}),
      );
      final tokenXml = tokenRes.data ?? '';
      final tokenMatch = RegExp(r'<ajax_response_xml_root>(.*?)</ajax_response_xml_root>').firstMatch(tokenXml);
      final loginToken = tokenMatch?.group(1)?.trim() ?? '';

      if (loginToken.isNotEmpty) {
        final shaWithToken = sha256.convert(utf8.encode('${credentials.password}$loginToken')).toString();
        final candidates = [shaWithToken, credentials.password];

        for (final pwdPayload in candidates) {
          final loginRes = await _dio.post<String>(
            '/?_type=loginData&_tag=login_entry',
            data: {
              'action': 'login',
              'Username': credentials.username,
              'Password': pwdPayload,
              'Frm_Logintoken': '',
            },
            options: Options(
              contentType: Headers.formUrlEncodedContentType,
              headers: {'X-Requested-With': 'XMLHttpRequest'},
            ),
          );

          final body = loginRes.data ?? '';
          final lower = body.toLowerCase();
          diag = 'Lua(${loginRes.statusCode})';

          if (lower.contains('login_need_refresh') || lower.contains('"loginerrmsg":""') || lower.contains('sess_id')) {
            final mainPage = await _dio.get<String>('/');
            final mainHtml = mainPage.data ?? '';
            final sessionMatch = RegExp(r'_sessionTmpToken\s*=\s*["\x27]([^"\x27]+)["\x27]').firstMatch(mainHtml);
            _sessionToken = sessionMatch?.group(1) ?? '';
            if (await _verifyLuaSession() || !mainHtml.contains('Frm_Password')) {
              return const RouterLoginResult(success: true);
            }
          }
        }
      }
    } catch (e) {
      diag = 'LuaErr';
    }

    // 2) نظام ZTE الكلاسيكي (WE H168N V3.1 / H108N V2.5 — .gch)
    try {
      final homeRes = await _dio.get<String>('/');
      final html = homeRes.data ?? '';
      final loginToken = RegExp(r'Frm_Logintoken["\x27]\)\.value\s*=\s*["\x27]([^"\x27]+)["\x27]').firstMatch(html)?.group(1) ??
          RegExp(r'Frm_Logintoken["\x27]\s*,\s*["\x27](\d+)["\x27]').firstMatch(html)?.group(1) ??
          '';
      final checkToken = RegExp(r'Frm_Loginchecktoken["\x27]\)\.value\s*=\s*["\x27]([^"\x27]+)["\x27]').firstMatch(html)?.group(1) ?? '';

      final pwdAttempts = <String>[
        if (checkToken.isNotEmpty) sha256.convert(utf8.encode('${credentials.password}$checkToken')).toString(),
        credentials.password,
      ];

      for (final pwd in pwdAttempts) {
        final loginRes = await _dio.post<String>(
          '/',
          data: {
            'frashnum': '',
            'action': 'login',
            'Frm_Logintoken': loginToken,
            if (checkToken.isNotEmpty) 'Frm_Loginchecktoken': checkToken,
            'Username': credentials.username,
            'Password': pwd,
          },
          options: Options(contentType: Headers.formUrlEncodedContentType),
        );

        final resBody = loginRes.data ?? '';
        diag = 'GCH(${loginRes.statusCode})';

        if (loginRes.statusCode == 200 && !resBody.contains('Frm_Password') && !resBody.toLowerCase().contains('incorrect')) {
          _isClassicGch = true;
          return const RouterLoginResult(success: true);
        }

        final statusCheck = await _dio.get<String>('/status_dev_info_t.gch');
        final statusBody = statusCheck.data ?? '';
        if (statusCheck.statusCode == 200 && statusBody.contains('Transfer_meaning') && !statusBody.contains('Frm_Password')) {
          _isClassicGch = true;
          return const RouterLoginResult(success: true);
        }
      }
    } catch (_) {}

    return RouterLoginResult(
      success: false,
      errorDetails:
          'لم ينجح الدخول التلقائي ($diag). تأكد من اسم المستخدم وكلمة المرور خلف الراوتر، أو اضغط "التحكم المباشر بالراوتر (192.168.1.1)" بالأسفل.',
    );
  }

  @override
  Future<RouterStatus> fetchStatus() async {
    final devicesMap = <String, ConnectedDevice>{};
    final blocked = <ConnectedDevice>[];

    if (_isClassicGch) {
      // قراءة الأجهزة من راوترات ZTE الكلاسيكية (.gch)
      try {
        final lanRes = await _dio.get<String>('/getpage.gch?pid=1002&nextpage=net_dhcp_dynamic_t.gch');
        final html = lanRes.data ?? '';
        final macMatches = RegExp(r'Transfer_meaning\(\s*[\x27"]MACAddr(\d+)[\x27"]\s*,\s*[\x27"]([^"\x27]+)[\x27"]\s*\)').allMatches(html);
        for (final m in macMatches) {
          final idx = m.group(1) ?? '';
          final mac = (m.group(2) ?? '').toUpperCase();
          final ip = RegExp('Transfer_meaning\\(\\s*[\\x27"]IPAddr$idx[\\x27"]\\s*,\\s*[\\x27"]([^"\\x27]+)[\\x27"]\\s*\\)').firstMatch(html)?.group(1) ?? '-';
          final host = RegExp('Transfer_meaning\\(\\s*[\\x27"]HostName$idx[\\x27"]\\s*,\\s*[\\x27"]([^"\\x27]+)[\\x27"]\\s*\\)').firstMatch(html)?.group(1) ?? 'جهاز متصل';
          if (mac.isNotEmpty) {
            devicesMap[mac] = ConnectedDevice(
              name: host.isEmpty ? 'جهاز متصل' : host,
              ipAddress: ip,
              macAddress: mac,
              band: 'Wi-Fi / LAN',
            );
          }
        }
      } catch (_) {}

      var ssid24 = '';
      try {
        final wlanRes = await _dio.get<String>('/getpage.gch?pid=1002&nextpage=net_wlan_ssid_t.gch');
        final html = wlanRes.data ?? '';
        ssid24 = RegExp(r'Transfer_meaning\(\s*[\x27"]ESSID[\x27"]\s*,\s*[\x27"]([^"\x27]+)[\x27"]\s*\)').firstMatch(html)?.group(1) ?? '';
      } catch (_) {}

      return RouterStatus(
        modelName: 'WE / ZTE (Classic)',
        routerIp: credentials.cleanIp,
        resolvedBaseUrl: resolvedBaseUrl,
        connectedDevices: devicesMap.values.toList(),
        blockedDevices: blocked,
        wifiConfig: WifiConfig(
          band24: WifiBandConfig(enabled: true, ssid: ssid24, password: '', maxClients: 32),
          band5: const WifiBandConfig(enabled: false, ssid: '', password: '', maxClients: 32),
          hasBand5Support: false,
        ),
        activeDnsProfile: DnsFilterProfile.presets.last,
      );
    }

    // نظام Lua الحديث (WE H188A / H168N V3.5 / F670L)
    for (final tag in ['accessdev_landev_lua.lua', 'home_wlan_assoc_lua.lua', 'wlan_assoc_lua.lua']) {
      try {
        final hostsRes = await _dio.get<String>(
          '/?_type=menuData&_tag=$tag',
          options: Options(headers: {'X-Requested-With': 'XMLHttpRequest'}),
        );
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

    var band24 = const WifiBandConfig(enabled: true, ssid: '', password: '', maxClients: 32);
    var band5 = const WifiBandConfig(enabled: false, ssid: '', password: '', maxClients: 32);
    var has5G = false;

    try {
      final wifiRes = await _dio.get<String>('/?_type=menuData&_tag=wlan_wlanbasicadconf_lua.lua');
      final secRes = await _dio.get<String>('/?_type=menuData&_tag=wlan_wlansecurity_lua.lua');
      final wifiBlocks = RegExp(r'<Instance>(.*?)</Instance>', dotAll: true).allMatches(wifiRes.data ?? '').toList();
      final secBlocks = RegExp(r'<Instance>(.*?)</Instance>', dotAll: true).allMatches(secRes.data ?? '').toList();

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

    var activeDns = DnsFilterProfile.presets.last;
    try {
      final dhcpRes = await _dio.get<String>('/?_type=menuData&_tag=localnet_lan_dhcp_lua.lua');
      final dns1 = (_extractXmlParam(dhcpRes.data ?? '', 'DNSServer1') ?? '').trim();
      for (final p in DnsFilterProfile.presets) {
        if (p.primaryDns == dns1 && p.blocksAdultContent) {
          activeDns = p;
          break;
        }
      }
    } catch (_) {}

    return RouterStatus(
      modelName: 'WE / ZTE Router',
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
    return res.statusCode == 200;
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
