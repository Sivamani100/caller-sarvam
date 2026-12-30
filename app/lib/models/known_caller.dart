class KnownCaller {
  const KnownCaller({
    required this.id,
    required this.userId,
    required this.phoneNumber,
    required this.name,
    this.notes,
  });

  final String id;
  final String userId;
  final String phoneNumber;
  final String name;
  final String? notes;

  factory KnownCaller.fromMap(Map<String, dynamic> map) {
    return KnownCaller(
      id: map['id'] as String,
      userId: map['user_id'] as String,
      phoneNumber: map['phone_number'] as String,
      name: map['name'] as String,
      notes: map['notes'] as String?,
    );
  }
}
