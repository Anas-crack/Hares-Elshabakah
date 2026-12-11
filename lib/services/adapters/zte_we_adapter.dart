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
  String _detectedModel = 'WE / ZTE Router';
  bool _isClassicGch = false;

  ZteWeAdapter(super.credentials, super.resolvedBaseUrl) {
    _cookieJar = CookieJar();
    _dio = RouterHttpClient.createDio(resolvedBaseUrl, _cookieJar);
  }

  String _decodeHtmlEntities(String input) {
    return input.replaceAllMapped(RegExp(r'&#(\d+);'), (m) {
      final code = int.tryParse(m.group(1) ?? '');
      return code != null ? String.fromCharCode(code) : m.group(0)!;
    }).trim();
  }

  String _decodeJsHexEscapes(String raw) {
    if (!raw.contains(r'\x')) return raw;
    return raw.replaceAllMapped(RegExp(r'\\x([0-9a-fA-F]{2})'), (m) {
      final code = int.tryParse(m.group(1) ?? '', radix: 16);
      return code != null ? String.fromCharCode(code) : m.group(0)!;
    });
  }

  String _extractLuaTmpToken(String html) {
    final m1 = RegExp(r'_sessionTmpToken\s*=\s*["\x27]([^"\x27]+)["\x27]').firstMatch(html)?.group(1);
    if (m1 != null && m1.isNotEmpty) return _decodeJsHexEscapes(m1);

    final m2 = RegExp(r'session_token["\x27]\s*[:=]\s*["\x27]([^"\x27]+)["\x27]').firstMatch(html)?.group(1);
    if (m2 != null && m2.isNotEmpty) return _decodeJsHexEscapes(m2);

    return _sessionToken;
  }

  Future<void> _seedZteCookies() async {
    try {
      final uri = Uri.parse(resolvedBaseUrl);
      await _cookieJar.saveFromResponse(uri, [Cookie('_TESTCOOKIESUPPORT', '1')]);
      final res = await _dio.get<String>('/');
      final html = res.data ?? '';
      final rawTitle = RegExp(r'<title[^>]*>(.*?)</title>', caseSensitive: false, dotAll: true)
              .firstMatch(html)
              ?.group(1) ??
          '';
      final decoded = _decodeHtmlEntities(rawTitle);
      if (decoded.isNotEmpty && decoded.length < 40) {
        _detectedModel = decoded;
      }
    } catch (_) {}
  }

  Future<void> _preloadLuaView(List<String> viewTags) async {
    for (final tag in viewTags) {
      try {
        final res = await _dio.get<String>(
          '/?_type=menuView&_tag=$tag&Menu3Location=0',
          options: Options(headers: {'X-Requested-With': 'XMLHttpRequest', 'Referer': '$resolvedBaseUrl/'}),
        );
        final html = res.data ?? '';
        final tok = _extractLuaTmpToken(html);
        if (tok.isNotEmpty) _sessionToken = tok;
      } catch (_) {}
    }
  }

  String _extractGchSessionToken(String html) {
    return RegExp(r'_SESSION_TOKEN["\x27]\s*,\s*["\x27]([^"\x27]+)["\x27]').firstMatch(html)?.group(1) ??
        RegExp(r'name=["\x27]_SESSION_TOKEN["\x27][^>]*value=["\x27]([^"\x27]+)["\x27]').firstMatch(html)?.group(1) ??
        RegExp(r'session_token\s*=\s*["\x27]([^"\x27]+)["\x27]').firstMatch(html)?.group(1) ??
        _sessionToken;
  }

  String _extractGchValue(String html, List<String> keys) {
    for (final key in keys) {
      final m1 = RegExp('Transfer_meaning\\(\\s*[\\x27"]$key[\\x27"]\\s*,\\s*[\\x27"]([^"\\x27]*)[\\x27"]\\s*\\)').firstMatch(html);
      if (m1 != null && (m1.group(1) ?? '').isNotEmpty) return m1.group(1)!;

      final m2 = RegExp('getObj\\([\\x27"](?:Frm_)?$key[\\x27"]\\)\\.value\\s*=\\s*[\\x27"]([^"\\x27]*)[\\x27"]').firstMatch(html);
      if (m2 != null && (m2.group(1) ?? '').isNotEmpty) return m2.group(1)!;

      final m3 = RegExp('name=["\x27](?:Frm_)?$key["\x27][^>]*value=["\x27]([^"\x27]*)["\x27]').firstMatch(html);
      if (m3 != null && (m3.group(1) ?? '').isNotEmpty) return m3.group(1)!;
    }
    return '';
  }

  Map<String, String> _extractHiddenInputs(String html) {
    final map = <String, String>{};
    final matches = RegExp(
      r'<input[^>]*type=["\x27]hidden["\x27][^>]*>',
      caseSensitive: false,
    ).allMatches(html);
    for (final m in matches) {
      final tag = m.group(0) ?? '';
      final name = RegExp(r'name=["\x27]([^"\x27]+)["\x27]', caseSensitive: false).firstMatch(tag)?.group(1);
      final value = RegExp(r'value=["\x27]([^"\x27]*)["\x27]', caseSensitive: false).firstMatch(tag)?.group(1) ?? '';
      if (name != null && name.isNotEmpty) {
        map[name] = value;
      }
    }
    return map;
  }

  String _resolveFormAction(String html, String fallbackPageUrl) {
    final m = RegExp(r'<form[^>]*action=["\x27]([^"\x27]+)["\x27]', caseSensitive: false).firstMatch(html);
    final action = m?.group(1)?.trim() ?? '';
    if (action.isEmpty || action.startsWith('javascript')) return fallbackPageUrl;
    if (action.startsWith('/')) return action;
    return '/$action';
  }

  Future<bool> _postGchForm(String pageUrl, Map<String, String> overrides) async {
    try {
      final pageRes = await _dio.get<String>(
        pageUrl,
        options: Options(headers: {'Referer': '$resolvedBaseUrl/'}),
      );
      final html = pageRes.data ?? '';
      if (html.isEmpty || html.contains('Frm_Password') || html.contains('404 Not Found')) {
        return false;
      }

      final formData = _extractHiddenInputs(html);
      final token = _extractGchSessionToken(html);
      if (token.isNotEmpty) {
        _sessionToken = token;
        formData['_SESSION_TOKEN'] = token;
      }
      formData.addAll(overrides);

      final actionUrl = _resolveFormAction(html, pageUrl);
      final res = await _dio.post<String>(
        actionUrl,
        data: formData,
        options: Options(
          contentType: Headers.formUrlEncodedContentType,
          headers: {
            'Referer': '$resolvedBaseUrl$pageUrl',
            'Origin': resolvedBaseUrl,
          },
        ),
      );
      final body = (res.data ?? '').toLowerCase();
      final failed = body.contains('frm_password') ||
          body.contains('errorstr>fail') ||
          body.contains('if_errorstr" value="fail') ||
          body.contains('404 not found');
      return res.statusCode == 200 && !failed;
    } catch (_) {
      return false;
    }
  }

  Future<bool> _verifyLuaSession() async {
    await _preloadLuaView(['homePage', 'wlanBasic', 'localNetStatus']);
    for (final tag in ['wlan_wlanbasicadconf_lua.lua', 'accessdev_landev_lua.lua', 'home_wlan_assoc_lua.lua']) {
      try {
        final res = await _dio.get<String>(
          '/?_type=menuData&_tag=$tag',
          options: Options(headers: {'X-Requested-With': 'XMLHttpRequest', 'Referer': '$resolvedBaseUrl/'}),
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

    // 1) نظام ZTE Lua الحديث (ZXHN H188A V6.0 / H168N V3.5 / F670L)
    bool isLuaRouter = false;
    try {
      // الخطوة 1: جلب sess_token من login_entry (مطلوب في H188A V6.0)
      String preSessToken = '';
      try {
        final entryRes = await _dio.get<String>(
          '/?_type=loginData&_tag=login_entry',
          options: Options(headers: {'X-Requested-With': 'XMLHttpRequest', 'Referer': '$resolvedBaseUrl/'}),
        );
        final entryBody = entryRes.data ?? '';
        final m = RegExp(r'"sess_token"\s*:\s*"([^"]+)"').firstMatch(entryBody);
        if (m != null) {
          preSessToken = _decodeJsHexEscapes(m.group(1) ?? '');
          isLuaRouter = true;
        }
      } catch (_) {}

      // الخطوة 2: جلب login_token الرقمي
      final tokenRes = await _dio.get<String>(
        '/?_type=loginData&_tag=login_token',
        options: Options(headers: {'X-Requested-With': 'XMLHttpRequest', 'Referer': '$resolvedBaseUrl/'}),
      );
      final tokenXml = tokenRes.data ?? '';
      final tokenMatch = RegExp(r'<ajax_response_xml_root>(.*?)</ajax_response_xml_root>').firstMatch(tokenXml);
      final loginToken = tokenMatch?.group(1)?.trim() ?? '';

      if (loginToken.isNotEmpty) {
        isLuaRouter = true;
        final shaWithToken = sha256.convert(utf8.encode('${credentials.password}$loginToken')).toString();

        // إرسال محاولة واحدة دقيقة أولاً بالـ SHA-256 + _sessionTOKEN حتى لا يُقفل الراوتر
        final loginRes = await _dio.post<String>(
          '/?_type=loginData&_tag=login_entry',
          data: {
            'action': 'login',
            'Username': credentials.username,
            'Password': shaWithToken,
            if (preSessToken.isNotEmpty) '_sessionTOKEN': preSessToken,
          },
          options: Options(
            contentType: Headers.formUrlEncodedContentType,
            headers: {
              'X-Requested-With': 'XMLHttpRequest',
              'Referer': '$resolvedBaseUrl/',
              'Origin': resolvedBaseUrl,
            },
          ),
        );

        final body = loginRes.data ?? '';
        final lower = body.toLowerCase();
        diag = 'Lua(${loginRes.statusCode})';

        String? luaErr;
        final errMatch = RegExp(r'"loginErrMsg"\s*:\s*"([^"]+)"').firstMatch(body);
        if (errMatch != null) {
          luaErr = errMatch.group(1)?.trim();
        }

        final postSessMatch = RegExp(r'"sess_token"\s*:\s*"([^"]+)"').firstMatch(body);
        if (postSessMatch != null) {
          _sessionToken = _decodeJsHexEscapes(postSessMatch.group(1) ?? '');
        }

        if (lower.contains('"login_need_refresh":1') ||
            lower.contains('"login_need_refresh":true') ||
            (lower.contains('login_need_refresh') && (luaErr == null || luaErr.isEmpty))) {
          final mainPage = await _dio.get<String>(
            '/',
            options: Options(headers: {'Referer': '$resolvedBaseUrl/'}),
          );
          final mainHtml = mainPage.data ?? '';
          final tmpTok = _extractLuaTmpToken(mainHtml);
          if (tmpTok.isNotEmpty) _sessionToken = tmpTok;
          return const RouterLoginResult(success: true);
        }

        if (await _verifyLuaSession()) {
          return const RouterLoginResult(success: true);
        }

        if (luaErr != null && luaErr.isNotEmpty) {
          return RouterLoginResult(
            success: false,
            errorDetails: 'رفض راوتر $_detectedModel الدخول: $luaErr',
          );
        }
      }
    } catch (_) {
      diag = 'LuaErr';
    }

    // إذا كان الراوتر مؤكداً من نوع Lua (مثل H188A V6.0)، لا نجرب .gch حتى لا نقفل الراوتر
    if (isLuaRouter) {
      return RouterLoginResult(
        success: false,
        errorDetails:
            'تعذر الدخول التلقائي إلى $_detectedModel ($diag). تأكد من كلمة المرور الموجودة خلف الراوتر (حساسة لحالة الأحرف الكبيرة/الصغيرة).',
      );
    }

    // 2) نظام ZTE الكلاسيكي (WE H168N V3.1 / H108N V2.5 — .gch)
    try {
      final homeRes = await _dio.get<String>('/');
      final html = homeRes.data ?? '';
      final hidden = _extractHiddenInputs(html);
      final loginToken = RegExp(r'Frm_Logintoken["\x27]\)\.value\s*=\s*["\x27]([^"\x27]+)["\x27]').firstMatch(html)?.group(1) ??
          RegExp(r'Frm_Logintoken["\x27]\s*,\s*["\x27](\d+)["\x27]').firstMatch(html)?.group(1) ??
          hidden['Frm_Logintoken'] ??
          '';
      final checkToken = RegExp(r'Frm_Loginchecktoken["\x27]\)\.value\s*=\s*["\x27]([^"\x27]+)["\x27]').firstMatch(html)?.group(1) ??
          hidden['Frm_Loginchecktoken'] ??
          '';

      final pwdAttempts = <String>[
        if (checkToken.isNotEmpty) sha256.convert(utf8.encode('${credentials.password}$checkToken')).toString(),
        if (loginToken.isNotEmpty) sha256.convert(utf8.encode('${credentials.password}$loginToken')).toString(),
        credentials.password,
      ];

      var sessionLocked = false;
      for (final pwd in pwdAttempts) {
        final payload = <String, String>{
          ...hidden,
          'frashnum': '',
          'action': 'login',
          'Frm_Logintoken': loginToken,
          if (checkToken.isNotEmpty) 'Frm_Loginchecktoken': checkToken,
          'Username': credentials.username,
          'Password': pwd,
        };
        final loginRes = await _dio.post<String>(
          '/',
          data: payload,
          options: Options(
            contentType: Headers.formUrlEncodedContentType,
            headers: {'Referer': '$resolvedBaseUrl/', 'Origin': resolvedBaseUrl},
          ),
        );

        final resBody = loginRes.data ?? '';
        final resLower = resBody.toLowerCase();
        diag = 'GCH(${loginRes.statusCode})';

        if (resLower.contains('already logged') ||
            resLower.contains('another user') ||
            resLower.contains('try again') ||
            resLower.contains('locked')) {
          sessionLocked = true;
        }

        if (loginRes.statusCode == 200 && !resBody.contains('Frm_Password') && !resLower.contains('incorrect')) {
          _isClassicGch = true;
          _sessionToken = _extractGchSessionToken(resBody);
          return const RouterLoginResult(success: true);
        }

        final statusCheck = await _dio.get<String>('/status_dev_info_t.gch');
        final statusBody = statusCheck.data ?? '';
        if (statusCheck.statusCode == 200 && statusBody.contains('Transfer_meaning') && !statusBody.contains('Frm_Password')) {
          _isClassicGch = true;
          _sessionToken = _extractGchSessionToken(statusBody);
          return const RouterLoginResult(success: true);
        }
      }

      if (sessionLocked) {
        return const RouterLoginResult(
          success: false,
          errorDetails:
              'الراوتر رفض الدخول مؤقتاً لوجود جلسة مفتوحة أو محاولات متكررة. انتظر دقيقة واحدة أو أعد تشغيل الراوتر وحاول مجدداً.',
        );
      }
    } catch (_) {}

    return RouterLoginResult(
      success: false,
      errorDetails:
          'لم ينجح الدخول التلقائي ($diag). تأكد من اسم المستخدم وكلمة المرور خلف الراوتر، أو اضغط "التحكم المباشر بالراوتر (192.168.1.1)".',
    );
  }

  @override
  Future<RouterStatus> fetchStatus() async {
    final devicesMap = <String, ConnectedDevice>{};
    final blocked = <ConnectedDevice>[];

    if (_isClassicGch) {
      final gchDevicePages = [
        '/getpage.gch?pid=1002&nextpage=net_wlan_assoc_t.gch',
        '/getpage.gch?pid=1002&nextpage=net_dhcp_dynamic_t.gch',
        '/getpage.gch?pid=1002&nextpage=status_lan_info_t.gch',
      ];
      for (final page in gchDevicePages) {
        try {
          final res = await _dio.get<String>(page);
          final html = res.data ?? '';
          final macMatches = RegExp(
            r'Transfer_meaning\(\s*[\x27"](?:MACAddr|MACAddress|MacAddr)(\d+)[\x27"]\s*,\s*[\x27"]([^"\x27]+)[\x27"]\s*\)',
          ).allMatches(html);

          for (final m in macMatches) {
            final idx = m.group(1) ?? '';
            final mac = (m.group(2) ?? '').trim().toUpperCase();
            if (mac.isEmpty || mac == '00:00:00:00:00:00') continue;

            final ip = RegExp('Transfer_meaning\\(\\s*[\\x27"](?:IPAddr|IPAddress)$idx[\\x27"]\\s*,\\s*[\\x27"]([^"\\x27]+)[\\x27"]\\s*\\)')
                    .firstMatch(html)
                    ?.group(1) ??
                '-';
            final host = RegExp('Transfer_meaning\\(\\s*[\\x27"](?:HostName|DeviceName)$idx[\\x27"]\\s*,\\s*[\\x27"]([^"\\x27]+)[\\x27"]\\s*\\)')
                    .firstMatch(html)
                    ?.group(1) ??
                '';

            devicesMap[mac] = ConnectedDevice(
              name: host.isEmpty ? 'جهاز متصل ($mac)' : host,
              ipAddress: ip,
              macAddress: mac,
              band: page.contains('lan_info') ? 'Ethernet (LAN)' : '2.4GHz',
            );
          }
        } catch (_) {}
      }

      final scanned = await LanScannerService.scanLocalSubnet(credentials.cleanIp);
      final localUsageGb = await LanScannerService.getLocalWifiUsageGb();
      final myIp = await LanScannerService.getCurrentPhoneIp();
      for (final d in scanned) {
        final existsByIp = devicesMap.values.any((e) => e.ipAddress == d.ipAddress);
        if (!devicesMap.containsKey(d.macAddress) && !existsByIp) {
          devicesMap[d.macAddress] = d;
        }
      }
      for (final key in devicesMap.keys.toList()) {
        final dev = devicesMap[key]!;
        if (dev.ipAddress == myIp && dev.usedGb == 0.0 && localUsageGb > 0) {
          devicesMap[key] = dev.copyWith(usedGb: localUsageGb);
        }
      }

      for (final macPage in [
        '/getpage.gch?pid=1002&nextpage=net_wlan_macfilter_t.gch',
        '/getpage.gch?pid=1002&nextpage=net_macfilter_t.gch',
        '/getpage.gch?pid=1002&nextpage=sec_macfilter_t.gch',
      ]) {
        try {
          final macRes = await _dio.get<String>(macPage);
          final html = macRes.data ?? '';
          final macMatches = RegExp(
            r'Transfer_meaning\(\s*[\x27"](?:MACAddr|SrcMACAddr|MACAddress)(\d+)[\x27"]\s*,\s*[\x27"]([^"\x27]+)[\x27"]\s*\)',
          ).allMatches(html);
          for (final m in macMatches) {
            final mac = (m.group(2) ?? '').trim().toUpperCase();
            if (mac.isNotEmpty && !blocked.any((b) => b.macAddress == mac)) {
              blocked.add(ConnectedDevice(
                name: 'جهاز محظور',
                ipAddress: 'محظور',
                macAddress: mac,
                band: 'MAC Filter',
                isBlocked: true,
              ));
            }
          }
        } catch (_) {}
      }

      var ssid24 = '';
      var pass24 = '';
      var maxClients = 32;
      var enabled24 = true;

      for (final page in [
        '/getpage.gch?pid=1002&nextpage=net_wlan_ssid_t.gch',
        '/getpage.gch?pid=1002&nextpage=net_wlan_conf_t.gch',
      ]) {
        try {
          final res = await _dio.get<String>(page);
          final html = res.data ?? '';
          if (_sessionToken.isEmpty) _sessionToken = _extractGchSessionToken(html);
          if (ssid24.isEmpty) ssid24 = _extractGchValue(html, ['ESSID', 'SSID', 'ESSID0', 'SSID0']);
          final maxStr = _extractGchValue(html, ['MaxUserNum', 'MaxUserNum0']);
          if (maxStr.isNotEmpty) maxClients = int.tryParse(maxStr) ?? maxClients;
          final enStr = _extractGchValue(html, ['Enable', 'RadioStatus']);
          if (enStr == '0') enabled24 = false;
        } catch (_) {}
      }

      try {
        final secRes = await _dio.get<String>('/getpage.gch?pid=1002&nextpage=net_wlan_sec_t.gch');
        final html = secRes.data ?? '';
        pass24 = _extractGchValue(html, ['KeyPassphrase', 'WPAPassphrase', 'PreSharedKey', 'KeyPassphrase0']);
      } catch (_) {}

      if (ssid24.isEmpty) {
        ssid24 = await LanScannerService.getCurrentWifiSsid();
      }

      var activeDns = DnsFilterProfile.presets.last;
      for (final dhcpPage in [
        '/getpage.gch?pid=1002&nextpage=net_dhcp_dynamic_t.gch',
        '/getpage.gch?pid=1002&nextpage=net_lan_conf_t.gch',
      ]) {
        try {
          final dhcpRes = await _dio.get<String>(dhcpPage);
          final dns1 = _extractGchValue(dhcpRes.data ?? '', ['DNSServer1', 'DnsServer1', 'PrimaryDNS']);
          for (final p in DnsFilterProfile.presets) {
            if (p.primaryDns == dns1 && p.blocksAdultContent) {
              activeDns = p;
              break;
            }
          }
        } catch (_) {}
      }

      return RouterStatus(
        modelName: _detectedModel,
        routerIp: credentials.cleanIp,
        resolvedBaseUrl: resolvedBaseUrl,
        connectedDevices: devicesMap.values.toList(),
        blockedDevices: blocked,
        wifiConfig: WifiConfig(
          band24: WifiBandConfig(enabled: enabled24, ssid: ssid24, password: pass24, maxClients: maxClients),
          band5: const WifiBandConfig(enabled: false, ssid: '', password: '', maxClients: 32),
          hasBand5Support: false,
        ),
        activeDnsProfile: activeDns,
      );
    }

    // --- نظام Lua الحديث (ZXHN H188A V6.0 / H168N V3.5 / F670L) ---
    await _preloadLuaView(['homePage', 'localNetStatus', 'lanDev']);
    for (final tag in ['accessdev_landevs_lua.lua', 'accessdev_landev_lua.lua', 'wlan_client_stat_lua.lua', 'home_wlan_assoc_lua.lua', 'wlan_assoc_lua.lua']) {
      try {
        final hostsRes = await _dio.get<String>(
          '/?_type=menuData&_tag=$tag',
          options: Options(headers: {'X-Requested-With': 'XMLHttpRequest', 'Referer': '$resolvedBaseUrl/'}),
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

    final scannedLua = await LanScannerService.scanLocalSubnet(credentials.cleanIp);
    final localUsageLua = await LanScannerService.getLocalWifiUsageGb();
    final myIpLua = await LanScannerService.getCurrentPhoneIp();
    for (final d in scannedLua) {
      final existsByIp = devicesMap.values.any((e) => e.ipAddress == d.ipAddress);
      if (!devicesMap.containsKey(d.macAddress) && !existsByIp) {
        devicesMap[d.macAddress] = d;
      }
    }
    for (final key in devicesMap.keys.toList()) {
      final dev = devicesMap[key]!;
      if (dev.ipAddress == myIpLua && dev.usedGb == 0.0 && localUsageLua > 0) {
        devicesMap[key] = dev.copyWith(usedGb: localUsageLua);
      }
    }

    await _preloadLuaView(['wlanMacFilter', 'macFilter']);
    try {
      final macRes = await _dio.get<String>(
        '/?_type=menuData&_tag=wlan_macfilter_lua.lua',
        options: Options(headers: {'X-Requested-With': 'XMLHttpRequest', 'Referer': '$resolvedBaseUrl/'}),
      );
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

    var band24 = const WifiBandConfig(enabled: false, ssid: '', password: '', maxClients: 32);
    var band5 = const WifiBandConfig(enabled: false, ssid: '', password: '', maxClients: 32);
    var has5G = false;
    bool? radio24Enabled;
    bool? radio5Enabled;

    await _preloadLuaView(['wlanBasic', 'wlanConfig']);
    try {
      final onOffRes = await _dio.get<String>(
        '/?_type=menuData&_tag=wlan_wlanbasiconoff_lua.lua',
        options: Options(headers: {'X-Requested-With': 'XMLHttpRequest', 'Referer': '$resolvedBaseUrl/'}),
      );
      final onOffBlocks = RegExp(r'<Instance>(.*?)</Instance>', dotAll: true).allMatches(onOffRes.data ?? '').toList();
      for (var i = 0; i < onOffBlocks.length; i++) {
        final c = onOffBlocks[i].group(1) ?? '';
        final rf = (_extractXmlParam(c, 'RFBand') ?? _extractXmlParam(c, 'Band') ?? '').toLowerCase();
        final inst = (_extractXmlParam(c, '_InstID') ?? '').toUpperCase();
        final en = (_extractXmlParam(c, 'Enable') ?? _extractXmlParam(c, 'RadioStatus') ?? '').trim();
        final isOn = en == '1' || en.toLowerCase() == 'true';
        if (rf.contains('5') || inst.contains('RD2') || inst.contains('5G') || i == 1) {
          radio5Enabled = isOn;
          has5G = true;
        } else if (rf.contains('2.4') || inst.contains('RD1') || i == 0) {
          radio24Enabled = isOn;
        }
      }
    } catch (_) {}

    await _preloadLuaView(['localNetStatus']);
    try {
      final stRes = await _dio.get<String>(
        '/?_type=menuData&_tag=wlan_wlanstatus_lua.lua',
        options: Options(headers: {'X-Requested-With': 'XMLHttpRequest', 'Referer': '$resolvedBaseUrl/'}),
      );
      final stBlocks = RegExp(r'<Instance>(.*?)</Instance>', dotAll: true).allMatches(stRes.data ?? '').toList();
      for (var i = 0; i < stBlocks.length; i++) {
        final c = stBlocks[i].group(1) ?? '';
        final rf = (_extractXmlParam(c, 'RFBand') ?? _extractXmlParam(c, 'Band') ?? '').toLowerCase();
        final inst = (_extractXmlParam(c, '_InstID') ?? '').toUpperCase();
        final en = (_extractXmlParam(c, 'Enable') ?? _extractXmlParam(c, 'RadioStatus') ?? _extractXmlParam(c, 'Status') ?? '').trim().toLowerCase();
        final isOn = en == '1' || en == 'true' || en == 'up' || en == 'on';
        if (rf.contains('5') || inst.contains('RD2') || inst.contains('WLAN5') || inst.contains('AP5')) {
          radio5Enabled ??= isOn;
          has5G = true;
        } else if (rf.contains('2.4') || inst.contains('RD1') || inst.contains('WLAN1') || inst.contains('AP1')) {
          radio24Enabled ??= isOn;
        }
      }
    } catch (_) {}

    try {
      final wifiRes = await _dio.get<String>(
        '/?_type=menuData&_tag=wlan_wlanbasicadconf_lua.lua',
        options: Options(headers: {'X-Requested-With': 'XMLHttpRequest', 'Referer': '$resolvedBaseUrl/'}),
      );
      final ssidRes = await _dio.get<String>(
        '/?_type=menuData&_tag=wlan_wlansssidconf_lua.lua',
        options: Options(headers: {'X-Requested-With': 'XMLHttpRequest', 'Referer': '$resolvedBaseUrl/'}),
      );
      final secRes = await _dio.get<String>(
        '/?_type=menuData&_tag=wlan_wlansecurity_lua.lua',
        options: Options(headers: {'X-Requested-With': 'XMLHttpRequest', 'Referer': '$resolvedBaseUrl/'}),
      );

      final wifiBlocks = RegExp(r'<Instance>(.*?)</Instance>', dotAll: true).allMatches(wifiRes.data ?? '').toList();
      final ssidBlocks = RegExp(r'<Instance>(.*?)</Instance>', dotAll: true).allMatches(ssidRes.data ?? '').toList();
      final secBlocks = RegExp(r'<Instance>(.*?)</Instance>', dotAll: true).allMatches(secRes.data ?? '').toList();

      final primaryBlocks = ssidBlocks.isNotEmpty ? ssidBlocks : wifiBlocks;
      for (var i = 0; i < primaryBlocks.length; i++) {
        final content = primaryBlocks[i].group(1) ?? '';
        final secContent = i < secBlocks.length ? (secBlocks[i].group(1) ?? '') : '';

        final instId = (_extractXmlParam(content, '_InstID') ?? _extractXmlParam(content, 'InstId') ?? '').toUpperCase();
        final rfBand = (_extractXmlParam(content, 'RFBand') ?? _extractXmlParam(content, 'Band') ?? '').toLowerCase();
        final standard = (_extractXmlParam(content, 'Standard') ?? '').toLowerCase();
        final channel = int.tryParse((_extractXmlParam(content, 'Channel') ?? '').trim()) ?? 0;
        final ssid = (_extractXmlParam(content, 'ESSID') ?? _extractXmlParam(content, 'SSID') ?? '').trim();
        final enabledStr = (_extractXmlParam(content, 'Enable') ?? '0').trim();
        final maxStr = (_extractXmlParam(content, 'MaxUserNum') ?? '32').trim();
        final pass = (_extractXmlParam(secContent, 'KeyPassphrase') ??
                _extractXmlParam(content, 'KeyPassphrase') ??
                _extractXmlParam(secContent, 'WPAPassphrase') ??
                '')
            .trim();

        final is5G = rfBand.contains('5') ||
            channel > 14 ||
            standard.contains('ac') ||
            standard.contains('ax') ||
            instId.contains('WLAN5') ||
            instId.contains('WLAN6') ||
            instId.contains('AP5') ||
            instId.contains('AP6') ||
            instId.contains('AP7') ||
            instId.contains('AP8') ||
            i >= 4 ||
            ssid.toUpperCase().contains('5G');

        final cfg = WifiBandConfig(
          enabled: (is5G ? (radio5Enabled ?? true) : (radio24Enabled ?? true)) &&
              (enabledStr == '1' || enabledStr.toLowerCase() == 'true'),
          ssid: ssid,
          password: pass,
          maxClients: int.tryParse(maxStr) ?? 32,
        );

        if (is5G) {
          has5G = true;
          if (band5.ssid.isEmpty || cfg.enabled) band5 = cfg;
        } else {
          if (band24.ssid.isEmpty || cfg.enabled) band24 = cfg;
        }
      }
    } catch (_) {}

    if (band24.ssid.isEmpty) {
      final localSsid = await LanScannerService.getCurrentWifiSsid();
      if (localSsid.isNotEmpty) {
        band24 = WifiBandConfig(
          enabled: band24.enabled,
          ssid: localSsid,
          password: band24.password,
          maxClients: band24.maxClients,
        );
      }
    }

    var activeDns = DnsFilterProfile.presets.last;
    await _preloadLuaView(['lanMgrIpv4', 'localNetStatus']);
    try {
      final dhcpRes = await _dio.get<String>(
        '/?_type=menuData&_tag=localnet_lan_dhcp_lua.lua',
        options: Options(headers: {'X-Requested-With': 'XMLHttpRequest', 'Referer': '$resolvedBaseUrl/'}),
      );
      final dns1 = (_extractXmlParam(dhcpRes.data ?? '', 'DNSServer1') ?? '').trim();
      for (final p in DnsFilterProfile.presets) {
        if (p.primaryDns == dns1 && p.blocksAdultContent) {
          activeDns = p;
          break;
        }
      }
    } catch (_) {}

    return RouterStatus(
      modelName: _detectedModel,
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
    final mac = macAddress.toUpperCase();
    if (_isClassicGch) {
      var anyOk = false;
      for (final page in [
        '/getpage.gch?pid=1002&nextpage=net_wlan_macfilter_t.gch',
        '/getpage.gch?pid=1002&nextpage=net_macfilter_t.gch',
        '/getpage.gch?pid=1002&nextpage=sec_macfilter_t.gch',
      ]) {
        await _postGchForm(page, {
          'IF_ACTION': 'apply',
          'Enable': '1',
          'Mode': 'Discard',
          'FilterMode': '1',
          'Policy': 'Discard',
        });
        final added = await _postGchForm(page, {
          'IF_ACTION': 'new',
          'IF_INDEX': '-1',
          'Enable': '1',
          'Mode': 'Discard',
          'Policy': 'Discard',
          'MACAddr': mac,
          'SrcMACAddr': mac,
          'MACAddress': mac,
          'Name': (deviceName ?? 'Blocked').replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), ''),
        });
        if (added) anyOk = true;
      }
      return anyOk;
    }

    final safeName = (deviceName ?? 'BlockedDevice').replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '');
    final ok = await _postLuaInstanceWithCurrent(
      viewTags: ['wlanMacFilter', 'macFilter', 'wlanSecurity'],
      dataTags: ['wlan_macfilter_lua.lua', 'firewall_macfilter_lua.lua', 'accessdev_macfilter_lua.lua'],
      overrides: {
        'IF_ACTION': 'Apply',
        '_InstID': '-1',
        'Enable': '1',
        'Policy': 'Discard',
        'FilterMode': 'Discard',
        'MACAddress': mac,
        'Name': safeName.isEmpty ? 'Blocked' : safeName,
      },
    );
    return ok;
  }

  @override
  Future<bool> unblockDeviceByMac(String macAddress) async {
    final mac = macAddress.toUpperCase();
    if (_isClassicGch) {
      var anyOk = false;
      for (final page in [
        '/getpage.gch?pid=1002&nextpage=net_wlan_macfilter_t.gch',
        '/getpage.gch?pid=1002&nextpage=net_macfilter_t.gch',
        '/getpage.gch?pid=1002&nextpage=sec_macfilter_t.gch',
      ]) {
        final ok = await _postGchForm(page, {
          'IF_ACTION': 'delete',
          'MACAddr': mac,
          'SrcMACAddr': mac,
          'MACAddress': mac,
        });
        if (ok) anyOk = true;
      }
      return anyOk;
    }

    await _preloadLuaView(['wlanMacFilter', 'macFilter']);
    final res = await _dio.post<String>(
      '/?_type=menuData&_tag=wlan_macfilter_lua.lua',
      data: {
        'IF_ACTION': 'Delete',
        'MACAddress': mac,
        '_sessionTOKEN': _sessionToken,
      },
      options: Options(
        contentType: Headers.formUrlEncodedContentType,
        headers: {'X-Requested-With': 'XMLHttpRequest', 'Referer': '$resolvedBaseUrl/'},
      ),
    );
    return res.statusCode == 200;
  }

  @override
  Future<bool> updateWifiConfig(WifiConfig config) async {
    if (_isClassicGch) {
      final okSsid = await _postGchForm('/getpage.gch?pid=1002&nextpage=net_wlan_ssid_t.gch', {
        'IF_ACTION': 'apply',
        'Enable': config.band24.enabled ? '1' : '0',
        if (config.band24.ssid.isNotEmpty) 'ESSID': config.band24.ssid,
        if (config.band24.ssid.isNotEmpty) 'SSID': config.band24.ssid,
        'MaxUserNum': config.band24.maxClients.toString(),
      });
      var okPass = true;
      if (config.band24.password.isNotEmpty) {
        okPass = await _postGchForm('/getpage.gch?pid=1002&nextpage=net_wlan_sec_t.gch', {
          'IF_ACTION': 'apply',
          'KeyPassphrase': config.band24.password,
          'WPAPassphrase': config.band24.password,
          'PreSharedKey': config.band24.password,
        });
      }
      return okSsid || okPass;
    }

    await _preloadLuaView(['wlanBasic', 'wlanConfig']);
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
      options: Options(
        contentType: Headers.formUrlEncodedContentType,
        headers: {'X-Requested-With': 'XMLHttpRequest', 'Referer': '$resolvedBaseUrl/'},
      ),
    );

    if (config.band24.password.isNotEmpty) {
      await _preloadLuaView(['wlanBasic', 'wlanConfig']);
      await _dio.post<String>(
        '/?_type=menuData&_tag=wlan_wlansecurity_lua.lua',
        data: {
          'IF_ACTION': 'Apply',
          'InstId': 'IGD.LD1.WLAN1',
          'KeyPassphrase': config.band24.password,
          '_sessionTOKEN': _sessionToken,
        },
        options: Options(
          contentType: Headers.formUrlEncodedContentType,
          headers: {'X-Requested-With': 'XMLHttpRequest', 'Referer': '$resolvedBaseUrl/'},
        ),
      );
    }

    if (config.hasBand5Support) {
      await _preloadLuaView(['wlanBasic', 'wlanConfig']);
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
        options: Options(
          contentType: Headers.formUrlEncodedContentType,
          headers: {'X-Requested-With': 'XMLHttpRequest', 'Referer': '$resolvedBaseUrl/'},
        ),
      );

      if (config.band5.password.isNotEmpty) {
        await _preloadLuaView(['wlanBasic', 'wlanConfig']);
        await _dio.post<String>(
          '/?_type=menuData&_tag=wlan_wlansecurity_lua.lua',
          data: {
            'IF_ACTION': 'Apply',
            'InstId': 'IGD.LD1.WLAN5',
            'KeyPassphrase': config.band5.password,
            '_sessionTOKEN': _sessionToken,
          },
          options: Options(
            contentType: Headers.formUrlEncodedContentType,
            headers: {'X-Requested-With': 'XMLHttpRequest', 'Referer': '$resolvedBaseUrl/'},
          ),
        );
      }
    }

    return res24.statusCode == 200;
  }

  @override
  Future<bool> applyDnsFilter(DnsFilterProfile profile) async {
    if (_isClassicGch) {
      var anyOk = false;
      for (final page in [
        '/getpage.gch?pid=1002&nextpage=net_dhcp_dynamic_t.gch',
        '/getpage.gch?pid=1002&nextpage=net_lan_conf_t.gch',
        '/getpage.gch?pid=1002&nextpage=net_dhcp_t.gch',
      ]) {
        final ok = await _postGchForm(page, {
          'IF_ACTION': 'apply',
          'SerEnable': '1',
          'DnsServerSource': profile.blocksAdultContent ? '1' : '0',
          'ISP_DNS': profile.blocksAdultContent ? '0' : '1',
          'DNSServer1': profile.primaryDns,
          'DNSServer2': profile.secondaryDns,
          'DnsServer1': profile.primaryDns,
          'DnsServer2': profile.secondaryDns,
          'PrimaryDNS': profile.primaryDns,
          'SecondaryDNS': profile.secondaryDns,
        });
        if (ok) anyOk = true;
      }
      return anyOk;
    }

    final ok = await _postLuaInstanceWithCurrent(
      viewTags: ['lanMgrIpv4', 'localNetStatus', 'lanDhcp'],
      dataTags: ['localnet_lan_dhcp_lua.lua', 'lan_dhcp_lua.lua', 'localnet_dhcp_lua.lua'],
      overrides: {
        'IF_ACTION': 'Apply',
        'SerEnable': '1',
        'DnsServerSource': profile.blocksAdultContent ? '1' : '0',
        'ISP_DNS': profile.blocksAdultContent ? '0' : '1',
        'DNSServer1': profile.primaryDns,
        'DNSServer2': profile.secondaryDns,
      },
    );
    return ok;
  }


  @override
  Future<String> runDiagnostics() async {
    final buf = StringBuffer();
    buf.writeln('=== Hares Router Diagnostics ===');
    buf.writeln('Model: $_detectedModel | ClassicGCH: $_isClassicGch | TokenLen: ${_sessionToken.length}');

    String redact(String s) {
      var out = s.replaceAll(RegExp(r'<ParaName>(?:KeyPassphrase|WPAPassphrase|PreSharedKey|Password)</ParaName>\s*<ParaValue>.*?</ParaValue>', caseSensitive: false), '<ParaName>PASS</ParaName><ParaValue>***</ParaValue>');
      out = out.replaceAll(RegExp(r'\s+'), ' ').trim();
      return out.length > 350 ? '${out.substring(0, 350)}...' : out;
    }

    try {
      final home = await _dio.get<String>('/');
      final tags = RegExp(r'_tag=([a-zA-Z0-9_.\-]+)').allMatches(home.data ?? '').map((m) => m.group(1)!).toSet().take(25).toList();
      final menuIds = RegExp(r'id["\x27]?\s*:\s*["\x27]([a-zA-Z0-9_]+)["\x27]').allMatches(home.data ?? '').map((m) => m.group(1)!).toSet().take(30).toList();
      buf.writeln('HomeTags: ${tags.join(", ")}');
      buf.writeln('MenuIDs: ${menuIds.join(", ")}');
    } catch (e) {
      buf.writeln('HomeErr: $e');
    }

    final checks = <String, List<String>>{
      'localNetStatus': ['wlan_wlanstatus_lua.lua', 'accessdev_landevs_lua.lua'],
      'wlanBasic': ['wlan_wlanbasiconoff_lua.lua', 'wlan_wlanbasicadconf_lua.lua', 'wlan_wlansssidconf_lua.lua'],
      'wlanMacFilter': ['wlan_macfilter_lua.lua'],
      'lanMgrIpv4': ['localnet_lan_dhcp_lua.lua'],
    };

    for (final entry in checks.entries) {
      await _preloadLuaView([entry.key]);
      for (final tag in entry.value) {
        try {
          final r = await _dio.get<String>(
            '/?_type=menuData&_tag=$tag',
            options: Options(headers: {'X-Requested-With': 'XMLHttpRequest', 'Referer': '$resolvedBaseUrl/'}),
          );
          buf.writeln('[$tag] (${r.statusCode}): ${redact(r.data ?? "")}');
        } catch (e) {
          buf.writeln('[$tag] ERR: $e');
        }
      }
    }
    return buf.toString();
  }

  @override
  Future<void> logout() async {
    try {
      await _dio.post('/?_type=loginData&_tag=logout_entry', data: {'IF_LogOff': '1'});
    } catch (_) {}
  }


  Map<String, String> _extractXmlInstanceMap(String instanceXml) {
    final map = <String, String>{};
    final matches = RegExp(r'<ParaName>(.*?)</ParaName>\s*<ParaValue>(.*?)</ParaValue>', dotAll: true)
        .allMatches(instanceXml);
    for (final m in matches) {
      final k = (m.group(1) ?? '').trim();
      final v = (m.group(2) ?? '').trim();
      if (k.isNotEmpty) map[k] = v;
    }
    final instMatch = RegExp(r'<InstName>(.*?)</InstName>').firstMatch(instanceXml);
    if (instMatch != null && (instMatch.group(1) ?? '').isNotEmpty && !map.containsKey('_InstID')) {
      map['_InstID'] = instMatch.group(1)!.trim();
    }
    return map;
  }

  Future<bool> _postLuaInstanceWithCurrent({
    required List<String> viewTags,
    required List<String> dataTags,
    required Map<String, String> overrides,
    int instanceIndex = 0,
  }) async {
    await _preloadLuaView(viewTags);
    for (final tag in dataTags) {
      try {
        final getRes = await _dio.get<String>(
          '/?_type=menuData&_tag=$tag',
          options: Options(headers: {'X-Requested-With': 'XMLHttpRequest', 'Referer': '$resolvedBaseUrl/'}),
        );
        final xml = getRes.data ?? '';
        final blocks = RegExp(r'<Instance>(.*?)</Instance>', dotAll: true).allMatches(xml).toList();
        final payload = <String, String>{};
        if (blocks.isNotEmpty && instanceIndex < blocks.length) {
          payload.addAll(_extractXmlInstanceMap(blocks[instanceIndex].group(1) ?? ''));
        }
        payload.addAll(overrides);
        payload['IF_ACTION'] = overrides['IF_ACTION'] ?? 'Apply';
        payload['_sessionTOKEN'] = _sessionToken;

        final postRes = await _dio.post<String>(
          '/?_type=menuData&_tag=$tag',
          data: payload,
          options: Options(
            contentType: Headers.formUrlEncodedContentType,
            headers: {
              'X-Requested-With': 'XMLHttpRequest',
              'Referer': '$resolvedBaseUrl/',
              'Origin': resolvedBaseUrl,
            },
          ),
        );
        final body = (postRes.data ?? '').toLowerCase();
        final hasErr = body.contains('sessiontimeout') ||
            body.contains('if_errorstr>fail') ||
            (body.contains('<if_errorstr>') && !body.contains('<if_errorstr>succ') && !body.contains('<if_errorstr></if_errorstr>'));
        if (postRes.statusCode == 200 && !hasErr) {
          return true;
        }
      } catch (_) {}
    }
    return false;
  }

  String? _extractXmlParam(String xml, String paramName) {
    final regex = RegExp('<ParaName>$paramName</ParaName>\\s*<ParaValue>(.*?)</ParaValue>');
    return regex.firstMatch(xml)?.group(1);
  }
}
