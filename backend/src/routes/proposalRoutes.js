const express = require('express');
const router = express.Router();
const proposalController = require('../controllers/proposalController');
const authMiddleware = require('../middleware/authMiddleware');
const { proposalDocumentUpload } = require('../middleware/proposalDocumentUpload');
const { isTestToolsEnabled } = require('../config/runtimeConfig');

router.use(authMiddleware);

router.get('/', proposalController.getProposals);
router.post('/', proposalDocumentUpload, proposalController.createProposal);
router.put('/:id', proposalDocumentUpload, proposalController.updateProposal);
router.patch('/:id/submit', proposalController.submitProposal);
router.patch('/:id/cancel', proposalController.cancelProposal);
router.patch('/:id/simulate-status', (req, res, next) => {
  if (!isTestToolsEnabled()) return res.status(404).json({ success: false, message: 'Endpoint tidak tersedia.' });
  return next();
}, proposalController.simulateSponsorStatus);
router.delete('/:id', proposalController.deleteProposal);

module.exports = router;
