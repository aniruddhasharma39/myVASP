import 'package:flutter/material.dart';
import '../services/api_service.dart';

class ProcurementProvider extends ChangeNotifier {
  final ApiService _apiService = ApiService();

  List<Map<String, dynamic>> _orders = [];
  List<Map<String, dynamic>> _categories = [];
  Map<String, dynamic>? _activeOrder;
  Map<String, dynamic>? _overview;
  Map<String, dynamic>? _projectFinancials;
  bool _isLoading = false;
  String? _errorMessage;

  List<Map<String, dynamic>> get orders => _orders;
  List<Map<String, dynamic>> get categories => _categories;
  Map<String, dynamic>? get activeOrder => _activeOrder;
  Map<String, dynamic>? get overview => _overview;
  Map<String, dynamic>? get projectFinancials => _projectFinancials;
  bool get isLoading => _isLoading;
  String? get errorMessage => _errorMessage;

  static String formatInr(dynamic paise) {
    final p = (paise is num) ? paise.toDouble() : 0.0;
    return '₹${(p / 100.0).toStringAsFixed(2)}';
  }

  Future<void> fetchCategories({bool includeInactive = false}) async {
    try {
      final list = await _apiService.getOrderCategories(includeInactive: includeInactive);
      _categories = list.map((e) => Map<String, dynamic>.from(e as Map)).toList();
      notifyListeners();
    } catch (_) {}
  }

  Future<bool> createCategory(String name) async {
    try {
      await _apiService.createOrderCategory(name);
      await fetchCategories(includeInactive: true);
      return true;
    } catch (e) {
      _errorMessage = e.toString().replaceAll('Exception: ', '');
      notifyListeners();
      return false;
    }
  }

  Future<void> fetchOrders({String? projectId, String? status, String? search}) async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();
    try {
      final list = await _apiService.getOrders(
        projectId: projectId,
        status: status,
        search: search,
      );
      _orders = list.map((e) => Map<String, dynamic>.from(e as Map)).toList();
    } catch (e) {
      _errorMessage = e.toString().replaceAll('Exception: ', '');
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<void> fetchAdminOverview() async {
    _isLoading = true;
    notifyListeners();
    try {
      _overview = await _apiService.getProcurementOverview();
      if (_overview?['orders'] is List) {
        _orders = (_overview!['orders'] as List)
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

  Future<void> fetchOrderDetail(String orderId) async {
    _isLoading = true;
    notifyListeners();
    try {
      _activeOrder = await _apiService.getOrderDetail(orderId);
    } catch (e) {
      _errorMessage = e.toString().replaceAll('Exception: ', '');
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<void> fetchProjectFinancials(String projectId) async {
    try {
      _projectFinancials = await _apiService.getProjectFinancials(projectId);
      notifyListeners();
    } catch (_) {}
  }

  Future<Map<String, dynamic>?> createOrder(Map<String, dynamic> data) async {
    _errorMessage = null;
    try {
      final created = await _apiService.createOrder(data);
      _orders.insert(0, created);
      notifyListeners();
      return created;
    } catch (e) {
      _errorMessage = e.toString().replaceAll('Exception: ', '');
      notifyListeners();
      return null;
    }
  }

  Future<bool> updateOrderStatus(String orderId, Map<String, dynamic> data) async {
    try {
      _activeOrder = await _apiService.updateOrderStatus(orderId, data);
      _syncOrder(_activeOrder!);
      notifyListeners();
      return true;
    } catch (e) {
      _errorMessage = e.toString().replaceAll('Exception: ', '');
      notifyListeners();
      return false;
    }
  }

  Future<bool> reviseEta(String orderId, String revisedEta, String reason) async {
    try {
      _activeOrder = await _apiService.reviseOrderEta(orderId, revisedEta, reason);
      _syncOrder(_activeOrder!);
      notifyListeners();
      return true;
    } catch (e) {
      _errorMessage = e.toString().replaceAll('Exception: ', '');
      notifyListeners();
      return false;
    }
  }

  Future<bool> addShipment(String orderId, Map<String, dynamic> data) async {
    try {
      await _apiService.addOrderShipment(orderId, data);
      await fetchOrderDetail(orderId);
      return true;
    } catch (e) {
      _errorMessage = e.toString().replaceAll('Exception: ', '');
      notifyListeners();
      return false;
    }
  }

  Future<bool> confirmReceipt(String orderId, Map<String, dynamic> data) async {
    try {
      _activeOrder = await _apiService.confirmGoodsReceipt(orderId, data);
      _syncOrder(_activeOrder!);
      notifyListeners();
      return true;
    } catch (e) {
      _errorMessage = e.toString().replaceAll('Exception: ', '');
      notifyListeners();
      return false;
    }
  }

  Future<bool> linkModuleDependency(String orderId, String moduleId, String description) async {
    try {
      await _apiService.linkOrderDependency(orderId, moduleId, description);
      await fetchOrderDetail(orderId);
      return true;
    } catch (e) {
      _errorMessage = e.toString().replaceAll('Exception: ', '');
      notifyListeners();
      return false;
    }
  }

  void _syncOrder(Map<String, dynamic> updated) {
    final idx = _orders.indexWhere((o) => o['id'] == updated['id']);
    if (idx != -1) _orders[idx] = updated;
  }
}
