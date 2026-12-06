import 'package:flutter/foundation.dart';

class ApiConfig {
  static String get baseUrl {
    if (kIsWeb) return 'http://13.234.106.118:5001';
    if (defaultTargetPlatform == TargetPlatform.android) return 'http://13.234.106.118:5001';
    return 'http://13.234.106.118:5001';
  }

  // Auth endpoints
  static String get register => '$baseUrl/api/auth/register';
  static String get login => '$baseUrl/api/auth/login';

  // Employee endpoints (existing)
  static String get employeeProfile => '$baseUrl/api/employee/profile';
  static String get employeeAttendance => '$baseUrl/api/employee/attendance';

  // Admin endpoints (existing)
  static String get adminAllUsers => '$baseUrl/api/admin/users';
  static String adminUnmapUser(String id) => '$baseUrl/api/admin/users/$id/fingerprint';
  static String get adminPendingUsers => '$baseUrl/api/admin/users/pending';
  static String adminUpdateUserStatus(String id) => '$baseUrl/api/admin/users/$id/status';
  static String get adminUnmappedUsers => '$baseUrl/api/admin/users/unmapped';
  static String adminEnrollUser(String id) => '$baseUrl/api/admin/users/$id/enroll';
  static String adminEnrollStatus(String id) => '$baseUrl/api/admin/users/$id/enroll-status';
  static String get adminMasterAttendance => '$baseUrl/api/admin/attendance';
  static String get adminMonthConfig => '$baseUrl/api/admin/month-config';
  static String get adminDailyReport => '$baseUrl/api/admin/daily-report';
  static String get adminMonthlySalary => '$baseUrl/api/admin/monthly-salary';
  static String get adminNotifications => '$baseUrl/api/admin/notifications';

  // Enterprise Projects Hierarchy & Governance
  static String get projects => '$baseUrl/api/projects';
  static String get projectsDashboardOverview => '$baseUrl/api/projects/dashboard/overview';
  static String get projectAuditLogs => '$baseUrl/api/projects/audit-logs';
  static String get extensionRequests => '$baseUrl/api/projects/extension-requests';
  static String reviewExtensionRequest(String reqId) =>
      '$baseUrl/api/projects/extension-requests/$reqId/review';
  static String projectWorkspace(String id) => '$baseUrl/api/projects/$id';
  static String projectArchive(String id) => '$baseUrl/api/projects/$id/archive';
  static String projectDeadline(String id) => '$baseUrl/api/projects/$id/deadline';
  static String projectContributions(String id) => '$baseUrl/api/projects/$id/contributions';
  static String projectSubProjects(String projectId) => '$baseUrl/api/projects/$projectId/sub-projects';
  static String subProjectReassign(String subId) => '$baseUrl/api/projects/sub-projects/$subId/reassign';
  static String subProjectDeadline(String subId) => '$baseUrl/api/projects/sub-projects/$subId/deadline';
  static String subProjectModules(String subId) => '$baseUrl/api/projects/sub-projects/$subId/modules';
  static String moduleDetail(String moduleId) => '$baseUrl/api/projects/modules/$moduleId';
  static String moduleSubmitCompletion(String moduleId) =>
      '$baseUrl/api/projects/modules/$moduleId/submit-completion';
  static String moduleReview(String moduleId) => '$baseUrl/api/projects/modules/$moduleId/review';
  static String moduleDependencies(String moduleId) =>
      '$baseUrl/api/projects/modules/$moduleId/dependencies';
  static String dependencyDelete(String depId) => '$baseUrl/api/projects/dependencies/$depId';
  static String moduleMilestones(String moduleId) =>
      '$baseUrl/api/projects/modules/$moduleId/milestones';
  static String moduleNotes(String moduleId) => '$baseUrl/api/projects/modules/$moduleId/notes';

  // Workforce Attendance Sessions, Contributions, Exceptions & Notifications
  static String get workforceToday => '$baseUrl/api/workforce/attendance/today';
  static String get workforceCheckIn => '$baseUrl/api/workforce/attendance/check-in';
  static String get workforceCheckOut => '$baseUrl/api/workforce/attendance/check-out';
  static String get workforceHistory => '$baseUrl/api/workforce/attendance/history';
  static String get workforceContributions => '$baseUrl/api/workforce/contributions';
  static String get workforceExceptions => '$baseUrl/api/workforce/exceptions';
  static String reviewException(String id) => '$baseUrl/api/workforce/exceptions/$id/review';
  static String get workforceNotifications => '$baseUrl/api/workforce/notifications';
  static String markNotificationRead(String id) => '$baseUrl/api/workforce/notifications/$id/read';
  static String get workforceFcmToken => '$baseUrl/api/workforce/fcm-token';

  // Procurement & Orders
  static String get orders => '$baseUrl/api/orders';
  static String get orderCategories => '$baseUrl/api/orders/categories';
  static String orderCategoryToggle(String id) => '$baseUrl/api/orders/categories/$id';
  static String get ordersOverview => '$baseUrl/api/orders/overview';
  static String projectFinancials(String projectId) => '$baseUrl/api/orders/project/$projectId/financials';
  static String orderDetail(String id) => '$baseUrl/api/orders/$id';
  static String orderStatus(String id) => '$baseUrl/api/orders/$id/status';
  static String orderEta(String id) => '$baseUrl/api/orders/$id/eta';
  static String orderShipments(String id) => '$baseUrl/api/orders/$id/shipments';
  static String orderReceipts(String id) => '$baseUrl/api/orders/$id/receipts';
  static String orderAttachments(String id) => '$baseUrl/api/orders/$id/attachments';
  static String orderDependencies(String id) => '$baseUrl/api/orders/$id/dependencies';

  // Reimbursements & Settlements
  static String get reimbursements => '$baseUrl/api/reimbursements';
  static String get reimbursementCategories => '$baseUrl/api/reimbursements/categories';
  static String reimbursementCategoryToggle(String id) => '$baseUrl/api/reimbursements/categories/$id';
  static String get reimbursementsAdminSummary => '$baseUrl/api/reimbursements/admin/summary';
  static String get reimbursementsBulkApprove => '$baseUrl/api/reimbursements/bulk-approve';
  static String get reimbursementSettlements => '$baseUrl/api/reimbursements/settlements';
  static String reimbursementDetail(String id) => '$baseUrl/api/reimbursements/$id';
  static String reimbursementReview(String id) => '$baseUrl/api/reimbursements/$id/review';
}
