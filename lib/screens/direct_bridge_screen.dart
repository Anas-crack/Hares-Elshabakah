import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:webview_flutter/webview_flutter.dart';
import '../models/router_models.dart';

class DirectBridgeScreen extends StatefulWidget {
  final RouterCredentials credentials;

  const DirectBridgeScreen({super.key, required this.credentials});

  @override
  State<DirectBridgeScreen> createState() => _DirectBridgeScreenState();
}

class _DirectBridgeScreenState extends State<DirectBridgeScreen> {
  late final WebViewController _webController;
  late final TextEditingController _urlController;
  bool _isLoading = true;
  bool _useHttps = false;

  @override
  void initState() {
    super.initState();
    final initialIp = widget.credentials.cleanIp.endsWith('.1') || widget.credentials.cleanIp.endsWith('.254')
        ? widget.credentials.cleanIp
        : '192.168.1.1';
    _urlController = TextEditingController(text: 'http://$initialIp');

    _webController = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageStarted: (url) {
            if (mounted) {
              setState(() {
                _isLoading = true;
                _urlController.text = url;
              });
            }
          },
          onPageFinished: (_) {
            if (mounted) setState(() => _isLoading = false);
            _tryAutoFillLogin();
          },
          onWebResourceError: (_) {
            if (mounted) setState(() => _isLoading = false);
          },
        ),
      )
      ..loadRequest(Uri.parse(_urlController.text));
  }

  void _navigateToInput() {
    var raw = _urlController.text.trim();
    if (raw.isEmpty) raw = '192.168.1.1';
    if (!raw.startsWith('http://') && !raw.startsWith('https://')) {
      raw = '${_useHttps ? 'https' : 'http'}://$raw';
    }
    _urlController.text = raw;
    _webController.loadRequest(Uri.parse(raw));
  }

  Future<void> _tryAutoFillLogin() async {
    final user = widget.credentials.username.replaceAll("'", "\\'");
    final pass = widget.credentials.password.replaceAll("'", "\\'");
    final js =
        "(function(){"
        "var u=document.querySelector('input[type=text],input[name*=user i],input[id*=user i],#Frm_Username');"
        "var p=document.querySelector('input[type=password],input[name*=pass i],input[id*=pass i],#Frm_Password');"
        "if(u&&!u.value){u.value='$user';u.dispatchEvent(new Event('input',{bubbles:true}));}"
        "if(p&&!p.value){p.value='$pass';p.dispatchEvent(new Event('input',{bubbles:true}));}"
        "})();";
    try {
      await _webController.runJavaScript(js);
    } catch (_) {}
  }

  void _toggleProtocol() {
    setState(() => _useHttps = !_useHttps);
    var raw = _urlController.text.trim().replaceFirst(RegExp(r'^https?://'), '');
    if (raw.isEmpty) raw = '192.168.1.1';
    _urlController.text = '${_useHttps ? 'https' : 'http'}://$raw';
    _webController.loadRequest(Uri.parse(_urlController.text));
  }

  @override
  void dispose() {
    _urlController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('التحكم المباشر بالراوتر', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
        actions: [
          IconButton(
            tooltip: 'تبديل HTTP / HTTPS',
            icon: Icon(_useHttps ? Icons.lock : Icons.lock_open),
            onPressed: _toggleProtocol,
          ),
          IconButton(
            tooltip: 'نسخ كلمة المرور',
            icon: const Icon(Icons.copy),
            onPressed: () {
              Clipboard.setData(ClipboardData(text: widget.credentials.password));
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('تم نسخ كلمة مرور الأدمن')),
              );
            },
          ),
          IconButton(
            tooltip: 'إعادة تحميل',
            icon: const Icon(Icons.refresh),
            onPressed: () => _webController.reload(),
          ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(54),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _urlController,
                    textDirection: TextDirection.ltr,
                    keyboardType: TextInputType.url,
                    onSubmitted: (_) => _navigateToInput(),
                    style: const TextStyle(fontSize: 13),
                    decoration: InputDecoration(
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      hintText: 'http://192.168.1.1',
                      suffixIcon: IconButton(
                        tooltip: 'إرجاع لـ 192.168.1.1',
                        icon: const Icon(Icons.restart_alt, size: 18),
                        onPressed: () {
                          _urlController.text = 'http://192.168.1.1';
                          _navigateToInput();
                        },
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: _navigateToInput,
                  style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10)),
                  child: const Text('فتح'),
                ),
              ],
            ),
          ),
        ),
      ),
      body: Stack(
        children: [
          WebViewWidget(controller: _webController),
          if (_isLoading) const LinearProgressIndicator(minHeight: 3),
        ],
      ),
    );
  }
}
