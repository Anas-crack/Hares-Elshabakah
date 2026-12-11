import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../models/router_models.dart';
import '../services/router_controller.dart';
import 'direct_bridge_screen.dart';

class RoomsScreen extends StatelessWidget {
  const RoomsScreen({super.key});

  IconData _roomIcon(String key) {
    switch (key) {
      case 'kids':
        return Icons.child_care;
      case 'guests':
        return Icons.people_outline;
      case 'work':
        return Icons.laptop_mac;
      default:
        return Icons.meeting_room_outlined;
    }
  }

  Future<void> _showCreateRoomDialog(BuildContext context, RouterController controller) async {
    final nameCtrl = TextEditingController();
    final quotaCtrl = TextEditingController();
    String selectedIcon = 'family';
    String selectedDns = 'cloudflare_family';

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) => AlertDialog(
          title: const Text('إنشاء غرفة فلاتر جديدة'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'اسم الغرفة (مثال: غرفة الأولاد)',
                    prefixIcon: Icon(Icons.meeting_room),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: quotaCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(
                    labelText: 'حصة الجيجات لكل جهاز (اختياري)',
                    hintText: 'مثال: 2.5',
                    prefixIcon: Icon(Icons.data_usage),
                  ),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  value: selectedDns,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'فلتر الحماية (DNS)'),
                  items: DnsFilterProfile.presets
                      .map((p) => DropdownMenuItem(value: p.id, child: Text(p.name, overflow: TextOverflow.ellipsis)))
                      .toList(),
                  onChanged: (v) => setState(() => selectedDns = v ?? selectedDns),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  children: [
                    ChoiceChip(
                      label: const Text('أطفال'),
                      selected: selectedIcon == 'kids',
                      onSelected: (_) => setState(() => selectedIcon = 'kids'),
                    ),
                    ChoiceChip(
                      label: const Text('ضيوف'),
                      selected: selectedIcon == 'guests',
                      onSelected: (_) => setState(() => selectedIcon = 'guests'),
                    ),
                    ChoiceChip(
                      label: const Text('عائلة'),
                      selected: selectedIcon == 'family',
                      onSelected: (_) => setState(() => selectedIcon = 'family'),
                    ),
                    ChoiceChip(
                      label: const Text('عمل'),
                      selected: selectedIcon == 'work',
                      onSelected: (_) => setState(() => selectedIcon = 'work'),
                    ),
                  ],
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
            FilledButton(
              onPressed: () async {
                final name = nameCtrl.text.trim();
                if (name.isEmpty) return;
                final q = double.tryParse(quotaCtrl.text.trim());
                await controller.addRoom(
                  FilterRoom(
                    id: 'room_${DateTime.now().millisecondsSinceEpoch}',
                    name: name,
                    iconKey: selectedIcon,
                    dnsProfileId: selectedDns,
                    quotaGb: (q != null && q > 0) ? q : null,
                  ),
                );
                if (ctx.mounted) Navigator.pop(ctx);
              },
              child: const Text('إنشاء'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showAssignDevicesSheet(
    BuildContext context,
    RouterController controller,
    FilterRoom room,
  ) async {
    final devices = controller.status?.connectedDevices ?? [];
    final selected = room.deviceMacs.toSet();

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) => Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('أجهزة ${room.name}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              if (devices.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 20),
                  child: Center(child: Text('لا توجد أجهزة متصلة حالياً لإضافتها.')),
                )
              else
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 340),
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: devices.length,
                    itemBuilder: (_, i) {
                      final d = devices[i];
                      final checked = selected.contains(d.macAddress.toUpperCase());
                      return CheckboxListTile(
                        value: checked,
                        title: Text(d.name),
                        subtitle: Text('${d.ipAddress} • ${d.macAddress}', style: const TextStyle(fontSize: 12)),
                        onChanged: (v) {
                          setState(() {
                            if (v == true) {
                              selected.add(d.macAddress.toUpperCase());
                            } else {
                              selected.remove(d.macAddress.toUpperCase());
                            }
                          });
                        },
                      );
                    },
                  ),
                ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: () async {
                    await controller.updateRoom(room.copyWith(deviceMacs: selected.toList()));
                    if (ctx.mounted) Navigator.pop(ctx);
                  },
                  icon: const Icon(Icons.check),
                  label: const Text('حفظ الأجهزة في الغرفة'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<RouterController>();
    final rooms = controller.rooms;

    return Scaffold(
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            color: const Color(0xFF10243E),
            child: const Padding(
              padding: EdgeInsets.all(14),
              child: Row(
                children: [
                  Icon(Icons.tune, color: Color(0xFF00D2FF), size: 30),
                  SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'اجمع الأجهزة داخل غرف مخصصة، وحدد لكل غرفة فلتر الحماية وحصة الجيجات وافصل النت عنها بضغطة واحدة.',
                      style: TextStyle(fontSize: 13),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          ...rooms.map((room) {
            final dns = DnsFilterProfile.byId(room.dnsProfileId);
            return Card(
              margin: const EdgeInsets.only(bottom: 14),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        CircleAvatar(
                          backgroundColor: room.isPaused
                              ? Colors.redAccent.withOpacity(0.2)
                              : const Color(0xFF00D2FF).withOpacity(0.18),
                          child: Icon(
                            _roomIcon(room.iconKey),
                            color: room.isPaused ? Colors.redAccent : const Color(0xFF00D2FF),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(room.name, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
                              Text(
                                '${room.deviceMacs.length} جهاز • ${room.quotaGb != null ? "حصة ${room.quotaGb} GB" : "بدون حد جيجات"}',
                                style: TextStyle(fontSize: 12, color: Colors.blueGrey.shade200),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: 'حذف الغرفة',
                          icon: const Icon(Icons.delete_outline, color: Colors.redAccent),
                          onPressed: () => controller.deleteRoom(room.id),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        FilterChip(
                          label: const Text('حظر الإباحية', style: TextStyle(fontSize: 12)),
                          selected: room.blockAdultContent,
                          onSelected: (v) => controller.updateRoom(
                            room.copyWith(
                              blockAdultContent: v,
                              dnsProfileId: v ? 'cloudflare_family' : 'default_isp',
                            ),
                          ),
                        ),
                        FilterChip(
                          label: const Text('حظر الإعلانات', style: TextStyle(fontSize: 12)),
                          selected: room.blockAdsAndTrackers,
                          onSelected: (v) => controller.updateRoom(
                            room.copyWith(
                              blockAdsAndTrackers: v,
                              dnsProfileId: v ? 'adguard_family' : room.dnsProfileId,
                            ),
                          ),
                        ),
                        FilterChip(
                          label: const Text('البحث الآمن', style: TextStyle(fontSize: 12)),
                          selected: room.safeSearch,
                          onSelected: (v) => controller.updateRoom(
                            room.copyWith(
                              safeSearch: v,
                              dnsProfileId: v ? 'cleanbrowsing_adult' : room.dnsProfileId,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'الفلتر المختار: ${dns.name} (${dns.primaryDns})',
                      style: const TextStyle(fontSize: 12, color: Color(0xFF00D2FF)),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () => _showAssignDevicesSheet(context, controller, room),
                            icon: const Icon(Icons.devices_other, size: 18),
                            label: const Text('الأجهزة'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: FilledButton.tonalIcon(
                            onPressed: () async {
                              final ok = await controller.applyRoomFiltersToRouter(room);
                              if (!context.mounted) return;
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    ok
                                        ? 'تم تطبيق فلاتر ${room.name} على الراوتر بنجاح'
                                        : 'لم يقبل الراوتر تعديل DNS تلقائياً — يمكنك تطبيقه من التحكم المباشر',
                                  ),
                                  action: (!ok && controller.lastCredentials != null)
                                      ? SnackBarAction(
                                          label: 'التحكم المباشر',
                                          onPressed: () {
                                            Navigator.of(context).push(
                                              MaterialPageRoute(
                                                builder: (_) => DirectBridgeScreen(
                                                  credentials: controller.lastCredentials!,
                                                ),
                                              ),
                                            );
                                          },
                                        )
                                      : null,
                                ),
                              );
                            },
                            icon: const Icon(Icons.shield, size: 18),
                            label: const Text('تطبيق الفلتر'),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: room.isPaused ? const Color(0xFF00E676) : Colors.redAccent,
                          foregroundColor: Colors.black,
                        ),
                        onPressed: room.deviceMacs.isEmpty
                            ? null
                            : () async {
                                final ok = await controller.toggleRoomPause(room);
                                if (!context.mounted) return;
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      ok
                                          ? (room.isPaused ? 'تم تشغيل الإنترنت لغرفة ${room.name}' : 'تم حظر أجهزة غرفة ${room.name}')
                                          : 'تعذر تطبيق الحظر التلقائي — جرب التحكم المباشر للراوتر',
                                    ),
                                  ),
                                );
                              },
                        icon: Icon(room.isPaused ? Icons.play_arrow : Icons.pause_circle_filled),
                        label: Text(room.isPaused ? 'تشغيل الإنترنت للغرفة' : 'إيقاف الإنترنت عن الغرفة بالكامل'),
                      ),
                    ),
                  ],
                ),
              ),
            );
          }),
          const SizedBox(height: 70),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _showCreateRoomDialog(context, controller),
        icon: const Icon(Icons.add),
        label: const Text('غرفة جديدة'),
      ),
    );
  }
}
