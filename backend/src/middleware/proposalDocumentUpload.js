const { randomUUID } = require('node:crypto');
const { mkdir, open, rm } = require('node:fs/promises');
const path = require('node:path');
const multer = require('multer');
const pool = require('../config/database');
const { logSafeServerError } = require('../config/runtimeConfig');
const { deleteMediaBlob, saveMediaBlob } = require('../services/mediaStorage');

const maxProposalBytes = 10 * 1024 * 1024;
const proposalDirectory = process.env.PROPOSAL_DOC_DIR
  ? path.resolve(process.env.PROPOSAL_DOC_DIR)
  : path.join(__dirname, '../../uploads/proposal-documents');
const proposalReferencePrefix = 'proposal-documents/';
const pdfHeader = Buffer.from('%PDF-', 'ascii');

const receiveProposal = multer({
  storage: multer.memoryStorage(),
  limits: {
    fileSize: maxProposalBytes + 1,
    files: 1,
    fields: 12,
    fieldSize: 128 * 1024,
    parts: 15,
  },
}).single('proposal_file');

function isValidPdf(file) {
  const extension = path.extname(file.originalname || '').toLowerCase();
  if (extension !== '.pdf') return false;
  if (!file.buffer || file.buffer.length < 5) return false;
  return file.buffer.subarray(0, 5).equals(pdfHeader);
}

function proposalDocumentUpload(req, res, next) {
  if (!req.is('multipart/form-data')) return next();

  receiveProposal(req, res, (error) => {
    const fail = (status, message) => res.status(status).json({ success: false, message });
    if (error?.code === 'LIMIT_FILE_SIZE' || req.file?.size > maxProposalBytes) {
      return fail(413, 'Ukuran dokumen proposal maksimal 10 MB.');
    }
    if (error) {
      return fail(400, 'Dokumen proposal tidak dapat dibaca. Pilih satu file PDF dan coba lagi.');
    }
    if (req.file && !isValidPdf(req.file)) {
      return fail(400, 'Dokumen proposal wajib berformat .pdf yang valid.');
    }
    return next();
  });
}

async function saveProposalDocument(file) {
  const name = randomUUID() + '.pdf';
  const location = path.join(proposalDirectory, name);
  await mkdir(proposalDirectory, { recursive: true });
  const handle = await open(location, 'wx');
  try {
    try {
      await handle.writeFile(file.buffer);
    } finally {
      await handle.close();
    }
    await saveMediaBlob(proposalReferencePrefix + name, file.buffer, 'application/pdf');
  } catch (error) {
    await removeProposalDocument(proposalReferencePrefix + name);
    throw error;
  }
  return proposalReferencePrefix + name;
}

async function removeProposalDocument(reference) {
  if (!reference || !String(reference).startsWith(proposalReferencePrefix)) return;
  try {
    const [references] = await pool.query(
      'SELECT 1 FROM proposals WHERE file_dokumen IN (?, ?) LIMIT 1',
      [reference, '/api/' + reference]
    );
    if (references.length) return;
    await rm(path.join(proposalDirectory, path.basename(reference)), { force: true });
    await deleteMediaBlob(reference);
  } catch (error) {
    logSafeServerError('ProposalDocCleanup', error);
  }
}

module.exports = {
  proposalDocumentUpload,
  proposalDirectory,
  proposalReferencePrefix,
  saveProposalDocument,
  removeProposalDocument,
};
