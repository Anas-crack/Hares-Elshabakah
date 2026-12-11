import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../services/ota_update_service.dart';
import '../services/router_controller.dart';
import '../widgets/ota_update_dialog.dart';
import 'dashboard_screen.dart';
import 'devices_screen.dart';
import 'family_protection_screen.dart';
import 'login_screen.dart';
import 'rooms_screen.dart';
import 'wifi_settings_screen.dart';

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _index = 0;

  final List<Widget> _pages = const [
    DashboardScreen(),
    DevicesScreen(),
    RoomsScreen(),
    WifiSettingsScreen(),
    FamilyProtectionScreen(),
  ];

  final List<String> _titles = const [
    'لوحة التحكم',
    'الأجهزة والحصص',
    'غرف الفلاتر',
    'إعدادات الواي فاي',
    'حماية العائلة',
  ];

  void _showAboutDialog(BuildContext context) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Image.asset('assets/images/logo.png', width: 36, height: 36),
            ),
            const SizedBox(width: 10),
            const Text('حارس الشبكة'),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('الإصدار: v${RouterController.appVersion}'),
            const SizedBox(height: 6),
            const Text('تطوير: ${RouterController.developerName}', style: TextStyle(fontWeight: FontWeight.bold)),
            if (OtaUpdateService.isConfigured) ...[
              const SizedBox(height: 6),
              Text('مستودع التحديثات: ${OtaUpdateService.githubRepo}', style: const TextStyle(fontSize: 11)),
            ],
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: () {
                  Navigator.pop(ctx);
                  OtaUpdateDialog.checkAndPrompt(context, showNoUpdateMessage: true);
                },
                icon: const Icon(Icons.system_update),
                label: const Text('التحقق من التحديثات (OTA)'),
              ),
            ),
          ],
        ),
        actions: [
          FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('إغلاق')),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<RouterController>();

    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Image.asset('assets/images/logo.png', width: 32, height: 32),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'حارس الشبكة — ${_titles[_index]}',
                style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'تحديث البيانات',
            icon: controller.isLoading
                ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.refresh),
            onPressed: controller.isLoading ? null : () => controller.refreshStatus(),
          ),
          IconButton(
            tooltip: 'عن التطبيق والتحديثات',
            icon: const Icon(Icons.info_outline),
            onPressed: () => _showAboutDialog(context),
          ),
          IconButton(
            tooltip: 'تسجيل الخروج',
            icon: const Icon(Icons.logout),
            onPressed: () async {
              await controller.logout();
              if (context.mounted) {
                Navigator.of(context).pushReplacement(
                  MaterialPageRoute(builder: (_) => const LoginScreen()),
                );
              }
            },
          ),
        ],
      ),
      body: _pages[_index],
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() => _index = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.dashboard_outlined), selectedIcon: Icon(Icons.dashboard), label: 'الرئيسية'),
          NavigationDestination(icon: Icon(Icons.devices_outlined), selectedIcon: Icon(Icons.devices), label: 'الأجهزة'),
          NavigationDestination(icon: Icon(Icons.meeting_room_outlined), selectedIcon: Icon(Icons.meeting_room), label: 'الغرف'),
          NavigationDestination(icon: Icon(Icons.wifi_outlined), selectedIcon: Icon(Icons.wifi), label: 'الواي فاي'),
          NavigationDestination(icon: Icon(Icons.shield_outlined), selectedIcon: Icon(Icons.shield), label: 'الحماية'),
        ],
      ),
    );
  }
}
