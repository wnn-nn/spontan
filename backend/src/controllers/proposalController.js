const { query, childMutation, isMutating, afterCommit } = require('../services/childMutation');
const { MutationError } = require('../services/eventTransaction');
const {
  saveProposalDocument,
  removeProposalDocument,
} = require('../middleware/proposalDocumentUpload');
const { notifyProposalPush } = require('../services/fcmPushService');

const STATUS_TITLE_CASE = {
  draft: 'Draft',
  pending: 'Pending',
  accepted: 'Accepted',
  rejected: 'Rejected',
  cancelled: 'Cancelled',
};

class ProposalError extends Error {
  constructor(status, message) {
    super(message);
    this.status = status;
  }
}

function parsePositiveInt(raw, label) {
  const value = Number(raw);
  if (!/^\d+$/.test(String(raw ?? '').trim()) || !Number.isSafeInteger(value) || value < 1) {
    throw new ProposalError(400, `${label} tidak valid.`);
  }
  return value;
}

// A managed filename is not a capability: clients must upload a new PDF, or
// keep the current proposal's reference. Otherwise another account could claim
// a known filename by attaching it to a new owned proposal.
function documentReference(raw, current = null) {
  const reference = typeof raw === 'string' ? raw.trim() || null : null;
  if (reference && /^(?:\/api\/)?proposal-documents\//.test(reference) && reference !== current) {
    throw new ProposalError(400, 'Unggah file PDF untuk mengganti atau melampirkan dokumen proposal.');
  }
  return reference;
}

function formatProposal(row) {
  const normalizedStatus =
    STATUS_TITLE_CASE[String(row.status || 'draft').toLowerCase()] || 'Draft';
  return {
    id_proposal: String(row.id_proposal),
    id_event: String(row.id_event),
    event_id: String(row.id_event),
    id_sponsor: String(row.id_sponsor),
    sponsor_id: String(row.id_sponsor),
    sponsor_name: row.sponsor_name,
    event_name: row.joined_event_name || row.event_name,
    jenis_kebutuhan: row.jenis_kebutuhan,
    id_pengirim: row.id_pengirim,
    isi_proposal: row.isi_proposal,
    file_dokumen: row.file_dokumen,
    status: normalizedStatus,
    alasan_pembatalan: row.alasan_pembatalan,
    catatan_sponsor: row.catatan_sponsor,
    tanggal_kirim: row.tanggal_kirim,
    status_diperbarui_pada: row.status_diperbarui_pada,
    created_at: row.created_at,
  };
}

function handle(action, mutating = true) {
  return async (req, res, next) => {
    try {
      if (mutating) await childMutation(req, res, 'proposal', action);
      else await action(req, res);
    } catch (error) {
      if (!(error instanceof ProposalError || error instanceof MutationError)) return next(error);
      res.status(error.status).json({ success: false, message: error.message,
        ...(error.commitUncertain ? { code: 'COMMIT_UNCERTAIN', refresh_required: true } : {}) });
    }
  };
}

async function getOwnedProposal(userId, rawId) {
  const idProposal = parsePositiveInt(rawId, 'ID proposal');
  const [rows] = await query(
    `SELECT p.*, e.judul AS joined_event_name
     FROM proposals p
     LEFT JOIN events e ON e.id_event = p.id_event
     WHERE p.id_proposal = ? AND p.id_pengirim = ?${isMutating() ? ' FOR UPDATE' : ''}`,
    [idProposal, userId]
  );
  if (!rows.length) {
    throw new ProposalError(404, 'Proposal tidak ditemukan atau bukan milik Anda.');
  }
  return rows[0];
}

// GET /api/proposals
const getProposals = handle(async (req, res) => {
  const params = [req.user.id_user];
  let filterSql = '';

  const rawEventId = req.query.id_event ?? req.query.event_id;
  if (rawEventId !== undefined && String(rawEventId).trim() !== '') {
    filterSql += ' AND p.id_event = ?';
    params.push(parsePositiveInt(rawEventId, 'ID event'));
  }

  if (req.query.status && String(req.query.status).trim() !== '') {
    const normalized = String(req.query.status).trim().toLowerCase();
    if (!STATUS_TITLE_CASE[normalized]) {
      throw new ProposalError(400, 'Filter status proposal tidak valid.');
    }
    filterSql += ' AND p.status = ?';
    params.push(normalized);
  }

  const [rows] = await query(
    `SELECT p.*, e.judul AS joined_event_name
     FROM proposals p
     LEFT JOIN events e ON e.id_event = p.id_event
     WHERE p.id_pengirim = ?${filterSql}
     ORDER BY p.created_at DESC, p.id_proposal DESC`,
    params
  );

  res.json({ success: true, data: rows.map(formatProposal) });
}, false);

// POST /api/proposals
const createProposal = handle(async (req, res) => {
  const body = req.body || {};
  const idEvent = parsePositiveInt(body.id_event ?? body.event_id, 'ID event');

  const [eventRows] = await query(
    'SELECT id_event, judul FROM events WHERE id_event = ? AND id_pembuat = ? AND archived_at IS NULL',
    [idEvent, req.user.id_user]
  );
  if (!eventRows.length) {
    throw new ProposalError(404, 'Event tidak ditemukan atau bukan milik Anda.');
  }

  const sponsorId = String(body.id_sponsor ?? body.sponsor_id ?? '').trim();
  if (!sponsorId || sponsorId.length > 50) {
    throw new ProposalError(400, 'ID sponsor wajib diisi.');
  }

  const isiProposal = typeof body.isi_proposal === 'string' ? body.isi_proposal.trim() : '';
  if (isiProposal.length < 20 || isiProposal.length > 1000) {
    throw new ProposalError(400, 'Isi pengantar proposal wajib diisi antara 20 hingga 1000 karakter.');
  }

  const requestedStatus = String(body.status || 'draft').trim().toLowerCase();
  if (!['draft', 'pending'].includes(requestedStatus)) {
    throw new ProposalError(400, 'Status awal proposal hanya boleh Draft atau Pending.');
  }

  let uploadedPath = null;
  let fileDokumen = req.file ? null : documentReference(body.file_dokumen);

  if (requestedStatus === 'pending' && !req.file && (!fileDokumen || !fileDokumen.toLowerCase().endsWith('.pdf'))) {
    if (uploadedPath) await removeProposalDocument(uploadedPath);
    throw new ProposalError(400, 'Dokumen proposal (.pdf) wajib dilampirkan sebelum mengirim.');
  }

  const [duplicateRows] = await query(
    `SELECT id_proposal, status
     FROM proposals
     WHERE id_event = ? AND id_sponsor = ? AND id_pengirim = ?
       AND LOWER(status) IN ('draft', 'pending', 'accepted')
     LIMIT 1`,
    [idEvent, sponsorId, req.user.id_user]
  );
  if (duplicateRows.length > 0) {
    if (uploadedPath) await removeProposalDocument(uploadedPath);
    const dupStatus =
      STATUS_TITLE_CASE[String(duplicateRows[0].status || '').toLowerCase()] ||
      duplicateRows[0].status;
    throw new ProposalError(
      409,
      `Proposal untuk sponsor ini pada event yang sama sudah ada (Status: ${dupStatus}).`
    );
  }

  const now = new Date();
  try {
    if (req.file) {
      uploadedPath = await saveProposalDocument(req.file);
      fileDokumen = uploadedPath;
    }
    const [result] = await query('INSERT INTO proposals SET ?', {
      id_event: idEvent,
      id_sponsor: sponsorId,
      sponsor_name: typeof body.sponsor_name === 'string' ? body.sponsor_name.trim() || null : null,
      event_name:
        (typeof body.event_name === 'string' ? body.event_name.trim() : '') ||
        eventRows[0].judul,
      jenis_kebutuhan:
        typeof body.jenis_kebutuhan === 'string' ? body.jenis_kebutuhan.trim() || null : null,
      id_pengirim: req.user.id_user,
      isi_proposal: isiProposal,
      file_dokumen: fileDokumen,
      status: requestedStatus,
      tanggal_kirim: requestedStatus === 'pending' ? now : null,
      status_diperbarui_pada: now,
    });

    const created = await getOwnedProposal(req.user.id_user, result.insertId);
    res.status(201).json({
      success: true,
      message:
        requestedStatus === 'pending'
          ? 'Proposal berhasil dikirim ke sponsor.'
          : 'Draft proposal berhasil disimpan.',
      data: formatProposal(created),
    });
  } catch (error) {
    if (uploadedPath) await removeProposalDocument(uploadedPath);
    throw error;
  }
});

// PUT /api/proposals/:id (Edit Draft - FR-M2-03)
const updateProposal = handle(async (req, res) => {
  const existing = await getOwnedProposal(req.user.id_user, req.params.id);
  if (String(existing.status).toLowerCase() !== 'draft') {
    throw new ProposalError(400, 'Hanya proposal berstatus Draft yang dapat diedit.');
  }

  const body = req.body || {};
  const updates = { status_diperbarui_pada: new Date() };

  if (Object.hasOwn(body, 'isi_proposal')) {
    const isi = typeof body.isi_proposal === 'string' ? body.isi_proposal.trim() : '';
    if (isi.length < 20 || isi.length > 1000) {
      throw new ProposalError(400, 'Isi pengantar proposal minimal 20 dan maksimal 1000 karakter.');
    }
    updates.isi_proposal = isi;
  }

  if (Object.hasOwn(body, 'jenis_kebutuhan')) {
    updates.jenis_kebutuhan =
      typeof body.jenis_kebutuhan === 'string' ? body.jenis_kebutuhan.trim() || null : null;
  }

  let uploadedPath = null;
  if (req.file) {
    uploadedPath = await saveProposalDocument(req.file);
    updates.file_dokumen = uploadedPath;
  } else if (Object.hasOwn(body, 'file_dokumen')) {
    updates.file_dokumen = documentReference(body.file_dokumen, existing.file_dokumen);
  }

  try {
    await query(
      'UPDATE proposals SET ? WHERE id_proposal = ? AND id_pengirim = ?',
      [updates, existing.id_proposal, req.user.id_user]
    );
    if (Object.hasOwn(updates, 'file_dokumen') && existing.file_dokumen && existing.file_dokumen !== updates.file_dokumen) {
      afterCommit(() => removeProposalDocument(existing.file_dokumen));
    }
    const updated = await getOwnedProposal(req.user.id_user, existing.id_proposal);
    res.json({
      success: true,
      message: 'Draft proposal berhasil diperbarui.',
      data: formatProposal(updated),
    });
  } catch (error) {
    if (uploadedPath) await removeProposalDocument(uploadedPath);
    throw error;
  }
});

// PATCH /api/proposals/:id/submit (Draft -> Pending)
const submitProposal = handle(async (req, res) => {
  const existing = await getOwnedProposal(req.user.id_user, req.params.id);
  if (String(existing.status).toLowerCase() !== 'draft') {
    throw new ProposalError(400, 'Hanya proposal berstatus Draft yang dapat dikirim.');
  }
  if (!existing.file_dokumen || !String(existing.file_dokumen).toLowerCase().endsWith('.pdf')) {
    throw new ProposalError(400, 'Dokumen proposal (.pdf) wajib diunggah sebelum mengirim.');
  }

  const [duplicateRows] = await query(
    `SELECT id_proposal, status
     FROM proposals
     WHERE id_event = ? AND id_sponsor = ? AND id_pengirim = ?
       AND id_proposal <> ?
       AND LOWER(status) IN ('pending', 'accepted')
     LIMIT 1`,
    [existing.id_event, existing.id_sponsor, req.user.id_user, existing.id_proposal]
  );
  if (duplicateRows.length > 0) {
    const dupStatus =
      STATUS_TITLE_CASE[String(duplicateRows[0].status || '').toLowerCase()] ||
      duplicateRows[0].status;
    throw new ProposalError(
      409,
      `Proposal aktif untuk sponsor ini pada event yang sama sudah ada (Status: ${dupStatus}).`
    );
  }

  const now = new Date();
  await query(
    `UPDATE proposals
     SET status = 'pending', tanggal_kirim = ?, status_diperbarui_pada = ?
     WHERE id_proposal = ? AND id_pengirim = ?`,
    [now, now, existing.id_proposal, req.user.id_user]
  );

  const updated = await getOwnedProposal(req.user.id_user, existing.id_proposal);
  afterCommit(() => notifyProposalPush(updated, 'pending'));
  res.json({
    success: true,
    message: 'Proposal berhasil dikirim (Status: Pending).',
    data: formatProposal(updated),
  });
});

// PATCH /api/proposals/:id/cancel (Pending -> Cancelled - FR-M3-05 & PRD §7.2.C #11)
const cancelProposal = handle(async (req, res) => {
  const existing = await getOwnedProposal(req.user.id_user, req.params.id);
  if (String(existing.status).toLowerCase() !== 'pending') {
    throw new ProposalError(400, 'Hanya proposal berstatus Pending yang dapat dibatalkan.');
  }

  const alasan = typeof req.body?.alasan_pembatalan === 'string'
    ? req.body.alasan_pembatalan.trim()
    : '';
  if (alasan.length < 5 || alasan.length > 500) {
    throw new ProposalError(400, 'Alasan pembatalan wajib diisi antara 5 hingga 500 karakter.');
  }

  const now = new Date();
  await query(
    `UPDATE proposals
     SET status = 'cancelled', alasan_pembatalan = ?, status_diperbarui_pada = ?
     WHERE id_proposal = ? AND id_pengirim = ?`,
    [alasan, now, existing.id_proposal, req.user.id_user]
  );

  const updated = await getOwnedProposal(req.user.id_user, existing.id_proposal);
  afterCommit(() => notifyProposalPush(updated, 'cancelled'));
  res.json({
    success: true,
    message: 'Proposal berhasil dibatalkan.',
    data: formatProposal(updated),
  });
});

// PATCH /api/proposals/:id/simulate-status (Simulasi respon sponsor untuk pengujian §2.9)
const simulateSponsorStatus = handle(async (req, res) => {
  const existing = await getOwnedProposal(req.user.id_user, req.params.id);
  if (String(existing.status).toLowerCase() !== 'pending') {
    throw new ProposalError(409, 'Hanya proposal Pending yang dapat menerima respons sponsor.');
  }
  const nextStatus = String(req.body?.status || '').trim().toLowerCase();
  if (!['accepted', 'rejected'].includes(nextStatus)) {
    throw new ProposalError(400, 'Status simulasi hanya boleh Accepted atau Rejected.');
  }

  const catatan = typeof req.body?.catatan_sponsor === 'string'
    ? req.body.catatan_sponsor.trim() || null
    : existing.catatan_sponsor;

  await query(
    `UPDATE proposals
     SET status = ?, catatan_sponsor = ?, status_diperbarui_pada = ?
     WHERE id_proposal = ? AND id_pengirim = ?`,
    [nextStatus, catatan, new Date(), existing.id_proposal, req.user.id_user]
  );

  const updated = await getOwnedProposal(req.user.id_user, existing.id_proposal);
  afterCommit(() => notifyProposalPush(updated, nextStatus));
  res.json({
    success: true,
    message: `Status proposal berhasil disimulasikan menjadi ${STATUS_TITLE_CASE[nextStatus]}.`,
    data: formatProposal(updated),
  });
});

// DELETE /api/proposals/:id (Hapus Draft - FR-M2-04)
const deleteProposal = handle(async (req, res) => {
  const existing = await getOwnedProposal(req.user.id_user, req.params.id);
  if (String(existing.status).toLowerCase() !== 'draft') {
    throw new ProposalError(400, 'Hanya proposal berstatus Draft yang dapat dihapus.');
  }

  await query(
    'DELETE FROM proposals WHERE id_proposal = ? AND id_pengirim = ?',
    [existing.id_proposal, req.user.id_user]
  );
  if (existing.file_dokumen) {
    afterCommit(() => removeProposalDocument(existing.file_dokumen));
  }

  res.json({
    success: true,
    message: 'Draft proposal berhasil dihapus.',
  });
});

module.exports = {
  getProposals,
  createProposal,
  updateProposal,
  submitProposal,
  cancelProposal,
  simulateSponsorStatus,
  deleteProposal,
};
