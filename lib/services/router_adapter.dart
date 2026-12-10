import 'package:dio/dio.dart';
import '../models/router_models.dart';
import 'adapters/demo_adapter.dart';
import 'adapters/dlink_adapter.dart';
import 'adapters/huawei_we_adapter.dart';
import 'adapters/tplink_adapter.dart';
import 'adapters/zte_we_adapter.dart';

abstract class RouterAdapter {
  final RouterCredentials credentials;
  RouterAdapter(this.credentials);

  Future<bool> login();
  Future<RouterStatus> fetchStatus();
  Future<void> blockDeviceByMac(String macAddress, {String? deviceName});
  Future<void> unblockDeviceByMac(String macAddress);
  Future<void> updateWifiConfig(WifiConfig config);
  Future<void> applyDnsFilter(DnsFilterProfile profile);
  Future<void> logout();
}

class RouterAdapterFactory {
  static Future<RouterAdapter> create(RouterCredentials credentials) async {
    RouterBrand resolvedBrand = credentials.brand;

    if (resolvedBrand == RouterBrand.autoDetect) {
      resolvedBrand = await detectRouterBrand(credentials.baseUrl);
    }

    switch (resolvedBrand) {
      case RouterBrand.weZte:
      case RouterBrand.zte:
        return ZteWeAdapter(credentials);
      case RouterBrand.weHuawei:
      case RouterBrand.huawei:
        return HuaweiWeAdapter(credentials);
      case RouterBrand.tpLink:
        return TpLinkAdapter(credentials);
      case RouterBrand.dLink:
        return DLinkAdapter(credentials);
      case RouterBrand.demo:
      case RouterBrand.autoDetect:
        return DemoRouterAdapter(credentials);
    }
  }

  /// فحص الصفحة الرئيسية للراوتر لتحديد النوع تلقائياً
  static Future<RouterBrand> detectRouterBrand(String baseUrl) async {
    final dio = Dio(BaseOptions(
      connectTimeout: const Duration(seconds: 4),
      receiveTimeout: const Duration(seconds: 4),
      validateStatus: (_) => true,
    ));

    try {
      final res = await dio.get<String>(baseUrl);
      final body = (res.data ?? '').toLowerCase();
      final serverHeader = (res.headers.value('server') ?? '').toLowerCase();

      if (body.contains('zte') || body.contains('h168n') || body.contains('h188a') || body.contains('h108n') || body.contains('_sessiontoken')) {
        return RouterBrand.weZte;
      }
      if (body.contains('huawei') || body.contains('hg630') || body.contains('dg8045') || body.contains('dn8245') || body.contains('hirouter')) {
        return RouterBrand.weHuawei;
      }
      if (body.contains('tp-link') || body.contains('tplink') || serverHeader.contains('tp-link')) {
        return RouterBrand.tpLink;
      }
      if (body.contains('d-link') || body.contains('dlink') || body.contains('dsl-2750')) {
        return RouterBrand.dLink;
      }
    } catch (_) {
      // في حال عدم الاستجابة يرجع للخيار الافتراضي الأكثر انتشاراً في مصر
    }
    return RouterBrand.weZte;
  }
}
