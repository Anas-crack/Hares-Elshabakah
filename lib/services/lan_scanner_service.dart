import 'dart:io';
import 'package:network_info_plus/network_info_plus.dart';
import '../models/router_models.dart';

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

  /// فحص سريع للأجهزة الحقيقية المتصلة على نفس الشبكة المحلية
  static Future<List<ConnectedDevice>> scanLocalSubnet(String gatewayIp) async {
    final parts = gatewayIp.split('.');
    if (parts.length != 4) return [];
    final prefix = '${parts[0]}.${parts[1]}.${parts[2]}';

    final found = <ConnectedDevice>[];
    const batchSize = 32;

    for (var start = 1; start <= 254; start += batchSize) {
      final end = (start + batchSize - 1).clamp(1, 254);
      final futures = <Future<void>>[];

      for (var i = start; i <= end; i++) {
        final ip = '$prefix.$i';
        if (ip == gatewayIp) continue;
        futures.add(_probeHost(ip).then((alive) {
          if (alive) {
            found.add(ConnectedDevice(
              name: 'جهاز على الشبكة ($ip)',
              ipAddress: ip,
              macAddress: 'يُقرأ من صفحة الراوتر',
              band: 'Wi-Fi / LAN',
            ));
          }
        }));
      }
      await Future.wait(futures);
    }

    return found;
  }

  static Future<bool> _probeHost(String ip) async {
    for (final port in [80, 443, 5353, 62078, 445]) {
      try {
        final socket = await Socket.connect(ip, port, timeout: const Duration(milliseconds: 140));
        socket.destroy();
        return true;
      } catch (_) {}
    }
    return false;
  }
}
