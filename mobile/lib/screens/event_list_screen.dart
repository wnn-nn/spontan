import 'dart:async';

import 'package:flutter/material.dart';

import '../core/services/event_store.dart';
import '../core/widgets/event_list_feedback.dart';
import '../models/event_model.dart';
import 'create_event_screen.dart';
import 'edit_event_screen.dart';
import 'event_detail_screen.dart';

class EventListScreen extends StatefulWidget {
  final VoidCallback? onOpenProfile;
  final EventStore? events;

  const EventListScreen({super.key, this.onOpenProfile, this.events});

  @override
  State<EventListScreen> createState() => _EventListScreenState();
}

class _EventListScreenState extends State<EventListScreen> {
  late final EventStore _events;
  String _query = '';
  String _status = 'Semua';

  static const _statuses = ['Semua', 'Draft', 'Aktif', 'Selesai'];

  @override
  void initState() {
    super.initState();
    _events = widget.events ?? EventStore();
    if (widget.events == null) unawaited(_events.refresh());
  }

  @override
  void dispose() {
    if (widget.events == null) _events.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    final event = await Navigator.push<EventModel>(
      context,
      MaterialPageRoute(builder: (_) => const CreateEventScreen()),
    );
    if (!mounted || event == null) return;
    unawaited(_events.saved(event));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Event "${event.judul}" berhasil dibuat.')),
    );
  }

  Future<void> _edit(EventModel event) async {
    final updated = await Navigator.push<EventModel>(
      context,
      MaterialPageRoute(builder: (_) => EditEventScreen(event: event)),
    );
    if (mounted && updated != null) unawaited(_events.saved(updated));
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _events,
      builder: (context, _) {
        final filtered = _events.items.where((event) {
          final matchesStatus =
              _status == 'Semua' ||
              event.status.toLowerCase() == _status.toLowerCase();
          return matchesStatus &&
              (event.judul.toLowerCase().contains(_query) ||
                  event.lokasi.toLowerCase().contains(_query));
        }).toList();

        return Scaffold(
          appBar: AppBar(
            title: const Text('Daftar Event'),
            actions: [
              if (widget.onOpenProfile != null)
                IconButton(
                  tooltip: 'Profil',
                  onPressed: widget.onOpenProfile,
                  icon: const Icon(Icons.person_outline),
                ),
            ],
          ),
          body: RefreshIndicator(
            onRefresh: _events.refresh,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(18, 12, 18, 96),
              children: [
                TextField(
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.search),
                    labelText: 'Cari judul atau lokasi',
                    border: OutlineInputBorder(),
                  ),
                  onChanged: (value) => setState(() {
                    _query = value.trim().toLowerCase();
                  }),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final status in _statuses)
                      ChoiceChip(
                        label: Text(status),
                        selected: _status == status,
                        onSelected: (_) => setState(() => _status = status),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                EventListFeedback(events: _events),
                if (_events.items.isNotEmpty && filtered.isEmpty)
                  const Text('Tidak ada event yang cocok dengan filter.'),
                for (final event in filtered)
                  Card(
                    key: ValueKey('event-${event.idEvent}'),
                    child: ListTile(
                      title: Text(event.judul),
                      subtitle: Text(
                        '${event.tanggalMulai} • ${event.lokasi}\n${event.statusLabel}',
                      ),
                      onTap: () => Navigator.push<void>(
                        context,
                        MaterialPageRoute(
                          builder: (_) => EventDetailScreen(
                            eventId: event.idEvent,
                            events: _events,
                          ),
                        ),
                      ),
                      trailing: IconButton(
                        tooltip: 'Edit Event',
                        icon: const Icon(Icons.edit_outlined),
                        onPressed: () => _edit(event),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          floatingActionButton: FloatingActionButton.extended(
            onPressed: _create,
            icon: const Icon(Icons.add),
            label: const Text('Buat Event'),
          ),
        );
      },
    );
  }
}
