import 'package:flutter/material.dart';
import '../services/api_service.dart';

class WorkforceProvider extends ChangeNotifier {
  final ApiService _apiService = ApiService();

  Map<String, dynamic>? _todaySession;
  List<Map<String, dynamic>> _history = [];
  List<Map<String, dynamic>> _contributions = [];
  List<Map<String, dynamic>> _exceptions = [];
  List<Map<String, dynamic>> _notifications = [];

  bool _isLoading = false;
  String? _errorMessage;
  String? _checkoutErrorCode;

  Map<String, dynamic>? get todaySession => _todaySession;
  List<Map<String, dynamic>> get history => _history;
  List<Map<String, dynamic>> get contributions => _contributions;
  List<Map<String, dynamic>> get exceptions => _exceptions;
  List<Map<String, dynamic>> get notifications => _notifications;
  bool get isLoading => _isLoading;
  String? get errorMessage => _errorMessage;
  String? get checkoutErrorCode => _checkoutErrorCode;

  int get unreadNotificationsCount =>
      _notifications.where((n) => n['is_read'] != true).length;

  Future<void> fetchTodaySession() async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();
    try {
      final res = await _apiService.getTodaySession();
      _todaySession = res['session'] != null
          ? Map<String, dynamic>.from(res['session'] as Map)
          : null;
    } catch (e) {
      _errorMessage = e.toString().replaceAll('Exception: ', '');
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<bool> checkIn() async {
    _errorMessage = null;
    try {
      _todaySession = await _apiService.checkIn(source: 'WEB');
      notifyListeners();
      return true;
    } catch (e) {
      _errorMessage = e.toString().replaceAll('Exception: ', '');
      notifyListeners();
      return false;
    }
  }

  Future<bool> checkOut() async {
    _errorMessage = null;
    _checkoutErrorCode = null;
    try {
      _todaySession = await _apiService.checkOut();
      notifyListeners();
      return true;
    } catch (e) {
      final msg = e.toString().replaceAll('Exception: ', '');
      _errorMessage = msg;
      if (msg.toLowerCase().contains('contribution is pending')) {
        _checkoutErrorCode = 'CONTRIBUTION_REQUIRED';
      }
      await fetchTodaySession();
      return false;
    }
  }

  Future<void> fetchHistory(int year, int month, {String? userId}) async {
    try {
      final list = await _apiService.getAttendanceHistory(year, month, userId: userId);
      _history = list.map((e) => Map<String, dynamic>.from(e as Map)).toList();
      notifyListeners();
    } catch (_) {}
  }

  Future<bool> submitContribution(Map<String, dynamic> data) async {
    _errorMessage = null;
    try {
      await _apiService.submitDailyContribution(data);
      await Future.wait([fetchTodaySession(), fetchContributions()]);
      return true;
    } catch (e) {
      _errorMessage = e.toString().replaceAll('Exception: ', '');
      notifyListeners();
      return false;
    }
  }

  Future<void> fetchContributions({String? userId, String? projectId}) async {
    try {
      final list = await _apiService.getContributions(userId: userId, projectId: projectId);
      _contributions = list.map((e) => Map<String, dynamic>.from(e as Map)).toList();
      notifyListeners();
    } catch (_) {}
  }

  Future<bool> submitException(String exceptionType, String reason) async {
    _errorMessage = null;
    try {
      await _apiService.createAttendanceException(exceptionType, reason);
      await Future.wait([fetchTodaySession(), fetchExceptions()]);
      return true;
    } catch (e) {
      _errorMessage = e.toString().replaceAll('Exception: ', '');
      notifyListeners();
      return false;
    }
  }

  Future<void> fetchExceptions() async {
    try {
      final list = await _apiService.getAttendanceExceptions();
      _exceptions = list.map((e) => Map<String, dynamic>.from(e as Map)).toList();
      notifyListeners();
    } catch (_) {}
  }

  Future<bool> reviewException(String id, bool approved, String reason) async {
    _errorMessage = null;
    try {
      await _apiService.reviewAttendanceException(id, approved, reason);
      await fetchExceptions();
      return true;
    } catch (e) {
      _errorMessage = e.toString().replaceAll('Exception: ', '');
      notifyListeners();
      return false;
    }
  }

  Future<void> fetchNotifications() async {
    try {
      final list = await _apiService.getWorkforceNotifications();
      _notifications = list.map((e) => Map<String, dynamic>.from(e as Map)).toList();
      notifyListeners();
    } catch (_) {}
  }

  Future<void> markRead(String id) async {
    try {
      await _apiService.markNotificationRead(id);
      final idx = _notifications.indexWhere((n) => n['id'] == id);
      if (idx != -1) {
        _notifications[idx]['is_read'] = true;
        notifyListeners();
      }
    } catch (_) {}
  }
}
