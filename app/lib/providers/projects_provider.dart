import 'package:flutter/material.dart';
import '../services/api_service.dart';

class ProjectsProvider extends ChangeNotifier {
  final ApiService _apiService = ApiService();

  List<Map<String, dynamic>> _projects = [];
  Map<String, dynamic>? _activeWorkspace;
  List<Map<String, dynamic>> _projectContributions = [];
  List<Map<String, dynamic>> _extensionRequests = [];
  List<Map<String, dynamic>> _auditLogs = [];
  Map<String, dynamic>? _adminOverview;

  bool _isLoading = false;
  bool _isWorkspaceLoading = false;
  String? _errorMessage;

  List<Map<String, dynamic>> get projects => _projects;
  Map<String, dynamic>? get activeWorkspace => _activeWorkspace;
  List<Map<String, dynamic>> get projectContributions => _projectContributions;
  List<Map<String, dynamic>> get extensionRequests => _extensionRequests;
  List<Map<String, dynamic>> get auditLogs => _auditLogs;
  Map<String, dynamic>? get adminOverview => _adminOverview;
  bool get isLoading => _isLoading;
  bool get isWorkspaceLoading => _isWorkspaceLoading;
  String? get errorMessage => _errorMessage;

  Future<void> fetchProjects({bool includeArchived = false, String? status, String? search}) async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();
    try {
      final list = await _apiService.getProjects(
        includeArchived: includeArchived,
        status: status,
        search: search,
      );
      _projects = list.map((e) => Map<String, dynamic>.from(e as Map)).toList();
    } catch (e) {
      _errorMessage = e.toString().replaceAll('Exception: ', '');
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<void> fetchWorkspace(String projectId) async {
    _isWorkspaceLoading = true;
    _errorMessage = null;
    notifyListeners();
    try {
      _activeWorkspace = await _apiService.getProjectWorkspace(projectId);
      _syncInList(_activeWorkspace!);
    } catch (e) {
      _errorMessage = e.toString().replaceAll('Exception: ', '');
    } finally {
      _isWorkspaceLoading = false;
      notifyListeners();
    }
  }

  Future<bool> createParentProject(Map<String, dynamic> data) async {
    _errorMessage = null;
    try {
      final created = await _apiService.createProject(data);
      _projects.insert(0, created);
      notifyListeners();
      return true;
    } catch (e) {
      _errorMessage = e.toString().replaceAll('Exception: ', '');
      notifyListeners();
      return false;
    }
  }

  Future<bool> reviseProjectDeadline(String id, String revisedDeadline, String reason) async {
    _errorMessage = null;
    try {
      final updated = await _apiService.reviseProjectDeadline(id, revisedDeadline, reason);
      _activeWorkspace = updated;
      _syncInList(updated);
      notifyListeners();
      return true;
    } catch (e) {
      _errorMessage = e.toString().replaceAll('Exception: ', '');
      notifyListeners();
      return false;
    }
  }

  Future<bool> archiveProject(String id, {bool isArchived = true, String? status}) async {
    _errorMessage = null;
    try {
      await _apiService.archiveProject(id, isArchived: isArchived, status: status);
      await fetchProjects();
      return true;
    } catch (e) {
      _errorMessage = e.toString().replaceAll('Exception: ', '');
      notifyListeners();
      return false;
    }
  }

  Future<bool> createSubProject(String projectId, Map<String, dynamic> data) async {
    _errorMessage = null;
    try {
      await _apiService.createSubProject(projectId, data);
      await fetchWorkspace(projectId);
      return true;
    } catch (e) {
      _errorMessage = e.toString().replaceAll('Exception: ', '');
      notifyListeners();
      return false;
    }
  }

  Future<bool> reassignSubProject(String projectId, String subId, Map<String, dynamic> data) async {
    _errorMessage = null;
    try {
      await _apiService.reassignSubProject(subId, data);
      await fetchWorkspace(projectId);
      return true;
    } catch (e) {
      _errorMessage = e.toString().replaceAll('Exception: ', '');
      notifyListeners();
      return false;
    }
  }

  Future<bool> reviseSubProjectDeadline(
    String projectId,
    String subId,
    String revisedDeadline,
    String reason,
  ) async {
    _errorMessage = null;
    try {
      await _apiService.reviseSubProjectDeadline(subId, revisedDeadline, reason);
      await fetchWorkspace(projectId);
      return true;
    } catch (e) {
      _errorMessage = e.toString().replaceAll('Exception: ', '');
      notifyListeners();
      return false;
    }
  }

  Future<bool> createModule(String projectId, String subId, Map<String, dynamic> data) async {
    _errorMessage = null;
    try {
      await _apiService.createModule(subId, data);
      await fetchWorkspace(projectId);
      return true;
    } catch (e) {
      _errorMessage = e.toString().replaceAll('Exception: ', '');
      notifyListeners();
      return false;
    }
  }

  Future<bool> updateModule(String projectId, String moduleId, Map<String, dynamic> data) async {
    _errorMessage = null;
    try {
      await _apiService.updateModule(moduleId, data);
      await fetchWorkspace(projectId);
      return true;
    } catch (e) {
      _errorMessage = e.toString().replaceAll('Exception: ', '');
      notifyListeners();
      return false;
    }
  }

  Future<bool> submitModuleCompletion(String projectId, String moduleId, Map<String, dynamic> data) async {
    _errorMessage = null;
    try {
      await _apiService.submitModuleCompletion(moduleId, data);
      await fetchWorkspace(projectId);
      return true;
    } catch (e) {
      _errorMessage = e.toString().replaceAll('Exception: ', '');
      notifyListeners();
      return false;
    }
  }

  Future<bool> reviewModuleCompletion(String projectId, String moduleId, bool approved, String feedback) async {
    _errorMessage = null;
    try {
      await _apiService.reviewModuleCompletion(moduleId, approved, feedback);
      await fetchWorkspace(projectId);
      return true;
    } catch (e) {
      _errorMessage = e.toString().replaceAll('Exception: ', '');
      notifyListeners();
      return false;
    }
  }

  Future<bool> addDependency(String projectId, String moduleId, Map<String, dynamic> data) async {
    _errorMessage = null;
    try {
      await _apiService.addModuleDependency(moduleId, data);
      await fetchWorkspace(projectId);
      return true;
    } catch (e) {
      _errorMessage = e.toString().replaceAll('Exception: ', '');
      notifyListeners();
      return false;
    }
  }

  Future<bool> deleteDependency(String projectId, String depId) async {
    _errorMessage = null;
    try {
      await _apiService.deleteModuleDependency(depId);
      await fetchWorkspace(projectId);
      return true;
    } catch (e) {
      _errorMessage = e.toString().replaceAll('Exception: ', '');
      notifyListeners();
      return false;
    }
  }

  Future<bool> addMilestone(String projectId, String moduleId, String title, String targetDate) async {
    _errorMessage = null;
    try {
      await _apiService.addModuleMilestone(moduleId, title, targetDate);
      await fetchWorkspace(projectId);
      return true;
    } catch (e) {
      _errorMessage = e.toString().replaceAll('Exception: ', '');
      notifyListeners();
      return false;
    }
  }

  Future<bool> addNote(String projectId, String moduleId, String note) async {
    _errorMessage = null;
    try {
      await _apiService.addModuleNote(moduleId, note);
      await fetchWorkspace(projectId);
      return true;
    } catch (e) {
      _errorMessage = e.toString().replaceAll('Exception: ', '');
      notifyListeners();
      return false;
    }
  }

  Future<void> fetchProjectContributions(String projectId, {String? employeeId, String? subProjectId}) async {
    try {
      final list = await _apiService.getProjectContributions(
        projectId,
        employeeId: employeeId,
        subProjectId: subProjectId,
      );
      _projectContributions = list.map((e) => Map<String, dynamic>.from(e as Map)).toList();
      notifyListeners();
    } catch (e) {
      _errorMessage = e.toString().replaceAll('Exception: ', '');
      notifyListeners();
    }
  }

  Future<void> fetchExtensionRequests() async {
    try {
      final list = await _apiService.getExtensionRequests();
      _extensionRequests = list.map((e) => Map<String, dynamic>.from(e as Map)).toList();
      notifyListeners();
    } catch (_) {}
  }

  Future<bool> createExtensionRequest(Map<String, dynamic> data) async {
    _errorMessage = null;
    try {
      await _apiService.createExtensionRequest(data);
      await fetchExtensionRequests();
      return true;
    } catch (e) {
      _errorMessage = e.toString().replaceAll('Exception: ', '');
      notifyListeners();
      return false;
    }
  }

  Future<bool> reviewExtensionRequest(String reqId, bool approved, String reason) async {
    _errorMessage = null;
    try {
      await _apiService.reviewExtensionRequest(reqId, approved, reason);
      await fetchExtensionRequests();
      await fetchAdminDashboardOverview();
      return true;
    } catch (e) {
      _errorMessage = e.toString().replaceAll('Exception: ', '');
      notifyListeners();
      return false;
    }
  }

  Future<void> fetchAdminDashboardOverview() async {
    try {
      _adminOverview = await _apiService.getAdminDashboardOverview();
      notifyListeners();
    } catch (_) {}
  }

  Future<void> fetchAuditLogs() async {
    try {
      final list = await _apiService.getAuditLogs();
      _auditLogs = list.map((e) => Map<String, dynamic>.from(e as Map)).toList();
      notifyListeners();
    } catch (_) {}
  }

  void _syncInList(Map<String, dynamic> updated) {
    final idx = _projects.indexWhere((p) => p['id'] == updated['id']);
    if (idx != -1) _projects[idx] = updated;
  }
}
