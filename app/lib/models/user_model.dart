class UserModel {
  final String id;
  final String name;
  final String email;
  final String role;
  final String registrationStatus;
  final int? fingerprintId;
  final DateTime? acceptedAt;
  final DateTime? createdAt;
  final AttendanceStats? stats;

  UserModel({
    required this.id,
    required this.name,
    required this.email,
    required this.role,
    required this.registrationStatus,
    this.fingerprintId,
    this.acceptedAt,
    this.createdAt,
    this.stats,
  });

  factory UserModel.fromJson(Map<String, dynamic> json) {
    return UserModel(
      id: json['id'] ?? '',
      name: json['name'] ?? '',
      email: json['email'] ?? '',
      role: json['role'] ?? 'EMPLOYEE',
      registrationStatus: json['registration_status'] ?? 'PENDING',
      fingerprintId: json['fingerprint_id'],
      acceptedAt: json['accepted_at'] != null ? DateTime.tryParse(json['accepted_at']) : null,
      createdAt: json['created_at'] != null ? DateTime.tryParse(json['created_at']) : null,
      stats: json['attendance_stats'] != null ? AttendanceStats.fromJson(json['attendance_stats']) : null,
    );
  }
}

class AttendanceStats {
  final int year;
  final int month;
  final num workingDays;
  final num presentDays;
  final num absentDays;
  final num percentage;

  AttendanceStats({
    required this.year,
    required this.month,
    required this.workingDays,
    required this.presentDays,
    required this.absentDays,
    required this.percentage,
  });

  factory AttendanceStats.fromJson(Map<String, dynamic> json) {
    return AttendanceStats(
      year: json['year'] ?? 0,
      month: json['month'] ?? 0,
      workingDays: json['workingDays'] ?? 0,
      presentDays: json['presentDays'] ?? 0,
      absentDays: json['absentDays'] ?? 0,
      percentage: json['percentage'] ?? 0.0,
    );
  }
}

