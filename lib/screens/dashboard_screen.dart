import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../services/router_controller.dart';

class DashboardScreen extends StatelessWidget {
  const DashboardScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<RouterController>();
    final status = controller.status;
    if (status == null) return const Center(child: CircularProgressIndicator());

    return RefreshIndicator(
      onRefresh: () => controller.refreshStatus(),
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
                        Text('IP الراوتر: ${status.routerIp}', style: TextStyle(color: Colors.blueGrey.shade200)),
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
            crossAxisCount: MediaQuery.of(context).size.width > 700 ? 4 : 2,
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
                title: 'شبكة 2.4GHz',
                value: status.wifiConfig.band24.enabled ? 'مفعلة' : 'متوقفة',
                icon: Icons.wifi,
                color: status.wifiConfig.band24.enabled ? const Color(0xFF00E676) : Colors.grey,
              ),
              _StatCard(
                title: 'شبكة 5GHz',
                value: status.wifiConfig.band5.enabled ? 'مفعلة' : 'متوقفة',
                icon: Icons.speed,
                color: status.wifiConfig.band5.enabled ? const Color(0xFF007BFF) : Colors.grey,
              ),
            ],
          ),
          const SizedBox(height: 14),
          Card(
            child: ListTile(
              contentPadding: const EdgeInsets.all(16),
              leading: Icon(
                status.activeDnsProfile.blocksAdultContent ? Icons.verified_user : Icons.gpp_maybe,
                color: status.activeDnsProfile.blocksAdultContent ? const Color(0xFF00E676) : Colors.amber,
                size: 34,
              ),
              title: const Text('حماية العائلة ومنع المحتوى الإباحي', style: TextStyle(fontWeight: FontWeight.bold)),
              subtitle: Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  status.activeDnsProfile.blocksAdultContent
                      ? 'مفعلة عبر ${status.activeDnsProfile.name} (${status.activeDnsProfile.primaryDns})'
                      : 'غير مفعلة حالياً — انتقل لتبويب الحماية لتفعيلها بضغطة زر',
                ),
              ),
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
                Text(value, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
                Text(title, style: TextStyle(fontSize: 12, color: Colors.blueGrey.shade200)),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
