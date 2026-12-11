import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../services/permissions_service.dart';
import '../services/router_controller.dart';

class SetupGuideScreen extends StatefulWidget {
  const SetupGuideScreen({super.key});

  @override
  State<SetupGuideScreen> createState() => _SetupGuideScreenState();
}

class _SetupGuideScreenState extends State<SetupGuideScreen> {
  bool _runningDiag = false;
  String? _diagReport;

  Future<void> _runDiag(RouterController controller) async {
    setState(() {
      _runningDiag = true;
      _diagReport = null;
    });
    final report = await controller.runRouterDiagnostics();
    if (!mounted) return;
    setState(() {
      _runningDiag = false;
      _diagReport = report;
    });
  }

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<RouterController>();

    return Scaffold(
      appBar: AppBar(
        title: const Text('دليل الإعدادات والتشخيص', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Card(
            color: Color(0xFF10243E),
            child: Padding(
              padding: EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.info_outline, color: Color(0xFF00D2FF)),
                      SizedBox(width: 8),
                      Text('هل يحتاج الراوتر تفعيل إذن خاص؟', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                    ],
                  ),
                  SizedBox(height: 8),
                  Text(
                    'لا يوجد أي إعداد مخفي داخل الراوتر تحتاج لتفعيله لكي يتحكم التطبيق فيه. كل ما تحتاجه هو تطبيق الخطوات الأربع بالأسفل على هاتفك:',
                    style: TextStyle(fontSize: 13),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          const _GuideStepCard(
            step: '1',
            title: 'الاتصال بالواي فاي وإغلاق بيانات الهاتف',
            body: 'اتصل بشبكة الواي فاي المنزلية وأغلق بيانات الموبايل (4G/5G) أثناء إدارة الراوتر حتى تصل الأوامر إلى 192.168.1.1 مباشرة.',
          ),
          const _GuideStepCard(
            step: '2',
            title: 'إغلاق صفحة الراوتر من المتصفح',
            body: 'راوترات WE (مثل ZXHN H188A) تسمح بجلسة أدمن واحدة فقط في نفس الوقت. أغلق أي تبويب مفتوح على 192.168.1.1 في Chrome قبل الدخول من التطبيق.',
          ),
          const _GuideStepCard(
            step: '3',
            title: 'تفعيل صلاحيات الخلفية على شاومي (MIUI)',
            body: 'من إعدادات التطبيق في الهاتف: اختر «توفير البطارية» واجعلها «بدون قيود (No restrictions)»، وفعّل «التشغيل التلقائي (Autostart)» حتى يستمر التطبيق في المراقبة.',
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: () => PermissionsService.requestAll(),
                  icon: const Icon(Icons.verified_user),
                  label: const Text('طلب الصلاحيات الآن'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => PermissionsService.openSystemSettings(),
                  icon: const Icon(Icons.settings),
                  label: const Text('إعدادات الهاتف'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Row(
                    children: [
                      Icon(Icons.bug_report, color: Colors.amber),
                      SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'فحص وتشخيص استجابة الراوتر (لضبط الحظر وDNS 100%)',
                          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'إذا تعذر الحظر أو تعديل DNS على موديل راوترك، اضغط الزر بالأسفل لقراءة أسماء الحقول الحقيقية من الراوتر (يتم إخفاء كلمات المرور تلقائياً).',
                    style: TextStyle(fontSize: 12),
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.tonalIcon(
                      onPressed: _runningDiag ? null : () => _runDiag(controller),
                      icon: _runningDiag
                          ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                          : const Icon(Icons.analytics_outlined),
                      label: Text(_runningDiag ? 'جاري فحص استجابة الراوتر...' : 'تشغيل فحص الراوتر'),
                    ),
                  ),
                  if (_diagReport != null) ...[
                    const SizedBox(height: 12),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Colors.black38,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: SelectableText(
                        _diagReport!,
                        textDirection: TextDirection.ltr,
                        style: const TextStyle(fontSize: 11, fontFamily: 'monospace'),
                      ),
                    ),
                    const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        onPressed: () {
                          Clipboard.setData(ClipboardData(text: _diagReport!));
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('تم نسخ تقرير التشخيص — الصقه في المحادثة لنضبط موديلك بدقة 100%')),
                          );
                        },
                        icon: const Icon(Icons.copy),
                        label: const Text('نسخ تقرير التشخيص'),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _GuideStepCard extends StatelessWidget {
  final String step;
  final String title;
  final String body;

  const _GuideStepCard({required this.step, required this.title, required this.body});

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: const Color(0xFF00D2FF).withOpacity(0.18),
          child: Text(step, style: const TextStyle(color: Color(0xFF00D2FF), fontWeight: FontWeight.bold)),
        ),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(body, style: const TextStyle(fontSize: 12)),
        ),
      ),
    );
  }
}
