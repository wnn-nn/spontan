// Export a reviewable working-tree snapshot without Git writes or user secrets.
// Uses only Node built-ins; never reads .env, databases, or ignored build output.
const fs = require('node:fs/promises');
const path = require('node:path');
const crypto = require('node:crypto');
const { execFileSync } = require('node:child_process');

const root = path.resolve(__dirname, '..');
const hash = (bytes) => crypto.createHash('sha256').update(bytes).digest('hex');
const git = (...args) => execFileSync('git', args, { cwd: root, encoding: 'utf8', windowsHide: true }).trim();

async function main() {
  const files = execFileSync('git', ['ls-files', '-c', '-o', '--exclude-standard', '-z'], { cwd: root, windowsHide: true })
    .toString('utf8').split('\0').filter(Boolean);
  const selected = [...new Set(files)].filter((file) =>
    /^(backend\/|mobile\/|docs\/|tools\/|README\.md$|\.gitignore$)/.test(file) &&
    !['docs/phase6/REVIEW_RECEIPT.json', 'docs/MASTER_VERIFICATION.json',
      'docs/phase6/CLEAN_REPRODUCTION.json', 'docs/phase6/CLEAN_HTTP_RESULTS.json',
      'docs/phase6/REMOTE_BASELINE_CHECK.json'].includes(file)
  ).sort();
  const stage = path.join(root, '.phase6-review', `candidate-${Date.now()}`);
  await fs.mkdir(stage, { recursive: true });
  const entries = [];
  const findings = [];
  const blocked = [];
  for (const file of selected) {
    const source = path.resolve(root, file);
    if (!source.startsWith(root + path.sep)) throw new Error('Source escaped workspace');
    let stat;
    try { stat = await fs.lstat(source); } catch (error) { if (error.code === 'ENOENT') continue; throw error; }
    if (!stat.isFile() || stat.isSymbolicLink()) { blocked.push({ file, category: 'non-regular-file' }); continue; }
    if ((/(^|\/)\.env($|\.)/.test(file) && !file.endsWith('.env.example')) ||
        /\.(pem|key|p12|pfx|jks|keystore|db|sqlite|sqlite3|apk|aab|zip|log)$/i.test(file) ||
        /(^|\/)(local\.properties|key\.properties|service-account[^/]*)$/i.test(file)) {
      blocked.push({ file, category: 'private-or-generated-artifact' }); continue;
    }
    const bytes = await fs.readFile(source);
    if (/\.(js|dart|kt|json|md|ya?ml|ps1|kts|example|xml|properties|txt)$/.test(file)) {
      const lines = bytes.toString('utf8').split(/\r?\n/);
      for (const [index, line] of lines.entries()) {
        if (/-----BEGIN (?:RSA |EC |OPENSSH )?PRIVATE KEY-----|"type"\s*:\s*"service_account"|\bAKIA[0-9A-Z]{16}\b|\beyJ[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+/.test(line)) {
          blocked.push({ file, line: index + 1, category: 'potential-secret-material' });
        }
        if (/JWT_SECRET\s*=\s*['"]|KNOWN_DEV_FALLBACK_JWT_SECRET\s*=/.test(line)) {
          findings.push({ file, line: index + 1, category: /test|fixture|phase5QaServer/i.test(file) ? 'synthetic-test-secret' : 'development-fallback-needs-release-review' });
        }
      }
    }
    const destination = path.resolve(stage, file);
    if (!destination.startsWith(stage + path.sep)) throw new Error('Destination escaped stage');
    await fs.mkdir(path.dirname(destination), { recursive: true });
    await fs.writeFile(destination, bytes);
    entries.push({ path: file, sha256: hash(bytes), bytes: bytes.length });
  }
  if (blocked.length) {
    // Report positions/categories only. Do not print secret values or source lines.
    console.error(JSON.stringify({ blocked }, null, 2));
    throw new Error('Review export blocked; inspect reported paths before sharing');
  }
  const fingerprint = hash(entries.map((e) => `${e.path}\0${e.sha256}\n`).join(''));
  const manifest = {
    base_commit: git('rev-parse', 'HEAD'), branch: git('branch', '--show-current'),
    local_origin_main: git('rev-parse', 'origin/main'), remote_ref_status: 'local cached ref; no fetch performed',
    candidate_type: 'uncommitted working tree snapshot; no PR/merge approval',
    captured_at: new Date().toISOString(), fingerprint, files: entries,
    hygiene: { method: 'path denylist + heuristic content checks; human review still required', blocked_count: 0, reviewed_categories: findings },
  };
  await fs.writeFile(path.join(stage, 'REVIEW_MANIFEST.json'), JSON.stringify(manifest, null, 2) + '\n');
  // Verify the exported bytes, not only the live working-tree hashes.
  for (const entry of entries) {
    if (hash(await fs.readFile(path.join(stage, entry.path))) !== entry.sha256) throw new Error('Export verification failed');
  }
  const receipt = {
    base_commit: manifest.base_commit, fingerprint, source_files: entries.length,
    stage: path.relative(root, stage).replaceAll('\\', '/'),
    copied_bytes_verified: true, potential_secret_blockers: 0,
    scope: 'local review snapshot only; P5.1, team review, and TiDB acceptance are separate gates',
    created_at: manifest.captured_at,
  };
  await fs.mkdir(path.join(root, 'docs/phase6'), { recursive: true });
  await fs.writeFile(path.join(root, 'docs/phase6/REVIEW_RECEIPT.json'), JSON.stringify(receipt, null, 2) + '\n');
  console.log(JSON.stringify(receipt, null, 2));
}
main().catch((error) => { console.error(error.message); process.exitCode = 1; });
