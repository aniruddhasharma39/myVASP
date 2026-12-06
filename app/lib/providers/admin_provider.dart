import 'dart:async';
import 'package:flutter/foundation.dart';
import '../models/user_model.dart';
import '../models/attendance_model.dart';
import '../services/api_service.dart';

class AdminProvider with ChangeNotifier {
  final ApiService _apiService = ApiService();

  // Pending users
  List<UserModel> _pendingUsers = [];
  bool _isPendingLoading = false;
  String? _pendingError;

  // Unmapped users & All users
  List<UserModel> _allUsers = [];
  bool _isUsersLoading = false;
  String? _usersError;
  List<UserModel> _unmappedUsers = [];
  bool _isUnmappedLoading = false;
  String? _unmappedError;

  // Mapping state
  String? _activeMappingUserId;
  String _mappingStatus = 'idle'; // idle, waiting, success, failed, timed out
  String? _mappingReason;
  int? _mappedFingerprintId;
  Timer? _pollingTimer;

  // Master attendance
  List<AttendanceRecord> _masterRecords = [];
  bool _isMasterLoading = false;
  String? _masterError;
  String? _filterDate;
  String? _filterUserId;

  // Getters
  List<UserModel> get pendingUsers => _pendingUsers;
  bool get isPendingLoading => _isPendingLoading;
  String? get pendingError => _pendingError;

  List<UserModel> get allUsers => _allUsers;
  bool get isUsersLoading => _isUsersLoading;
  String? get usersError => _usersError;

  List<UserModel> get unmappedUsers => _unmappedUsers;
  bool get isUnmappedLoading => _isUnmappedLoading;
  String? get unmappedError => _unmappedError;

  String? get activeMappingUserId => _activeMappingUserId;
  String get mappingStatus => _mappingStatus;
  String? get mappingReason => _mappingReason;
  int? get mappedFingerprintId => _mappedFingerprintId;

  List<AttendanceRecord> get masterRecords => _masterRecords;
  bool get isMasterLoading => _isMasterLoading;
  String? get masterError => _masterError;
  String? get filterDate => _filterDate;
  String? get filterUserId => _filterUserId;

  // --- 1. Pending Users ---
  Future<void> fetchPendingUsers() async {
    _isPendingLoading = true;
    _pendingError = null;
    notifyListeners();

    try {
      final list = await _apiService.getPendingUsers();
      _pendingUsers = list.map((u) => UserModel.fromJson(u)).toList();
      _isPendingLoading = false;
      notifyListeners();
    } catch (e) {
      _isPendingLoading = false;
      _pendingError = e.toString();
      notifyListeners();
    }
  }

  Future<bool> updateUserStatus(String userId, String status) async {
    try {
      await _apiService.updateUserStatus(userId, status);
      // Remove from pending list locally
      _pendingUsers.removeWhere((u) => u.id == userId);
      notifyListeners();
      // If approved, refresh unmapped users
      if (status == 'ACCEPTED') {
        fetchUnmappedUsers();
      }
      return true;
    } catch (e) {
      _pendingError = e.toString();
      notifyListeners();
      return false;
    }
  }

  // --- 2. Users & Mapping ---
  Future<void> fetchUsers() async {
    _isUsersLoading = true;
    _usersError = null;
    notifyListeners();

    try {
      final list = await _apiService.getAllUsers();
      _allUsers = list.map((u) => UserModel.fromJson(u)).toList();
      _unmappedUsers = _allUsers.where((u) => u.fingerprintId == null).toList();
      _isUsersLoading = false;
      notifyListeners();
    } catch (e) {
      _isUsersLoading = false;
      _usersError = e.toString();
      notifyListeners();
    }
  }

  Future<void> unmapFingerprint(String userId) async {
    try {
      await _apiService.unmapUserFingerprint(userId);
      await fetchUsers();
    } catch (e) {
      _usersError = e.toString();
      notifyListeners();
    }
  }

  Future<void> fetchUnmappedUsers() async {
    await fetchUsers();
  }

  Future<void> startMapping(String userId) async {
    _activeMappingUserId = userId;
    _mappingStatus = 'waiting';
    _mappingReason = null;
    _mappedFingerprintId = null;
    notifyListeners();

    try {
      await _apiService.startEnrollment(userId);
      _startPolling(userId);
    } catch (e) {
      _mappingStatus = 'failed';
      _mappingReason = e.toString();
      notifyListeners();
    }
  }

  void _startPolling(String userId) {
    _pollingTimer?.cancel();
    _pollingTimer = Timer.periodic(const Duration(seconds: 3), (timer) async {
      try {
        final statusData = await _apiService.getEnrollmentStatus(userId);
        final status = statusData['status'];

        if (status == 'success') {
          timer.cancel();
          _mappingStatus = 'success';
          _mappedFingerprintId = statusData['fingerprint_id'];
          // Refresh users list
          fetchUsers();
          notifyListeners();
        } else if (status == 'failed') {
          timer.cancel();
          _mappingStatus = 'failed';
          _mappingReason = statusData['reason'] ?? 'Enrollment failed on device';
          notifyListeners();
        } else if (status == 'timed out') {
          timer.cancel();
          _mappingStatus = 'timed out';
          _mappingReason = 'Enrollment timed out after 2 minutes';
          notifyListeners();
        }
      } catch (err) {
        // Continue polling on transient network error
      }
    });
  }

  void resetMappingState() {
    _pollingTimer?.cancel();
    _activeMappingUserId = null;
    _mappingStatus = 'idle';
    _mappingReason = null;
    _mappedFingerprintId = null;
    notifyListeners();
  }

  // --- 3. Master Attendance ---
  Future<void> fetchMasterAttendance({String? date, String? userId}) async {
    _isMasterLoading = true;
    _masterError = null;
    _filterDate = date;
    _filterUserId = userId;
    notifyListeners();

    try {
      final data = await _apiService.getMasterAttendance(date: date, userId: userId);
      final recordsList = data['records'] as List<dynamic>? ?? [];
      _masterRecords = recordsList.map((r) => AttendanceRecord.fromJson(r)).toList();
      _isMasterLoading = false;
      notifyListeners();
    } catch (e) {
      _isMasterLoading = false;
      _masterError = e.toString();
      notifyListeners();
    }
  }

  void clearFilters() {
    _filterDate = null;
    _filterUserId = null;
    fetchMasterAttendance();
  }

  // --- 4. Month Config & Calendar Schedule ---
  Map<String, dynamic>? _monthConfig;
  bool _isMonthConfigLoading = false;
  String? _monthConfigError;

  Map<String, dynamic>? get monthConfig => _monthConfig;
  bool get isMonthConfigLoading => _isMonthConfigLoading;
  String? get monthConfigError => _monthConfigError;

  Future<void> fetchMonthConfig(int year, int month) async {
    _isMonthConfigLoading = true;
    _monthConfigError = null;
    notifyListeners();

    try {
      final data = await _apiService.getMonthConfig(year, month);
      _monthConfig = data;
      _isMonthConfigLoading = false;
      notifyListeners();
    } catch (e) {
      _isMonthConfigLoading = false;
      _monthConfigError = e.toString();
      notifyListeners();
    }
  }

  Future<bool> saveMonthConfig(Map<String, dynamic> configData) async {
    try {
      final updated = await _apiService.upsertMonthConfig(configData);
      _monthConfig = updated;
      notifyListeners();
      return true;
    } catch (e) {
      _monthConfigError = e.toString();
      notifyListeners();
      return false;
    }
  }

  // --- 5. Daily Attendance Report ---
  Map<String, dynamic>? _dailyReport;
  bool _isDailyReportLoading = false;
  String? _dailyReportError;
  String? _selectedDailyDate;

  Map<String, dynamic>? get dailyReport => _dailyReport;
  bool get isDailyReportLoading => _isDailyReportLoading;
  String? get dailyReportError => _dailyReportError;
  String? get selectedDailyDate => _selectedDailyDate;

  Future<void> fetchDailyReport({String? date}) async {
    _isDailyReportLoading = true;
    _dailyReportError = null;
    if (date != null) _selectedDailyDate = date;
    notifyListeners();

    try {
      final data = await _apiService.getDailyReport(date ?? _selectedDailyDate);
      _dailyReport = data;
      _isDailyReportLoading = false;
      notifyListeners();
    } catch (e) {
      _isDailyReportLoading = false;
      _dailyReportError = e.toString();
      notifyListeners();
    }
  }

  // --- 6. Monthly Salary Report ---
  Map<String, dynamic>? _salaryReport;
  bool _isSalaryLoading = false;
  String? _salaryError;

  Map<String, dynamic>? get salaryReport => _salaryReport;
  bool get isSalaryLoading => _isSalaryLoading;
  String? get salaryError => _salaryError;

  Future<void> fetchMonthlySalary(int year, int month) async {
    _isSalaryLoading = true;
    _salaryError = null;
    notifyListeners();

    try {
      final data = await _apiService.getMonthlySalary(year, month);
      _salaryReport = data;
      _isSalaryLoading = false;
      notifyListeners();
    } catch (e) {
      _isSalaryLoading = false;
      _salaryError = e.toString();
      notifyListeners();
    }
  }

  // --- 7. Live Activity Notifications ---
  List<dynamic> _notifications = [];
  bool _isNotificationsLoading = false;

  List<dynamic> get notifications => _notifications;
  bool get isNotificationsLoading => _isNotificationsLoading;

  Future<void> fetchNotifications() async {
    try {
      final list = await _apiService.getNotifications(limit: 50);
      _notifications = list;
      notifyListeners();
    } catch (_) {}
  }

  @override
  void dispose() {
    _pollingTimer?.cancel();
    super.dispose();
  }
}
