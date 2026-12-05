const { randomUUID } = require('node:crypto');
const { mkdir, open, rm } = require('node:fs/promises');
const path = require('node:path');
const multer = require('multer');

const maxPosterBytes = 5 * 1024 * 1024;
const posterDirectory = process.env.EVENT_POSTER_DIR
  ? path.resolve(process.env.EVENT_POSTER_DIR)
  : path.join(__dirname, '../../uploads/event-posters');
const posterReferencePrefix = 'event-posters/';
const formatMessage = 'Pilih foto JPG, JPEG, atau PNG yang valid.';
const sizeMessage = 'Ukuran foto poster maksimal 5 MB. Pilih foto yang lebih kecil.';
const pngHeader = Buffer.from('89504e470d0a1a0a0000000d49484452', 'hex');
const pngEnd = Buffer.from('0000000049454e44ae426082', 'hex');
const jpegHeader = Buffer.from('ffd8ff', 'hex');
const jpegEnd = Buffer.from('ffd9', 'hex');

const receivePoster = multer({
  storage: multer.memoryStorage(),
  limits: { fileSize: maxPosterBytes + 1, files: 1, fields: 10, fieldSize: 64 * 1024, parts: 12 },
}).single('poster_file');

function imageExtension(file) {
  const extension = path.extname(file.originalname).toLowerCase();
  const bytes = file.buffer;
  if (extension === '.png' && bytes.subarray(0, 16).equals(pngHeader) &&
      bytes.subarray(-12).equals(pngEnd)) return '.png';
  if (['.jpg', '.jpeg'].includes(extension) && bytes.subarray(0, 3).equals(jpegHeader) &&
      bytes.lastIndexOf(jpegEnd) > 3) return '.jpg';
  return null;
}

function eventPosterUpload(req, res, next) {
  if (!req.is('multipart/form-data')) return next();

  receivePoster(req, res, (error) => {
    const fail = (status, message) => res.status(status).json({ success: false, message });
    if (error?.code === 'LIMIT_FILE_SIZE' || req.file?.size > maxPosterBytes) {
      return fail(413, sizeMessage);
    }
    if (error) {
      return fail(400, 'Unggahan poster tidak dapat dibaca. Pilih satu foto dan coba lagi.');
    }
    if (req.file) {
      const extension = imageExtension(req.file);
      if (!extension) return fail(400, formatMessage);
      if (req.body.poster_event?.length) {
        return fail(400, 'Pilih satu poster: foto atau URL.');
      }
      req.file.extension = extension;
    }
    if (typeof req.body.target_audiences === 'string') {
      try {
        req.body.target_audiences = JSON.parse(req.body.target_audiences);
      } catch {
        return fail(400, 'Pilih target audiens yang valid dan coba lagi.');
      }
    }
    return next();
  });
}

async function saveEventPoster(file) {
  const name = randomUUID() + file.extension;
  const location = path.join(posterDirectory, name);
  await mkdir(posterDirectory, { recursive: true });
  const handle = await open(location, 'wx');
  try {
    try {
      await handle.writeFile(file.buffer);
    } finally {
      await handle.close();
    }
  } catch (error) {
    await removeEventPoster(posterReferencePrefix + name);
    throw error;
  }
  return posterReferencePrefix + name;
}

async function removeEventPoster(reference) {
  try {
    await rm(path.join(posterDirectory, path.basename(reference)), { force: true });
  } catch (error) {
    console.error('Gagal membersihkan foto poster event:', error);
  }
}

module.exports = { eventPosterUpload, posterDirectory, saveEventPoster, removeEventPoster };
