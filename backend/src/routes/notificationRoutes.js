const express = require('express');
const router = express.Router();
const authMiddleware = require('../middleware/authMiddleware');
const {
  registerDeviceToken,
  unregisterDeviceToken,
  getPushStatus,
} = require('../controllers/notificationTokenController');

router.use(authMiddleware);
router.post('/device-token', registerDeviceToken);
router.delete('/device-token', unregisterDeviceToken);
router.get('/push-status', getPushStatus);

module.exports = router;
