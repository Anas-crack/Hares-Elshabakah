enum RouterBrand {
  autoDetect('تحديد تلقائي (ذكي)'),
  weZte('راوتر WE - إصدارات ZTE (H168N / H188A / H108N)'),
  weHuawei('راوتر WE - إصدارات Huawei (HG630 / HG633 / DG8045 / DN8245V)'),
  zte('ZTE (كافة الإصدارات)'),
  huawei('Huawei (كافة الإصدارات)'),
  tpLink('TP-Link (Archer / TD-W)'),
  dLink('D-Link (DSL / DIR)'),
  demo('وضع التجربة (بدون راوتر فعلي)');

  final String arabicLabel;
  const RouterBrand(this.arabicLabel);
}

class RouterCredentials {
  final String ipAddress;
  final String username;
  final String password;
  final RouterBrand brand;

  const RouterCredentials({
    required this.ipAddress,
    required this.username,
    required this.password,
    required this.brand,
  });

  String get baseUrl {
    final trimmed = ipAddress.trim();
    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      return trimmed.endsWith('/') ? trimmed.substring(0, trimmed.length - 1) : trimmed;
    }
    return 'http://$trimmed';
  }
}

class ConnectedDevice {
  final String name;
  final String ipAddress;
  final String macAddress;
  final String band; // '2.4GHz', '5GHz', 'Ethernet (LAN)'
  final bool isBlocked;
  final double usedGb; // الاستهلاك الحالي بالجيجابايت
  final double? quotaGb; // الحد الأقصى المسموح بالجيجابايت (null = غير محدود)

  const ConnectedDevice({
    required this.name,
    required this.ipAddress,
    required this.macAddress,
    required this.band,
    this.isBlocked = false,
    this.usedGb = 0.0,
    this.quotaGb,
  });

  bool get isQuotaExceeded => quotaGb != null && quotaGb! > 0 && usedGb >= quotaGb!;

  double get quotaProgress {
    if (quotaGb == null || quotaGb! <= 0) return 0.0;
    return (usedGb / quotaGb!).clamp(0.0, 1.0);
  }

  ConnectedDevice copyWith({
    bool? isBlocked,
    double? usedGb,
    double? quotaGb,
    bool clearQuota = false,
  }) {
    return ConnectedDevice(
      name: name,
      ipAddress: ipAddress,
      macAddress: macAddress,
      band: band,
      isBlocked: isBlocked ?? this.isBlocked,
      usedGb: usedGb ?? this.usedGb,
      quotaGb: clearQuota ? null : (quotaGb ?? this.quotaGb),
    );
  }
}

class WifiBandConfig {
  final bool enabled;
  final String ssid;
  final String password;
  final int maxClients;

  const WifiBandConfig({
    required this.enabled,
    required this.ssid,
    required this.password,
    required this.maxClients,
  });

  WifiBandConfig copyWith({
    bool? enabled,
    String? ssid,
    String? password,
    int? maxClients,
  }) {
    return WifiBandConfig(
      enabled: enabled ?? this.enabled,
      ssid: ssid ?? this.ssid,
      password: password ?? this.password,
      maxClients: maxClients ?? this.maxClients,
    );
  }
}

class WifiConfig {
  final WifiBandConfig band24;
  final WifiBandConfig band5;

  const WifiConfig({
    required this.band24,
    required this.band5,
  });

  WifiConfig copyWith({
    WifiBandConfig? band24,
    WifiBandConfig? band5,
  }) {
    return WifiConfig(
      band24: band24 ?? this.band24,
      band5: band5 ?? this.band5,
    );
  }
}

class DnsFilterProfile {
  final String id;
  final String name;
  final String description;
  final String primaryDns;
  final String secondaryDns;
  final bool blocksAdultContent;

  const DnsFilterProfile({
    required this.id,
    required this.name,
    required this.description,
    required this.primaryDns,
    required this.secondaryDns,
    required this.blocksAdultContent,
  });

  static const List<DnsFilterProfile> presets = [
    DnsFilterProfile(
      id: 'cloudflare_family',
      name: 'Cloudflare Family (موصى به)',
      description: 'يحجب المواقع الإباحية والبرمجيات الخبيثة بسرعة عالية جداً',
      primaryDns: '1.1.1.3',
      secondaryDns: '1.0.0.3',
      blocksAdultContent: true,
    ),
    DnsFilterProfile(
      id: 'cleanbrowsing_adult',
      name: 'CleanBrowsing Adult Filter',
      description: 'حجب صارم للمحتوى الإباحي وتفعيل البحث الآمن في جوجل ويوتيوب',
      primaryDns: '185.228.168.10',
      secondaryDns: '185.228.169.11',
      blocksAdultContent: true,
    ),
    DnsFilterProfile(
      id: 'opendns_family',
      name: 'OpenDNS FamilyShield',
      description: 'حماية عائلية مستقرة من Cisco لحجب المحتوى غير اللائق',
      primaryDns: '208.67.222.123',
      secondaryDns: '208.67.220.123',
      blocksAdultContent: true,
    ),
    DnsFilterProfile(
      id: 'default_isp',
      name: 'الوضع الافتراضي (بدون تصفية)',
      description: 'استخدام خوادم مزود الخدمة الافتراضية (WE / Vodafone / Orange / Etisalat)',
      primaryDns: '0.0.0.0',
      secondaryDns: '0.0.0.0',
      blocksAdultContent: false,
    ),
  ];
}

class RouterStatus {
  final String modelName;
  final String routerIp;
  final List<ConnectedDevice> connectedDevices;
  final List<ConnectedDevice> blockedDevices;
  final WifiConfig wifiConfig;
  final DnsFilterProfile activeDnsProfile;

  const RouterStatus({
    required this.modelName,
    required this.routerIp,
    required this.connectedDevices,
    required this.blockedDevices,
    required this.wifiConfig,
    required this.activeDnsProfile,
  });
}
