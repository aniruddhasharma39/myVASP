const express = require('express');
const ctrl = require('./reimbursements.controller');
const { authenticate, authorize } = require('../../middleware/auth');

const router = express.Router();
router.use(authenticate);

router.get('/categories', ctrl.listCategories);
router.post('/categories', authorize('ADMIN'), ctrl.createCategory);
router.patch('/categories/:id', authorize('ADMIN'), ctrl.toggleCategory);

router.get('/admin/summary', authorize('ADMIN'), ctrl.getAdminSummary);
router.post('/bulk-approve', authorize('ADMIN'), ctrl.bulkApprove);
router.post('/settlements', authorize('ADMIN'), ctrl.createSettlement);

router.get('/', ctrl.listClaims);
router.post('/', ctrl.createClaim);
router.get('/:id', ctrl.getClaim);
router.patch('/:id/review', authorize('ADMIN'), ctrl.reviewClaim);

module.exports = router;
