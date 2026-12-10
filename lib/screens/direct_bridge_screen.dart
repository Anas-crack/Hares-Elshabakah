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
  bool _isLoading = true;
  bool _useHttps = false;

  @override
  void initState() {
    super.initState();
    _webController = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageStarted: (_) => setState(() => _isLoading = true),
          onPageFinished: (_) {
            setState(() => _isLoading = false);
            _tryAutoFillLogin();
          },
          onWebResourceError: (_) => setState(() => _isLoading = false),
        ),
      )
      ..loadRequest(Uri.parse(widget.credentials.httpBaseUrl));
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
    final url = _useHttps ? widget.credentials.httpsBaseUrl : widget.credentials.httpBaseUrl;
    _webController.loadRequest(Uri.parse(url));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('التحكم المباشر (${widget.credentials.cleanIp})', style: const TextStyle(fontSize: 16)),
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
      ),
      body: Stack(
        children: [
          WebViewWidget(controller: _webController),
          if (_isLoading)
            const LinearProgressIndicator(minHeight: 3),
        ],
      ),
    );
  }
}
