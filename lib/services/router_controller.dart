import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/router_models.dart';
import 'router_adapter.dart';

class RouterController extends ChangeNotifier {
  RouterAdapter? _adapter;
  RouterStatus? _status;
  bool _isLoading = false;
  String? _errorMessage;

  RouterStatus? get status => _status;
  bool get isLoading => _isLoading;
  bool get isLoggedIn => _adapter != null && _status != null;
  String? get errorMessage => _errorMessage;

  Future<bool> login(RouterCredentials credentials, {bool rememberIp = true}) async {
    _setLoading(true);
    _errorMessage = null;
    try {
      final adapter = await RouterAdapterFactory.create(credentials);
      final ok = await adapter.login();
      if (!ok) {
        _errorMessage = 'فشل تسجيل الدخول. تأكد من عنوان IP واسم المستخدم وكلمة المرور الموجودة خلف الراوتر.';
        _setLoading(false);
        return false;
      }
      _adapter = adapter;
      _status = await adapter.fetchStatus();
      if (rememberIp) {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('last_router_ip', credentials.ipAddress);
        await prefs.setString('last_router_user', credentials.username);
      }
      _setLoading(false);
      return true;
    } catch (e) {
      _errorMessage = 'تعذر الاتصال بالراوتر (${credentials.ipAddress}). تأكد من اتصالك بشبكة الواي فاي المنزلية.';
      _setLoading(false);
      return false;
    }
  }

  Future<void> refreshStatus() async {
    if (_adapter == null) return;
    _setLoading(true);
    try {
      _status = await _adapter!.fetchStatus();
    } catch (_) {
      _errorMessage = 'حدث خطأ أثناء تحديث البيانات من الراوتر.';
    }
    _setLoading(false);
  }

  Future<void> blockDevice(ConnectedDevice device) async {
    if (_adapter == null) return;
    _setLoading(true);
    try {
      await _adapter!.blockDeviceByMac(device.macAddress, deviceName: device.name);
      _status = await _adapter!.fetchStatus();
    } catch (_) {
      _errorMessage = 'تعذر حظر الجهاز. تأكد من صلاحيات الأدمن.';
    }
    _setLoading(false);
  }

  Future<void> unblockDevice(ConnectedDevice device) async {
    if (_adapter == null) return;
    _setLoading(true);
    try {
      await _adapter!.unblockDeviceByMac(device.macAddress);
      _status = await _adapter!.fetchStatus();
    } catch (_) {
      _errorMessage = 'تعذر فك حظر الجهاز.';
    }
    _setLoading(false);
  }

  Future<bool> saveWifiConfig(WifiConfig config) async {
    if (_adapter == null) return false;
    _setLoading(true);
    try {
      await _adapter!.updateWifiConfig(config);
      _status = await _adapter!.fetchStatus();
      _setLoading(false);
      return true;
    } catch (_) {
      _errorMessage = 'تعذر حفظ إعدادات الواي فاي.';
      _setLoading(false);
      return false;
    }
  }

  Future<bool> setDnsFilter(DnsFilterProfile profile) async {
    if (_adapter == null) return false;
    _setLoading(true);
    try {
      await _adapter!.applyDnsFilter(profile);
      _status = await _adapter!.fetchStatus();
      _setLoading(false);
      return true;
    } catch (_) {
      _errorMessage = 'تعذر تطبيق فلتر الحماية على الراوتر.';
      _setLoading(false);
      return false;
    }
  }

  Future<void> logout() async {
    await _adapter?.logout();
    _adapter = null;
    _status = null;
    notifyListeners();
  }

  void _setLoading(bool value) {
    _isLoading = value;
    notifyListeners();
  }
}
