const prisma = require('../../config/db');
const { logAudit, createNotification } = require('../../utils/auditLogger');

const DEFAULT_ORDER_CATEGORIES = [
  'Electronic Components',
  'Sensors',
  'Microcontrollers',
  'Communication Modules',
  'PCB Manufacturing',
  'Tools and Equipment',
  'Mechanical Components',
  'Power Supply',
  'Office Supplies',
  'Other'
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

function computeDeliveryHealth(order, now = new Date()) {
  if (order.order_status === 'DELIVERED' || order.actual_delivery_date) return 'DELIVERED';
  if (order.order_status === 'CANCELLED' || order.order_status === 'RETURNED') return order.order_status;
  if (!order.current_eta) return 'DELIVERY_DATE_UNAVAILABLE';
  const eta = new Date(order.current_eta);
  const diffDays = (eta.getTime() - now.getTime()) / (1000 * 60 * 60 * 24);
  if (diffDays < 0) return 'DELIVERY_OVERDUE';
  if (diffDays <= 2) return 'ARRIVING_SOON';
  return 'ON_TRACK';
}

async function ensureOrderCategoriesSeeded() {
  const count = await prisma.orderCategory.count();
  if (count === 0) {
    await prisma.orderCategory.createMany({
      data: DEFAULT_ORDER_CATEGORIES.map((name) => ({ name })),
      skipDuplicates: true
    });
  }
}

async function listOrderCategories({ includeInactive = false } = {}) {
  await ensureOrderCategoriesSeeded();
  return prisma.orderCategory.findMany({
    where: includeInactive ? {} : { is_active: true },
    orderBy: { name: 'asc' }
  });
}

async function createOrderCategory(adminUser, name) {
  if (adminUser.role !== 'ADMIN') throw createErr('Admin required.', 403, 'FORBIDDEN');
  if (!name?.trim()) throw createErr('Category name required.', 400, 'VALIDATION_ERROR');
  return prisma.orderCategory.create({ data: { name: name.trim() } });
}

async function toggleOrderCategory(adminUser, id, isActive) {
  if (adminUser.role !== 'ADMIN') throw createErr('Admin required.', 403, 'FORBIDDEN');
  return prisma.orderCategory.update({ where: { id }, data: { is_active: Boolean(isActive) } });
}

const orderInclude = {
  category: true,
  orderedBy: { select: { id: true, name: true, email: true } },
  createdBy: { select: { id: true, name: true, email: true } },
  paidBy: { select: { id: true, name: true, email: true } },
  items: true,
  allocations: {
    include: {
      project: { select: { id: true, name: true, project_code: true } },
      subProject: { select: { id: true, name: true } },
      module: { select: { id: true, name: true } }
    }
  },
  shipments: { orderBy: { created_at: 'desc' } },
  deliveryRevisions: { orderBy: { created_at: 'desc' } },
  receipts: {
    include: { receivedBy: { select: { id: true, name: true } } },
    orderBy: { created_at: 'desc' }
  },
  attachments: {
    select: {
      id: true,
      doc_type: true,
      file_name: true,
      mime_type: true,
      file_size: true,
      created_at: true
    },
    orderBy: { created_at: 'desc' }
  },
  dependencies: {
    include: {
      module: {
        select: {
          id: true,
          name: true,
          planned_start_date: true,
          subProject: { select: { id: true, name: true, project_id: true } }
        }
      }
    }
  },
  reimbursements: {
    select: {
      id: true,
      claim_code: true,
      status: true,
      requested_paise: true,
      approved_paise: true,
      settled_paise: true
    }
  },
  activities: { orderBy: { created_at: 'desc' } }
};

function enrichOrder(order, user) {
  const deliveryHealth = computeDeliveryHealth(order);
  const canViewSensitivePayment =
    user.role === 'ADMIN' ||
    order.ordered_by_id === user.id ||
    order.created_by_id === user.id ||
    order.paid_by_id === user.id;

  const reimbursedTotalPaise = (order.reimbursements || [])
    .filter((r) => r.status !== 'REJECTED' && r.status !== 'CANCELLED')
    .reduce((s, r) => s + (r.requested_paise || 0), 0);

  return {
    ...order,
    delivery_health: deliveryHealth,
    payment_reference: canViewSensitivePayment ? order.payment_reference : null,
    eligible_reimbursement_paise:
      order.payment_source === 'EMPLOYEE_PAID'
        ? Math.max(0, order.total_paise - reimbursedTotalPaise)
        : 0
  };
}

async function listOrders(user, { project_id, sub_project_id, status, category_id, search } = {}) {
  const where = { is_archived: false };
  if (status && status !== 'ALL') where.order_status = status;
  if (category_id) where.category_id = category_id;
  if (project_id || sub_project_id) {
    where.allocations = {
      some: {
        ...(project_id ? { project_id } : {}),
        ...(sub_project_id ? { sub_project_id } : {})
      }
    };
  }

  if (user.role !== 'ADMIN') {
    where.OR = [
      { ordered_by_id: user.id },
      { created_by_id: user.id },
      { is_general_resource: true },
      {
        allocations: {
          some: {
            project: {
              subProjects: {
                some: {
                  OR: [
                    { primary_assignee_id: user.id },
                    { collaborators: { some: { user_id: user.id } } }
                  ]
                }
              }
            }
          }
        }
      }
    ];
  }

  const orders = await prisma.order.findMany({
    where,
    include: orderInclude,
    orderBy: { order_date: 'desc' }
  });

  let result = orders.map((o) => enrichOrder(o, user));
  if (search?.trim()) {
    const q = search.trim().toLowerCase();
    result = result.filter(
      (o) =>
        o.title.toLowerCase().includes(q) ||
        o.supplier_name.toLowerCase().includes(q) ||
        o.order_code.toLowerCase().includes(q) ||
        (o.external_order_ref || '').toLowerCase().includes(q)
    );
  }
  return result;
}

async function getOrderDetail(user, orderId) {
  const order = await prisma.order.findUnique({
    where: { id: orderId },
    include: orderInclude
  });
  if (!order) throw createErr('Order not found.', 404, 'NOT_FOUND');

  if (user.role !== 'ADMIN') {
    const isOwner = order.ordered_by_id === user.id || order.created_by_id === user.id;
    if (!isOwner && !order.is_general_resource) {
      const projectIds = (order.allocations || []).map((a) => a.project_id).filter(Boolean);
      const assigned = projectIds.length
        ? await prisma.subProject.findFirst({
            where: {
              project_id: { in: projectIds },
              OR: [
                { primary_assignee_id: user.id },
                { collaborators: { some: { user_id: user.id } } }
              ]
            }
          })
        : null;
      if (!assigned) throw createErr('Not authorized to view this order.', 403, 'FORBIDDEN');
    }
  }

  return enrichOrder(order, user);
}

async function createOrder(user, data) {
  if (!data.title?.trim() || !data.supplier_name?.trim()) {
    throw createErr('Order title and supplier name are required.', 400, 'VALIDATION_ERROR');
  }

  // Duplicate detection on external_order_ref or invoice_number
  if (!data.confirm_duplicate && (data.external_order_ref?.trim() || data.invoice_number?.trim())) {
    const dup = await prisma.order.findFirst({
      where: {
        is_archived: false,
        OR: [
          ...(data.external_order_ref?.trim()
            ? [{ external_order_ref: data.external_order_ref.trim() }]
            : []),
          ...(data.invoice_number?.trim() ? [{ invoice_number: data.invoice_number.trim() }] : [])
        ]
      }
    });
    if (dup) {
      throw createErr(
        `Possible duplicate order detected (${dup.order_code}: ${dup.title}). Confirm to proceed.`,
        409,
        'DUPLICATE_WARNING'
      );
    }
  }

  const rawItems = Array.isArray(data.items) ? data.items : [];
  let subtotalPaise = 0;
  let itemTaxPaise = 0;
  let itemDiscountPaise = 0;

  const cleanItems = rawItems
    .filter((i) => i && i.item_name?.trim())
    .map((i) => {
      const qty = Math.max(1, parseInt(i.quantity, 10) || 1);
      const unitPaise = toPaise(i.unit_price);
      const taxP = toPaise(i.tax_amount);
      const discP = toPaise(i.discount);
      const lineTotal = Math.max(0, qty * unitPaise + taxP - discP);
      subtotalPaise += qty * unitPaise;
      itemTaxPaise += taxP;
      itemDiscountPaise += discP;
      return {
        item_name: i.item_name.trim(),
        part_number: i.part_number?.trim() || null,
        specification: i.specification?.trim() || null,
        quantity: qty,
        unit_price_paise: unitPaise,
        tax_paise: taxP,
        discount_paise: discP,
        line_total_paise: lineTotal
      };
    });

  const shippingPaise = toPaise(data.shipping_charges);
  const extraTaxPaise = data.items?.length ? itemTaxPaise : toPaise(data.tax_amount);
  const extraDiscPaise = data.items?.length ? itemDiscountPaise : toPaise(data.discount);
  const totalPaise =
    cleanItems.length > 0
      ? Math.max(0, subtotalPaise + extraTaxPaise + shippingPaise - extraDiscPaise)
      : toPaise(data.total_amount);

  if (totalPaise <= 0) {
    throw createErr('Total order amount must be greater than zero.', 400, 'VALIDATION_ERROR');
  }

  // Allocations validation
  const rawAllocations = Array.isArray(data.allocations) ? data.allocations : [];
  const cleanAllocations =
    rawAllocations.length > 0
      ? rawAllocations.map((a) => ({
          scope_type: a.scope_type || 'GENERAL',
          project_id: a.project_id || null,
          sub_project_id: a.sub_project_id || null,
          module_id: a.module_id || null,
          allocated_paise: toPaise(a.allocated_amount)
        }))
      : [
          {
            scope_type: 'GENERAL',
            project_id: null,
            sub_project_id: null,
            module_id: null,
            allocated_paise: totalPaise
          }
        ];

  const allocatedSum = cleanAllocations.reduce((s, a) => s + a.allocated_paise, 0);
  if (allocatedSum > totalPaise) {
    throw createErr(
      'Total allocated amount across projects cannot exceed the order total.',
      400,
      'ALLOCATION_EXCEEDS_TOTAL'
    );
  }

  const isGeneral = cleanAllocations.every((a) => a.scope_type === 'GENERAL');
  const eta = data.estimated_delivery_date ? new Date(data.estimated_delivery_date) : null;
  const orderDate = data.order_date ? new Date(data.order_date) : new Date();
  const paymentSource = data.payment_source || 'COMPANY_PAID';
  const paymentStatus = data.payment_status || (paymentSource === 'EMPLOYEE_PAID' ? 'PAID' : 'UNPAID');
  const paidPaise = paymentStatus === 'PAID' ? totalPaise : toPaise(data.paid_amount);

  const created = await prisma.$transaction(async (tx) => {
    const count = await tx.order.count();
    const orderCode = `VASP-ORD-${String(count + 1).padStart(4, '0')}`;

    const ord = await tx.order.create({
      data: {
        order_code: orderCode,
        title: data.title.trim(),
        description: data.description?.trim() || null,
        supplier_name: data.supplier_name.trim(),
        supplier_website: data.supplier_website?.trim() || null,
        external_order_ref: data.external_order_ref?.trim() || null,
        category_id: data.category_id || null,
        ordered_by_id: data.ordered_by_id || user.id,
        created_by_id: user.id,
        paid_by_id: paymentSource === 'EMPLOYEE_PAID' ? data.paid_by_id || user.id : null,
        order_date: orderDate,
        original_eta: eta,
        current_eta: eta,
        order_status: data.order_status || 'ORDERED',
        payment_status: paymentStatus,
        invoice_status: data.invoice_number ? 'UPLOADED' : data.invoice_status || 'PENDING_UPLOAD',
        payment_source: paymentSource,
        payment_method: data.payment_method?.trim() || null,
        payment_date: data.payment_date ? new Date(data.payment_date) : null,
        payment_reference: data.payment_reference?.trim() || null,
        invoice_number: data.invoice_number?.trim() || null,
        invoice_date: data.invoice_date ? new Date(data.invoice_date) : null,
        currency: data.currency || 'INR',
        subtotal_paise: cleanItems.length ? subtotalPaise : totalPaise,
        tax_paise: extraTaxPaise,
        shipping_paise: shippingPaise,
        discount_paise: extraDiscPaise,
        total_paise: totalPaise,
        paid_paise: paidPaise,
        delivery_location: data.delivery_location?.trim() || null,
        delivery_instructions: data.delivery_instructions?.trim() || null,
        is_general_resource: isGeneral,
        items: cleanItems.length ? { create: cleanItems } : undefined,
        allocations: { create: cleanAllocations },
        shipments:
          data.tracking_number?.trim() || data.tracking_url?.trim() || data.courier_name?.trim()
            ? {
                create: {
                  courier_name: data.courier_name?.trim() || null,
                  tracking_number: data.tracking_number?.trim() || null,
                  tracking_url: data.tracking_url?.trim() || null,
                  supplier_order_url: data.supplier_order_url?.trim() || null,
                  estimated_arrival: eta,
                  status: 'PENDING'
                }
              }
            : undefined,
        activities: {
          create: {
            event_type: 'ORDER_CREATED',
            description: `Order ${orderCode} recorded (${data.supplier_name.trim()}).`,
            actor_name: user.name || user.email
          }
        }
      },
      include: orderInclude
    });

    await logAudit({
      tx,
      action: 'ORDER_CREATED',
      performedById: user.id,
      entityType: 'ORDER',
      entityId: ord.id,
      updatedValue: { order_code: ord.order_code, total_paise: totalPaise, supplier: ord.supplier_name }
    });

    return ord;
  });

  return enrichOrder(created, user);
}

async function updateOrderStatuses(user, orderId, data) {
  const existing = await getOrderDetail(user, orderId);
  const updates = {};
  const events = [];

  if (data.order_status && data.order_status !== existing.order_status) {
    updates.order_status = data.order_status;
    if (data.order_status === 'DELIVERED') updates.actual_delivery_date = new Date();
    events.push(`Order status → ${data.order_status}`);
  }
  if (data.payment_status && data.payment_status !== existing.payment_status) {
    updates.payment_status = data.payment_status;
    if (data.payment_status === 'PAID') updates.paid_paise = existing.total_paise;
    events.push(`Payment status → ${data.payment_status}`);
  }
  if (data.invoice_status && data.invoice_status !== existing.invoice_status) {
    if (data.invoice_status === 'VERIFIED' && user.role !== 'ADMIN') {
      throw createErr('Only administrators can verify invoices.', 403, 'FORBIDDEN');
    }
    updates.invoice_status = data.invoice_status;
    events.push(`Invoice status → ${data.invoice_status}`);
  }
  if (data.refunded_amount !== undefined) {
    updates.refunded_paise = toPaise(data.refunded_amount);
    events.push(`Refund recorded: ₹${(updates.refunded_paise / 100).toFixed(2)}`);
  }

  if (Object.keys(updates).length === 0) return existing;

  const updated = await prisma.$transaction(async (tx) => {
    const o = await tx.order.update({
      where: { id: orderId },
      data: {
        ...updates,
        activities: {
          create: {
            event_type: 'STATUS_UPDATED',
            description: events.join(' | '),
            actor_name: user.name || user.email
          }
        }
      },
      include: orderInclude
    });

    await logAudit({
      tx,
      action: 'ORDER_STATUS_UPDATED',
      performedById: user.id,
      entityType: 'ORDER',
      entityId: orderId,
      previousValue: {
        order_status: existing.order_status,
        payment_status: existing.payment_status,
        invoice_status: existing.invoice_status
      },
      updatedValue: updates
    });
    return o;
  });

  return enrichOrder(updated, user);
}

async function reviseOrderEta(user, orderId, { revised_eta, reason }) {
  if (!revised_eta || !reason?.trim()) {
    throw createErr('Revised ETA and reason are required.', 400, 'VALIDATION_ERROR');
  }
  const existing = await getOrderDetail(user, orderId);
  const newEta = new Date(revised_eta);
  const prevEta = existing.current_eta ? new Date(existing.current_eta) : new Date(existing.order_date);
  const delayDays = Math.round((newEta.getTime() - prevEta.getTime()) / (1000 * 60 * 60 * 24));

  const updated = await prisma.$transaction(async (tx) => {
    await tx.deliveryDateRevision.create({
      data: {
        order_id: orderId,
        previous_eta: prevEta,
        revised_eta: newEta,
        delay_days: delayDays,
        reason: reason.trim(),
        updated_by_id: user.id
      }
    });

    const o = await tx.order.update({
      where: { id: orderId },
      data: {
        original_eta: existing.original_eta || newEta,
        current_eta: newEta,
        activities: {
          create: {
            event_type: 'ETA_REVISED',
            description: `ETA revised to ${newEta.toISOString().slice(0, 10)} (${delayDays >= 0 ? `+${delayDays}` : delayDays}d): ${reason.trim()}`,
            actor_name: user.name || user.email
          }
        }
      },
      include: orderInclude
    });

    // Notify modules depending on this order if delayed
    if (delayDays > 0 && existing.dependencies?.length) {
      for (const dep of existing.dependencies) {
        await tx.procurementDependency.update({
          where: { id: dep.id },
          data: { status: 'DELAYED' }
        });
        if (dep.module?.subProject?.project_id) {
          await createNotification({
            tx,
            userId: existing.ordered_by_id,
            userName: existing.orderedBy?.name || 'Employee',
            type: 'PROCUREMENT_DELAYED',
            title: `Delivery Delayed: ${existing.title}`,
            message: `New ETA ${newEta.toISOString().slice(0, 10)} may impact module ${dep.module.name}.`,
            targetType: 'ORDER',
            targetId: orderId
          });
        }
      }
    }

    return o;
  });

  return enrichOrder(updated, user);
}

async function addShipment(user, orderId, data) {
  await getOrderDetail(user, orderId);
  const shipment = await prisma.orderShipment.create({
    data: {
      order_id: orderId,
      courier_name: data.courier_name?.trim() || null,
      tracking_number: data.tracking_number?.trim() || null,
      tracking_url: data.tracking_url?.trim() || null,
      supplier_order_url: data.supplier_order_url?.trim() || null,
      estimated_arrival: data.estimated_arrival ? new Date(data.estimated_arrival) : null,
      status: data.status || 'IN_TRANSIT',
      latest_event: data.latest_event?.trim() || 'Tracking details added'
    }
  });

  await prisma.orderActivity.create({
    data: {
      order_id: orderId,
      event_type: 'SHIPMENT_ADDED',
      description: `Tracking ${data.tracking_number || data.courier_name || ''} added.`,
      actor_name: user.name || user.email
    }
  });

  return shipment;
}

async function confirmGoodsReceipt(user, orderId, data) {
  const existing = await getOrderDetail(user, orderId);
  const receivedQty = parseInt(data.received_qty, 10) || 0;
  const acceptedQty = parseInt(data.accepted_qty, 10) || receivedQty;
  const damagedQty = parseInt(data.damaged_qty, 10) || 0;
  const missingQty = parseInt(data.missing_qty, 10) || 0;

  const totalOrderedQty = (existing.items || []).reduce((s, i) => s + (i.quantity || 0), 0);
  const prevReceivedTotal = (existing.receipts || []).reduce((s, r) => s + (r.accepted_qty || 0), 0);
  const newReceivedTotal = prevReceivedTotal + acceptedQty;

  const isComplete = totalOrderedQty === 0 || newReceivedTotal >= totalOrderedQty;

  const updated = await prisma.$transaction(async (tx) => {
    await tx.goodsReceipt.create({
      data: {
        order_id: orderId,
        received_by_id: user.id,
        received_qty: receivedQty,
        accepted_qty: acceptedQty,
        damaged_qty: damagedQty,
        missing_qty: missingQty,
        condition: data.condition || (damagedQty > 0 ? 'DAMAGED' : 'GOOD'),
        remarks: data.remarks?.trim() || null
      }
    });

    const o = await tx.order.update({
      where: { id: orderId },
      data: {
        order_status: isComplete ? 'DELIVERED' : 'PARTIALLY_DELIVERED',
        actual_delivery_date: isComplete ? new Date() : existing.actual_delivery_date,
        activities: {
          create: {
            event_type: 'GOODS_RECEIPT',
            description: `Physical receipt confirmed: ${acceptedQty} accepted, ${damagedQty} damaged, ${missingQty} missing.`,
            actor_name: user.name || user.email
          }
        }
      },
      include: orderInclude
    });

    if (isComplete && existing.dependencies?.length) {
      await tx.procurementDependency.updateMany({
        where: { order_id: orderId },
        data: { status: 'RESOLVED' }
      });
    }

    await logAudit({
      tx,
      action: 'GOODS_RECEIPT_CONFIRMED',
      performedById: user.id,
      entityType: 'ORDER',
      entityId: orderId,
      updatedValue: { acceptedQty, damagedQty, missingQty, isComplete }
    });

    return o;
  });

  return enrichOrder(updated, user);
}

async function addOrderAttachment(user, orderId, data) {
  await getOrderDetail(user, orderId);
  if (!data.file_name || !data.file_data) {
    throw createErr('File name and content are required.', 400, 'VALIDATION_ERROR');
  }
  const att = await prisma.orderAttachment.create({
    data: {
      order_id: orderId,
      doc_type: data.doc_type || 'INVOICE',
      file_name: data.file_name,
      file_data: data.file_data,
      mime_type: data.mime_type || 'application/octet-stream',
      file_size: data.file_size || data.file_data.length,
      uploaded_by_id: user.id
    }
  });

  if (data.doc_type === 'INVOICE') {
    await prisma.order.update({
      where: { id: orderId },
      data: { invoice_status: 'UPLOADED' }
    });
  }

  await prisma.orderActivity.create({
    data: {
      order_id: orderId,
      event_type: 'ATTACHMENT_UPLOADED',
      description: `${data.doc_type || 'Document'} uploaded: ${data.file_name}`,
      actor_name: user.name || user.email
    }
  });

  return { id: att.id, doc_type: att.doc_type, file_name: att.file_name, created_at: att.created_at };
}

async function linkOrderToModule(user, orderId, { module_id, description }) {
  await getOrderDetail(user, orderId);
  const mod = await prisma.projectModule.findUnique({ where: { id: module_id } });
  if (!mod) throw createErr('Module not found.', 404, 'NOT_FOUND');

  return prisma.procurementDependency.upsert({
    where: { order_id_module_id: { order_id: orderId, module_id } },
    update: { description: description?.trim() || null },
    create: {
      order_id: orderId,
      module_id,
      description: description?.trim() || null,
      status: 'WAITING'
    }
  });
}

/**
 * Consolidated Project Financial Summary (non-double-counting!)
 */
async function getProjectFinancialSummary(user, projectId) {
  const project = await prisma.project.findUnique({
    where: { id: projectId },
    include: {
      subProjects: { select: { id: true, name: true } }
    }
  });
  if (!project) throw createErr('Project not found.', 404, 'NOT_FOUND');

  const allocations = await prisma.orderAllocation.findMany({
    where: { project_id: projectId },
    include: { order: true, subProject: { select: { id: true, name: true } } }
  });

  let totalProcurementPaise = 0;
  let paidProcurementPaise = 0;
  let refundedPaise = 0;
  const subProjectTotals = {};

  for (const alloc of allocations) {
    const o = alloc.order;
    if (!o || o.order_status === 'CANCELLED') continue;
    totalProcurementPaise += alloc.allocated_paise;
    if (o.payment_status === 'PAID') {
      paidProcurementPaise += alloc.allocated_paise;
    } else if (o.total_paise > 0) {
      paidProcurementPaise += Math.round((alloc.allocated_paise * o.paid_paise) / o.total_paise);
    }
    if (o.total_paise > 0 && o.refunded_paise > 0) {
      refundedPaise += Math.round((alloc.allocated_paise * o.refunded_paise) / o.total_paise);
    }
    const subKey = alloc.sub_project_id || 'PARENT';
    subProjectTotals[subKey] = (subProjectTotals[subKey] || 0) + alloc.allocated_paise;
  }

  // Non-order reimbursements ONLY (linked_order_id IS NULL) to prevent double-counting!
  const claims = await prisma.reimbursementRequest.findMany({
    where: { project_id: projectId }
  });

  let approvedNonOrderExpensePaise = 0;
  let pendingExpenseClaimsPaise = 0;
  let reimbursementsPayablePaise = 0;
  let reimbursementsSettledPaise = 0;

  for (const c of claims) {
    if (['SUBMITTED', 'UNDER_REVIEW', 'CLARIFICATION_REQUIRED', 'RESUBMITTED'].includes(c.status)) {
      pendingExpenseClaimsPaise += c.requested_paise;
    }
    const isApproved = ['APPROVED', 'PARTIALLY_APPROVED', 'PARTIALLY_REIMBURSED', 'REIMBURSED'].includes(c.status);
    if (isApproved) {
      if (!c.linked_order_id) {
        approvedNonOrderExpensePaise += c.approved_paise;
        if (c.sub_project_id) {
          subProjectTotals[c.sub_project_id] = (subProjectTotals[c.sub_project_id] || 0) + c.approved_paise;
        }
      }
      reimbursementsSettledPaise += c.settled_paise;
      reimbursementsPayablePaise += Math.max(0, c.approved_paise - c.settled_paise);
    }
  }

  const netExpenditurePaise = Math.max(
    0,
    totalProcurementPaise + approvedNonOrderExpensePaise - refundedPaise
  );

  return {
    project_id: projectId,
    budget_paise: project.budget_paise,
    total_procurement_paise: totalProcurementPaise,
    paid_procurement_paise: paidProcurementPaise,
    outstanding_procurement_paise: Math.max(0, totalProcurementPaise - paidProcurementPaise),
    approved_non_procurement_paise: approvedNonOrderExpensePaise,
    pending_expense_claims_paise: pendingExpenseClaimsPaise,
    reimbursements_payable_paise: reimbursementsPayablePaise,
    reimbursements_settled_paise: reimbursementsSettledPaise,
    refunds_received_paise: refundedPaise,
    net_expenditure_paise: netExpenditurePaise,
    sub_project_breakdown: project.subProjects.map((s) => ({
      sub_project_id: s.id,
      name: s.name,
      expenditure_paise: subProjectTotals[s.id] || 0
    }))
  };
}

async function getProcurementOverview(adminUser) {
  if (adminUser.role !== 'ADMIN') throw createErr('Admin required.', 403, 'FORBIDDEN');
  const orders = await prisma.order.findMany({
    where: { is_archived: false },
    include: orderInclude,
    orderBy: { order_date: 'desc' }
  });

  const now = new Date();
  const currMonthKey = `${now.getUTCFullYear()}-${String(now.getUTCMonth() + 1).padStart(2, '0')}`;
  let totalValuePaise = 0;
  let monthOrders = 0;
  let inTransit = 0;
  let overdue = 0;
  let delivered = 0;
  let pendingInvoices = 0;
  let outstandingPaymentsPaise = 0;
  let employeePaidPendingReimb = 0;

  for (const o of orders) {
    if (o.order_status === 'CANCELLED') continue;
    totalValuePaise += o.total_paise;
    if (o.order_date.toISOString().startsWith(currMonthKey)) monthOrders++;
    if (['SHIPPED', 'PROCESSING', 'CONFIRMED'].includes(o.order_status)) inTransit++;
    if (o.order_status === 'DELIVERED') delivered++;
    if (computeDeliveryHealth(o, now) === 'DELIVERY_OVERDUE') overdue++;
    if (['NOT_AVAILABLE', 'PENDING_UPLOAD', 'CORRECTION_REQUIRED'].includes(o.invoice_status)) {
      pendingInvoices++;
    }
    outstandingPaymentsPaise += Math.max(0, o.total_paise - o.paid_paise);
    if (o.payment_source === 'EMPLOYEE_PAID') {
      const settled = (o.reimbursements || []).reduce((s, r) => s + (r.settled_paise || 0), 0);
      if (settled < o.total_paise) employeePaidPendingReimb++;
    }
  }

  return {
    summary: {
      total_orders: orders.length,
      total_value_paise: totalValuePaise,
      orders_this_month: monthOrders,
      in_transit: inTransit,
      overdue_deliveries: overdue,
      delivered_orders: delivered,
      pending_invoices: pendingInvoices,
      outstanding_payments_paise: outstandingPaymentsPaise,
      employee_paid_pending_reimbursement: employeePaidPendingReimb
    },
    orders: orders.map((o) => enrichOrder(o, adminUser))
  };
}

module.exports = {
  listOrderCategories,
  createOrderCategory,
  toggleOrderCategory,
  listOrders,
  getOrderDetail,
  createOrder,
  updateOrderStatuses,
  reviseOrderEta,
  addShipment,
  confirmGoodsReceipt,
  addOrderAttachment,
  linkOrderToModule,
  getProjectFinancialSummary,
  getProcurementOverview
};
