import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:spontan/core/widgets/file_upload_widget.dart';
import 'package:spontan/models/app_constants.dart';
import 'package:spontan/models/event_model.dart';
import 'package:spontan/models/proposal_model.dart';
import 'package:spontan/models/sponsor_model.dart';
import 'package:spontan/repositories/proposal_repository.dart';
import 'package:spontan/routes/app_routes.dart';
import 'package:spontan/routes/route_generator.dart';
import 'package:spontan/screens/form_proposal_screen.dart';

EventModel _buildProposalTestEvent() {
  return EventModel(
    idEvent: 8001,
    idPembuat: 1,
    judul: 'Unand Tech Expo 2026',
    deskripsi: 'Pameran teknologi dan inovasi mahasiswa tingkat nasional di Universitas Andalas.',
    tanggalMulai: '2026-12-25',
    tanggalSelesai: '2026-12-26',
    lokasi: 'Auditorium Unand',
    kategori: 'Seminar',
    estimasiPeserta: 500,
    status: 'aktif',
    targetAudiences: const ['Mahasiswa'],
  );
}

SponsorModel _buildProposalTestSponsor() {
  return const SponsorModel(
    idSponsor: 'SPON-TEST-8001',
    namaBrand: 'PT Digital Nusantara',
    industri: 'Teknologi',
    deskripsi: 'Mitra sponsorship acara teknologi mahasiswa.',
    preferensiKategori: ['Seminar'],
    preferensiTargetAudience: ['Mahasiswa'],
    preferensiJenisSponsorship: ['Dana'],
  );
}

void main() {
  group('Modul 2 Fase 2: FileUploadWidget (Native Device Feature)', () {
    testWidgets('Mode PDF menerima file .pdf <= 10 MB dan menolak ukuran > 10 MB atau non-PDF',
        (tester) async {
      PickedUploadFile? pickedResult;

      // 1. Tolak ekstensi selain .pdf
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: FileUploadWidget(
              mode: FileUploadMode.pdf,
              label: 'Unggah Proposal PDF',
              onFileChanged: (f) => pickedResult = f,
              onPickPdfOverride: () async => const PickedUploadFile(
                path: '/tmp/proposal.docx',
                name: 'proposal.docx',
                sizeInBytes: 1024,
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Pilih Dokumen PDF'));
      await tester.pumpAndSettle();
      expect(find.text('Dokumen proposal wajib berformat .pdf.'), findsOneWidget);
      expect(pickedResult, isNull);

      // 2. Tolak ukuran > 10 MB
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: FileUploadWidget(
              mode: FileUploadMode.pdf,
              label: 'Unggah Proposal PDF',
              onFileChanged: (f) => pickedResult = f,
              onPickPdfOverride: () async => const PickedUploadFile(
                path: '/tmp/proposal_besar.pdf',
                name: 'proposal_besar.pdf',
                sizeInBytes: 11 * 1024 * 1024,
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Pilih Dokumen PDF'));
      await tester.pumpAndSettle();
      expect(find.text('Ukuran dokumen PDF maksimal 10 MB.'), findsOneWidget);
      expect(pickedResult, isNull);

      // 3. Terima PDF valid <= 10 MB
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: FileUploadWidget(
              mode: FileUploadMode.pdf,
              label: 'Unggah Proposal PDF',
              onFileChanged: (f) => pickedResult = f,
              onPickPdfOverride: () async => const PickedUploadFile(
                path: '/tmp/proposal_resmi.pdf',
                name: 'proposal_resmi.pdf',
                sizeInBytes: 2 * 1024 * 1024,
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Pilih Dokumen PDF'));
      await tester.pumpAndSettle();
      expect(pickedResult, isNotNull);
      expect(pickedResult!.name, 'proposal_resmi.pdf');
      expect(find.text('proposal_resmi.pdf'), findsOneWidget);
      expect(find.text('Ganti Dokumen PDF'), findsOneWidget);

      // Hapus berkas
      await tester.tap(find.byTooltip('Hapus berkas'));
      await tester.pumpAndSettle();
      expect(pickedResult, isNull);
    });

    testWidgets('Mode Image mendukung Kamera & Galeri dan memvalidasi ukuran maks 5 MB',
        (tester) async {
      PickedUploadFile? pickedImage;
      ImageSource? capturedSource;
      PickedUploadFile? galleryResult;
      var cameraDenied = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: FileUploadWidget(
              mode: FileUploadMode.image,
              label: 'Foto Poster Event',
              onFileChanged: (f) => pickedImage = f,
              onPickImageOverride: (source) async {
                capturedSource = source;
                if (source == ImageSource.gallery) return galleryResult;
                if (cameraDenied) {
                  throw PlatformException(code: 'camera_access_denied');
                }
                return const PickedUploadFile(
                  path: '/tmp/poster.png',
                  name: 'poster.png',
                  sizeInBytes: 512 * 1024,
                );
              },
            ),
          ),
        ),
      );

      await tester.tap(find.text('Ambil Foto'));
      await tester.pumpAndSettle();
      expect(capturedSource, ImageSource.camera);
      expect(pickedImage?.name, 'poster.png');

      await tester.tap(find.text('Ganti dari Galeri'));
      await tester.pumpAndSettle();
      expect(capturedSource, ImageSource.gallery);
      expect(pickedImage?.name, 'poster.png');

      galleryResult = const PickedUploadFile(
        path: '/tmp/poster.gif',
        name: 'poster.gif',
        sizeInBytes: 512,
      );
      await tester.tap(find.text('Ganti dari Galeri'));
      await tester.pumpAndSettle();
      expect(find.text('Format gambar harus .jpg, .jpeg, atau .png.'), findsOneWidget);
      expect(pickedImage?.name, 'poster.png');

      galleryResult = const PickedUploadFile(
        path: '/tmp/poster_besar.jpeg',
        name: 'poster_besar.jpeg',
        sizeInBytes: 5 * 1024 * 1024 + 1,
      );
      await tester.tap(find.text('Ganti dari Galeri'));
      await tester.pumpAndSettle();
      expect(find.text('Ukuran gambar maksimal 5 MB.'), findsOneWidget);
      expect(pickedImage?.name, 'poster.png');

      cameraDenied = true;
      await tester.tap(find.text('Ambil Ulang Foto'));
      await tester.pumpAndSettle();
      expect(
        find.text('Izinkan akses kamera di Pengaturan atau pilih foto dari galeri.'),
        findsOneWidget,
      );
      expect(pickedImage?.name, 'poster.png');

      galleryResult = const PickedUploadFile(
        path: '/tmp/pengganti.jpeg',
        name: 'pengganti.jpeg',
        sizeInBytes: 5 * 1024 * 1024,
      );
      await tester.tap(find.text('Ganti dari Galeri'));
      await tester.pumpAndSettle();
      expect(pickedImage?.name, 'pengganti.jpeg');

      await tester.tap(find.byTooltip('Hapus foto'));
      await tester.pumpAndSettle();
      expect(pickedImage, isNull);
    });
  });

  group('Modul 2 Fase 2: FormProposalScreen (Create, Draft, Edit, Delete, Submit)', () {
    testWidgets('Menolak kirim proposal jika PDF belum diunggah atau isi < 20 karakter',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: FormProposalScreen(
            event: _buildProposalTestEvent(),
            sponsor: _buildProposalTestSponsor(),
          ),
        ),
      );

      await tester.enterText(find.byType(TextFormField), 'Terlalu pendek');
      await tester.ensureVisible(find.text('Kirim Proposal'));
      await tester.tap(find.text('Kirim Proposal'));
      await tester.pumpAndSettle();

      expect(find.text('Isi proposal minimal 20 karakter.'), findsOneWidget);
      expect(
        find.text('Dokumen proposal (.pdf) wajib diunggah sebelum mengirim.'),
        findsOneWidget,
      );
    });

    testWidgets('Simpan Draft -> Edit Draft -> Kirim Proposal menjadi Pending', (tester) async {
      final repo = ProposalRepository.instance;
      final event = _buildProposalTestEvent();
      final sponsor = _buildProposalTestSponsor();
      final beforeCount = (await repo.getByEvent('8001')).length;
      bool? firstResult;
      bool? secondResult;

      // 1. Simpan sebagai Draft
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: ElevatedButton(
                onPressed: () async {
                  firstResult = await Navigator.push<bool>(
                    context,
                    MaterialPageRoute(
                      builder: (_) => FormProposalScreen(
                        event: event,
                        sponsor: sponsor,
                        onPickPdfOverride: () async => const PickedUploadFile(
                          path: '/tmp/proposal_expo.pdf',
                          name: 'proposal_expo.pdf',
                          sizeInBytes: 1500000,
                        ),
                      ),
                    ),
                  );
                },
                child: const Text('Buka Buat Proposal'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Buka Buat Proposal'));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byType(TextFormField),
        'Kami mengajukan permohonan sponsorship untuk Unand Tech Expo 2026.',
      );
      await tester.ensureVisible(find.text('Simpan sebagai Draft'));
      await tester.tap(find.text('Simpan sebagai Draft'));
      await tester.pumpAndSettle();

      expect(firstResult, isTrue);
      final afterDraft = await repo.getByEvent('8001');
      expect(afterDraft.length, beforeCount + 1);
      final draft = afterDraft.last;
      expect(draft.status, AppConstants.statusProposalDraft);

      // 2. Edit Draft dan Kirim Proposal (Draft -> Pending)
      await tester.pumpWidget(
        MaterialApp(
          key: const ValueKey('edit-draft-app'),
          home: Builder(
            builder: (context) => Scaffold(
              body: ElevatedButton(
                onPressed: () async {
                  secondResult = await Navigator.push<bool>(
                    context,
                    MaterialPageRoute(
                      builder: (_) => FormProposalScreen(
                        event: event,
                        sponsor: sponsor,
                        existingDraft: draft,
                        onPickPdfOverride: () async => const PickedUploadFile(
                          path: '/tmp/proposal_expo_final.pdf',
                          name: 'proposal_expo_final.pdf',
                          sizeInBytes: 1800000,
                        ),
                      ),
                    ),
                  );
                },
                child: const Text('Buka Edit Draft'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Buka Edit Draft'));
      await tester.pumpAndSettle();

      expect(find.text('Edit Draft Proposal'), findsOneWidget);
      expect(find.byTooltip('Hapus draft'), findsOneWidget);

      await tester.tap(find.text('Pilih Dokumen PDF'));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Kirim Proposal'));
      await tester.tap(find.text('Kirim Proposal'));
      await tester.pumpAndSettle();

      expect(secondResult, isTrue);
      final updated = await repo.getById(draft.id);
      expect(updated, isNotNull);
      expect(updated!.status, AppConstants.statusProposalPending);
      expect(updated.fileDokumen, '/tmp/proposal_expo_final.pdf');
      expect(updated.tanggalKirim, isNotNull);

      await repo.delete(draft.id);
    });

    testWidgets('Hapus Draft proposal menghapus item dari ProposalRepository (FR-M2-04)',
        (tester) async {
      final repo = ProposalRepository.instance;
      final draft = ProposalModel(
        id: 'PROP-DEL-8002',
        eventId: '8002',
        sponsorId: 'SPON-TEST-8001',
        sponsorName: 'PT Digital Nusantara',
        eventName: 'Unand Tech Expo 2026',
        isiProposal: 'Draft proposal yang akan dihapus oleh mahasiswa untuk pengujian.',
        status: AppConstants.statusProposalDraft,
      );
      await repo.add(draft);
      bool? deleteResult;

      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: ElevatedButton(
                onPressed: () async {
                  deleteResult = await Navigator.push<bool>(
                    context,
                    MaterialPageRoute(
                      builder: (_) => FormProposalScreen(
                        existingDraft: draft,
                      ),
                    ),
                  );
                },
                child: const Text('Buka Draft'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Buka Draft'));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Hapus draft'));
      await tester.pumpAndSettle();
      expect(find.text('Hapus Draft Proposal?'), findsOneWidget);

      await tester.tap(find.text('Hapus'));
      await tester.pumpAndSettle();

      expect(deleteResult, isTrue);
      expect(await repo.getById('PROP-DEL-8002'), isNull);
    });

    test('RouteGenerator menghasilkan route untuk AppRoutes.proposalForm', () {
      final route = RouteGenerator.onGenerateRoute(
        RouteSettings(
          name: AppRoutes.proposalForm,
          arguments: {
            'event': _buildProposalTestEvent(),
            'sponsor': _buildProposalTestSponsor(),
          },
        ),
      );

      expect(route, isA<MaterialPageRoute<dynamic>>());
    });
  });
}
