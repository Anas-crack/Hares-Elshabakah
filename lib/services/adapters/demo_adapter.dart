import '../../models/router_models.dart';
import '../router_adapter.dart';

/// وضع تجريبي تفاعلي لاختبار كل خصائص التطبيق قبل الربط الفعلي بالراوتر
class DemoRouterAdapter extends RouterAdapter {
  DemoRouterAdapter(super.credentials);

  final List<ConnectedDevice> _connected = [
    const ConnectedDevice(name: 'Samsung Galaxy S24', ipAddress: '192.168.1.4', macAddress: 'A4:83:E7:2B:91:0F', band: '5GHz'),
    const ConnectedDevice(name: 'iPhone 15 Pro', ipAddress: '192.168.1.7', macAddress: 'BC:9F:EF:44:12:8A', band: '5GHz'),
    const ConnectedDevice(name: 'Smart TV Living Room', ipAddress: '192.168.1.12', macAddress: '3C:A9:F4:88:21:6C', band: '2.4GHz'),
    const ConnectedDevice(name: 'Laptop Dell XPS', ipAddress: '192.168.1.15', macAddress: 'D8:BB:C1:55:09:4E', band: '5GHz'),
    const ConnectedDevice(name: 'جهاز غير معروف', ipAddress: '192.168.1.23', macAddress: '70:5A:0F:9E:33:11', band: '2.4GHz'),
  ];

  final List<ConnectedDevice> _blocked = [
    const ConnectedDevice(name: 'جهاز محظور سابقاً', ipAddress: 'محظور', macAddress: 'F0:18:98:6D:42:AA', band: 'MAC Filter', isBlocked: true),
  ];

  WifiConfig _wifiConfig = const WifiConfig(
    band24: WifiBandConfig(enabled: true, ssid: 'Home_WE_2.4G', password: 'HomePassword@2026', maxClients: 16),
    band5: WifiBandConfig(enabled: true, ssid: 'Home_WE_5G', password: 'HomePassword@2026', maxClients: 16),
  );

  DnsFilterProfile _dnsProfile = DnsFilterProfile.presets.first;

  @override
  Future<bool> login() async {
    await Future.delayed(const Duration(milliseconds: 500));
    return true;
  }

  @override
  Future<RouterStatus> fetchStatus() async {
    await Future.delayed(const Duration(milliseconds: 300));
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
    await Future.delayed(const Duration(milliseconds: 300));
    final idx = _connected.indexWhere((d) => d.macAddress == macAddress);
    if (idx != -1) {
      final dev = _connected.removeAt(idx);
      _blocked.add(dev.copyWith(isBlocked: true));
    }
  }

  @override
  Future<void> unblockDeviceByMac(String macAddress) async {
    await Future.delayed(const Duration(milliseconds: 300));
    _blocked.removeWhere((d) => d.macAddress == macAddress);
  }

  @override
  Future<void> updateWifiConfig(WifiConfig config) async {
    await Future.delayed(const Duration(milliseconds: 350));
    _wifiConfig = config;
  }

  @override
  Future<void> applyDnsFilter(DnsFilterProfile profile) async {
    await Future.delayed(const Duration(milliseconds: 350));
    _dnsProfile = profile;
  }

  @override
  Future<void> logout() async {}
}
