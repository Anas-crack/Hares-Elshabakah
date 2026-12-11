enum RouterBrand {
  autoDetect('تحديد تلقائي (ذكي)'),
  weZte('راوتر WE - إصدارات ZTE (H168N / H188A / H108N)'),
  weHuawei('راوتر WE - إصدارات Huawei (HG630 / HG633 / DG8045 / DN8245V)'),
  zte('ZTE (كافة الإصدارات)'),
  huawei('Huawei (كافة الإصدارات)'),
  tpLink('TP-Link (Archer / TD-W)'),
  dLink('D-Link (DSL / DIR)');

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

  String get cleanIp {
    var s = ipAddress.trim();
    s = s.replaceFirst(RegExp(r'^https?://'), '');
    if (s.endsWith('/')) s = s.substring(0, s.length - 1);
    return s;
  }

  String get httpBaseUrl => 'http://$cleanIp';
  String get httpsBaseUrl => 'https://$cleanIp';
}

class ConnectedDevice {
  final String name;
  final String ipAddress;
  final String macAddress;
  final String band;
  final bool isBlocked;
  final double usedGb;
  final double? quotaGb;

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
}

class WifiConfig {
  final WifiBandConfig band24;
  final WifiBandConfig band5;
  final bool hasBand5Support;

  const WifiConfig({
    required this.band24,
    required this.band5,
    this.hasBand5Support = true,
  });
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

  static DnsFilterProfile byId(String id) {
    return presets.firstWhere((p) => p.id == id, orElse: () => presets.first);
  }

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
      id: 'adguard_family',
      name: 'AdGuard Family DNS',
      description: 'يحجب الإعلانات المزعجة والمحتوى الإباحي والمتتبعات معاً',
      primaryDns: '94.140.14.15',
      secondaryDns: '94.140.15.16',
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

class FilterRoom {
  final String id;
  final String name;
  final String iconKey;
  final List<String> deviceMacs;
  final String dnsProfileId;
  final double? quotaGb;
  final bool blockAdultContent;
  final bool blockAdsAndTrackers;
  final bool safeSearch;
  final bool isPaused;

  const FilterRoom({
    required this.id,
    required this.name,
    this.iconKey = 'family',
    this.deviceMacs = const [],
    this.dnsProfileId = 'cloudflare_family',
    this.quotaGb,
    this.blockAdultContent = true,
    this.blockAdsAndTrackers = false,
    this.safeSearch = true,
    this.isPaused = false,
  });

  static List<FilterRoom> defaultRooms() => const [
        FilterRoom(
          id: 'kids_room',
          name: 'غرفة الأطفال',
          iconKey: 'kids',
          dnsProfileId: 'cleanbrowsing_adult',
          quotaGb: 2.0,
          blockAdultContent: true,
          blockAdsAndTrackers: true,
          safeSearch: true,
        ),
        FilterRoom(
          id: 'guests_room',
          name: 'غرفة الضيوف',
          iconKey: 'guests',
          dnsProfileId: 'cloudflare_family',
          quotaGb: 1.0,
          blockAdultContent: true,
          blockAdsAndTrackers: false,
          safeSearch: false,
        ),
        FilterRoom(
          id: 'family_room',
          name: 'غرفة العائلة',
          iconKey: 'family',
          dnsProfileId: 'adguard_family',
          quotaGb: null,
          blockAdultContent: true,
          blockAdsAndTrackers: true,
          safeSearch: false,
        ),
      ];

  FilterRoom copyWith({
    String? name,
    String? iconKey,
    List<String>? deviceMacs,
    String? dnsProfileId,
    double? quotaGb,
    bool clearQuota = false,
    bool? blockAdultContent,
    bool? blockAdsAndTrackers,
    bool? safeSearch,
    bool? isPaused,
  }) {
    return FilterRoom(
      id: id,
      name: name ?? this.name,
      iconKey: iconKey ?? this.iconKey,
      deviceMacs: deviceMacs ?? this.deviceMacs,
      dnsProfileId: dnsProfileId ?? this.dnsProfileId,
      quotaGb: clearQuota ? null : (quotaGb ?? this.quotaGb),
      blockAdultContent: blockAdultContent ?? this.blockAdultContent,
      blockAdsAndTrackers: blockAdsAndTrackers ?? this.blockAdsAndTrackers,
      safeSearch: safeSearch ?? this.safeSearch,
      isPaused: isPaused ?? this.isPaused,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'iconKey': iconKey,
        'deviceMacs': deviceMacs,
        'dnsProfileId': dnsProfileId,
        'quotaGb': quotaGb,
        'blockAdultContent': blockAdultContent,
        'blockAdsAndTrackers': blockAdsAndTrackers,
        'safeSearch': safeSearch,
        'isPaused': isPaused,
      };

  factory FilterRoom.fromJson(Map<String, dynamic> json) {
    return FilterRoom(
      id: json['id']?.toString() ?? '',
      name: json['name']?.toString() ?? 'غرفة تحكم',
      iconKey: json['iconKey']?.toString() ?? 'family',
      deviceMacs: (json['deviceMacs'] as List<dynamic>? ?? []).map((e) => e.toString().toUpperCase()).toList(),
      dnsProfileId: json['dnsProfileId']?.toString() ?? 'cloudflare_family',
      quotaGb: json['quotaGb'] == null ? null : (json['quotaGb'] as num).toDouble(),
      blockAdultContent: json['blockAdultContent'] as bool? ?? true,
      blockAdsAndTrackers: json['blockAdsAndTrackers'] as bool? ?? false,
      safeSearch: json['safeSearch'] as bool? ?? false,
      isPaused: json['isPaused'] as bool? ?? false,
    );
  }
}

class RouterStatus {
  final String modelName;
  final String routerIp;
  final String resolvedBaseUrl;
  final List<ConnectedDevice> connectedDevices;
  final List<ConnectedDevice> blockedDevices;
  final WifiConfig wifiConfig;
  final DnsFilterProfile activeDnsProfile;
  final String? diagnosticNote;

  const RouterStatus({
    required this.modelName,
    required this.routerIp,
    required this.resolvedBaseUrl,
    required this.connectedDevices,
    required this.blockedDevices,
    required this.wifiConfig,
    required this.activeDnsProfile,
    this.diagnosticNote,
  });
}

class OtaReleaseInfo {
  final String latestVersion;
  final String releaseNotes;
  final String downloadUrl;
  final String assetName;

  const OtaReleaseInfo({
    required this.latestVersion,
    required this.releaseNotes,
    required this.downloadUrl,
    required this.assetName,
  });
}
