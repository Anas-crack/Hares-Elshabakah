import 'dart:io';
import 'package:network_info_plus/network_info_plus.dart';

class LanScannerService {
  static Future<String> detectGatewayIp() async {
    try {
      final info = NetworkInfo();
      final gw = await info.getWifiGatewayIP();
      if (gw != null && gw.isNotEmpty && gw != '0.0.0.0') {
        return gw;
      }
    } catch (_) {}
    return '192.168.1.1';
  }
}
