const procurementService = require('./procurement.service');
const { sendSuccess } = require('../../utils/response');

async function listCategories(req, res, next) {
  try {
    const list = await procurementService.listOrderCategories({
      includeInactive: req.query.include_inactive === 'true'
    });
    return sendSuccess(res, list);
  } catch (err) {
    next(err);
  }
}

async function createCategory(req, res, next) {
  try {
    const cat = await procurementService.createOrderCategory(req.user, req.body.name);
    return sendSuccess(res, cat, 201, 'Order category created.');
  } catch (err) {
    next(err);
  }
}

async function toggleCategory(req, res, next) {
  try {
    const cat = await procurementService.toggleOrderCategory(
      req.user,
      req.params.id,
      req.body.is_active
    );
    return sendSuccess(res, cat);
  } catch (err) {
    next(err);
  }
}

async function listOrders(req, res, next) {
  try {
    const list = await procurementService.listOrders(req.user, req.query);
    return sendSuccess(res, list);
  } catch (err) {
    next(err);
  }
}

async function getOverview(req, res, next) {
  try {
    const data = await procurementService.getProcurementOverview(req.user);
    return sendSuccess(res, data);
  } catch (err) {
    next(err);
  }
}

async function getOrder(req, res, next) {
  try {
    const ord = await procurementService.getOrderDetail(req.user, req.params.id);
    return sendSuccess(res, ord);
  } catch (err) {
    next(err);
  }
}

async function createOrder(req, res, next) {
  try {
    const ord = await procurementService.createOrder(req.user, req.body);
    return sendSuccess(res, ord, 201, 'Order recorded successfully.');
  } catch (err) {
    next(err);
  }
}

async function updateStatuses(req, res, next) {
  try {
    const ord = await procurementService.updateOrderStatuses(req.user, req.params.id, req.body);
    return sendSuccess(res, ord, 200, 'Order updated.');
  } catch (err) {
    next(err);
  }
}

async function reviseEta(req, res, next) {
  try {
    const ord = await procurementService.reviseOrderEta(req.user, req.params.id, req.body);
    return sendSuccess(res, ord, 200, 'Expected delivery date revised.');
  } catch (err) {
    next(err);
  }
}

async function addShipment(req, res, next) {
  try {
    const s = await procurementService.addShipment(req.user, req.params.id, req.body);
    return sendSuccess(res, s, 201, 'Shipment tracking added.');
  } catch (err) {
    next(err);
  }
}

async function confirmReceipt(req, res, next) {
  try {
    const ord = await procurementService.confirmGoodsReceipt(req.user, req.params.id, req.body);
    return sendSuccess(res, ord, 201, 'Goods receipt recorded.');
  } catch (err) {
    next(err);
  }
}

async function addAttachment(req, res, next) {
  try {
    const att = await procurementService.addOrderAttachment(req.user, req.params.id, req.body);
    return sendSuccess(res, att, 201, 'Document uploaded.');
  } catch (err) {
    next(err);
  }
}

async function linkModule(req, res, next) {
  try {
    const dep = await procurementService.linkOrderToModule(req.user, req.params.id, req.body);
    return sendSuccess(res, dep, 201, 'Procurement dependency linked.');
  } catch (err) {
    next(err);
  }
}

async function getProjectFinancials(req, res, next) {
  try {
    const summary = await procurementService.getProjectFinancialSummary(
      req.user,
      req.params.projectId
    );
    return sendSuccess(res, summary);
  } catch (err) {
    next(err);
  }
}

module.exports = {
  listCategories,
  createCategory,
  toggleCategory,
  listOrders,
  getOverview,
  getOrder,
  createOrder,
  updateStatuses,
  reviseEta,
  addShipment,
  confirmReceipt,
  addAttachment,
  linkModule,
  getProjectFinancials
};
