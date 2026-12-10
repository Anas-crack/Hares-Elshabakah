import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/router_models.dart';
import 'ota_update_service.dart';
import 'router_adapter.dart';

class RouterController extends ChangeNotifier {
  static String get appVersion => OtaUpdateService.currentVersion;
  static const String developerName = 'أنس محمد (Anas Mohamed)';

  RouterAdapter? _adapter;
  RouterCredentials? _lastCredentials;
  RouterStatus? _status;
  bool _isLoading = false;
  String? _errorMessage;
  bool _bridgeFallbackAvailable = false;
  Map<String, double> _deviceQuotasGb = {};
  Timer? _quotaWatchTimer;

  RouterStatus? get status => _status;
  RouterCredentials? get lastCredentials => _lastCredentials;
  bool get isLoading => _isLoading;
  bool get isLoggedIn => _adapter != null && _status != null;
  String? get errorMessage => _errorMessage;
  bool get bridgeFallbackAvailable => _bridgeFallbackAvailable;

  Future<void> _loadSavedQuotas() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('device_quotas_gb');
    if (raw != null && raw.isNotEmpty) {
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      _deviceQuotasGb = decoded.map((k, v) => MapEntry(k, (v as num).toDouble()));
    }
  }

  Future<void> _saveQuotas() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('device_quotas_gb', jsonEncode(_deviceQuotasGb));
  }

  RouterStatus _mergeQuotasIntoStatus(RouterStatus raw) {
    final updatedConnected = raw.connectedDevices.map((d) {
      final savedQuota = _deviceQuotasGb[d.macAddress] ?? d.quotaGb;
      return d.copyWith(quotaGb: savedQuota);
    }).toList();

    return RouterStatus(
      modelName: raw.modelName,
      routerIp: raw.routerIp,
      resolvedBaseUrl: raw.resolvedBaseUrl,
      connectedDevices: updatedConnected,
      blockedDevices: raw.blockedDevices,
      wifiConfig: raw.wifiConfig,
      activeDnsProfile: raw.activeDnsProfile,
      isDirectBridgeRecommended: raw.isDirectBridgeRecommended,
    );
  }

  Future<void> _enforceQuotas() async {
    if (_adapter == null || _status == null) return;
    bool blockedAny = false;
    for (final device in _status!.connectedDevices) {
      if (device.isQuotaExceeded && !device.macAddress.contains('يُقرأ')) {
        await _adapter!.blockDeviceByMac(
          device.macAddress,
          deviceName: '${device.name} (انتهت الحصة)',
        );
        blockedAny = true;
      }
    }
    if (blockedAny) {
      final fresh = await _adapter!.fetchStatus();
      _status = _mergeQuotasIntoStatus(fresh);
      notifyListeners();
    }
  }

  void _startQuotaWatcher() {
    _quotaWatchTimer?.cancel();
    _quotaWatchTimer = Timer.periodic(const Duration(seconds: 45), (_) async {
      if (_adapter == null) return;
      try {
        final fresh = await _adapter!.fetchStatus();
        _status = _mergeQuotasIntoStatus(fresh);
        await _enforceQuotas();
        notifyListeners();
      } catch (_) {}
    });
  }

  Future<bool> login(RouterCredentials credentials, {bool rememberIp = true}) async {
    _setLoading(true);
    _errorMessage = null;
    _bridgeFallbackAvailable = false;
    _lastCredentials = credentials;

    try {
      await _loadSavedQuotas();
      final created = await RouterAdapterFactory.create(credentials);
      final loginResult = await created.adapter.login();

      if (!loginResult.success) {
        _errorMessage = loginResult.errorDetails ??
            'فشل تسجيل الدخول. تأكد من عنوان IP واسم المستخدم وكلمة المرور الموجودة خلف الراوتر.';
        _bridgeFallbackAvailable = loginResult.allowBridgeFallback;
        _setLoading(false);
        return false;
      }

      _adapter = created.adapter;
      final fresh = await created.adapter.fetchStatus();
      _status = _mergeQuotasIntoStatus(fresh);
      await _enforceQuotas();
      _startQuotaWatcher();

      if (rememberIp) {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('last_router_ip', credentials.cleanIp);
        await prefs.setString('last_router_user', credentials.username);
      }
      _setLoading(false);
      return true;
    } catch (e) {
      _errorMessage = e.toString().replaceFirst('Exception: ', '');
      _bridgeFallbackAvailable = true;
      _setLoading(false);
      return false;
    }
  }

  Future<void> refreshStatus() async {
    if (_adapter == null) return;
    _setLoading(true);
    try {
      final fresh = await _adapter!.fetchStatus();
      _status = _mergeQuotasIntoStatus(fresh);
      await _enforceQuotas();
    } catch (_) {
      _errorMessage = 'حدث خطأ أثناء تحديث البيانات من الراوتر.';
    }
    _setLoading(false);
  }

  Future<void> setDeviceQuotaGb(ConnectedDevice device, double? quotaGb) async {
    if (quotaGb == null || quotaGb <= 0) {
      _deviceQuotasGb.remove(device.macAddress);
    } else {
      _deviceQuotasGb[device.macAddress] = quotaGb;
    }
    await _saveQuotas();

    if (_status != null) {
      final updatedList = _status!.connectedDevices.map((d) {
        if (d.macAddress == device.macAddress) {
          return quotaGb == null || quotaGb <= 0
              ? d.copyWith(clearQuota: true)
              : d.copyWith(quotaGb: quotaGb);
        }
        return d;
      }).toList();

      _status = RouterStatus(
        modelName: _status!.modelName,
        routerIp: _status!.routerIp,
        resolvedBaseUrl: _status!.resolvedBaseUrl,
        connectedDevices: updatedList,
        blockedDevices: _status!.blockedDevices,
        wifiConfig: _status!.wifiConfig,
        activeDnsProfile: _status!.activeDnsProfile,
      );
      notifyListeners();
      await _enforceQuotas();
    }
  }

  Future<void> blockDevice(ConnectedDevice device) async {
    if (_adapter == null) return;
    _setLoading(true);
    try {
      await _adapter!.blockDeviceByMac(device.macAddress, deviceName: device.name);
      final fresh = await _adapter!.fetchStatus();
      _status = _mergeQuotasIntoStatus(fresh);
    } catch (_) {
      _errorMessage = 'تعذر حظر الجهاز تلقائياً. جرب حظره من تبويب "التحكم المباشر".';
    }
    _setLoading(false);
  }

  Future<void> unblockDevice(ConnectedDevice device) async {
    if (_adapter == null) return;
    _setLoading(true);
    try {
      await _adapter!.unblockDeviceByMac(device.macAddress);
      final fresh = await _adapter!.fetchStatus();
      _status = _mergeQuotasIntoStatus(fresh);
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
      final fresh = await _adapter!.fetchStatus();
      _status = _mergeQuotasIntoStatus(fresh);
      _setLoading(false);
      return true;
    } catch (_) {
      _errorMessage = 'تعذر حفظ إعدادات الواي فاي تلقائياً. يمكنك تعديلها من تبويب "التحكم المباشر".';
      _setLoading(false);
      return false;
    }
  }

  Future<bool> setDnsFilter(DnsFilterProfile profile) async {
    if (_adapter == null) return false;
    _setLoading(true);
    try {
      await _adapter!.applyDnsFilter(profile);
      final fresh = await _adapter!.fetchStatus();
      _status = _mergeQuotasIntoStatus(fresh);
      _setLoading(false);
      return true;
    } catch (_) {
      _errorMessage = 'تعذر تطبيق فلتر الحماية تلقائياً.';
      _setLoading(false);
      return false;
    }
  }

  Future<void> logout() async {
    _quotaWatchTimer?.cancel();
    await _adapter?.logout();
    _adapter = null;
    _status = null;
    notifyListeners();
  }

  void _setLoading(bool value) {
    _isLoading = value;
    notifyListeners();
  }

  @override
  void dispose() {
    _quotaWatchTimer?.cancel();
    super.dispose();
  }
}
