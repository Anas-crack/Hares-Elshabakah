import 'package:flutter/material.dart';
import '../models/router_models.dart';
import '../services/ota_update_service.dart';

class OtaUpdateDialog extends StatefulWidget {
  final OtaReleaseInfo release;

  const OtaUpdateDialog({super.key, required this.release});

  static Future<void> checkAndPrompt(BuildContext context, {bool showNoUpdateMessage = false}) async {
    try {
      final release = await OtaUpdateService.checkForUpdate();
      if (!context.mounted) return;

      if (release != null) {
        await showDialog<void>(
          context: context,
          barrierDismissible: false,
          builder: (_) => OtaUpdateDialog(release: release),
        );
      } else if (showNoUpdateMessage) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              OtaUpdateService.isConfigured
                  ? 'أنت تستخدم أحدث إصدار بالفعل (v${OtaUpdateService.currentVersion})'
                  : 'تم البناء محلياً — فعّل البناء عبر GitHub لتفعيل التحديث التلقائي OTA',
            ),
          ),
        );
      }
    } catch (_) {
      if (showNoUpdateMessage && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تعذر التحقق من التحديثات. تأكد من اتصالك بالإنترنت.')),
        );
      }
    }
  }

  @override
  State<OtaUpdateDialog> createState() => _OtaUpdateDialogState();
}

class _OtaUpdateDialogState extends State<OtaUpdateDialog> {
  bool _downloading = false;
  double _progress = 0.0;
  String? _error;

  Future<void> _startDownload() async {
    setState(() {
      _downloading = true;
      _error = null;
    });
    try {
      await OtaUpdateService.downloadAndInstall(
        widget.release,
        onProgress: (p) {
          if (mounted) setState(() => _progress = p);
        },
      );
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (mounted) {
        setState(() {
          _downloading = false;
          _error = 'فشل تحميل التحديث. تأكد من الاتصال بالإنترنت ومنح إذن تثبيت التطبيقات.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('تحديث جديد متاح (v${widget.release.latestVersion})'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'الإصدار الحالي: v${OtaUpdateService.currentVersion}',
            style: TextStyle(fontSize: 12, color: Colors.blueGrey.shade200),
          ),
          const SizedBox(height: 10),
          Text(widget.release.releaseNotes, style: const TextStyle(fontSize: 13)),
          if (_downloading) ...[
            const SizedBox(height: 16),
            LinearProgressIndicator(value: _progress > 0 ? _progress : null),
            const SizedBox(height: 6),
            Text('جاري التحميل... ${(_progress * 100).round()}%'),
          ],
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(_error!, style: const TextStyle(color: Colors.redAccent, fontSize: 12)),
          ],
        ],
      ),
      actions: [
        if (!_downloading)
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('لاحقاً')),
        FilledButton.icon(
          onPressed: _downloading ? null : _startDownload,
          icon: const Icon(Icons.system_update),
          label: const Text('تحميل وتثبيت الآن'),
        ),
      ],
    );
  }
}
