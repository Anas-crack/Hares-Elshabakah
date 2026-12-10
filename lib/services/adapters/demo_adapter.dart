import '../../models/router_models.dart';
import '../router_adapter.dart';

/// وضع تجريبي تفاعلي لاختبار كل خصائص التطبيق بما فيها حصة الجيجابايت (Wi-Fi و Ethernet)
class DemoRouterAdapter extends RouterAdapter {
  DemoRouterAdapter(super.credentials);

  final List<ConnectedDevice> _connected = [
    const ConnectedDevice(
      name: 'Samsung Galaxy S24',
      ipAddress: '192.168.1.4',
      macAddress: 'A4:83:E7:2B:91:0F',
      band: '5GHz',
      usedGb: 2.4,
      quotaGb: 5.0,
    ),
    const ConnectedDevice(
      name: 'Desktop PC (كابل)',
      ipAddress: '192.168.1.6',
      macAddress: 'E0:D5:5E:19:4A:22',
      band: 'Ethernet (LAN)',
      usedGb: 8.7,
      quotaGb: 10.0,
    ),
    const ConnectedDevice(
      name: 'iPhone 15 Pro',
      ipAddress: '192.168.1.7',
      macAddress: 'BC:9F:EF:44:12:8A',
      band: '5GHz',
      usedGb: 1.2,
    ),
    const ConnectedDevice(
      name: 'Smart TV Living Room',
      ipAddress: '192.168.1.12',
      macAddress: '3C:A9:F4:88:21:6C',
      band: 'Ethernet (LAN)',
      usedGb: 4.5,
      quotaGb: 15.0,
    ),
    const ConnectedDevice(
      name: 'جهاز غير معروف',
      ipAddress: '192.168.1.23',
      macAddress: '70:5A:0F:9E:33:11',
      band: '2.4GHz',
      usedGb: 0.9,
      quotaGb: 1.0,
    ),
  ];

  final List<ConnectedDevice> _blocked = [
    const ConnectedDevice(
      name: 'جهاز محظور سابقاً',
      ipAddress: 'محظور',
      macAddress: 'F0:18:98:6D:42:AA',
      band: 'MAC Filter',
      isBlocked: true,
    ),
  ];

  WifiConfig _wifiConfig = const WifiConfig(
    band24: WifiBandConfig(enabled: true, ssid: 'Home_WE_2.4G', password: 'HomePassword@2026', maxClients: 16),
    band5: WifiBandConfig(enabled: true, ssid: 'Home_WE_5G', password: 'HomePassword@2026', maxClients: 16),
  );

  DnsFilterProfile _dnsProfile = DnsFilterProfile.presets.first;

  @override
  Future<bool> login() async {
    await Future.delayed(const Duration(milliseconds: 450));
    return true;
  }

  @override
  Future<RouterStatus> fetchStatus() async {
    await Future.delayed(const Duration(milliseconds: 250));
    return RouterStatus(
      modelName: 'WE ZTE H188A (وضع التجربة)',
      routerIp: credentials.ipAddress,
      connectedDevices: List.unmodifiable(_connected),
      blockedDevices: List.unmodifiable(_blocked),
      wifiConfig: _wifiConfig,
      activeDnsProfile: _dnsProfile,
    );
  }

  @override
  Future<void> blockDeviceByMac(String macAddress, {String? deviceName}) async {
    await Future.delayed(const Duration(milliseconds: 250));
    final idx = _connected.indexWhere((d) => d.macAddress == macAddress);
    if (idx != -1) {
      final dev = _connected.removeAt(idx);
      _blocked.add(dev.copyWith(isBlocked: true));
    }
  }

  @override
  Future<void> unblockDeviceByMac(String macAddress) async {
    await Future.delayed(const Duration(milliseconds: 250));
    _blocked.removeWhere((d) => d.macAddress == macAddress);
  }

  @override
  Future<void> updateWifiConfig(WifiConfig config) async {
    await Future.delayed(const Duration(milliseconds: 300));
    _wifiConfig = config;
  }

  @override
  Future<void> applyDnsFilter(DnsFilterProfile profile) async {
    await Future.delayed(const Duration(milliseconds: 300));
    _dnsProfile = profile;
  }

  @override
  Future<void> logout() async {}
}
