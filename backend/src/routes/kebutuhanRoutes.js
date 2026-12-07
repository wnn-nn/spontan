const express = require('express');
const router = express.Router();
const kebutuhanController = require('../controllers/kebutuhanController');
const authMiddleware = require('../middleware/authMiddleware');

router.use(authMiddleware);

router.get('/', kebutuhanController.getKebutuhanByEvent);
router.post('/', kebutuhanController.createKebutuhan);
router.put('/:id', kebutuhanController.updateKebutuhan);
router.delete('/:id', kebutuhanController.deleteKebutuhan);

module.exports = router;
