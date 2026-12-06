import 'package:flutter/material.dart';

class AppTheme {
  static const Color brandNavy = Color(0xFF0A226B);
  static const Color brandAccent = Color(0xFF1565C0);
  static const Color brandOrange = Color(0xFFF4511E);

  static Color statusColor(String status) {
    switch (status.toUpperCase()) {
      case 'COMPLETED':
      case 'ON_TRACK':
      case 'APPROVED':
        return const Color(0xFF15803D); // Green
      case 'IN_PROGRESS':
      case 'PLANNED':
      case 'CHECKED_IN':
        return const Color(0xFF1D4ED8); // Blue
      case 'AT_RISK':
      case 'ON_HOLD':
      case 'PENDING':
        return const Color(0xFFD97706); // Amber
      case 'BLOCKED':
      case 'DELAYED':
      case 'OVERDUE':
      case 'REJECTED':
        return const Color(0xFFDC2626); // Red
      case 'UNDER_REVIEW':
        return const Color(0xFF7C3AED); // Purple
      default:
        return const Color(0xFF64748B); // Grey
    }
  }

  static String statusLabel(String status) {
    switch (status.toUpperCase()) {
      case 'NOT_STARTED':
        return 'Not Started';
      case 'PLANNED':
        return 'Planned';
      case 'IN_PROGRESS':
        return 'In Progress';
      case 'ON_HOLD':
        return 'On Hold';
      case 'BLOCKED':
        return 'Blocked';
      case 'UNDER_REVIEW':
        return 'Under Review';
      case 'COMPLETED':
        return 'Completed';
      case 'CANCELLED':
        return 'Cancelled';
      case 'ON_TRACK':
        return 'On Track';
      case 'AT_RISK':
        return 'At Risk';
      case 'DELAYED':
        return 'Delayed';
      case 'ARCHIVED':
        return 'Archived';
      default:
        return status.replaceAll('_', ' ');
    }
  }

  static Widget statusBadge(String status, {bool compact = false}) {
    final color = statusColor(status);
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 7 : 10,
        vertical: compact ? 2 : 4,
      ),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Text(
        statusLabel(status),
        style: TextStyle(
          color: color,
          fontSize: compact ? 10 : 11,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}
