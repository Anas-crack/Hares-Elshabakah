import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../models/router_models.dart';
import '../services/router_controller.dart';
import 'direct_bridge_screen.dart';

class FamilyProtectionScreen extends StatelessWidget {
  const FamilyProtectionScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<RouterController>();
    final activeProfile = controller.status?.activeDnsProfile ?? DnsFilterProfile.presets.last;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          color: activeProfile.blocksAdultContent
              ? const Color(0xFF00E676).withOpacity(0.12)
              : Colors.amber.withOpacity(0.12),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Row(
              children: [
                Icon(
                  activeProfile.blocksAdultContent ? Icons.shield : Icons.shield_outlined,
                  size: 42,
                  color: activeProfile.blocksAdultContent ? const Color(0xFF00E676) : Colors.amber,
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        activeProfile.blocksAdultContent ? 'الحماية الأسرية مفعّلة' : 'الحماية الأسرية متوقفة',
                        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 4),
                      const Text(
                        'يتم تطبيق الحجب على مستوى الراوتر عبر خوادم DNS آمنة لحماية جميع الهواتف والتلفزيونات وأجهزة الكمبيوتر في المنزل تلقائياً.',
                        style: TextStyle(fontSize: 13),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        const Text('اختر مستوى الحماية (DNS Filter):', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
        const SizedBox(height: 10),
        ...DnsFilterProfile.presets.map((profile) {
          final isSelected = profile.id == activeProfile.id;
          return Card(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: BorderSide(
                color: isSelected ? const Color(0xFF00D2FF) : Colors.transparent,
                width: 1.5,
              ),
            ),
            child: RadioListTile<String>(
              value: profile.id,
              groupValue: activeProfile.id,
              onChanged: controller.isLoading
                  ? null
                  : (_) async {
                      final ok = await controller.setDnsFilter(profile);
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(ok
                                ? 'تم تفعيل ${profile.name} على الراوتر بنجاح'
                                : 'راوترك يتطلب تعديل DNS من التحكم المباشر'),
                            action: (!ok && controller.lastCredentials != null)
                                ? SnackBarAction(
                                    label: 'التحكم المباشر',
                                    onPressed: () {
                                      Navigator.of(context).push(
                                        MaterialPageRoute(builder: (_) => DirectBridgeScreen(credentials: controller.lastCredentials!)),
                                      );
                                    },
                                  )
                                : null,
                          ),
                        );
                      }
                    },
              title: Text(profile.name, style: const TextStyle(fontWeight: FontWeight.bold)),
              subtitle: Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(profile.description, style: const TextStyle(fontSize: 12)),
                    if (profile.blocksAdultContent)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          'DNS: ${profile.primaryDns}  |  ${profile.secondaryDns}',
                          style: const TextStyle(fontSize: 12, color: Color(0xFF00D2FF)),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          );
        }),
      ],
    );
  }
}
