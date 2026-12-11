import 'package:permission_handler/permission_handler.dart';

class PermissionSummary {
  final bool locationGranted;
  final bool notificationGranted;
  final bool batteryOptimizationIgnored;

  const PermissionSummary({
    required this.locationGranted,
    required this.notificationGranted,
    required this.batteryOptimizationIgnored,
  });

  bool get allGranted => locationGranted && notificationGranted && batteryOptimizationIgnored;
}

class PermissionsService {
  static Future<PermissionSummary> checkAll() async {
    final loc = await Permission.locationWhenInUse.isGranted;
    final notif = await Permission.notification.isGranted;
    final batt = await Permission.ignoreBatteryOptimizations.isGranted;
    return PermissionSummary(
      locationGranted: loc,
      notificationGranted: notif,
      batteryOptimizationIgnored: batt,
    );
  }

  static Future<PermissionSummary> requestAll() async {
    await [
      Permission.locationWhenInUse,
      Permission.nearbyWifiDevices,
      Permission.notification,
    ].request();

    if (!await Permission.ignoreBatteryOptimizations.isGranted) {
      await Permission.ignoreBatteryOptimizations.request();
    }

    return checkAll();
  }

  static Future<void> openSystemSettings() async {
    await openAppSettings();
  }
}
