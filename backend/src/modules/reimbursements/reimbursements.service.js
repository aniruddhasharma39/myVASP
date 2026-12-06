const prisma = require('../../config/db');
const { logAudit, createNotification } = require('../../utils/auditLogger');

const DEFAULT_EXPENSE_CATEGORIES = [
  'Travel',
  'Accommodation',
  'Food',
  'Hardware Procurement',
  'Software and Subscriptions',
  'Local Transportation',
  'Fuel',
  'Courier and Logistics',
  'Client Meetings',
  'Office Supplies',
  'Communication Expenses',
  'Miscellaneous'
];

function toPaise(amount) {
  if (amount === null || amount === undefined) return 0;
  const n = Number(amount);
  if (isNaN(n) || n < 0) return 0;
  return Math.round(n * 100);
}

function createErr(message, statusCode = 400, code = 'BAD_REQUEST') {
  const err = new Error(message);
  err.statusCode = statusCode;
  err.code = code;
  return err;
}

async function ensureExpenseCategoriesSeeded() {
  const count = await prisma.expenseCategory.count();
  if (count === 0) {
    await prisma.expenseCategory.createMany({
      data: DEFAULT_EXPENSE_CATEGORIES.map((name) => ({ name })),
      skipDuplicates: true
    });
  }
}

async function listExpenseCategories({ includeInactive = false } = {}) {
  await ensureExpenseCategoriesSeeded();
  return prisma.expenseCategory.findMany({
    where: includeInactive ? {} : { is_active: true },
    orderBy: { name: 'asc' }
  });
}

async function createExpenseCategory(adminUser, name) {
  if (adminUser.role !== 'ADMIN') throw createErr('Admin required.', 403, 'FORBIDDEN');
  if (!name?.trim()) throw createErr('Category name required.', 400, 'VALIDATION_ERROR');
  return prisma.expenseCategory.create({ data: { name: name.trim() } });
}

async function toggleExpenseCategory(adminUser, id, isActive) {
  if (adminUser.role !== 'ADMIN') throw createErr('Admin required.', 403, 'FORBIDDEN');
  return prisma.expenseCategory.update({ where: { id }, data: { is_active: Boolean(isActive) } });
}

const claimInclude = {
  employee: { select: { id: true, name: true, email: true } },
  reviewedBy: { select: { id: true, name: true } },
  linkedOrder: {
    select: {
      id: true,
      order_code: true,
      title: true,
      supplier_name: true,
      total_paise: true,
      payment_source: true
    }
  },
  project: { select: { id: true, name: true, project_code: true } },
  subProject: { select: { id: true, name: true } },
  module: { select: { id: true, name: true } },
  category: true,
  items: { include: { category: true } },
  attachments: {
    select: { id: true, doc_type: true, file_name: true, file_size: true, created_at: true }
  },
  reviews: { orderBy: { created_at: 'desc' } },
  settlementAllocations: {
    include: {
      settlement: {
        select: {
          id: true,
          settlement_code: true,
          payment_date: true,
          payment_method: true,
          transaction_ref: true
        }
      }
    }
  }
};

async function listClaims(user, { employee_id, status, project_id } = {}) {
  const where = {};
  if (user.role !== 'ADMIN') {
    where.employee_id = user.id;
  } else if (employee_id) {
    where.employee_id = employee_id;
  }
  if (status && status !== 'ALL') where.status = status;
  if (project_id) where.project_id = project_id;

  return prisma.reimbursementRequest.findMany({
    where,
    include: claimInclude,
    orderBy: { created_at: 'desc' }
  });
}

async function getClaimDetail(user, claimId) {
  const claim = await prisma.reimbursementRequest.findUnique({
    where: { id: claimId },
    include: claimInclude
  });
  if (!claim) throw createErr('Reimbursement request not found.', 404, 'NOT_FOUND');
  if (user.role !== 'ADMIN' && claim.employee_id !== user.id) {
    throw createErr('Not authorized to view this claim.', 403, 'FORBIDDEN');
  }
  return claim;
}

async function createClaim(user, data) {
  if (!data.title?.trim()) {
    throw createErr('Expense title is required.', 400, 'VALIDATION_ERROR');
  }

  // Linked order validation: prevent exceeding eligible employee-paid amount
  if (data.linked_order_id) {
    const order = await prisma.order.findUnique({
      where: { id: data.linked_order_id },
      include: { reimbursements: true }
    });
    if (!order) throw createErr('Linked order not found.', 404, 'NOT_FOUND');
    if (order.payment_source !== 'EMPLOYEE_PAID') {
      throw createErr('Only employee-paid orders are eligible for reimbursement.', 400, 'VALIDATION_ERROR');
    }
    const alreadyClaimed = order.reimbursements
      .filter((r) => r.status !== 'REJECTED' && r.status !== 'CANCELLED')
      .reduce((s, r) => s + (r.requested_paise || 0), 0);
    const newReqPaise = toPaise(data.amount);
    if (alreadyClaimed + newReqPaise > order.total_paise) {
      throw createErr(
        `Claim exceeds remaining eligible order amount (₹${((order.total_paise - alreadyClaimed) / 100).toFixed(2)}).`,
        400,
        'DUPLICATE_OR_EXCESS_CLAIM'
      );
    }
  }

  const rawItems = Array.isArray(data.items) ? data.items : [];
  const cleanItems = rawItems
    .filter((i) => i && i.description?.trim())
    .map((i) => ({
      category_id: i.category_id || data.category_id || null,
      expense_date: i.expense_date ? new Date(i.expense_date) : new Date(data.expense_date || Date.now()),
      description: i.description.trim(),
      amount_paise: toPaise(i.amount),
      approved_paise: 0,
      status: 'PENDING'
    }));

  const requestedPaise =
    cleanItems.length > 0
      ? cleanItems.reduce((s, i) => s + i.amount_paise, 0)
      : toPaise(data.amount);

  if (requestedPaise <= 0) {
    throw createErr('Requested reimbursement amount must be greater than zero.', 400, 'VALIDATION_ERROR');
  }

  // Duplicate warning check on transaction_ref or same date + amount
  if (!data.confirm_duplicate && data.transaction_ref?.trim()) {
    const dup = await prisma.reimbursementRequest.findFirst({
      where: {
        employee_id: user.id,
        transaction_ref: data.transaction_ref.trim(),
        status: { notIn: ['REJECTED', 'CANCELLED'] }
      }
    });
    if (dup) {
      throw createErr(
        `Possible duplicate claim (${dup.claim_code}) with same transaction reference.`,
        409,
        'DUPLICATE_WARNING'
      );
    }
  }

  const isDraft = Boolean(data.is_draft);
  const created = await prisma.$transaction(async (tx) => {
    const count = await tx.reimbursementRequest.count();
    const claimCode = `VASP-CLM-${String(count + 1).padStart(4, '0')}`;

    const claim = await tx.reimbursementRequest.create({
      data: {
        claim_code: claimCode,
        employee_id: user.id,
        title: data.title.trim(),
        description: data.description?.trim() || null,
        expense_date: data.expense_date ? new Date(data.expense_date) : new Date(),
        currency: data.currency || 'INR',
        payment_method: data.payment_method?.trim() || null,
        transaction_ref: data.transaction_ref?.trim() || null,
        linked_order_id: data.linked_order_id || null,
        scope_type: data.scope_type || (data.project_id ? 'PROJECT' : 'GENERAL'),
        project_id: data.project_id || null,
        sub_project_id: data.sub_project_id || null,
        module_id: data.module_id || null,
        category_id: data.category_id || null,
        requested_paise: requestedPaise,
        status: isDraft ? 'DRAFT' : 'SUBMITTED',
        no_doc_reason: data.no_doc_reason?.trim() || null,
        submitted_at: isDraft ? null : new Date(),
        items: cleanItems.length ? { create: cleanItems } : undefined,
        attachments: Array.isArray(data.attachments) && data.attachments.length
          ? {
              create: data.attachments.map((a) => ({
                doc_type: a.doc_type || 'RECEIPT',
                file_name: a.file_name,
                file_data: a.file_data,
                file_size: a.file_size || a.file_data?.length || 0,
                uploaded_by_id: user.id
              }))
            }
          : undefined
      },
      include: claimInclude
    });

    if (!isDraft) {
      const admins = await tx.user.findMany({ where: { role: 'ADMIN' } });
      for (const adm of admins) {
        await createNotification({
          tx,
          userId: adm.id,
          userName: adm.name,
          type: 'REIMBURSEMENT_SUBMITTED',
          title: `New Claim ${claimCode}: ${user.name}`,
          message: `${claim.title} — ₹${(requestedPaise / 100).toFixed(2)}`,
          targetType: 'REIMBURSEMENT',
          targetId: claim.id
        });
      }
    }

    await logAudit({
      tx,
      action: isDraft ? 'REIMBURSEMENT_DRAFTED' : 'REIMBURSEMENT_SUBMITTED',
      performedById: user.id,
      entityType: 'REIMBURSEMENT',
      entityId: claim.id,
      updatedValue: { claim_code: claimCode, requested_paise: requestedPaise }
    });

    return claim;
  });

  return created;
}

async function reviewClaim(adminUser, claimId, { action, approved_amount, reason, item_decisions }) {
  if (adminUser.role !== 'ADMIN') throw createErr('Admin required.', 403, 'FORBIDDEN');
  const validActions = ['APPROVE', 'PARTIAL_APPROVE', 'REJECT', 'CLARIFICATION'];
  if (!validActions.includes(action)) {
    throw createErr('Invalid review action.', 400, 'VALIDATION_ERROR');
  }
  if (action !== 'APPROVE' && !reason?.trim()) {
    throw createErr('Mandatory reason required for rejection, partial approval, or clarification.', 400, 'VALIDATION_ERROR');
  }

  const claim = await prisma.reimbursementRequest.findUnique({
    where: { id: claimId },
    include: { employee: true, items: true }
  });
  if (!claim) throw createErr('Claim not found.', 404, 'NOT_FOUND');

  let newStatus = 'APPROVED';
  let approvedPaise = claim.requested_paise;

  if (action === 'REJECT') {
    newStatus = 'REJECTED';
    approvedPaise = 0;
  } else if (action === 'CLARIFICATION') {
    newStatus = 'CLARIFICATION_REQUIRED';
    approvedPaise = 0;
  } else if (action === 'PARTIAL_APPROVE') {
    approvedPaise = toPaise(approved_amount);
    if (approvedPaise <= 0 || approvedPaise > claim.requested_paise) {
      throw createErr('Approved amount must be between 0 and requested amount.', 400, 'VALIDATION_ERROR');
    }
    newStatus = approvedPaise === claim.requested_paise ? 'APPROVED' : 'PARTIALLY_APPROVED';
  }

  const updated = await prisma.$transaction(async (tx) => {
    if (Array.isArray(item_decisions)) {
      for (const dec of item_decisions) {
        await tx.reimbursementItem.updateMany({
          where: { id: dec.item_id, request_id: claimId },
          data: {
            status: dec.approved ? 'APPROVED' : 'REJECTED',
            approved_paise: dec.approved ? toPaise(dec.approved_amount) : 0,
            rejection_reason: dec.reason?.trim() || null
          }
        });
      }
    }

    await tx.reimbursementReview.create({
      data: {
        request_id: claimId,
        action,
        reason: reason?.trim() || null,
        reviewer_id: adminUser.id
      }
    });

    const c = await tx.reimbursementRequest.update({
      where: { id: claimId },
      data: {
        status: newStatus,
        approved_paise: approvedPaise,
        review_reason: reason?.trim() || null,
        reviewed_by_id: adminUser.id,
        reviewed_at: new Date()
      },
      include: claimInclude
    });

    await createNotification({
      tx,
      userId: claim.employee_id,
      userName: claim.employee?.name || 'Employee',
      type: `REIMBURSEMENT_${newStatus}`,
      title: `Claim ${claim.claim_code}: ${newStatus.replace('_', ' ')}`,
      message: reason?.trim() || `Approved ₹${(approvedPaise / 100).toFixed(2)}`,
      targetType: 'REIMBURSEMENT',
      targetId: claimId
    });

    await logAudit({
      tx,
      action: `REIMBURSEMENT_${action}`,
      performedById: adminUser.id,
      entityType: 'REIMBURSEMENT',
      entityId: claimId,
      previousValue: { status: claim.status },
      updatedValue: { status: newStatus, approved_paise: approvedPaise },
      reason: reason?.trim() || null
    });

    return c;
  });

  return updated;
}

async function bulkApproveClaims(adminUser, claimIds = []) {
  if (adminUser.role !== 'ADMIN') throw createErr('Admin required.', 403, 'FORBIDDEN');
  if (!Array.isArray(claimIds) || claimIds.length === 0) {
    throw createErr('Select at least one claim.', 400, 'VALIDATION_ERROR');
  }

  const results = [];
  for (const id of claimIds) {
    const c = await prisma.reimbursementRequest.findUnique({ where: { id } });
    if (c && ['SUBMITTED', 'UNDER_REVIEW', 'RESUBMITTED'].includes(c.status)) {
      results.push(await reviewClaim(adminUser, id, { action: 'APPROVE', reason: 'Bulk approved' }));
    }
  }
  return results;
}

/**
 * Consolidated Settlement Payment Batch (supports partial & multi-claim settlement)
 */
async function createSettlement(
  adminUser,
  { employee_id, payment_method, transaction_ref, payment_date, remarks, allocations = [] }
) {
  if (adminUser.role !== 'ADMIN') throw createErr('Admin required.', 403, 'FORBIDDEN');
  if (!employee_id || !payment_method?.trim() || !transaction_ref?.trim() || !allocations.length) {
    throw createErr(
      'Employee, payment method, transaction reference, and at least one claim allocation are required.',
      400,
      'VALIDATION_ERROR'
    );
  }

  let totalPaise = 0;
  const cleanAllocs = [];
  for (const a of allocations) {
    const claim = await prisma.reimbursementRequest.findUnique({ where: { id: a.request_id } });
    if (!claim || claim.employee_id !== employee_id) {
      throw createErr('Invalid claim in settlement batch.', 400, 'VALIDATION_ERROR');
    }
    const outstanding = Math.max(0, claim.approved_paise - claim.settled_paise);
    const allocPaise = toPaise(a.amount);
    if (allocPaise <= 0 || allocPaise > outstanding) {
      throw createErr(
        `Settlement for ${claim.claim_code} exceeds outstanding approved amount (₹${(outstanding / 100).toFixed(2)}).`,
        400,
        'SETTLEMENT_EXCEEDS_APPROVED'
      );
    }
    totalPaise += allocPaise;
    cleanAllocs.push({ request_id: claim.id, allocated_paise: allocPaise, claim });
  }

  const settlement = await prisma.$transaction(async (tx) => {
    const count = await tx.reimbursementSettlement.count();
    const settlementCode = `VASP-SET-${String(count + 1).padStart(4, '0')}`;

    const setRec = await tx.reimbursementSettlement.create({
      data: {
        settlement_code: settlementCode,
        employee_id,
        total_paise: totalPaise,
        payment_date: payment_date ? new Date(payment_date) : new Date(),
        payment_method: payment_method.trim(),
        transaction_ref: transaction_ref.trim(),
        remarks: remarks?.trim() || null,
        processed_by_id: adminUser.id,
        allocations: {
          create: cleanAllocs.map((a) => ({
            request_id: a.request_id,
            allocated_paise: a.allocated_paise
          }))
        }
      },
      include: {
        employee: { select: { id: true, name: true, email: true } },
        allocations: true
      }
    });

    for (const item of cleanAllocs) {
      const newSettled = item.claim.settled_paise + item.allocated_paise;
      const isFull = newSettled >= item.claim.approved_paise;
      await tx.reimbursementRequest.update({
        where: { id: item.request_id },
        data: {
          settled_paise: newSettled,
          status: isFull ? 'REIMBURSED' : 'PARTIALLY_REIMBURSED'
        }
      });
    }

    await createNotification({
      tx,
      userId: employee_id,
      userName: setRec.employee?.name || 'Employee',
      type: 'REIMBURSEMENT_SETTLED',
      title: `Reimbursement Paid: ₹${(totalPaise / 100).toFixed(2)}`,
      message: `Settlement ${settlementCode} (${payment_method.trim()} • Ref: ${transaction_ref.trim()})`,
      targetType: 'REIMBURSEMENT',
      targetId: setRec.id
    });

    await logAudit({
      tx,
      action: 'REIMBURSEMENT_SETTLED',
      performedById: adminUser.id,
      entityType: 'SETTLEMENT',
      entityId: setRec.id,
      updatedValue: { settlement_code: settlementCode, total_paise: totalPaise, transaction_ref }
    });

    return setRec;
  });

  return settlement;
}

async function getAdminReimbursementSummary(adminUser) {
  if (adminUser.role !== 'ADMIN') throw createErr('Admin required.', 403, 'FORBIDDEN');
  const claims = await prisma.reimbursementRequest.findMany({
    include: claimInclude,
    orderBy: { created_at: 'desc' }
  });

  let totalRequestedPaise = 0;
  let pendingApprovalPaise = 0;
  let approvedUnpaidPaise = 0;
  let totalReimbursedPaise = 0;
  let rejectedPaise = 0;
  const byEmployee = {};

  for (const c of claims) {
    totalRequestedPaise += c.requested_paise;
    if (['SUBMITTED', 'UNDER_REVIEW', 'CLARIFICATION_REQUIRED', 'RESUBMITTED'].includes(c.status)) {
      pendingApprovalPaise += c.requested_paise;
    }
    if (c.status === 'REJECTED') {
      rejectedPaise += c.requested_paise;
    }
    const unpaid = Math.max(0, c.approved_paise - c.settled_paise);
    approvedUnpaidPaise += unpaid;
    totalReimbursedPaise += c.settled_paise;

    const empId = c.employee_id;
    if (!byEmployee[empId]) {
      byEmployee[empId] = {
        employee_id: empId,
        employee_name: c.employee?.name || 'Employee',
        employee_email: c.employee?.email || '',
        request_count: 0,
        total_claimed_paise: 0,
        pending_approval_paise: 0,
        approved_paise: 0,
        settled_paise: 0,
        outstanding_payable_paise: 0,
        claims: []
      };
    }
    const g = byEmployee[empId];
    g.request_count++;
    g.total_claimed_paise += c.requested_paise;
    if (['SUBMITTED', 'UNDER_REVIEW', 'CLARIFICATION_REQUIRED', 'RESUBMITTED'].includes(c.status)) {
      g.pending_approval_paise += c.requested_paise;
    }
    g.approved_paise += c.approved_paise;
    g.settled_paise += c.settled_paise;
    g.outstanding_payable_paise += unpaid;
    g.claims.push(c);
  }

  return {
    summary: {
      total_claims: claims.length,
      total_requested_paise: totalRequestedPaise,
      pending_approval_paise: pendingApprovalPaise,
      approved_unpaid_paise: approvedUnpaidPaise,
      total_reimbursed_paise: totalReimbursedPaise,
      rejected_paise: rejectedPaise
    },
    employees: Object.values(byEmployee),
    claims
  };
}

module.exports = {
  listExpenseCategories,
  createExpenseCategory,
  toggleExpenseCategory,
  listClaims,
  getClaimDetail,
  createClaim,
  reviewClaim,
  bulkApproveClaims,
  createSettlement,
  getAdminReimbursementSummary
};
