class UserProfile {
  const UserProfile({
    required this.id,
    required this.fullName,
    this.email,
    this.dpdpConsentAcceptedAt,
  });

  final String id;
  final String fullName;
  final String? email;
  final DateTime? dpdpConsentAcceptedAt;

  factory UserProfile.fromMap(Map<String, dynamic> map) {
    return UserProfile(
      id: map['id'] as String,
      fullName: (map['full_name'] as String?) ?? '',
      email: map['email'] as String?,
      dpdpConsentAcceptedAt: map['dpdp_consent_accepted_at'] != null
          ? DateTime.tryParse(map['dpdp_consent_accepted_at'] as String)
          : null,
    );
  }
}
