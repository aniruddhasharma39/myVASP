import 'package:flutter/foundation.dart';
import '../models/user_model.dart';
import '../models/attendance_model.dart';
import '../services/api_service.dart';

class EmployeeProvider with ChangeNotifier {
  final ApiService _apiService = ApiService();

  UserModel? _profile;
  List<AttendanceRecord> _attendanceRecords = [];
  bool _isLoading = false;
  String? _errorMessage;

  UserModel? get profile => _profile;
  List<AttendanceRecord> get attendanceRecords => _attendanceRecords;
  bool get isLoading => _isLoading;
  String? get errorMessage => _errorMessage;

  Future<void> fetchEmployeeData() async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      final profileData = await _apiService.getEmployeeProfile();
      _profile = UserModel.fromJson(profileData);

      final attendanceData = await _apiService.getEmployeeAttendance();
      final recordsList = attendanceData['records'] as List<dynamic>? ?? [];
      _attendanceRecords = recordsList.map((r) => AttendanceRecord.fromJson(r)).toList();

      _isLoading = false;
      notifyListeners();
    } catch (e) {
      _isLoading = false;
      _errorMessage = e.toString();
      notifyListeners();
    }
  }

  Future<void> refresh() async {
    await fetchEmployeeData();
  }
}

