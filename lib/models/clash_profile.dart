class ClashProfile {
  const ClashProfile({
    required this.id,
    required this.name,
    this.subscriptionUrl = '',
    this.rawYaml = '',
    this.lastUpdatedMs = 0,
    this.userInfo = '',
  });

  final String id;
  final String name;
  final String subscriptionUrl;
  final String rawYaml;
  final int lastUpdatedMs;
  final String userInfo;

  String get displayName => name.trim().isNotEmpty
      ? name.trim()
      : (subscriptionUrl.trim().isNotEmpty ? subscriptionUrl.trim() : 'Clash 配置');

  bool get hasConfig => rawYaml.trim().isNotEmpty;

  ClashProfile copyWith({
    String? id,
    String? name,
    String? subscriptionUrl,
    String? rawYaml,
    int? lastUpdatedMs,
    String? userInfo,
  }) {
    return ClashProfile(
      id: id ?? this.id,
      name: name ?? this.name,
      subscriptionUrl: subscriptionUrl ?? this.subscriptionUrl,
      rawYaml: rawYaml ?? this.rawYaml,
      lastUpdatedMs: lastUpdatedMs ?? this.lastUpdatedMs,
      userInfo: userInfo ?? this.userInfo,
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'id': id,
      'name': name,
      'subscriptionUrl': subscriptionUrl,
      'rawYaml': rawYaml,
      'lastUpdatedMs': lastUpdatedMs,
      'userInfo': userInfo,
    };
  }

  factory ClashProfile.fromJson(Map<String, dynamic> json) {
    return ClashProfile(
      id: (json['id'] as String?) ?? '',
      name: (json['name'] as String?) ?? '',
      subscriptionUrl: (json['subscriptionUrl'] as String?) ?? '',
      rawYaml: (json['rawYaml'] as String?) ?? '',
      lastUpdatedMs: (json['lastUpdatedMs'] as num?)?.toInt() ?? 0,
      userInfo: (json['userInfo'] as String?) ?? '',
    );
  }
}
