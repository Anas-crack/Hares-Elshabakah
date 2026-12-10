import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/router_models.dart';
import '../services/router_controller.dart';
import 'home_shell.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _ipController = TextEditingController(text: '192.168.1.1');
  final _userController = TextEditingController(text: 'admin');
  final _passController = TextEditingController();
  RouterBrand _selectedBrand = RouterBrand.autoDetect;
  bool _obscurePassword = true;

  @override
  void initState() {
    super.initState();
    _loadSavedPrefs();
  }

  Future<void> _loadSavedPrefs() async {
    final prefs = await SharedPreferences.getInstance();
    final savedIp = prefs.getString('last_router_ip');
    final savedUser = prefs.getString('last_router_user');
    if (savedIp != null && savedIp.isNotEmpty) _ipController.text = savedIp;
    if (savedUser != null && savedUser.isNotEmpty) _userController.text = savedUser;
  }

  Future<void> _submit({bool isDemo = false}) async {
    if (!isDemo && !(_formKey.currentState?.validate() ?? false)) return;

    final controller = context.read<RouterController>();
    final ok = await controller.login(
      RouterCredentials(
        ipAddress: _ipController.text.trim(),
        username: _userController.text.trim(),
        password: _passController.text,
        brand: isDemo ? RouterBrand.demo : _selectedBrand,
      ),
    );

    if (ok && mounted) {
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(builder: (_) => const HomeShell()),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<RouterController>();

    return Scaffold(
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Form(
                  key: _formKey,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(22),
                        child: Image.asset('assets/images/logo.png', width: 92, height: 92),
                      ),
                      const SizedBox(height: 16),
                      const Text(
                        'حارس الشبكة',
                        style: TextStyle(fontSize: 26, fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'أدخل بيانات الراوتر المكتوبة في ظهر الجهاز',
                        style: TextStyle(color: Colors.blueGrey.shade200, fontSize: 13),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 24),
                      TextFormField(
                        controller: _ipController,
                        textDirection: TextDirection.ltr,
                        decoration: const InputDecoration(
                          labelText: 'عنوان IP للراوتر',
                          hintText: '192.168.1.1',
                          prefixIcon: Icon(Icons.router_outlined),
                        ),
                        validator: (v) => (v == null || v.trim().isEmpty) ? 'أدخل عنوان IP' : null,
                      ),
                      const SizedBox(height: 14),
                      TextFormField(
                        controller: _userController,
                        textDirection: TextDirection.ltr,
                        decoration: const InputDecoration(
                          labelText: 'اسم المستخدم (Admin)',
                          hintText: 'admin',
                          prefixIcon: Icon(Icons.person_outline),
                        ),
                        validator: (v) => (v == null || v.trim().isEmpty) ? 'أدخل اسم المستخدم' : null,
                      ),
                      const SizedBox(height: 14),
                      TextFormField(
                        controller: _passController,
                        obscureText: _obscurePassword,
                        textDirection: TextDirection.ltr,
                        decoration: InputDecoration(
                          labelText: 'كلمة مرور الراوتر',
                          prefixIcon: const Icon(Icons.lock_outline),
                          suffixIcon: IconButton(
                            icon: Icon(_obscurePassword ? Icons.visibility_off : Icons.visibility),
                            onPressed: () => setState(() => _obscurePassword = !_obscurePassword),
                          ),
                        ),
                        validator: (v) => (v == null || v.isEmpty) ? 'أدخل كلمة المرور' : null,
                      ),
                      const SizedBox(height: 14),
                      DropdownButtonFormField<RouterBrand>(
                        value: _selectedBrand,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'نوع الراوتر',
                          prefixIcon: Icon(Icons.devices_other),
                        ),
                        items: RouterBrand.values
                            .where((b) => b != RouterBrand.demo)
                            .map((brand) => DropdownMenuItem(
                                  value: brand,
                                  child: Text(brand.arabicLabel, overflow: TextOverflow.ellipsis),
                                ))
                            .toList(),
                        onChanged: (val) {
                          if (val != null) setState(() => _selectedBrand = val);
                        },
                      ),
                      if (controller.errorMessage != null) ...[
                        const SizedBox(height: 14),
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: Colors.redAccent.withOpacity(0.15),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: Colors.redAccent.withOpacity(0.4)),
                          ),
                          child: Row(
                            children: [
                              const Icon(Icons.error_outline, color: Colors.redAccent),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(controller.errorMessage!, style: const TextStyle(fontSize: 13)),
                              ),
                            ],
                          ),
                        ),
                      ],
                      const SizedBox(height: 20),
                      SizedBox(
                        width: double.infinity,
                        height: 50,
                        child: FilledButton.icon(
                          onPressed: controller.isLoading ? null : () => _submit(),
                          icon: controller.isLoading
                              ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                              : const Icon(Icons.login),
                          label: const Text('اتصال بالراوتر', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextButton.icon(
                        onPressed: controller.isLoading ? null : () => _submit(isDemo: true),
                        icon: const Icon(Icons.science_outlined),
                        label: const Text('تجربة التطبيق الآن (وضع تجريبي بدون راوتر)'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
