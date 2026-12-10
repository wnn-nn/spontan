import 'package:flutter/material.dart';

import '../services/event_store.dart';

class EventListFeedback extends StatelessWidget {
  final EventStore events;
  final String emptyMessage;

  const EventListFeedback({
    super.key,
    required this.events,
    this.emptyMessage = 'Belum ada event. Buat event pertama Anda.',
  });

  @override
  Widget build(BuildContext context) {
    final error = events.error;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (events.loading) const LinearProgressIndicator(),
        if (error != null) ...[
          if (events.showingOfflineSnapshot)
            const Text('Offline — menampilkan daftar terakhir akun ini.'),
          Text(error),
          TextButton(onPressed: events.refresh, child: const Text('Coba lagi')),
        ],
        if (!events.loading && error == null && events.items.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(emptyMessage),
          ),
      ],
    );
  }
}
