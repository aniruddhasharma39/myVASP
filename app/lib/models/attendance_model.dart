class AttendanceRecord {
  final String id;
  final String userId;
  final DateTime punchTime;
  final String syncStatus;
  final bool isManual;
  final String? userName;
  final String? userEmail;
  final int? fingerprintId;

  AttendanceRecord({
    required this.id,
    required this.userId,
    required this.punchTime,
    required this.syncStatus,
    required this.isManual,
    this.userName,
    this.userEmail,
    this.fingerprintId,
  });

  factory AttendanceRecord.fromJson(Map<String, dynamic> json) {
    return AttendanceRecord(
      id: json['id'] ?? '',
      userId: json['user_id'] ?? '',
      punchTime: DateTime.tryParse(json['punch_time'] ?? '')?.toLocal() ?? DateTime.now(),
      syncStatus: json['sync_status'] ?? 'LIVE',
      isManual: json['is_manual'] ?? false,
      userName: json['user']?['name'],
      userEmail: json['user']?['email'],
      fingerprintId: json['user']?['fingerprint_id'],
    );
  }
}

