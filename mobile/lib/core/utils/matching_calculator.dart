import '../../models/event_model.dart';
import '../../models/kebutuhan_model.dart';
import '../../models/matching_score_model.dart';
import '../../models/sponsor_model.dart';

class MatchingCalculator {
  MatchingCalculator._();

  static MatchingScoreModel calculate({
    required EventModel event,
    required SponsorModel sponsor,
    required List<KebutuhanModel> kebutuhanList,
  }) {
    final eventKategoriLower = event.kategori.trim().toLowerCase();
    final isKategoriMatch = sponsor.preferensiKategori
        .any((k) => k.trim().toLowerCase() == eventKategoriLower);
    final int p1Score = isKategoriMatch ? 40 : 0;

    final sponsorAudiencesLower = sponsor.preferensiTargetAudience
        .map((a) => a.trim().toLowerCase())
        .toSet();

    bool isAudienceMatch = false;
    String matchedAudienceText = '';

    if (event.targetAudiences.isNotEmpty) {
      for (final audience in event.targetAudiences) {
        if (sponsorAudiencesLower.contains(audience.trim().toLowerCase())) {
          isAudienceMatch = true;
          matchedAudienceText = audience;
          break;
        }
      }
    }
    final int p2Score = isAudienceMatch ? 30 : 0;

    final sponsorJenisLower = sponsor.preferensiJenisSponsorship
        .map((j) => j.trim().toLowerCase())
        .toSet();

    final eventJenisSet = kebutuhanList
        .map((k) => k.jenis.trim())
        .where((j) => j.isNotEmpty)
        .toSet();

    int p3Score = 0;
    int matchedJenisCount = 0;
    final List<String> matchedJenisList = [];

    if (eventJenisSet.isNotEmpty) {
      for (final jenis in eventJenisSet) {
        if (sponsorJenisLower.contains(jenis.toLowerCase())) {
          matchedJenisCount++;
          matchedJenisList.add(jenis);
        }
      }
      p3Score = ((30 * matchedJenisCount) / eventJenisSet.length).round();
    }

    final int totalScore = (p1Score + p2Score + p3Score).clamp(0, 100);

    String label;
    if (totalScore >= 75) {
      label = 'Tinggi';
    } else if (totalScore >= 50) {
      label = 'Sedang';
    } else {
      label = 'Rendah';
    }

    final List<String> matches = [];
    final List<String> missing = [];

    if (p1Score > 0) {
      matches.add('Kategori ${event.kategori} sesuai preferensi sponsor');
    } else {
      missing.add('Kategori "${event.kategori}" belum termasuk preferensi sponsor');
    }

    if (p2Score > 0) {
      final audText = matchedAudienceText.isNotEmpty
          ? matchedAudienceText
          : (event.targetAudiences.isNotEmpty ? event.targetAudiences.first : 'Target audiens');
      matches.add('Target audience $audText sesuai');
    } else {
      missing.add('Target audience event belum sesuai preferensi sponsor');
    }

    if (eventJenisSet.isEmpty) {
      missing.add('Event belum memiliki kebutuhan sponsorship');
    } else if (p3Score > 0) {
      if (matchedJenisCount == eventJenisSet.length) {
        matches.add('Mendukung ${matchedJenisList.join(" & ")}');
      } else {
        matches.add('Mendukung $matchedJenisCount dari ${eventJenisSet.length} jenis kebutuhan');
      }
      if (matchedJenisCount < eventJenisSet.length) {
        final missingKinds = eventJenisSet
            .where((j) => !sponsorJenisLower.contains(j.toLowerCase()))
            .toList();
        missing.add('Belum mendukung kebutuhan: ${missingKinds.join(", ")}');
      }
    } else {
      missing.add('Bentuk sponsorship yang dibutuhkan event belum didukung sponsor');
    }

    final int criteriaCount = matches.length;
    final String alasanMatching = criteriaCount > 0
        ? '$criteriaCount dari 3 kriteria terpenuhi: ${matches.join(", ")}.'
        : 'Belum ada kriteria utama yang terpenuhi.';

    return MatchingScoreModel(
      idMatching: 'MATCH-${event.idEvent}-${sponsor.idSponsor}',
      idEvent: event.idEvent.toString(),
      idSponsor: sponsor.idSponsor,
      score: totalScore,
      skorKategori: p1Score,
      skorAudience: p2Score,
      skorKebutuhan: p3Score,
      label: label,
      alasanMatching: alasanMatching,
      catatanKurang: missing,
      generatedAt: DateTime.now(),
      sponsor: sponsor,
    );
  }

  static List<MatchingScoreModel> calculateRecommendations({
    required EventModel event,
    required List<SponsorModel> allSponsors,
    required List<KebutuhanModel> kebutuhanList,
  }) {
    final List<MatchingScoreModel> results = [];

    for (final sponsor in allSponsors) {
      final scoreModel = calculate(
        event: event,
        sponsor: sponsor,
        kebutuhanList: kebutuhanList,
      );

      if (scoreModel.score >= 40) {
        results.add(scoreModel);
      }
    }

    results.sort((a, b) {
      final scoreCompare = b.score.compareTo(a.score);
      if (scoreCompare != 0) return scoreCompare;
      final nameA = a.sponsor?.namaBrand ?? '';
      final nameB = b.sponsor?.namaBrand ?? '';
      return nameA.toLowerCase().compareTo(nameB.toLowerCase());
    });

    return results;
  }
}

