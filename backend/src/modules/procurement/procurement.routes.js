const express = require('express');
const ctrl = require('./procurement.controller');
const { authenticate, authorize } = require('../../middleware/auth');

const router = express.Router();
router.use(authenticate);

router.get('/categories', ctrl.listCategories);
router.post('/categories', authorize('ADMIN'), ctrl.createCategory);
router.patch('/categories/:id', authorize('ADMIN'), ctrl.toggleCategory);

router.get('/overview', authorize('ADMIN'), ctrl.getOverview);
router.get('/project/:projectId/financials', ctrl.getProjectFinancials);

router.get('/', ctrl.listOrders);
router.post('/', ctrl.createOrder);
router.get('/:id', ctrl.getOrder);
router.patch('/:id/status', ctrl.updateStatuses);
router.patch('/:id/eta', ctrl.reviseEta);
router.post('/:id/shipments', ctrl.addShipment);
router.post('/:id/receipts', ctrl.confirmReceipt);
router.post('/:id/attachments', ctrl.addAttachment);
router.post('/:id/dependencies', ctrl.linkModule);

module.exports = router;
