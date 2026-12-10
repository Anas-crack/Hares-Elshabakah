import 'package:network_info_plus/network_info_plus.dart';

class LanScannerService {
  /// يحدد عنوان الراوتر الحقيقي (غالباً .1) ويتجنب خطأ بعض أجهزة أندرويد التي ترجع IP الهاتف نفسه (.6 مثلاً)
  static Future<String> detectGatewayIp() async {
    try {
      final info = NetworkInfo();
      final wifiIp = (await info.getWifiIP() ?? '').trim();
      final gw = (await info.getWifiGatewayIP() ?? '').trim();

      // لو getWifiGatewayIP رجّع عنواناً صالحاً ومختلفاً عن IP الموبايل نفسه وينتهي بـ .1 أو .254
      if (gw.isNotEmpty &&
          gw != '0.0.0.0' &&
          gw != wifiIp &&
          (gw.endsWith('.1') || gw.endsWith('.254'))) {
        return gw;
      }

      // لو عرفنا IP الموبايل (مثل 192.168.1.6 أو 192.168.0.15) نستنتج الراوتر تلقائياً (.1)
      final parts = wifiIp.split('.');
      if (parts.length == 4 && parts[0] != '0') {
        return '${parts[0]}.${parts[1]}.${parts[2]}.1';
      }
    } catch (_) {}
    return '192.168.1.1';
  }
}
