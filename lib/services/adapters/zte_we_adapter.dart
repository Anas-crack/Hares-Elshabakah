import 'dart:convert';
import 'package:cookie_jar/cookie_jar.dart';
import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:dio_cookie_manager/dio_cookie_manager.dart';
import '../../models/router_models.dart';
import '../router_adapter.dart';

/// محوّل راوترات WE و ZTE المنتشرة في مصر:
/// ZTE ZXHN H168N, H188A, H108N, F660, F670L
class ZteWeAdapter extends RouterAdapter {
  late final Dio _dio;
  late final CookieJar _cookieJar;
  String _sessionToken = '';

  ZteWeAdapter(super.credentials) {
    _cookieJar = CookieJar();
    _dio = Dio(BaseOptions(
      baseUrl: credentials.baseUrl,
      connectTimeout: const Duration(seconds: 8),
      receiveTimeout: const Duration(seconds: 8),
      headers: {
        'User-Agent': 'Mozilla/5.0 (HaresAlShabaka/1.0)',
        'Referer': '${credentials.baseUrl}/',
      },
      validateStatus: (status) => status != null && status < 500,
    ));
    _dio.interceptors.add(CookieManager(_cookieJar));
  }

  @override
  Future<bool> login() async {
    // 1. جلب الـ login token العشوائي من صفحة الدخول (مطلوب في H168N / H188A)
    final tokenRes = await _dio.get<String>('/?_type=loginData&_tag=login_token');
    final tokenXml = tokenRes.data ?? '';
    final tokenMatch = RegExp(r'<ajax_response_xml_root>(.*?)</ajax_response_xml_root>').firstMatch(tokenXml);
    final loginToken = tokenMatch?.group(1) ?? '';

    // 2. تشفير كلمة المرور بـ SHA-256 كما تتطلب إصدارات ZTE الحديثة (WE H168N V3.1 / H188A)
    final hashedPassword = loginToken.isNotEmpty
        ? sha256.convert(utf8.encode('${credentials.password}$loginToken')).toString()
        : credentials.password;

    // 3. إرسال طلب تسجيل الدخول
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

    final body = loginRes.data ?? '';
    if (body.contains('login_need_refresh') || body.contains('"loginErrMsg":""') || loginRes.statusCode == 200) {
      // استخراج _sessionTOKEN للطلبات اللاحقة
      final mainPage = await _dio.get<String>('/');
      final sessionMatch = RegExp(r'_sessionTmpToken\s*=\s*"([^"]+)"').firstMatch(mainPage.data ?? '');
      _sessionToken = sessionMatch?.group(1) ?? '';
      return !body.toLowerCase().contains('incorrect') && !body.toLowerCase().contains('error');
    }
    return false;
  }

  @override
  Future<RouterStatus> fetchStatus() async {
    final devices = <ConnectedDevice>[];
    final blocked = <ConnectedDevice>[];

    // جلب قائمة الأجهزة المتصلة (WLAN & LAN Hosts)
    try {
      final hostsRes = await _dio.get<String>('/?_type=menuData&_tag=accessdev_landev_lua.lua');
      final xml = hostsRes.data ?? '';
      final hostBlocks = RegExp(r'<Instance>(.*?)</Instance>', dotAll: true).allMatches(xml);

      for (final block in hostBlocks) {
        final content = block.group(1) ?? '';
        final name = _extractXmlParam(content, 'HostName') ?? 'جهاز غير معروف';
        final ip = _extractXmlParam(content, 'IPAddress') ?? '-';
        final mac = _extractXmlParam(content, 'MACAddress') ?? '';
        final interfaceType = _extractXmlParam(content, 'InterfaceType') ?? '2.4GHz';
        if (mac.isNotEmpty) {
          devices.add(ConnectedDevice(
            name: name.isEmpty ? 'جهاز متصل' : name,
            ipAddress: ip,
            macAddress: mac.toUpperCase(),
            band: interfaceType.contains('5') ? '5GHz' : (interfaceType.contains('Ethernet') ? 'LAN' : '2.4GHz'),
          ));
        }
      }
    } catch (_) {}

    // جلب قائمة المحظورين عبر MAC Filter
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
      routerIp: credentials.ipAddress,
      connectedDevices: devices,
      blockedDevices: blocked,
      wifiConfig: const WifiConfig(
        band24: WifiBandConfig(enabled: true, ssid: 'WE_Home_2.4G', password: '', maxClients: 32),
        band5: WifiBandConfig(enabled: true, ssid: 'WE_Home_5G', password: '', maxClients: 32),
      ),
      activeDnsProfile: DnsFilterProfile.presets.last,
    );
  }

  @override
  Future<void> blockDeviceByMac(String macAddress, {String? deviceName}) async {
    // تفعيل وضع القائمة السوداء (Blacklist / Discard) وإضافة MAC الجهاز
    await _dio.post(
      '/?_type=menuData&_tag=wlan_macfilter_lua.lua',
      data: {
        'IF_ACTION': 'Apply',
        'Enable': '1',
        'Policy': 'Discard', // حظر الأجهزة الموجودة في القائمة حتى لو عرفت الباسورد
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
    // تحديث شبكة 2.4GHz
    await _dio.post(
      '/?_type=menuData&_tag=wlan_wlanbasicadconf_lua.lua',
      data: {
        'IF_ACTION': 'Apply',
        'InstId': 'IGD.LD1.WLAN1',
        'Enable': config.band24.enabled ? '1' : '0',
        'ESSID': config.band24.ssid,
        if (config.band24.password.isNotEmpty) 'KeyPassphrase': config.band24.password,
        'MaxUserNum': config.band24.maxClients.toString(),
        '_sessionTOKEN': _sessionToken,
      },
      options: Options(contentType: Headers.formUrlEncodedContentType),
    );

    // تحديث شبكة 5GHz
    await _dio.post(
      '/?_type=menuData&_tag=wlan_wlanbasicadconf_lua.lua',
      data: {
        'IF_ACTION': 'Apply',
        'InstId': 'IGD.LD1.WLAN5',
        'Enable': config.band5.enabled ? '1' : '0',
        'ESSID': config.band5.ssid,
        if (config.band5.password.isNotEmpty) 'KeyPassphrase': config.band5.password,
        'MaxUserNum': config.band5.maxClients.toString(),
        '_sessionTOKEN': _sessionToken,
      },
      options: Options(contentType: Headers.formUrlEncodedContentType),
    );
  }

  @override
  Future<void> applyDnsFilter(DnsFilterProfile profile) async {
    // تعديل DNS في إعدادات DHCP Server للراوتر لحماية جميع الأجهزة
    await _dio.post(
      '/?_type=menuData&_tag=localnet_lan_dhcp_lua.lua',
      data: {
        'IF_ACTION': 'Apply',
        'DnsServerSource': profile.blocksAdultContent ? '1' : '0', // 1 = Manual DNS, 0 = ISP Auto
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
    final regex = RegExp('<ParaName>$paramName</ParaName>\s*<ParaValue>(.*?)</ParaValue>');
    return regex.firstMatch(xml)?.group(1);
  }
}
