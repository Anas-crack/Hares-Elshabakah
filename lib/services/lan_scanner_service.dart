import 'dart:io';
import 'package:network_info_plus/network_info_plus.dart';
import '../models/router_models.dart';

class LanScannerService {
  static Future<String> detectGatewayIp() async {
    try {
      final info = NetworkInfo();
      final wifiIp = (await info.getWifiIP() ?? '').trim();
      final gw = (await info.getWifiGatewayIP() ?? '').trim();

      if (gw.isNotEmpty &&
          gw != '0.0.0.0' &&
          gw != wifiIp &&
          (gw.endsWith('.1') || gw.endsWith('.254'))) {
        return gw;
      }

      final parts = wifiIp.split('.');
      if (parts.length == 4 && parts[0] != '0') {
        return '${parts[0]}.${parts[1]}.${parts[2]}.1';
      }
    } catch (_) {}
    return '192.168.1.1';
  }

  static Future<String> getCurrentWifiSsid() async {
    try {
      final raw = await NetworkInfo().getWifiName();
      if (raw != null && raw.isNotEmpty && raw != '<unknown ssid>') {
        return raw.replaceAll('"', '').trim();
      }
    } catch (_) {}
    return '';
  }

  static Future<String> getCurrentPhoneIp() async {
    try {
      return (await NetworkInfo().getWifiIP() ?? '').trim();
    } catch (_) {
      return '';
    }
  }

  /// فحص الشبكة المحلية لاكتشاف الأجهزة الحقيقية المتصلة حالياً (بما فيها هاتفك الحالي)
  static Future<List<ConnectedDevice>> scanLocalSubnet(String gatewayIp) async {
    final myIp = await getCurrentPhoneIp();
    final parts = (myIp.isNotEmpty ? myIp : gatewayIp).split('.');
    if (parts.length != 4) return [];
    final prefix = '${parts[0]}.${parts[1]}.${parts[2]}';

    final found = <String, ConnectedDevice>{};

    if (myIp.isNotEmpty) {
      found[myIp] = ConnectedDevice(
        name: 'هذا الهاتف (جهازك الحالي)',
        ipAddress: myIp,
        macAddress: myIp,
        band: 'Wi-Fi',
      );
    }

    const batchSize = 32;
    for (var start = 2; start <= 254; start += batchSize) {
      final end = (start + batchSize - 1).clamp(2, 254);
      final futures = <Future<void>>[];

      for (var i = start; i <= end; i++) {
        final ip = '$prefix.$i';
        if (ip == gatewayIp || ip == myIp) continue;
        futures.add(_probeHost(ip).then((alive) {
          if (alive) {
            found[ip] = ConnectedDevice(
              name: 'جهاز متصل ($ip)',
              ipAddress: ip,
              macAddress: ip,
              band: 'Wi-Fi / LAN',
            );
          }
        }));
      }
      await Future.wait(futures);
    }

    return found.values.toList();
  }

  static Future<bool> _probeHost(String ip) async {
    for (final port in [80, 443, 5353, 62078, 8008, 445, 5555]) {
      try {
        final socket = await Socket.connect(ip, port, timeout: const Duration(milliseconds: 110));
        socket.destroy();
        return true;
      } catch (_) {}
    }
    return false;
  }
}
