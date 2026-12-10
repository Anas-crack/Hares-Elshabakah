import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../models/router_models.dart';
import '../services/router_controller.dart';

class DevicesScreen extends StatelessWidget {
  const DevicesScreen({super.key});

  Future<void> _confirmBlock(BuildContext context, ConnectedDevice device) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('حظر الجهاز نهائياً'),
        content: Text(
          'هل تريد طرد وحظر الجهاز "${device.name}" (${device.macAddress})؟

لن يتمكن من الاتصال بالشبكة مرة أخرى حتى لو كان يعرف كلمة المرور.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.redAccent),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('حظر الآن'),
          ),
        ],
      ),
    );

    if (confirm == true && context.mounted) {
      await context.read<RouterController>().blockDevice(device);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('تم حظر ${device.name} عبر MAC Filter بنجاح')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<RouterController>();
    final status = controller.status;
    if (status == null) return const Center(child: CircularProgressIndicator());

    return DefaultTabController(
      length: 2,
      child: Column(
        children: [
          TabBar(
            tabs: [
              Tab(text: 'الأجهزة المتصلة (${status.connectedDevices.length})'),
              Tab(text: 'المحظورون (${status.blockedDevices.length})'),
            ],
          ),
          Expanded(
            child: TabBarView(
              children: [
                _DeviceList(
                  devices: status.connectedDevices,
                  emptyText: 'لا توجد أجهزة متصلة حالياً',
                  actionLabel: 'حظر',
                  actionIcon: Icons.block,
                  actionColor: Colors.redAccent,
                  onAction: (d) => _confirmBlock(context, d),
                ),
                _DeviceList(
                  devices: status.blockedDevices,
                  emptyText: 'قائمة الحظر فارغة',
                  actionLabel: 'فك الحظر',
                  actionIcon: Icons.check_circle_outline,
                  actionColor: const Color(0xFF00E676),
                  onAction: (d) => controller.unblockDevice(d),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _DeviceList extends StatelessWidget {
  final List<ConnectedDevice> devices;
  final String emptyText;
  final String actionLabel;
  final IconData actionIcon;
  final Color actionColor;
  final ValueChanged<ConnectedDevice> onAction;

  const _DeviceList({
    required this.devices,
    required this.emptyText,
    required this.actionLabel,
    required this.actionIcon,
    required this.actionColor,
    required this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    if (devices.isEmpty) {
      return Center(child: Text(emptyText, style: TextStyle(color: Colors.blueGrey.shade300)));
    }
    return ListView.separated(
      padding: const EdgeInsets.all(16),
      itemCount: devices.length,
      separatorBuilder: (_, __) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        final d = devices[index];
        return Card(
          child: ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            leading: CircleAvatar(
              backgroundColor: actionColor.withOpacity(0.15),
              child: Icon(d.isBlocked ? Icons.phonelink_erase : Icons.smartphone, color: actionColor),
            ),
            title: Text(d.name, style: const TextStyle(fontWeight: FontWeight.bold)),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(height: 4),
                Text('IP: ${d.ipAddress}  •  التردد: ${d.band}', style: const TextStyle(fontSize: 12)),
                Text('MAC: ${d.macAddress}', style: TextStyle(fontSize: 12, color: Colors.blueGrey.shade300)),
              ],
            ),
            trailing: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: actionColor,
                side: BorderSide(color: actionColor.withOpacity(0.5)),
              ),
              onPressed: () => onAction(d),
              icon: Icon(actionIcon, size: 18),
              label: Text(actionLabel),
            ),
          ),
        );
      },
    );
  }
}
