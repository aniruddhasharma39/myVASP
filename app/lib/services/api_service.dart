import 'dart:convert';
import 'package:http/http.dart' as http;
import '../config/api_config.dart';
import 'storage_service.dart';

class ApiException implements Exception {
  final String message;
  final String? code;
  final int statusCode;

  ApiException({required this.message, this.code, required this.statusCode});

  @override
  String toString() => message;
}

class ApiService {
  final StorageService _storageService = StorageService();

  Future<Map<String, String>> _getHeaders({bool withAuth = true}) async {
    final headers = <String, String>{
      'Content-Type': 'application/json',
      'Accept': 'application/json',
    };

    if (withAuth) {
      final token = await _storageService.getToken();
      if (token != null && token.isNotEmpty) {
        headers['Authorization'] = 'Bearer $token';
      }
    }
    return headers;
  }

  dynamic _handleResponse(http.Response response) {
    dynamic body;
    try {
      body = jsonDecode(response.body);
    } catch (_) {
      throw ApiException(
        message: 'Invalid server response (${response.statusCode})',
        statusCode: response.statusCode,
      );
    }

    if (response.statusCode >= 200 && response.statusCode < 300) {
      if (body is Map && body.containsKey('data')) {
        return body['data'];
      }
      return body;
    } else {
      String errorMessage = 'Request failed';
      String? errorCode;
      if (body is Map && body.containsKey('error') && body['error'] is Map) {
        errorMessage = body['error']['message'] ?? errorMessage;
        errorCode = body['error']['code'];
      } else if (body is Map && body.containsKey('message')) {
        errorMessage = body['message'];
      }
      throw ApiException(
        message: errorMessage,
        code: errorCode,
        statusCode: response.statusCode,
      );
    }
  }

  // --- Auth ---
  Future<dynamic> register(String name, String email, String password) async {
    final response = await http.post(
      Uri.parse(ApiConfig.register),
      headers: await _getHeaders(withAuth: false),
      body: jsonEncode({'name': name, 'email': email, 'password': password}),
    );
    return _handleResponse(response);
  }

  Future<Map<String, dynamic>> login(String email, String password) async {
    final response = await http.post(
      Uri.parse(ApiConfig.login),
      headers: await _getHeaders(withAuth: false),
      body: jsonEncode({'email': email, 'password': password}),
    );
    final data = _handleResponse(response);
    if (data is Map<String, dynamic>) {
      if (data.containsKey('token')) {
        await _storageService.saveToken(data['token']);
      }
      return data;
    }
    throw ApiException(message: 'Unexpected login response', statusCode: 500);
  }

  Future<void> logout() async {
    await _storageService.clearToken();
  }

  // --- Employee ---
  Future<Map<String, dynamic>> getEmployeeProfile() async {
    final response = await http.get(
      Uri.parse(ApiConfig.employeeProfile),
      headers: await _getHeaders(),
    );
    return Map<String, dynamic>.from(_handleResponse(response));
  }

  Future<Map<String, dynamic>> getEmployeeAttendance() async {
    final response = await http.get(
      Uri.parse(ApiConfig.employeeAttendance),
      headers: await _getHeaders(),
    );
    return Map<String, dynamic>.from(_handleResponse(response));
  }

  // --- Admin ---
  Future<List<dynamic>> getPendingUsers() async {
    final response = await http.get(
      Uri.parse(ApiConfig.adminPendingUsers),
      headers: await _getHeaders(),
    );
    return List<dynamic>.from(_handleResponse(response));
  }

  Future<dynamic> updateUserStatus(String userId, String status) async {
    final response = await http.patch(
      Uri.parse(ApiConfig.adminUpdateUserStatus(userId)),
      headers: await _getHeaders(),
      body: jsonEncode({'status': status}),
    );
    return _handleResponse(response);
  }

  Future<List<dynamic>> getAllUsers() async {
    final response = await http.get(
      Uri.parse(ApiConfig.adminAllUsers),
      headers: await _getHeaders(),
    );
    return List<dynamic>.from(_handleResponse(response));
  }

  Future<void> unmapUserFingerprint(String userId) async {
    final response = await http.delete(
      Uri.parse(ApiConfig.adminUnmapUser(userId)),
      headers: await _getHeaders(),
    );
    _handleResponse(response);
  }

  Future<List<dynamic>> getUnmappedUsers() async {
    final response = await http.get(
      Uri.parse(ApiConfig.adminUnmappedUsers),
      headers: await _getHeaders(),
    );
    return List<dynamic>.from(_handleResponse(response));
  }

  Future<Map<String, dynamic>> startEnrollment(String userId) async {
    final response = await http.post(
      Uri.parse(ApiConfig.adminEnrollUser(userId)),
      headers: await _getHeaders(),
    );
    return Map<String, dynamic>.from(_handleResponse(response));
  }

  Future<Map<String, dynamic>> getEnrollmentStatus(String userId) async {
    final response = await http.get(
      Uri.parse(ApiConfig.adminEnrollStatus(userId)),
      headers: await _getHeaders(),
    );
    return Map<String, dynamic>.from(_handleResponse(response));
  }

  Future<Map<String, dynamic>> getMasterAttendance({String? date, String? userId}) async {
    final queryParams = <String, String>{};
    if (date != null && date.isNotEmpty) queryParams['date'] = date;
    if (userId != null && userId.isNotEmpty) queryParams['user_id'] = userId;

    final uri = Uri.parse(ApiConfig.adminMasterAttendance).replace(queryParameters: queryParams.isEmpty ? null : queryParams);
    final response = await http.get(uri, headers: await _getHeaders());
    return Map<String, dynamic>.from(_handleResponse(response));
  }

  // --- Month Config, Schedule & Salary Reports ---
  Future<Map<String, dynamic>> getMonthConfig(int year, int month) async {
    final uri = Uri.parse(ApiConfig.adminMonthConfig).replace(queryParameters: {
      'year': year.toString(),
      'month': month.toString(),
    });
    final response = await http.get(uri, headers: await _getHeaders());
    return Map<String, dynamic>.from(_handleResponse(response));
  }

  Future<Map<String, dynamic>> upsertMonthConfig(Map<String, dynamic> data) async {
    final response = await http.post(
      Uri.parse(ApiConfig.adminMonthConfig),
      headers: await _getHeaders(),
      body: jsonEncode(data),
    );
    return Map<String, dynamic>.from(_handleResponse(response));
  }

  Future<Map<String, dynamic>> getDailyReport(String? date) async {
    final queryParams = <String, String>{};
    if (date != null && date.isNotEmpty) queryParams['date'] = date;

    final uri = Uri.parse(ApiConfig.adminDailyReport).replace(queryParameters: queryParams.isEmpty ? null : queryParams);
    final response = await http.get(uri, headers: await _getHeaders());
    return Map<String, dynamic>.from(_handleResponse(response));
  }

  Future<Map<String, dynamic>> getMonthlySalary(int year, int month) async {
    final uri = Uri.parse(ApiConfig.adminMonthlySalary).replace(queryParameters: {
      'year': year.toString(),
      'month': month.toString(),
    });
    final response = await http.get(uri, headers: await _getHeaders());
    return Map<String, dynamic>.from(_handleResponse(response));
  }

  Future<List<dynamic>> getNotifications({int limit = 50}) async {
    final uri = Uri.parse(ApiConfig.adminNotifications).replace(queryParameters: {
      'limit': limit.toString(),
    });
    final response = await http.get(uri, headers: await _getHeaders());
    return List<dynamic>.from(_handleResponse(response));
  }

  // --- Enterprise Projects Hierarchy (Parent -> Sub-Project -> Module) ---
  Future<List<dynamic>> getProjects({bool includeArchived = false, String? status, String? search}) async {
    final queryParams = <String, String>{};
    if (includeArchived) queryParams['include_archived'] = 'true';
    if (status != null && status.isNotEmpty) queryParams['status'] = status;
    if (search != null && search.isNotEmpty) queryParams['search'] = search;

    final uri = Uri.parse(ApiConfig.projects).replace(
      queryParameters: queryParams.isEmpty ? null : queryParams,
    );
    final response = await http.get(uri, headers: await _getHeaders());
    return List<dynamic>.from(_handleResponse(response));
  }

  Future<Map<String, dynamic>> getProjectWorkspace(String id) async {
    final response = await http.get(
      Uri.parse(ApiConfig.projectWorkspace(id)),
      headers: await _getHeaders(),
    );
    return Map<String, dynamic>.from(_handleResponse(response));
  }

  Future<Map<String, dynamic>> createProject(Map<String, dynamic> data) async {
    final response = await http.post(
      Uri.parse(ApiConfig.projects),
      headers: await _getHeaders(),
      body: jsonEncode(data),
    );
    return Map<String, dynamic>.from(_handleResponse(response));
  }

  Future<Map<String, dynamic>> archiveProject(String id, {bool isArchived = true, String? status}) async {
    final response = await http.patch(
      Uri.parse(ApiConfig.projectArchive(id)),
      headers: await _getHeaders(),
      body: jsonEncode({'is_archived': isArchived, 'status': ?status}),
    );
    return Map<String, dynamic>.from(_handleResponse(response));
  }

  Future<Map<String, dynamic>> reviseProjectDeadline(String id, String revisedDeadline, String reason) async {
    final response = await http.patch(
      Uri.parse(ApiConfig.projectDeadline(id)),
      headers: await _getHeaders(),
      body: jsonEncode({'revised_deadline': revisedDeadline, 'reason': reason}),
    );
    return Map<String, dynamic>.from(_handleResponse(response));
  }

  Future<Map<String, dynamic>> createSubProject(String projectId, Map<String, dynamic> data) async {
    final response = await http.post(
      Uri.parse(ApiConfig.projectSubProjects(projectId)),
      headers: await _getHeaders(),
      body: jsonEncode(data),
    );
    return Map<String, dynamic>.from(_handleResponse(response));
  }

  Future<Map<String, dynamic>> reassignSubProject(String subId, Map<String, dynamic> data) async {
    final response = await http.patch(
      Uri.parse(ApiConfig.subProjectReassign(subId)),
      headers: await _getHeaders(),
      body: jsonEncode(data),
    );
    return Map<String, dynamic>.from(_handleResponse(response));
  }

  Future<Map<String, dynamic>> reviseSubProjectDeadline(String subId, String revisedDeadline, String reason) async {
    final response = await http.patch(
      Uri.parse(ApiConfig.subProjectDeadline(subId)),
      headers: await _getHeaders(),
      body: jsonEncode({'revised_deadline': revisedDeadline, 'reason': reason}),
    );
    return Map<String, dynamic>.from(_handleResponse(response));
  }

  Future<Map<String, dynamic>> createModule(String subId, Map<String, dynamic> data) async {
    final response = await http.post(
      Uri.parse(ApiConfig.subProjectModules(subId)),
      headers: await _getHeaders(),
      body: jsonEncode(data),
    );
    return Map<String, dynamic>.from(_handleResponse(response));
  }

  Future<Map<String, dynamic>> updateModule(String moduleId, Map<String, dynamic> data) async {
    final response = await http.patch(
      Uri.parse(ApiConfig.moduleDetail(moduleId)),
      headers: await _getHeaders(),
      body: jsonEncode(data),
    );
    return Map<String, dynamic>.from(_handleResponse(response));
  }

  Future<Map<String, dynamic>> submitModuleCompletion(String moduleId, Map<String, dynamic> data) async {
    final response = await http.post(
      Uri.parse(ApiConfig.moduleSubmitCompletion(moduleId)),
      headers: await _getHeaders(),
      body: jsonEncode(data),
    );
    return Map<String, dynamic>.from(_handleResponse(response));
  }

  Future<Map<String, dynamic>> reviewModuleCompletion(String moduleId, bool approved, String feedback) async {
    final response = await http.patch(
      Uri.parse(ApiConfig.moduleReview(moduleId)),
      headers: await _getHeaders(),
      body: jsonEncode({'approved': approved, 'feedback': feedback}),
    );
    return Map<String, dynamic>.from(_handleResponse(response));
  }

  Future<Map<String, dynamic>> addModuleDependency(String moduleId, Map<String, dynamic> data) async {
    final response = await http.post(
      Uri.parse(ApiConfig.moduleDependencies(moduleId)),
      headers: await _getHeaders(),
      body: jsonEncode(data),
    );
    return Map<String, dynamic>.from(_handleResponse(response));
  }

  Future<void> deleteModuleDependency(String depId) async {
    final response = await http.delete(
      Uri.parse(ApiConfig.dependencyDelete(depId)),
      headers: await _getHeaders(),
    );
    _handleResponse(response);
  }

  Future<Map<String, dynamic>> addModuleMilestone(String moduleId, String title, String targetDate) async {
    final response = await http.post(
      Uri.parse(ApiConfig.moduleMilestones(moduleId)),
      headers: await _getHeaders(),
      body: jsonEncode({'title': title, 'target_date': targetDate}),
    );
    return Map<String, dynamic>.from(_handleResponse(response));
  }

  Future<Map<String, dynamic>> addModuleNote(String moduleId, String note) async {
    final response = await http.post(
      Uri.parse(ApiConfig.moduleNotes(moduleId)),
      headers: await _getHeaders(),
      body: jsonEncode({'note': note}),
    );
    return Map<String, dynamic>.from(_handleResponse(response));
  }

  Future<List<dynamic>> getExtensionRequests() async {
    final response = await http.get(Uri.parse(ApiConfig.extensionRequests), headers: await _getHeaders());
    return List<dynamic>.from(_handleResponse(response));
  }

  Future<Map<String, dynamic>> createExtensionRequest(Map<String, dynamic> data) async {
    final response = await http.post(
      Uri.parse(ApiConfig.extensionRequests),
      headers: await _getHeaders(),
      body: jsonEncode(data),
    );
    return Map<String, dynamic>.from(_handleResponse(response));
  }

  Future<Map<String, dynamic>> reviewExtensionRequest(String reqId, bool approved, String reason) async {
    final response = await http.patch(
      Uri.parse(ApiConfig.reviewExtensionRequest(reqId)),
      headers: await _getHeaders(),
      body: jsonEncode({'approved': approved, 'review_reason': reason}),
    );
    return Map<String, dynamic>.from(_handleResponse(response));
  }

  Future<List<dynamic>> getProjectContributions(String projectId, {String? employeeId, String? subProjectId}) async {
    final q = <String, String>{};
    if (employeeId != null && employeeId.isNotEmpty) q['employee_id'] = employeeId;
    if (subProjectId != null && subProjectId.isNotEmpty) q['sub_project_id'] = subProjectId;
    final uri = Uri.parse(ApiConfig.projectContributions(projectId)).replace(queryParameters: q.isEmpty ? null : q);
    final response = await http.get(uri, headers: await _getHeaders());
    return List<dynamic>.from(_handleResponse(response));
  }

  Future<Map<String, dynamic>> getAdminDashboardOverview() async {
    final response = await http.get(Uri.parse(ApiConfig.projectsDashboardOverview), headers: await _getHeaders());
    return Map<String, dynamic>.from(_handleResponse(response));
  }

  Future<List<dynamic>> getAuditLogs({String? entityType}) async {
    final uri = Uri.parse(ApiConfig.projectAuditLogs).replace(
      queryParameters: entityType != null ? {'entity_type': entityType} : null,
    );
    final response = await http.get(uri, headers: await _getHeaders());
    return List<dynamic>.from(_handleResponse(response));
  }

  // --- Workforce Attendance Sessions, Contributions, Exceptions & Notifications ---
  Future<Map<String, dynamic>> getTodaySession() async {
    final response = await http.get(Uri.parse(ApiConfig.workforceToday), headers: await _getHeaders());
    return Map<String, dynamic>.from(_handleResponse(response));
  }

  Future<Map<String, dynamic>> checkIn({String source = 'WEB'}) async {
    final response = await http.post(
      Uri.parse(ApiConfig.workforceCheckIn),
      headers: await _getHeaders(),
      body: jsonEncode({'source': source}),
    );
    return Map<String, dynamic>.from(_handleResponse(response));
  }

  Future<Map<String, dynamic>> checkOut() async {
    final response = await http.post(
      Uri.parse(ApiConfig.workforceCheckOut),
      headers: await _getHeaders(),
    );
    return Map<String, dynamic>.from(_handleResponse(response));
  }

  Future<List<dynamic>> getAttendanceHistory(int year, int month, {String? userId}) async {
    final uri = Uri.parse(ApiConfig.workforceHistory).replace(queryParameters: {
      'year': year.toString(),
      'month': month.toString(),
      'user_id': ?userId,
    });
    final response = await http.get(uri, headers: await _getHeaders());
    return List<dynamic>.from(_handleResponse(response));
  }

  Future<Map<String, dynamic>> submitDailyContribution(Map<String, dynamic> data) async {
    final response = await http.post(
      Uri.parse(ApiConfig.workforceContributions),
      headers: await _getHeaders(),
      body: jsonEncode(data),
    );
    return Map<String, dynamic>.from(_handleResponse(response));
  }

  Future<List<dynamic>> getContributions({String? userId, String? projectId}) async {
    final q = <String, String>{};
    if (userId != null) q['user_id'] = userId;
    if (projectId != null) q['project_id'] = projectId;
    final uri = Uri.parse(ApiConfig.workforceContributions).replace(queryParameters: q.isEmpty ? null : q);
    final response = await http.get(uri, headers: await _getHeaders());
    return List<dynamic>.from(_handleResponse(response));
  }

  Future<Map<String, dynamic>> createAttendanceException(String exceptionType, String reason) async {
    final response = await http.post(
      Uri.parse(ApiConfig.workforceExceptions),
      headers: await _getHeaders(),
      body: jsonEncode({'exception_type': exceptionType, 'reason': reason}),
    );
    return Map<String, dynamic>.from(_handleResponse(response));
  }

  Future<List<dynamic>> getAttendanceExceptions() async {
    final response = await http.get(Uri.parse(ApiConfig.workforceExceptions), headers: await _getHeaders());
    return List<dynamic>.from(_handleResponse(response));
  }

  Future<Map<String, dynamic>> reviewAttendanceException(String id, bool approved, String reason) async {
    final response = await http.patch(
      Uri.parse(ApiConfig.reviewException(id)),
      headers: await _getHeaders(),
      body: jsonEncode({'approved': approved, 'review_reason': reason}),
    );
    return Map<String, dynamic>.from(_handleResponse(response));
  }

  Future<List<dynamic>> getWorkforceNotifications() async {
    final response = await http.get(Uri.parse(ApiConfig.workforceNotifications), headers: await _getHeaders());
    return List<dynamic>.from(_handleResponse(response));
  }

  Future<void> markNotificationRead(String id) async {
    final response = await http.patch(
      Uri.parse(ApiConfig.markNotificationRead(id)),
      headers: await _getHeaders(),
    );
    _handleResponse(response);
  }

  Future<void> registerFcmToken(String token, {String platform = 'android'}) async {
    final response = await http.post(
      Uri.parse(ApiConfig.workforceFcmToken),
      headers: await _getHeaders(),
      body: jsonEncode({'token': token, 'platform': platform}),
    );
    _handleResponse(response);
  }

  // --- Procurement & Orders ---
  Future<List<dynamic>> getOrderCategories({bool includeInactive = false}) async {
    final uri = Uri.parse(ApiConfig.orderCategories).replace(
      queryParameters: includeInactive ? {'include_inactive': 'true'} : null,
    );
    final response = await http.get(uri, headers: await _getHeaders());
    return List<dynamic>.from(_handleResponse(response));
  }

  Future<Map<String, dynamic>> createOrderCategory(String name) async {
    final response = await http.post(
      Uri.parse(ApiConfig.orderCategories),
      headers: await _getHeaders(),
      body: jsonEncode({'name': name}),
    );
    return Map<String, dynamic>.from(_handleResponse(response));
  }

  Future<List<dynamic>> getOrders({String? projectId, String? status, String? search}) async {
    final q = <String, String>{};
    if (projectId != null && projectId.isNotEmpty) q['project_id'] = projectId;
    if (status != null && status.isNotEmpty) q['status'] = status;
    if (search != null && search.isNotEmpty) q['search'] = search;
    final uri = Uri.parse(ApiConfig.orders).replace(queryParameters: q.isEmpty ? null : q);
    final response = await http.get(uri, headers: await _getHeaders());
    return List<dynamic>.from(_handleResponse(response));
  }

  Future<Map<String, dynamic>> getProcurementOverview() async {
    final response = await http.get(Uri.parse(ApiConfig.ordersOverview), headers: await _getHeaders());
    return Map<String, dynamic>.from(_handleResponse(response));
  }

  Future<Map<String, dynamic>> getOrderDetail(String id) async {
    final response = await http.get(Uri.parse(ApiConfig.orderDetail(id)), headers: await _getHeaders());
    return Map<String, dynamic>.from(_handleResponse(response));
  }

  Future<Map<String, dynamic>> getProjectFinancials(String projectId) async {
    final response = await http.get(
      Uri.parse(ApiConfig.projectFinancials(projectId)),
      headers: await _getHeaders(),
    );
    return Map<String, dynamic>.from(_handleResponse(response));
  }

  Future<Map<String, dynamic>> createOrder(Map<String, dynamic> data) async {
    final response = await http.post(
      Uri.parse(ApiConfig.orders),
      headers: await _getHeaders(),
      body: jsonEncode(data),
    );
    return Map<String, dynamic>.from(_handleResponse(response));
  }

  Future<Map<String, dynamic>> updateOrderStatus(String id, Map<String, dynamic> data) async {
    final response = await http.patch(
      Uri.parse(ApiConfig.orderStatus(id)),
      headers: await _getHeaders(),
      body: jsonEncode(data),
    );
    return Map<String, dynamic>.from(_handleResponse(response));
  }

  Future<Map<String, dynamic>> reviseOrderEta(String id, String revisedEta, String reason) async {
    final response = await http.patch(
      Uri.parse(ApiConfig.orderEta(id)),
      headers: await _getHeaders(),
      body: jsonEncode({'revised_eta': revisedEta, 'reason': reason}),
    );
    return Map<String, dynamic>.from(_handleResponse(response));
  }

  Future<Map<String, dynamic>> addOrderShipment(String id, Map<String, dynamic> data) async {
    final response = await http.post(
      Uri.parse(ApiConfig.orderShipments(id)),
      headers: await _getHeaders(),
      body: jsonEncode(data),
    );
    return Map<String, dynamic>.from(_handleResponse(response));
  }

  Future<Map<String, dynamic>> confirmGoodsReceipt(String id, Map<String, dynamic> data) async {
    final response = await http.post(
      Uri.parse(ApiConfig.orderReceipts(id)),
      headers: await _getHeaders(),
      body: jsonEncode(data),
    );
    return Map<String, dynamic>.from(_handleResponse(response));
  }

  Future<Map<String, dynamic>> linkOrderDependency(String id, String moduleId, String description) async {
    final response = await http.post(
      Uri.parse(ApiConfig.orderDependencies(id)),
      headers: await _getHeaders(),
      body: jsonEncode({'module_id': moduleId, 'description': description}),
    );
    return Map<String, dynamic>.from(_handleResponse(response));
  }

  // --- Reimbursements & Settlements ---
  Future<List<dynamic>> getExpenseCategories({bool includeInactive = false}) async {
    final uri = Uri.parse(ApiConfig.reimbursementCategories).replace(
      queryParameters: includeInactive ? {'include_inactive': 'true'} : null,
    );
    final response = await http.get(uri, headers: await _getHeaders());
    return List<dynamic>.from(_handleResponse(response));
  }

  Future<Map<String, dynamic>> createExpenseCategory(String name) async {
    final response = await http.post(
      Uri.parse(ApiConfig.reimbursementCategories),
      headers: await _getHeaders(),
      body: jsonEncode({'name': name}),
    );
    return Map<String, dynamic>.from(_handleResponse(response));
  }

  Future<List<dynamic>> getReimbursements({String? status, String? projectId}) async {
    final q = <String, String>{};
    if (status != null && status.isNotEmpty) q['status'] = status;
    if (projectId != null && projectId.isNotEmpty) q['project_id'] = projectId;
    final uri = Uri.parse(ApiConfig.reimbursements).replace(queryParameters: q.isEmpty ? null : q);
    final response = await http.get(uri, headers: await _getHeaders());
    return List<dynamic>.from(_handleResponse(response));
  }

  Future<Map<String, dynamic>> getReimbursementsAdminSummary() async {
    final response = await http.get(
      Uri.parse(ApiConfig.reimbursementsAdminSummary),
      headers: await _getHeaders(),
    );
    return Map<String, dynamic>.from(_handleResponse(response));
  }

  Future<Map<String, dynamic>> createReimbursement(Map<String, dynamic> data) async {
    final response = await http.post(
      Uri.parse(ApiConfig.reimbursements),
      headers: await _getHeaders(),
      body: jsonEncode(data),
    );
    return Map<String, dynamic>.from(_handleResponse(response));
  }

  Future<Map<String, dynamic>> reviewReimbursement(
    String id, {
    required String action,
    double? approvedAmount,
    String? reason,
  }) async {
    final response = await http.patch(
      Uri.parse(ApiConfig.reimbursementReview(id)),
      headers: await _getHeaders(),
      body: jsonEncode({
        'action': action,
        'approved_amount': ?approvedAmount,
        'reason': ?reason,
      }),
    );
    return Map<String, dynamic>.from(_handleResponse(response));
  }

  Future<List<dynamic>> bulkApproveReimbursements(List<String> claimIds) async {
    final response = await http.post(
      Uri.parse(ApiConfig.reimbursementsBulkApprove),
      headers: await _getHeaders(),
      body: jsonEncode({'claim_ids': claimIds}),
    );
    return List<dynamic>.from(_handleResponse(response));
  }

  Future<Map<String, dynamic>> createSettlement(Map<String, dynamic> data) async {
    final response = await http.post(
      Uri.parse(ApiConfig.reimbursementSettlements),
      headers: await _getHeaders(),
      body: jsonEncode(data),
    );
    return Map<String, dynamic>.from(_handleResponse(response));
  }
}

