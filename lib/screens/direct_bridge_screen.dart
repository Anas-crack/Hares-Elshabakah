import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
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
  String? _loadError;

  @override
  void initState() {
    super.initState();
    final initialIp = widget.credentials.cleanIp.endsWith('.1') || widget.credentials.cleanIp.endsWith('.254')
        ? widget.credentials.cleanIp
        : '192.168.1.1';
    _urlController = TextEditingController(text: 'http://$initialIp');

    _webController = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(const Color(0xFF0A1424))
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageStarted: (url) {
            if (mounted) {
              setState(() {
                _isLoading = true;
                _loadError = null;
                if (url.startsWith('http')) {
                  _urlController.text = url;
                  _useHttps = url.startsWith('https://');
                }
              });
            }
          },
          onPageFinished: (_) {
            if (mounted) setState(() => _isLoading = false);
            _tryAutoFillLogin();
          },
          onWebResourceError: (err) {
            if (mounted && (err.isForMainFrame ?? true)) {
              setState(() {
                _isLoading = false;
                _loadError = err.description.isNotEmpty
                    ? err.description
                    : 'تعذر عرض الصفحة داخل المتصفح المدمج (قد يكون بسبب شهادة أمان HTTPS للراوتر).';
              });
            }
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
    setState(() {
      _loadError = null;
      _isLoading = true;
      _urlController.text = raw;
    });
    _webController.loadRequest(Uri.parse(raw));
  }

  Future<void> _openInExternalBrowser() async {
    var raw = _urlController.text.trim();
    if (raw.isEmpty) raw = 'http://192.168.1.1';
    if (!raw.startsWith('http://') && !raw.startsWith('https://')) {
      raw = 'http://$raw';
    }
    final uri = Uri.parse(raw);
    final launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!launched && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تعذر فتح المتصفح الخارجي — انسخ العنوان وافتحه في Chrome')),
      );
    }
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
    setState(() {
      _useHttps = !_useHttps;
      _loadError = null;
      _isLoading = true;
    });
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
        title: const Text('التحكم المباشر بالراوتر', style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
        actions: [
          IconButton(
            tooltip: 'فتح في متصفح الهاتف (Chrome)',
            icon: const Icon(Icons.open_in_browser),
            onPressed: _openInExternalBrowser,
          ),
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
      body: Column(
        children: [
          if (_isLoading) const LinearProgressIndicator(minHeight: 3),
          if (_loadError != null)
            Container(
              width: double.infinity,
              color: const Color(0xFF2B1818),
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(_loadError!, style: const TextStyle(fontSize: 13, color: Colors.white)),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: _openInExternalBrowser,
                          icon: const Icon(Icons.open_in_browser),
                          label: const Text('فتح في متصفح الهاتف (Chrome)'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton(
                        onPressed: _toggleProtocol,
                        child: Text(_useHttps ? 'تجربة HTTP' : 'تجربة HTTPS'),
                      ),
                    ],
                  ),
                ],
              ),
            )
          else
            Container(
              width: double.infinity,
              color: const Color(0xFF0E1D33),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: Row(
                children: [
                  const Expanded(
                    child: Text(
                      'لو الصفحة ظهرت بيضاء أو رفضت الدخول، افتحها في متصفح الهاتف:',
                      style: TextStyle(fontSize: 11, color: Colors.white70),
                    ),
                  ),
                  TextButton.icon(
                    onPressed: _openInExternalBrowser,
                    icon: const Icon(Icons.open_in_browser, size: 16),
                    label: const Text('فتح بالخارج', style: TextStyle(fontSize: 12)),
                  ),
                ],
              ),
            ),
          Expanded(
            child: WebViewWidget(controller: _webController),
          ),
        ],
      ),
    );
  }
}
