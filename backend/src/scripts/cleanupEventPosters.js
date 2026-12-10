const pool = require('../config/database');
const { drainPosterCleanup } = require('../services/posterCleanup');
drainPosterCleanup().finally(() => pool.end());
