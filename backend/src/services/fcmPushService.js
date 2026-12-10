const fs = require('node:fs');
const crypto = require('node:crypto');
const pool = require('../config/database');
const { logSafeServerError } = require('../config/runtimeConfig');

const DEFAULT_FIREBASE_PROJECT_ID = 'notifikasi-2411521001';
const OAUTH_TOKEN_URI = 'https://oauth2.googleapis.com/token';
const FCM_SCOPE = 'https://www.googleapis.com/auth/firebase.messaging';

let firebaseAdminApp = null;
let initialized = false;
let cachedServiceAccount = null;
let cachedAccessToken = null;
let cachedAccessTokenExpiry = 0;
let loggedMissingConfig = false;
let testTransport = null;

function resolveServiceAccount() {
  if (cachedServiceAccount) return cachedServiceAccount;
  const rawJson = String(process.env.FIREBASE_SERVICE_ACCOUNT_JSON || '').trim();
  const keyPath = String(process.env.FIREBASE_SERVICE_ACCOUNT_PATH || '').trim();
  let parsed = null;
  try {
    if (rawJson) {
      parsed = JSON.parse(rawJson);
    } else if (keyPath && fs.existsSync(keyPath)) {
      parsed = JSON.parse(fs.readFileSync(keyPath, 'utf8'));
    }
  } catch (error) {
    logSafeServerError('FcmServiceAccountParse', error);
    return null;
  }
  if (!parsed || typeof parsed !== 'object') return null;
  if (!parsed.client_email || !parsed.private_key) return null;
  const expectedProject = String(
    process.env.FIREBASE_PROJECT_ID || parsed.project_id || DEFAULT_FIREBASE_PROJECT_ID
  ).trim();
  cachedServiceAccount = {
    project_id: expectedProject,
    client_email: parsed.client_email,
    private_key: String(parsed.private_key).replace(/\\n/g, '\n'),
    token_uri: parsed.token_uri || OAUTH_TOKEN_URI,
  };
  return cachedServiceAccount;
}

function getFirebaseAdminMessaging() {
  if (initialized) {
    return firebaseAdminApp ? firebaseAdminApp.messaging() : null;
  }
  initialized = true;
  const sa = resolveServiceAccount();
  if (!sa) {
    if (!loggedMissingConfig && process.env.NODE_ENV !== 'test') {
      loggedMissingConfig = true;
      console.log(
        '[FCM] Kredensial service account belum dikonfigurasi; push remote dilewati secara aman (fail-safe).'
      );
    }
    return null;
  }
  try {
    // Gunakan firebase-admin apabila terpasang; jika belum terpasang, fallback otomatis ke FCM HTTP v1 native.
    // eslint-disable-next-line global-require
    const admin = require('firebase-admin');
    const existing = admin.apps.find((a) => a && a.name === 'spontan-fcm');
    firebaseAdminApp =
      existing ||
      admin.initializeApp(
        {
          credential: admin.credential.cert(sa),
          projectId: sa.project_id,
        },
        'spontan-fcm'
      );
    return firebaseAdminApp.messaging();
  } catch (_) {
    return null;
  }
}

function getFcmConfigStatus() {
  const sa = resolveServiceAccount();
  let engine = 'none';
  if (testTransport) {
    engine = 'test-transport';
  } else if (sa) {
    engine = getFirebaseAdminMessaging() ? 'firebase-admin' : 'fcm-http-v1-native';
  }
  return {
    fcmConfigured: Boolean(sa || testTransport),
    projectId: String(
      process.env.FIREBASE_PROJECT_ID || sa?.project_id || DEFAULT_FIREBASE_PROJECT_ID
    ).trim(),
    engine,
  };
}

function base64Url(input) {
  return Buffer.from(input)
    .toString('base64')
    .replace(/=/g, '')
    .replace(/\+/g, '-')
    .replace(/\//g, '_');
}

async function getGoogleAccessToken(sa) {
  const nowSec = Math.floor(Date.now() / 1000);
  if (cachedAccessToken && nowSec < cachedAccessTokenExpiry - 60) {
    return cachedAccessToken;
  }
  const header = base64Url(JSON.stringify({ alg: 'RS256', typ: 'JWT' }));
  const claim = base64Url(
    JSON.stringify({
      iss: sa.client_email,
      scope: FCM_SCOPE,
      aud: sa.token_uri || OAUTH_TOKEN_URI,
      iat: nowSec,
      exp: nowSec + 3600,
    })
  );
  const signer = crypto.createSign('RSA-SHA256');
  signer.update(`${header}.${claim}`);
  const signature = base64Url(signer.sign(sa.private_key));
  const assertion = `${header}.${claim}.${signature}`;

  const res = await fetch(sa.token_uri || OAUTH_TOKEN_URI, {
    method: 'POST',
    headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
    body: new URLSearchParams({
      grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer',
      assertion,
    }),
  });
  if (!res.ok) {
    throw new Error(`FCM_OAUTH_HTTP_${res.status}`);
  }
  const body = await res.json();
  cachedAccessToken = body.access_token;
  cachedAccessTokenExpiry = nowSec + Number(body.expires_in || 3600);
  return cachedAccessToken;
}

function stringifyDataPayload(data) {
  const out = {};
  for (const [k, v] of Object.entries(data || {})) {
    if (v === undefined || v === null) continue;
    out[String(k)] = String(v);
  }
  return out;
}

async function pruneInvalidTokens(tokens) {
  if (!tokens || tokens.length === 0) return;
  try {
    await pool.query('DELETE FROM user_device_tokens WHERE fcm_token IN (?)', [tokens]);
  } catch (error) {
    logSafeServerError('FcmPruneTokens', error);
  }
}

async function sendViaHttpV1(sa, tokens, data) {
  const accessToken = await getGoogleAccessToken(sa);
  const url = `https://fcm.googleapis.com/v1/projects/${encodeURIComponent(sa.project_id)}/messages:send`;
  const invalidTokens = [];
  let sent = 0;

  for (const token of tokens) {
    const res = await fetch(url, {
      method: 'POST',
      headers: {
        Authorization: `Bearer ${accessToken}`,
        'Content-Type': 'application/json',
      },
      body: JSON.stringify({
        message: {
          token,
          data,
          android: {
            priority: 'HIGH',
          },
        },
      }),
    });
    if (res.ok) {
      sent += 1;
      continue;
    }
    const errText = await res.text().catch(() => '');
    if (
      res.status === 404 ||
      errText.includes('UNREGISTERED') ||
      errText.includes('INVALID_ARGUMENT')
    ) {
      invalidTokens.push(token);
    }
  }
  if (invalidTokens.length > 0) {
    await pruneInvalidTokens(invalidTokens);
  }
  return { sent, pruned: invalidTokens.length, skipped: false, engine: 'fcm-http-v1-native' };
}

/**
 * Mengirim data-only FCM push ke seluruh perangkat aktif milik `userId`.
 * Selalu fail-safe: tidak pernah melempar error yang menggagalkan transaksi bisnis.
 */
async function sendPushToUser(userId, payload) {
  try {
    const numericUserId = Number(userId);
    if (!Number.isInteger(numericUserId) || numericUserId <= 0) {
      return { sent: 0, skipped: true, reason: 'invalid_user' };
    }
    let rows;
    try {
      [rows] = await pool.query(
        'SELECT fcm_token FROM user_device_tokens WHERE id_user = ?',
        [numericUserId]
      );
    } catch (error) {
      if (error && error.code === 'ER_NO_SUCH_TABLE') {
        return { sent: 0, skipped: true, reason: 'table_missing' };
      }
      throw error;
    }
    const tokens = rows.map((r) => String(r.fcm_token || '').trim()).filter(Boolean);
    if (tokens.length === 0) {
      return { sent: 0, skipped: true, reason: 'no_tokens' };
    }

    const data = stringifyDataPayload({
      v: '2',
      ownerId: String(numericUserId),
      ...payload,
    });

    if (testTransport) {
      const result = await testTransport({ userId: numericUserId, tokens, data });
      if (Array.isArray(result?.invalidTokens) && result.invalidTokens.length > 0) {
        await pruneInvalidTokens(result.invalidTokens);
      }
      return {
        sent: Number(result?.sent ?? tokens.length),
        pruned: Array.isArray(result?.invalidTokens) ? result.invalidTokens.length : 0,
        skipped: false,
        engine: 'test-transport',
      };
    }

    const sa = resolveServiceAccount();
    if (!sa) {
      return { sent: 0, skipped: true, reason: 'not_configured' };
    }

    const messaging = getFirebaseAdminMessaging();
    if (messaging) {
      const response = await messaging.sendEachForMulticast({
        tokens,
        data,
        android: {
          priority: 'high',
        },
      });
      const invalidTokens = [];
      response.responses.forEach((item, idx) => {
        if (!item.success) {
          const code = item.error?.code || '';
          if (
            code === 'messaging/registration-token-not-registered' ||
            code === 'messaging/invalid-registration-token'
          ) {
            invalidTokens.push(tokens[idx]);
          }
        }
      });
      if (invalidTokens.length > 0) {
        await pruneInvalidTokens(invalidTokens);
      }
      return {
        sent: response.successCount,
        pruned: invalidTokens.length,
        skipped: false,
        engine: 'firebase-admin',
      };
    }

    return await sendViaHttpV1(sa, tokens, data);
  } catch (error) {
    logSafeServerError('FcmPushSend', error);
    return { sent: 0, skipped: true, reason: 'send_error' };
  }
}

async function notifyEventStatusPush(event) {
  if (!event || !event.id_pembuat || !event.id_event) return;
  const labelMap = { draft: 'Draft', aktif: 'Aktif', selesai: 'Selesai' };
  const label = labelMap[String(event.status || '').toLowerCase()] || String(event.status || '');
  const businessKey = `event_status:${event.id_pembuat}:${event.id_event}:${event.status_version ?? 0}:${event.status}`;
  return sendPushToUser(event.id_pembuat, {
    type: 'event_status',
    eventId: String(event.id_event),
    businessKey,
    title: 'Status event diperbarui',
    body: `Status "${event.judul}" menjadi ${label}.`,
  });
}

async function notifyProposalPush(proposal, nextStatus) {
  if (!proposal || !proposal.id_pengirim || !proposal.id_proposal) return;
  const statusLower = String(nextStatus || proposal.status || '').toLowerCase();
  const sponsor = proposal.sponsor_name || 'Sponsor mitra';
  const eventName = proposal.event_name || 'event Anda';
  let title = 'Pembaruan Proposal';
  let body = `Status proposal untuk "${eventName}" diperbarui.`;
  if (statusLower === 'pending') {
    title = 'Proposal Terkirim';
    body = `Proposal untuk "${eventName}" berhasil dikirim ke ${sponsor} (Status: Pending).`;
  } else if (statusLower === 'accepted') {
    title = 'Proposal Diterima!';
    body = `${sponsor} menyetujui proposal untuk event "${eventName}".`;
  } else if (statusLower === 'rejected') {
    title = 'Proposal Ditolak';
    body = `${sponsor} belum dapat mendukung proposal untuk event "${eventName}".`;
  } else if (statusLower === 'cancelled') {
    title = 'Proposal Dibatalkan';
    body = `Proposal untuk "${eventName}" ke ${sponsor} telah dibatalkan.`;
  }
  const businessKey = `proposal:${proposal.id_pengirim}:${proposal.id_proposal}:${statusLower}`;
  return sendPushToUser(proposal.id_pengirim, {
    type: 'proposal_status',
    proposalId: String(proposal.id_proposal),
    status: statusLower,
    businessKey,
    title,
    body,
  });
}

function setPushTransportForTesting(fn) {
  testTransport = typeof fn === 'function' ? fn : null;
}

function resetFcmStateForTesting() {
  testTransport = null;
  cachedServiceAccount = null;
  cachedAccessToken = null;
  cachedAccessTokenExpiry = 0;
  initialized = false;
  firebaseAdminApp = null;
  loggedMissingConfig = false;
}

module.exports = {
  DEFAULT_FIREBASE_PROJECT_ID,
  getFcmConfigStatus,
  sendPushToUser,
  notifyEventStatusPush,
  notifyProposalPush,
  setPushTransportForTesting,
  resetFcmStateForTesting,
};
