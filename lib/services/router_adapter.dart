import '../models/router_models.dart';
import 'adapters/dlink_adapter.dart';
import 'adapters/huawei_we_adapter.dart';
import 'adapters/tplink_adapter.dart';
import 'adapters/zte_we_adapter.dart';
import 'router_http_client.dart';

class RouterLoginResult {
  final bool success;
  final String? errorDetails;

  const RouterLoginResult({
    required this.success,
    this.errorDetails,
  });
}

abstract class RouterAdapter {
  final RouterCredentials credentials;
  final String resolvedBaseUrl;

  RouterAdapter(this.credentials, this.resolvedBaseUrl);

  Future<RouterLoginResult> login();
  Future<RouterStatus> fetchStatus();
  Future<bool> blockDeviceByMac(String macAddress, {String? deviceName});
  Future<bool> unblockDeviceByMac(String macAddress);
  Future<bool> updateWifiConfig(WifiConfig config);
  Future<bool> applyDnsFilter(DnsFilterProfile profile);
  Future<void> logout();
  Future<String> runDiagnostics() async => 'لا يوجد تقرير تشخيص متاح لهذا المحول.';
}

class RouterAdapterFactory {
  static RouterAdapter _build(RouterBrand brand, RouterCredentials credentials, String baseUrl) {
    return switch (brand) {
      RouterBrand.weZte || RouterBrand.zte => ZteWeAdapter(credentials, baseUrl),
      RouterBrand.weHuawei || RouterBrand.huawei => HuaweiWeAdapter(credentials, baseUrl),
      RouterBrand.tpLink => TpLinkAdapter(credentials, baseUrl),
      RouterBrand.dLink => DLinkAdapter(credentials, baseUrl),
      RouterBrand.autoDetect => ZteWeAdapter(credentials, baseUrl),
    };
  }

  static Future<({List<RouterAdapter> candidates, String pageTitle, String baseUrl})> createCandidates(
    RouterCredentials credentials,
  ) async {
    final probe = await RouterHttpClient.probeRouter(credentials.cleanIp);
    if (probe == null) {
      throw Exception(
        'لم يستجب الراوتر على العنوان ${credentials.cleanIp}.\nتأكد من اتصالك بشبكة الواي فاي المنزلية وإغلاق بيانات الهاتف (4G/5G).',
      );
    }

    final rawTitle = RegExp(r'<title[^>]*>(.*?)</title>', caseSensitive: false, dotAll: true)
            .firstMatch(probe.html)
            ?.group(1)
            ?.trim() ??
        '';
    final title = rawTitle.replaceAllMapped(RegExp(r'&#(\d+);'), (m) {
      final code = int.tryParse(m.group(1) ?? '');
      return code != null ? String.fromCharCode(code) : m.group(0)!;
    }).trim();

    if (credentials.brand != RouterBrand.autoDetect) {
      return (
        candidates: [_build(credentials.brand, credentials, probe.baseUrl)],
        pageTitle: title,
        baseUrl: probe.baseUrl,
      );
    }

    final primary = _classifyFromProbe(probe.html, probe.serverHeader);
    final orderedBrands = <RouterBrand>[
      primary,
      if (primary != RouterBrand.weZte) RouterBrand.weZte,
      if (primary != RouterBrand.weHuawei) RouterBrand.weHuawei,
      if (primary != RouterBrand.tpLink) RouterBrand.tpLink,
      if (primary != RouterBrand.dLink) RouterBrand.dLink,
    ];

    return (
      candidates: orderedBrands.map((b) => _build(b, credentials, probe.baseUrl)).toList(),
      pageTitle: title,
      baseUrl: probe.baseUrl,
    );
  }

  static Future<({RouterAdapter adapter, RouterBrand detectedBrand})> create(RouterCredentials credentials) async {
    final res = await createCandidates(credentials);
    return (adapter: res.candidates.first, detectedBrand: credentials.brand);
  }

  static RouterBrand _classifyFromProbe(String html, String serverHeader) {
    final body = html.toLowerCase();
    final srv = serverHeader.toLowerCase();

    if (body.contains('huawei') ||
        body.contains('hg630') ||
        body.contains('hg633') ||
        body.contains('dg8045') ||
        body.contains('dn8245') ||
        body.contains('csrf_param') ||
        body.contains('/html/index.html')) {
      return RouterBrand.weHuawei;
    }
    if (body.contains('tp-link') || body.contains('tplink') || srv.contains('tp-link')) {
      return RouterBrand.tpLink;
    }
    if (body.contains('d-link') || body.contains('dlink') || body.contains('dsl-2750')) {
      return RouterBrand.dLink;
    }
    return RouterBrand.weZte;
  }
}
