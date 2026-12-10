const express = require('express');
const router = express.Router();
const savedSponsorController = require('../controllers/savedSponsorController');
const authMiddleware = require('../middleware/authMiddleware');

router.use(authMiddleware);

router.get('/', savedSponsorController.getSavedSponsors);
router.post('/', savedSponsorController.createSavedSponsor);
router.patch('/:id/note', savedSponsorController.updateSavedSponsorNote);
router.delete('/:id', savedSponsorController.deleteSavedSponsor);

module.exports = router;
