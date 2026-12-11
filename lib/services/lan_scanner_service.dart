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

  /// قراءة الاستهلاك الحقيقي لواجهة الواي فاي (wlan0) بالجيجابايت من نواة أندرويد
  static Future<double> getLocalWifiUsageGb() async {
    try {
      final file = File('/proc/net/dev');
      if (await file.exists()) {
        final lines = await file.readAsLines();
        for (final line in lines) {
          if (line.contains('wlan0:')) {
            final afterColon = line.split(':')[1].trim();
            final cols = afterColon.split(RegExp(r'\s+'));
            if (cols.length >= 9) {
              final rxBytes = double.tryParse(cols[0]) ?? 0;
              final txBytes = double.tryParse(cols[8]) ?? 0;
              return (rxBytes + txBytes) / (1024 * 1024 * 1024);
            }
          }
        }
      }
    } catch (_) {}
    return 0.0;
  }

  /// فحص الشبكة بالكامل عبر UDP Sweep + ARP + ip neigh لاكتشاف كل الموبايلات والأجهزة حتى المغلقة المنافذ
  static Future<List<ConnectedDevice>> scanLocalSubnet(String gatewayIp) async {
    final myIp = await getCurrentPhoneIp();
    final localUsageGb = await getLocalWifiUsageGb();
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
        usedGb: localUsageGb,
      );
    }

    // 1. إرسال حزم UDP خفيفة لكل عناوين الشبكة لإيقاظ جدول الـ ARP في أندرويد
    try {
      final udp = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      final payload = [0x00, 0x01];
      for (var i = 1; i <= 254; i++) {
        final ip = '$prefix.$i';
        try {
          udp.send(payload, InternetAddress(ip), 5353);
          udp.send(payload, InternetAddress(ip), 137);
        } catch (_) {}
      }
      await Future.delayed(const Duration(milliseconds: 450));
      udp.close();
    } catch (_) {}

    // 2. قراءة جدول الجيران (ip neigh) لاكتشاف كل الأجهزة الحقيقية وعناوين MAC الخاصة بها
    try {
      final res = await Process.run('ip', ['neigh']);
      final output = res.stdout.toString();
      for (final line in output.split('\n')) {
        final match = RegExp(r'^(\d+\.\d+\.\d+\.\d+)\s+dev\s+\S+\s+lladdr\s+([0-9a-fA-F:]{17})\s+(\S+)').firstMatch(line.trim());
        if (match != null) {
          final ip = match.group(1)!;
          final mac = match.group(2)!.toUpperCase();
          final state = (match.group(3) ?? '').toUpperCase();
          if (ip == gatewayIp || mac == '00:00:00:00:00:00' || state == 'FAILED') continue;
          found[ip] = ConnectedDevice(
            name: ip == myIp ? 'هذا الهاتف (جهازك الحالي)' : 'جهاز متصل ($ip)',
            ipAddress: ip,
            macAddress: mac,
            band: 'Wi-Fi / LAN',
            usedGb: ip == myIp ? localUsageGb : 0.0,
          );
        }
      }
    } catch (_) {}

    // 3. قراءة /proc/net/arp كبديل إضافي
    try {
      final arpFile = File('/proc/net/arp');
      if (await arpFile.exists()) {
        final lines = await arpFile.readAsLines();
        for (final line in lines.skip(1)) {
          final cols = line.trim().split(RegExp(r'\s+'));
          if (cols.length >= 4) {
            final ip = cols[0];
            final flags = cols[2];
            final mac = cols[3].toUpperCase();
            if (ip == gatewayIp || flags == '0x0' || mac == '00:00:00:00:00:00') continue;
            found[ip] = ConnectedDevice(
              name: ip == myIp ? 'هذا الهاتف (جهازك الحالي)' : 'جهاز متصل ($ip)',
              ipAddress: ip,
              macAddress: mac,
              band: 'Wi-Fi / LAN',
              usedGb: ip == myIp ? localUsageGb : 0.0,
            );
          }
        }
      }
    } catch (_) {}

    // 4. فحص ICMP Ping سريع لأول 40 عنوان (الأكثر شيوعاً في DHCP المنزلي)
    final pingFutures = <Future<void>>[];
    for (var i = 2; i <= 40; i++) {
      final ip = '$prefix.$i';
      if (ip == gatewayIp || found.containsKey(ip)) continue;
      pingFutures.add(_pingHost(ip).then((alive) {
        if (alive && !found.containsKey(ip)) {
          found[ip] = ConnectedDevice(
            name: 'جهاز متصل ($ip)',
            ipAddress: ip,
            macAddress: ip,
            band: 'Wi-Fi / LAN',
          );
        }
      }));
    }
    await Future.wait(pingFutures);

    return found.values.toList();
  }

  static Future<bool> _pingHost(String ip) async {
    try {
      final res = await Process.run('ping', ['-c', '1', '-W', '1', ip]);
      return res.exitCode == 0;
    } catch (_) {
      return false;
    }
  }
}
