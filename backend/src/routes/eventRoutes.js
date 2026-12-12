const express = require('express');
const router = express.Router();
const eventController = require('../controllers/eventController');
const authMiddleware = require('../middleware/authMiddleware');
const { eventPosterUpload } = require('../middleware/eventPosterUpload');

router.use(authMiddleware);

router.get('/', eventController.getMyEvents);
router.get('/:id', eventController.getEvent);
router.post('/', eventPosterUpload, eventController.createEvent);
router.put('/:id', eventPosterUpload, eventController.updateEvent);
router.delete('/:id', eventController.deleteEvent);

module.exports = router;
