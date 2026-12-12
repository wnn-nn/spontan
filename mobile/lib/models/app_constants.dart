class AppConstants {
  AppConstants._();

  static const String jenisKebutuhanDana = 'Dana';
  static const String jenisKebutuhanBarang = 'Barang';
  static const String jenisKebutuhanMediaPartner = 'Media Partner';
  static const String jenisKebutuhanLainnya = 'Lainnya';

  static const List<String> jenisKebutuhanOptions = [
    jenisKebutuhanDana,
    jenisKebutuhanBarang,
    jenisKebutuhanMediaPartner,
    jenisKebutuhanLainnya,
  ];

  static const String statusKebutuhanTerbuka = 'Terbuka';
  static const String statusKebutuhanTerpenuhi = 'Terpenuhi';

  static const String statusProposalDraft = 'Draft';
  static const String statusProposalPending = 'Pending';
  static const String statusProposalAccepted = 'Accepted';
  static const String statusProposalRejected = 'Rejected';
  static const String statusProposalCancelled = 'Cancelled';

  static const List<String> statusProposalOptions = [
    statusProposalDraft,
    statusProposalPending,
    statusProposalAccepted,
    statusProposalRejected,
    statusProposalCancelled,
  ];
}
