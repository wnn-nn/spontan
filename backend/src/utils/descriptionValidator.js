
const KNOWN_PLACEHOLDERS = [
  'jelaskan tujuan kegiatan, latar belakang, dan manfaat bagi peserta',
  'jelaskan tujuan kegiatan, latar belakang, dan manfaat bagi peserta...',
  'rincian penjelasan kegiatan, tujuan, dan latar belakang',
  'rincian penjelasan kegiatan, tujuan, dan latar belakang.',
  'rincian penjelasan kegiatan',
  'rincian penjelasan kegiatan...',
  'rincian detail kegiatan',
  'deskripsi kegiatan'
];

function normalizeText(text) {
  return text
    .toLowerCase()
    .trim()
    .replace(/[.,;:!…\s]+$/, '')
    .replace(/\s+/g, ' ');
}

function validateEventDescription(deskripsi) {
  if (!deskripsi || !deskripsi.trim()) {
    return 'Deskripsi event wajib diisi dan tidak boleh hanya berisi spasi.';
  }

  const trimmed = deskripsi.trim();

  if (trimmed.length < 20) {
    return 'Deskripsi event minimal harus 20 karakter.';
  }
  if (trimmed.length > 3000) {
    return 'Deskripsi event maksimal 3000 karakter.';
  }

  const normalized = normalizeText(trimmed);
  for (const placeholder of KNOWN_PLACEHOLDERS) {
    if (normalized === normalizeText(placeholder)) {
      return 'Deskripsi event tidak boleh menggunakan teks petunjuk bawaan (placeholder). Harap tuliskan deskripsi asli kegiatan Anda.';
    }
  }

  if (/(.)\1{5,}/i.test(trimmed)) {
    return 'Deskripsi event mengandung karakter berulang yang tidak wajar.';
  }

  const keyboardSmashRegex = /qwertyqwerty|asdfghjkl|zxcvbnm|qwertyuiop|poiuytrewq|lkjhgfdsa|mnbvcxz/i;
  if (keyboardSmashRegex.test(trimmed)) {
    return 'Deskripsi event terindikasi ketikan acak tombol keyboard (spam).';
  }

  if (/[^aeiouAEIOU\d\s\W]{6,}/.test(trimmed)) {
    return 'Deskripsi event mengandung susunan huruf mati berurutan yang tidak wajar.';
  }

  const repeatedConsecutive = /\b([a-zA-Z0-9]+)\b(?:\s+\1\b){2,}/i;
  if (repeatedConsecutive.test(trimmed)) {
    return 'Deskripsi event terindikasi pengulangan kata yang sama berturut-turut.';
  }

  const words = trimmed
    .split(/[\s,.;:!?]+/)
    .map(w => w.toLowerCase())
    .filter(w => w.length >= 2);

  if (words.length >= 4) {
    const freq = {};
    let maxCount = 0;
    let mostFrequentWord = '';

    for (const w of words) {
      freq[w] = (freq[w] || 0) + 1;
      if (freq[w] > maxCount) {
        maxCount = freq[w];
        mostFrequentWord = w;
      }
    }

    if (maxCount >= 3 && (maxCount / words.length) >= 0.5) {
      return `Deskripsi event terindikasi pengulangan kata '${mostFrequentWord}' secara berlebihan. Harap jelaskan kegiatan secara wajar.`;
    }
  }

  const letterCount = (trimmed.match(/[a-zA-Z]/g) || []).length;
  if (letterCount < 10) {
    return 'Deskripsi event harus berupa kalimat yang jelas (minimal 10 huruf alfabet).';
  }
  if (!/[aeiouAEIOU]/.test(trimmed)) {
    return 'Deskripsi event tidak valid. Masukkan penjelasan kegiatan yang bermakna.';
  }

  return null;
}

module.exports = {
  validateEventDescription,
  KNOWN_PLACEHOLDERS
};
