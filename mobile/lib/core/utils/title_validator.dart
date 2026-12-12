class TitleValidator {
  static String? validate(String? val) {
    if (val == null || val.trim().isEmpty) {
      return 'Judul event wajib diisi dan tidak boleh hanya berisi spasi';
    }

    final trimmed = val.trim();

    if (trimmed.length < 5) {
      return 'Judul event minimal harus 5 karakter';
    }
    if (trimmed.length > 100) {
      return 'Judul event maksimal 100 karakter';
    }

    final letterCount = trimmed.replaceAll(RegExp(r'[^a-zA-Z]'), '').length;
    if (letterCount < 3) {
      return 'Judul event harus berupa nama kegiatan yang jelas (minimal 3 huruf alfabet)';
    }

    if (RegExp(r'(.)\1{3,}').hasMatch(trimmed)) {
      return 'Judul event tidak boleh berisi karakter berulang tanpa makna';
    }

    final noSpaces = trimmed.replaceAll(RegExp(r'\s+'), '');
    if (RegExp(r'(.{2,4})\1{2,}').hasMatch(noSpaces)) {
      return 'Judul event mengandung pengulangan pola acak yang tidak bermakna';
    }

    final keyboardSmash = RegExp(
      r'qwerty|wertyu|ertyui|rtyuio|tyuiop|poiuy|oiuyt|iuytr|uytre|ytrew|trewq|asdfg|sdfgh|dfghj|fghjk|ghjkl|lkjhg|kjhgf|jhgfd|hgfds|gfdsa|zxcvb|xcvbn|cvbnm|mnbvc|nbvcx|bvcxz',
      caseSensitive: false,
    );
    if (keyboardSmash.hasMatch(trimmed)) {
      return 'Judul event terindikasi ketikan deretan tombol keyboard acak';
    }

    final words = trimmed.split(RegExp(r'[\s\/\-_.,;:()]+')).where((w) => w.isNotEmpty);
    for (final word in words) {
      final cleanWord = word.replaceAll(RegExp(r'[^a-zA-Z0-9]'), '');
      if (cleanWord.isEmpty) continue;

      if (cleanWord.length >= 6 &&
          RegExp(r'[a-zA-Z]').hasMatch(cleanWord) &&
          RegExp(r'[0-9]').hasMatch(cleanWord)) {
        final transitions = RegExp(r'([a-zA-Z][0-9])|([0-9][a-zA-Z])')
            .allMatches(cleanWord)
            .length;
        if (transitions >= 3) {
          return 'Judul event mengandung kata kombinasi acak ("$word"). Masukkan nama kegiatan yang wajar';
        }
      }

      final alphaOnly = cleanWord.replaceAll(RegExp(r'[^a-zA-Z]'), '');
      if (alphaOnly.length >= 4) {
        if (RegExp(r'[aeiouAEIOU]{4,}').hasMatch(alphaOnly)) {
          return 'Judul event mengandung deretan vokal acak ("$word"). Gunakan kata yang bermakna';
        }

        if (RegExp(r'[^aeiouAEIOU\d]{5,}').hasMatch(alphaOnly)) {
          return 'Judul event mengandung deretan konsonan acak ("$word"). Gunakan kata yang bermakna';
        }

        if (RegExp(r'q(?![uU])', caseSensitive: false).hasMatch(alphaOnly)) {
          return 'Judul event mengandung struktur huruf janggal ("$word"). Harap gunakan kata yang benar';
        }

        if (RegExp(r'qv|vq|zx|xz|qx|xq|qz|zq|vj|jv|bx|dx|fx|gx|jx|kx|mx|px|wx',
                caseSensitive: false)
            .hasMatch(alphaOnly)) {
          return 'Judul event mengandung kombinasi huruf tidak wajar ("$word")';
        }

        if (!RegExp(r'[aeiouAEIOU]').hasMatch(alphaOnly)) {
          return 'Judul event tidak valid. Masukkan nama kegiatan yang bermakna';
        }

        if (alphaOnly.length >= 7) {
          final vowels = RegExp(r'[aeiouAEIOU]').allMatches(alphaOnly).length;
          final ratio = vowels / alphaOnly.length;
          if (ratio < 0.20 || ratio > 0.75) {
            return 'Judul event mengandung kata dengan susunan huruf tidak wajar ("$word")';
          }
        }
      }
    }

    return null;
  }
}
