const reimbService = require('./reimbursements.service');
const { sendSuccess } = require('../../utils/response');

async function listCategories(req, res, next) {
  try {
    const list = await reimbService.listExpenseCategories({
      includeInactive: req.query.include_inactive === 'true'
    });
    return sendSuccess(res, list);
  } catch (err) {
    next(err);
  }
}

async function createCategory(req, res, next) {
  try {
    const cat = await reimbService.createExpenseCategory(req.user, req.body.name);
    return sendSuccess(res, cat, 201, 'Expense category created.');
  } catch (err) {
    next(err);
  }
}

async function toggleCategory(req, res, next) {
  try {
    const cat = await reimbService.toggleExpenseCategory(
      req.user,
      req.params.id,
      req.body.is_active
    );
    return sendSuccess(res, cat);
  } catch (err) {
    next(err);
  }
}

async function listClaims(req, res, next) {
  try {
    const list = await reimbService.listClaims(req.user, req.query);
    return sendSuccess(res, list);
  } catch (err) {
    next(err);
  }
}

async function getAdminSummary(req, res, next) {
  try {
    const data = await reimbService.getAdminReimbursementSummary(req.user);
    return sendSuccess(res, data);
  } catch (err) {
    next(err);
  }
}

async function getClaim(req, res, next) {
  try {
    const claim = await reimbService.getClaimDetail(req.user, req.params.id);
    return sendSuccess(res, claim);
  } catch (err) {
    next(err);
  }
}

async function createClaim(req, res, next) {
  try {
    const claim = await reimbService.createClaim(req.user, req.body);
    return sendSuccess(res, claim, 201, 'Reimbursement request saved.');
  } catch (err) {
    next(err);
  }
}

async function reviewClaim(req, res, next) {
  try {
    const claim = await reimbService.reviewClaim(req.user, req.params.id, req.body);
    return sendSuccess(res, claim, 200, 'Claim reviewed.');
  } catch (err) {
    next(err);
  }
}

async function bulkApprove(req, res, next) {
  try {
    const list = await reimbService.bulkApproveClaims(req.user, req.body.claim_ids || []);
    return sendSuccess(res, list, 200, `${list.length} claim(s) approved.`);
  } catch (err) {
    next(err);
  }
}

async function createSettlement(req, res, next) {
  try {
    const s = await reimbService.createSettlement(req.user, req.body);
    return sendSuccess(res, s, 201, 'Settlement recorded.');
  } catch (err) {
    next(err);
  }
}

module.exports = {
  listCategories,
  createCategory,
  toggleCategory,
  listClaims,
  getAdminSummary,
  getClaim,
  createClaim,
  reviewClaim,
  bulkApprove,
  createSettlement
};
