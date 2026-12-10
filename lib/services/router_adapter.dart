import '../models/router_models.dart';
import 'adapters/dlink_adapter.dart';
import 'adapters/huawei_we_adapter.dart';
import 'adapters/tplink_adapter.dart';
import 'adapters/zte_we_adapter.dart';
import 'router_http_client.dart';

class RouterLoginResult {
  final bool success;
  final String? errorDetails;
  final bool allowBridgeFallback;

  const RouterLoginResult({
    required this.success,
    this.errorDetails,
    this.allowBridgeFallback = false,
  });
}

abstract class RouterAdapter {
  final RouterCredentials credentials;
  final String resolvedBaseUrl;

  RouterAdapter(this.credentials, this.resolvedBaseUrl);

  Future<RouterLoginResult> login();
  Future<RouterStatus> fetchStatus();
  Future<void> blockDeviceByMac(String macAddress, {String? deviceName});
  Future<void> unblockDeviceByMac(String macAddress);
  Future<void> updateWifiConfig(WifiConfig config);
  Future<void> applyDnsFilter(DnsFilterProfile profile);
  Future<void> logout();
}

class RouterAdapterFactory {
  static Future<({RouterAdapter adapter, RouterBrand detectedBrand})> create(RouterCredentials credentials) async {
    final probe = await RouterHttpClient.probeRouter(credentials.cleanIp);
    if (probe == null) {
      throw Exception(
        'لم يستجب الراوتر على العنوان ${credentials.cleanIp} عبر HTTP أو HTTPS.\nتأكد من اتصالك بشبكة الواي فاي المنزلية وإغلاق بيانات الهاتف (4G/5G) أثناء الاتصال بالراوتر.',
      );
    }

    RouterBrand resolvedBrand = credentials.brand;
    if (resolvedBrand == RouterBrand.autoDetect) {
      resolvedBrand = _classifyFromProbe(probe.html, probe.serverHeader);
    }

    final adapter = switch (resolvedBrand) {
      RouterBrand.weZte || RouterBrand.zte => ZteWeAdapter(credentials, probe.baseUrl),
      RouterBrand.weHuawei || RouterBrand.huawei => HuaweiWeAdapter(credentials, probe.baseUrl),
      RouterBrand.tpLink => TpLinkAdapter(credentials, probe.baseUrl),
      RouterBrand.dLink => DLinkAdapter(credentials, probe.baseUrl),
      RouterBrand.autoDetect => ZteWeAdapter(credentials, probe.baseUrl),
    };

    return (adapter: adapter, detectedBrand: resolvedBrand);
  }

  static RouterBrand _classifyFromProbe(String html, String serverHeader) {
    final body = html.toLowerCase();
    final srv = serverHeader.toLowerCase();

    if (body.contains('huawei') || body.contains('hg630') || body.contains('hg633') || body.contains('dg8045') || body.contains('dn8245') || body.contains('csrf_param')) {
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
