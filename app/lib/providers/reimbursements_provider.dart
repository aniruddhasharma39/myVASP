import 'package:flutter/material.dart';
import '../services/api_service.dart';

class ReimbursementsProvider extends ChangeNotifier {
  final ApiService _apiService = ApiService();

  List<Map<String, dynamic>> _claims = [];
  List<Map<String, dynamic>> _categories = [];
  Map<String, dynamic>? _adminSummary;
  bool _isLoading = false;
  String? _errorMessage;

  List<Map<String, dynamic>> get claims => _claims;
  List<Map<String, dynamic>> get categories => _categories;
  Map<String, dynamic>? get adminSummary => _adminSummary;
  bool get isLoading => _isLoading;
  String? get errorMessage => _errorMessage;

  Future<void> fetchCategories({bool includeInactive = false}) async {
    try {
      final list = await _apiService.getExpenseCategories(includeInactive: includeInactive);
      _categories = list.map((e) => Map<String, dynamic>.from(e as Map)).toList();
      notifyListeners();
    } catch (_) {}
  }

  Future<bool> createCategory(String name) async {
    try {
      await _apiService.createExpenseCategory(name);
      await fetchCategories(includeInactive: true);
      return true;
    } catch (e) {
      _errorMessage = e.toString().replaceAll('Exception: ', '');
      notifyListeners();
      return false;
    }
  }

  Future<void> fetchClaims({String? status, String? projectId}) async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();
    try {
      final list = await _apiService.getReimbursements(status: status, projectId: projectId);
      _claims = list.map((e) => Map<String, dynamic>.from(e as Map)).toList();
    } catch (e) {
      _errorMessage = e.toString().replaceAll('Exception: ', '');
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<void> fetchAdminSummary() async {
    _isLoading = true;
    notifyListeners();
    try {
      _adminSummary = await _apiService.getReimbursementsAdminSummary();
      if (_adminSummary?['claims'] is List) {
        _claims = (_adminSummary!['claims'] as List)
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();
      }
    } catch (e) {
      _errorMessage = e.toString().replaceAll('Exception: ', '');
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<bool> createClaim(Map<String, dynamic> data) async {
    _errorMessage = null;
    try {
      final created = await _apiService.createReimbursement(data);
      _claims.insert(0, created);
      notifyListeners();
      return true;
    } catch (e) {
      _errorMessage = e.toString().replaceAll('Exception: ', '');
      notifyListeners();
      return false;
    }
  }

  Future<bool> reviewClaim(
    String claimId, {
    required String action,
    double? approvedAmount,
    String? reason,
  }) async {
    _errorMessage = null;
    try {
      await _apiService.reviewReimbursement(
        claimId,
        action: action,
        approvedAmount: approvedAmount,
        reason: reason,
      );
      await fetchAdminSummary();
      return true;
    } catch (e) {
      _errorMessage = e.toString().replaceAll('Exception: ', '');
      notifyListeners();
      return false;
    }
  }

  Future<bool> bulkApprove(List<String> claimIds) async {
    _errorMessage = null;
    try {
      await _apiService.bulkApproveReimbursements(claimIds);
      await fetchAdminSummary();
      return true;
    } catch (e) {
      _errorMessage = e.toString().replaceAll('Exception: ', '');
      notifyListeners();
      return false;
    }
  }

  Future<bool> createSettlement(Map<String, dynamic> data) async {
    _errorMessage = null;
    try {
      await _apiService.createSettlement(data);
      await fetchAdminSummary();
      return true;
    } catch (e) {
      _errorMessage = e.toString().replaceAll('Exception: ', '');
      notifyListeners();
      return false;
    }
  }
}
