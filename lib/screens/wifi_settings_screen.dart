import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../models/router_models.dart';
import '../services/router_controller.dart';
import 'direct_bridge_screen.dart';

class WifiSettingsScreen extends StatefulWidget {
  const WifiSettingsScreen({super.key});

  @override
  State<WifiSettingsScreen> createState() => _WifiSettingsScreenState();
}

class _WifiSettingsScreenState extends State<WifiSettingsScreen> {
  late bool _enable24;
  late TextEditingController _ssid24;
  late TextEditingController _pass24;
  late int _max24;

  late bool _enable5;
  late TextEditingController _ssid5;
  late TextEditingController _pass5;
  late int _max5;
  late bool _hasBand5;

  bool _showPass24 = false;
  bool _showPass5 = false;

  @override
  void initState() {
    super.initState();
    final cfg = context.read<RouterController>().status!.wifiConfig;
    _enable24 = cfg.band24.enabled;
    _ssid24 = TextEditingController(text: cfg.band24.ssid);
    _pass24 = TextEditingController(text: cfg.band24.password);
    _max24 = cfg.band24.maxClients;

    _hasBand5 = cfg.hasBand5Support;
    _enable5 = cfg.band5.enabled;
    _ssid5 = TextEditingController(text: cfg.band5.ssid);
    _pass5 = TextEditingController(text: cfg.band5.password);
    _max5 = cfg.band5.maxClients;
  }

  Future<void> _save() async {
    final controller = context.read<RouterController>();
    final ok = await controller.saveWifiConfig(
      WifiConfig(
        hasBand5Support: _hasBand5,
        band24: WifiBandConfig(
          enabled: _enable24,
          ssid: _ssid24.text.trim(),
          password: _pass24.text,
          maxClients: _max24,
        ),
        band5: WifiBandConfig(
          enabled: _enable5,
          ssid: _ssid5.text.trim(),
          password: _pass5.text,
          maxClients: _max5,
        ),
      ),
    );
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(ok ? 'تم تحديث إعدادات الواي فاي على الراوتر بنجاح!' : 'إصدار راوترك يمنع التعديل الخارجي — يمكنك التعديل من التحكم المباشر'),
          action: (!ok && controller.lastCredentials != null)
              ? SnackBarAction(
                  label: 'فتح التحكم المباشر',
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
  }

  @override
  Widget build(BuildContext context) {
    final isLoading = context.watch<RouterController>().isLoading;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _buildBandCard(
          title: 'شبكة 2.4 GHz (تغطية أوسع)',
          enabled: _enable24,
          onToggle: (v) => setState(() => _enable24 = v),
          ssidController: _ssid24,
          passController: _pass24,
          showPass: _showPass24,
          onTogglePass: () => setState(() => _showPass24 = !_showPass24),
          maxClients: _max24,
          onMaxChanged: (v) => setState(() => _max24 = v),
        ),
        if (_hasBand5) ...[
          const SizedBox(height: 16),
          _buildBandCard(
            title: 'شبكة 5 GHz (سرعة أعلى)',
            enabled: _enable5,
            onToggle: (v) => setState(() => _enable5 = v),
            ssidController: _ssid5,
            passController: _pass5,
            showPass: _showPass5,
            onTogglePass: () => setState(() => _showPass5 = !_showPass5),
            maxClients: _max5,
            onMaxChanged: (v) => setState(() => _max5 = v),
          ),
        ],
        const SizedBox(height: 20),
        SizedBox(
          height: 52,
          child: FilledButton.icon(
            onPressed: isLoading ? null : _save,
            icon: const Icon(Icons.save),
            label: const Text('حفظ وتطبيق التغييرات على الراوتر', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
          ),
        ),
      ],
    );
  }

  Widget _buildBandCard({
    required String title,
    required bool enabled,
    required ValueChanged<bool> onToggle,
    required TextEditingController ssidController,
    required TextEditingController passController,
    required bool showPass,
    required VoidCallback onTogglePass,
    required int maxClients,
    required ValueChanged<int> onMaxChanged,
  }) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
                Switch(value: enabled, onChanged: onToggle),
              ],
            ),
            if (enabled) ...[
              const SizedBox(height: 12),
              TextField(
                controller: ssidController,
                textDirection: TextDirection.ltr,
                decoration: const InputDecoration(
                  labelText: 'اسم الشبكة (SSID)',
                  prefixIcon: Icon(Icons.wifi),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: passController,
                obscureText: !showPass,
                textDirection: TextDirection.ltr,
                decoration: InputDecoration(
                  labelText: 'كلمة مرور الشبكة',
                  hintText: 'اتركه كما هو أو اكتب كلمة مرور جديدة',
                  prefixIcon: const Icon(Icons.password),
                  suffixIcon: IconButton(
                    icon: Icon(showPass ? Icons.visibility : Icons.visibility_off),
                    onPressed: onTogglePass,
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('الحد الأقصى للأجهزة المتصلة:'),
                  Text('$maxClients جهاز', style: const TextStyle(fontWeight: FontWeight.bold, color: Color(0xFF00D2FF))),
                ],
              ),
              Slider(
                value: maxClients.toDouble().clamp(1, 32),
                min: 1,
                max: 32,
                divisions: 31,
                label: '$maxClients',
                onChanged: (v) => onMaxChanged(v.round()),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
