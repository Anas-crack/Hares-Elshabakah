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
  Map<String, double> _deviceQuotasGb = {};
  List<FilterRoom> _rooms = FilterRoom.defaultRooms();
  Timer? _quotaWatchTimer;

  RouterStatus? get status => _status;
  RouterCredentials? get lastCredentials => _lastCredentials;
  List<FilterRoom> get rooms => List.unmodifiable(_rooms);
  bool get isLoading => _isLoading;
  bool get isLoggedIn => _adapter != null && _status != null;
  String? get errorMessage => _errorMessage;

  Future<void> _loadSavedQuotasAndRooms() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('device_quotas_gb');
    if (raw != null && raw.isNotEmpty) {
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      _deviceQuotasGb = decoded.map((k, v) => MapEntry(k, (v as num).toDouble()));
    }
    final rawRooms = prefs.getString('filter_rooms_v1');
    if (rawRooms != null && rawRooms.isNotEmpty) {
      final list = jsonDecode(rawRooms) as List<dynamic>;
      _rooms = list.map((e) => FilterRoom.fromJson(e as Map<String, dynamic>)).toList();
    } else {
      _rooms = FilterRoom.defaultRooms();
    }
  }

  Future<void> _saveQuotas() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('device_quotas_gb', jsonEncode(_deviceQuotasGb));
  }

  Future<void> _saveRooms() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('filter_rooms_v1', jsonEncode(_rooms.map((r) => r.toJson()).toList()));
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
      diagnosticNote: raw.diagnosticNote,
    );
  }

  Future<void> _enforceQuotas() async {
    if (_adapter == null || _status == null) return;
    bool blockedAny = false;
    for (final device in _status!.connectedDevices) {
      if (device.isQuotaExceeded) {
        final ok = await _adapter!.blockDeviceByMac(
          device.macAddress,
          deviceName: '${device.name} (انتهت الحصة)',
        );
        if (ok) blockedAny = true;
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
    _lastCredentials = credentials;

    try {
      await _loadSavedQuotasAndRooms();
      final bundle = await RouterAdapterFactory.createCandidates(credentials);

      RouterAdapter? matchedAdapter;
      String? lastErr;
      for (final candidate in bundle.candidates) {
        final res = await candidate.login();
        if (res.success) {
          matchedAdapter = candidate;
          break;
        }
        lastErr ??= res.errorDetails;
      }

      if (matchedAdapter == null) {
        final modelHint = bundle.pageTitle.isNotEmpty ? ' [الموديل: ${bundle.pageTitle}]' : '';
        _errorMessage = (lastErr ??
                'فشل تسجيل الدخول. تأكد من عنوان IP واسم المستخدم وكلمة المرور الموجودة خلف الراوتر.') +
            modelHint;
        _setLoading(false);
        return false;
      }

      _adapter = matchedAdapter;
      final fresh = await matchedAdapter.fetchStatus();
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

  Future<void> addRoom(FilterRoom room) async {
    _rooms = [..._rooms, room];
    await _saveRooms();
    notifyListeners();
  }

  Future<void> updateRoom(FilterRoom updated) async {
    _rooms = _rooms.map((r) => r.id == updated.id ? updated : r).toList();
    if (updated.quotaGb != null && updated.quotaGb! > 0) {
      for (final mac in updated.deviceMacs) {
        _deviceQuotasGb[mac.toUpperCase()] = updated.quotaGb!;
      }
      await _saveQuotas();
    }
    await _saveRooms();
    if (_status != null) {
      _status = _mergeQuotasIntoStatus(_status!);
    }
    notifyListeners();
  }

  Future<void> deleteRoom(String roomId) async {
    _rooms = _rooms.where((r) => r.id != roomId).toList();
    await _saveRooms();
    notifyListeners();
  }

  Future<bool> toggleRoomPause(FilterRoom room) async {
    if (_adapter == null) return false;
    _setLoading(true);
    final shouldPause = !room.isPaused;
    var allOk = true;
    try {
      for (final mac in room.deviceMacs) {
        final ok = shouldPause
            ? await _adapter!.blockDeviceByMac(mac, deviceName: room.name)
            : await _adapter!.unblockDeviceByMac(mac);
        if (!ok) allOk = false;
      }
      await updateRoom(room.copyWith(isPaused: shouldPause));
      final fresh = await _adapter!.fetchStatus();
      _status = _mergeQuotasIntoStatus(fresh);
    } catch (_) {
      allOk = false;
    }
    _setLoading(false);
    return allOk;
  }

  Future<bool> applyRoomFiltersToRouter(FilterRoom room) async {
    if (_adapter == null) return false;
    _setLoading(true);
    var ok = false;
    try {
      // تطبيق حصة الجيجات على أجهزة الغرفة
      if (room.quotaGb != null && room.quotaGb! > 0) {
        for (final mac in room.deviceMacs) {
          _deviceQuotasGb[mac.toUpperCase()] = room.quotaGb!;
        }
        await _saveQuotas();
      }
      // تطبيق فلتر الـ DNS الخاص بالغرفة على الراوتر
      final dnsProfile = DnsFilterProfile.byId(room.dnsProfileId);
      ok = await _adapter!.applyDnsFilter(dnsProfile);
      final fresh = await _adapter!.fetchStatus();
      _status = _mergeQuotasIntoStatus(fresh);
      await _enforceQuotas();
    } catch (_) {
      ok = false;
    }
    _setLoading(false);
    return ok;
  }

  Future<bool> blockDevice(ConnectedDevice device) async {
    if (_adapter == null) return false;
    _setLoading(true);
    var ok = false;
    try {
      ok = await _adapter!.blockDeviceByMac(device.macAddress, deviceName: device.name);
      final fresh = await _adapter!.fetchStatus();
      _status = _mergeQuotasIntoStatus(fresh);
    } catch (_) {
      _errorMessage = 'تعذر حظر الجهاز.';
    }
    _setLoading(false);
    return ok;
  }

  Future<bool> unblockDevice(ConnectedDevice device) async {
    if (_adapter == null) return false;
    _setLoading(true);
    var ok = false;
    try {
      ok = await _adapter!.unblockDeviceByMac(device.macAddress);
      final fresh = await _adapter!.fetchStatus();
      _status = _mergeQuotasIntoStatus(fresh);
    } catch (_) {
      _errorMessage = 'تعذر فك حظر الجهاز.';
    }
    _setLoading(false);
    return ok;
  }

  Future<bool> saveWifiConfig(WifiConfig config) async {
    if (_adapter == null) return false;
    _setLoading(true);
    var ok = false;
    try {
      ok = await _adapter!.updateWifiConfig(config);
      final fresh = await _adapter!.fetchStatus();
      _status = _mergeQuotasIntoStatus(fresh);
    } catch (_) {
      _errorMessage = 'تعذر حفظ إعدادات الواي فاي.';
    }
    _setLoading(false);
    return ok;
  }

  Future<bool> setDnsFilter(DnsFilterProfile profile) async {
    if (_adapter == null) return false;
    _setLoading(true);
    var ok = false;
    try {
      ok = await _adapter!.applyDnsFilter(profile);
      final fresh = await _adapter!.fetchStatus();
      _status = _mergeQuotasIntoStatus(fresh);
    } catch (_) {
      _errorMessage = 'تعذر تطبيق فلتر الحماية.';
    }
    _setLoading(false);
    return ok;
  }

  Future<String> runRouterDiagnostics() async {
    if (_adapter == null) return 'غير متصل بالراوتر.';
    return _adapter!.runDiagnostics();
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
