import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../models/router_models.dart';
import '../services/permissions_service.dart';
import '../services/router_controller.dart';
import 'direct_bridge_screen.dart';
import 'setup_guide_screen.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  PermissionSummary? _permSummary;

  @override
  void initState() {
    super.initState();
    _loadPermissions();
  }

  Future<void> _loadPermissions() async {
    final s = await PermissionsService.checkAll();
    if (mounted) setState(() => _permSummary = s);
  }

  Future<void> _requestAllPermissions() async {
    final s = await PermissionsService.requestAll();
    if (!mounted) return;
    setState(() => _permSummary = s);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          s.allGranted
              ? 'تم تفعيل جميع صلاحيات النظام والخلفية بنجاح'
              : 'تم طلب الصلاحيات — يمكنك استكمال استثناء البطارية من دليل الإعدادات',
        ),
      ),
    );
  }

  String _activeBandsSummary(WifiConfig cfg) {
    final on24 = cfg.band24.enabled;
    final on5 = cfg.hasBand5Support && cfg.band5.enabled;
    if (on24 && on5) return '2.4GHz + 5GHz';
    if (on5) return '5GHz فقط';
    if (on24) return '2.4GHz فقط';
    return 'غير محدد';
  }

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<RouterController>();
    final status = controller.status;
    if (status == null) return const Center(child: CircularProgressIndicator());

    final allPermsOk = _permSummary?.allGranted ?? false;
    final activeBands = _activeBandsSummary(status.wifiConfig);

    return RefreshIndicator(
      onRefresh: () async {
        await controller.refreshStatus();
        await _loadPermissions();
      },
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: const Color(0xFF00D2FF).withOpacity(0.15),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: const Icon(Icons.router, color: Color(0xFF00D2FF), size: 32),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(status.modelName, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                        const SizedBox(height: 4),
                        Text(
                          status.wifiConfig.band24.ssid.isNotEmpty
                              ? 'الشبكة: ${status.wifiConfig.band24.ssid}'
                              : (status.wifiConfig.band5.ssid.isNotEmpty
                                  ? 'الشبكة: ${status.wifiConfig.band5.ssid}'
                                  : 'IP: ${status.routerIp}'),
                          style: TextStyle(color: Colors.blueGrey.shade200),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(
                      color: const Color(0xFF00E676).withOpacity(0.18),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: const Text('متصل', style: TextStyle(color: Color(0xFF00E676), fontWeight: FontWeight.bold)),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          GridView.count(
            crossAxisCount: 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 12,
            crossAxisSpacing: 12,
            childAspectRatio: 1.3,
            children: [
              _StatCard(
                title: 'الأجهزة المتصلة',
                value: '${status.connectedDevices.length}',
                icon: Icons.devices,
                color: const Color(0xFF00D2FF),
              ),
              _StatCard(
                title: 'الأجهزة المحظورة',
                value: '${status.blockedDevices.length}',
                icon: Icons.block,
                color: Colors.redAccent,
              ),
              _StatCard(
                title: 'النطاق النشط',
                value: activeBands,
                icon: Icons.wifi,
                color: const Color(0xFF00E676),
              ),
              _StatCard(
                title: 'غرف الفلاتر',
                value: '${controller.rooms.length}',
                icon: Icons.meeting_room,
                color: const Color(0xFF007BFF),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Card(
            color: allPermsOk ? const Color(0xFF0E2A22) : const Color(0xFF2A1F0E),
            child: ListTile(
              contentPadding: const EdgeInsets.all(14),
              leading: Icon(
                allPermsOk ? Icons.verified_user : Icons.security_update_warning,
                color: allPermsOk ? const Color(0xFF00E676) : Colors.amber,
                size: 32,
              ),
              title: Text(
                allPermsOk ? 'صلاحيات النظام والخلفية مفعلة' : 'تفعيل صلاحيات النظام والعمل في الخلفية',
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              subtitle: Text(
                allPermsOk
                    ? 'التطبيق محمي من الإغلاق التلقائي على شاومي/MIUI.'
                    : 'امنح التطبيق صلاحيات الشبكة واستثناء البطارية ليعمل بدون توقف.',
              ),
              trailing: allPermsOk
                  ? const Icon(Icons.check_circle, color: Color(0xFF00E676))
                  : FilledButton(
                      onPressed: _requestAllPermissions,
                      child: const Text('تفعيل'),
                    ),
            ),
          ),
          const SizedBox(height: 10),
          Card(
            child: ListTile(
              contentPadding: const EdgeInsets.all(14),
              leading: const Icon(Icons.menu_book_outlined, color: Colors.amber, size: 30),
              title: const Text('دليل الإعدادات وتشخيص الراوتر', style: TextStyle(fontWeight: FontWeight.bold)),
              subtitle: const Text('إرشادات التفعيل وفحص استجابة راوترك لضبط الحظر وDNS بدقة 100%'),
              trailing: const Icon(Icons.arrow_forward_ios, size: 16),
              onTap: () {
                Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const SetupGuideScreen()),
                );
              },
            ),
          ),
          const SizedBox(height: 10),
          if (controller.lastCredentials != null)
            Card(
              child: ListTile(
                contentPadding: const EdgeInsets.all(14),
                leading: const Icon(Icons.admin_panel_settings, color: Color(0xFF00D2FF), size: 32),
                title: const Text('لوحة التحكم المباشرة للراوتر', style: TextStyle(fontWeight: FontWeight.bold)),
                subtitle: const Text('افتح صفحة الراوتر داخل التطبيق أو في متصفح Chrome الخارجي'),
                trailing: const Icon(Icons.arrow_forward_ios, size: 16),
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => DirectBridgeScreen(credentials: controller.lastCredentials!),
                    ),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}

class _StatCard extends StatelessWidget {
  final String title;
  final String value;
  final IconData icon;
  final Color color;

  const _StatCard({
    required this.title,
    required this.value,
    required this.icon,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Icon(icon, color: color, size: 28),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(value, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                Text(title, style: TextStyle(fontSize: 12, color: Colors.blueGrey.shade200)),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
