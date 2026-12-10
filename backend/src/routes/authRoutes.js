const express = require('express');
const router = express.Router();
const authController = require('../controllers/authController');
const authMiddleware = require('../middleware/authMiddleware');
const { loginRateLimiter } = require('../middleware/loginRateLimiter');

router.post('/register', authController.register);
router.post('/login', loginRateLimiter, authController.login);
router.get('/me', authMiddleware, authController.getMe);

module.exports = router;
