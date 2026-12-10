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
          'هل تريد طرد وحظر الجهاز "${device.name}" (${device.macAddress})؟\n\nلن يتمكن من الاتصال بالشبكة (واي فاي أو إيثرنت) مرة أخرى حتى لو كان يعرف كلمة المرور.',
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
      final ok = await context.read<RouterController>().blockDevice(device);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(ok ? 'تم حظر ${device.name} عبر MAC Filter بنجاح' : 'تعذر الحظر، تأكد من صلاحيات الراوتر')),
        );
      }
    }
  }

  Future<void> _showQuotaDialog(BuildContext context, ConnectedDevice device) async {
    final controller = TextEditingController(
      text: device.quotaGb != null ? device.quotaGb!.toStringAsFixed(1) : '',
    );

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('تحديد حصة الإنترنت — ${device.name}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'نوع الاتصال: ${device.band}\nالاستهلاك الحالي: ${device.usedGb.toStringAsFixed(2)} جيجابايت',
              style: TextStyle(fontSize: 13, color: Colors.blueGrey.shade200),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: controller,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              textDirection: TextDirection.ltr,
              decoration: const InputDecoration(
                labelText: 'الحد الأقصى بالجيجابايت (GB)',
                hintText: 'مثال: 5 أو 10 (اتركه فارغاً لإلغاء الحد)',
                suffixText: 'GB',
              ),
            ),
            const SizedBox(height: 10),
            Text(
              'عند انتهاء الحصة المحددة، يتم فصل وحظر الجهاز تلقائياً لمنع استهلاك أي بيانات إضافية.',
              style: TextStyle(fontSize: 12, color: Colors.amber.shade200),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () async {
              await context.read<RouterController>().setDeviceQuotaGb(device, null);
              if (ctx.mounted) Navigator.pop(ctx);
            },
            child: const Text('إلغاء الحد (مفتوح)'),
          ),
          FilledButton(
            onPressed: () async {
              final parsed = double.tryParse(controller.text.trim());
              await context.read<RouterController>().setDeviceQuotaGb(device, parsed);
              if (ctx.mounted) Navigator.pop(ctx);
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      parsed != null && parsed > 0
                          ? 'تم تحديد حصة ${device.name} بـ $parsed جيجابايت'
                          : 'تم جعل استهلاك ${device.name} غير محدود',
                    ),
                  ),
                );
              }
            },
            child: const Text('حفظ الحصة'),
          ),
        ],
      ),
    );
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
                _ConnectedDeviceList(
                  devices: status.connectedDevices,
                  onBlock: (d) => _confirmBlock(context, d),
                  onSetQuota: (d) => _showQuotaDialog(context, d),
                ),
                _BlockedDeviceList(
                  devices: status.blockedDevices,
                  onUnblock: (d) => controller.unblockDevice(d),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ConnectedDeviceList extends StatelessWidget {
  final List<ConnectedDevice> devices;
  final ValueChanged<ConnectedDevice> onBlock;
  final ValueChanged<ConnectedDevice> onSetQuota;

  const _ConnectedDeviceList({
    required this.devices,
    required this.onBlock,
    required this.onSetQuota,
  });

  @override
  Widget build(BuildContext context) {
    if (devices.isEmpty) {
      return Center(child: Text('لا توجد أجهزة متصلة حالياً', style: TextStyle(color: Colors.blueGrey.shade300)));
    }
    return ListView.separated(
      padding: const EdgeInsets.all(16),
      itemCount: devices.length,
      separatorBuilder: (_, __) => const SizedBox(height: 12),
      itemBuilder: (context, index) {
        final d = devices[index];
        final isEthernet = d.band.toLowerCase().contains('ethernet') || d.band.toLowerCase().contains('lan');
        return Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    CircleAvatar(
                      backgroundColor: const Color(0xFF00D2FF).withOpacity(0.15),
                      child: Icon(
                        isEthernet ? Icons.settings_ethernet : Icons.smartphone,
                        color: const Color(0xFF00D2FF),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(d.name, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                          const SizedBox(height: 2),
                          Text('IP: ${d.ipAddress}  •  ${d.band}', style: const TextStyle(fontSize: 12)),
                          Text('MAC: ${d.macAddress}', style: TextStyle(fontSize: 11, color: Colors.blueGrey.shade300)),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      d.quotaGb != null
                          ? 'الاستهلاك: ${d.usedGb.toStringAsFixed(1)} / ${d.quotaGb!.toStringAsFixed(1)} GB'
                          : 'الاستهلاك: ${d.usedGb.toStringAsFixed(1)} GB (غير محدود)',
                      style: TextStyle(
                        fontSize: 12,
                        color: d.quotaProgress > 0.85 ? Colors.amber : Colors.blueGrey.shade200,
                      ),
                    ),
                    if (d.quotaGb != null)
                      Text(
                        '${(d.quotaProgress * 100).round()}%',
                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFF00D2FF)),
                      ),
                  ],
                ),
                if (d.quotaGb != null) ...[
                  const SizedBox(height: 6),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: LinearProgressIndicator(
                      value: d.quotaProgress,
                      minHeight: 7,
                      backgroundColor: Colors.white.withOpacity(0.08),
                      color: d.quotaProgress > 0.85 ? Colors.redAccent : const Color(0xFF00E676),
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => onSetQuota(d),
                        icon: const Icon(Icons.data_usage, size: 18),
                        label: Text(d.quotaGb != null ? 'تعديل الحصة (GB)' : 'تحديد حصة (GB)'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.redAccent,
                          side: BorderSide(color: Colors.redAccent.withOpacity(0.5)),
                        ),
                        onPressed: () => onBlock(d),
                        icon: const Icon(Icons.block, size: 18),
                        label: const Text('حظر الجهاز'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _BlockedDeviceList extends StatelessWidget {
  final List<ConnectedDevice> devices;
  final ValueChanged<ConnectedDevice> onUnblock;

  const _BlockedDeviceList({
    required this.devices,
    required this.onUnblock,
  });

  @override
  Widget build(BuildContext context) {
    if (devices.isEmpty) {
      return Center(child: Text('قائمة الحظر فارغة', style: TextStyle(color: Colors.blueGrey.shade300)));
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
              backgroundColor: Colors.redAccent.withOpacity(0.15),
              child: const Icon(Icons.phonelink_erase, color: Colors.redAccent),
            ),
            title: Text(d.name, style: const TextStyle(fontWeight: FontWeight.bold)),
            subtitle: Text('MAC: ${d.macAddress}', style: TextStyle(fontSize: 12, color: Colors.blueGrey.shade300)),
            trailing: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: const Color(0xFF00E676),
                side: BorderSide(color: const Color(0xFF00E676).withOpacity(0.5)),
              ),
              onPressed: () => onUnblock(d),
              icon: const Icon(Icons.check_circle_outline, size: 18),
              label: const Text('فك الحظر'),
            ),
          ),
        );
      },
    );
  }
}
