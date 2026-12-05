import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../core/services/api_service.dart';
import '../core/utils/description_validator.dart';
import '../core/utils/title_validator.dart';
import '../models/event_model.dart';
import '../models/reference_data_model.dart';

class EditEventScreen extends StatefulWidget {
  final EventModel event;

  const EditEventScreen({super.key, required this.event});

  @override
  State<EditEventScreen> createState() => _EditEventScreenState();
}

class _EditEventScreenState extends State<EditEventScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _title;
  late final TextEditingController _description;
  late final TextEditingController _location;
  late final TextEditingController _participants;
  late String _start;
  late String _end;
  late String _category;
  late Set<String> _audiences;
  ReferenceDataModel? _reference;
  String? _referenceError;
  String? _error;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final event = widget.event;
    _title = TextEditingController(text: event.judul);
    _description = TextEditingController(text: event.deskripsi);
    _location = TextEditingController(text: event.lokasi);
    _participants = TextEditingController(
      text: event.estimasiPeserta.toString(),
    );
    _start = event.tanggalMulai;
    _end = event.tanggalSelesai;
    _category = event.kategori;
    _audiences = event.targetAudiences.toSet();
    _loadReference();
  }

  @override
  void dispose() {
    _title.dispose();
    _description.dispose();
    _location.dispose();
    _participants.dispose();
    super.dispose();
  }

  Future<void> _loadReference() async {
    setState(() => _referenceError = null);
    try {
      final reference = await ApiService.getReferenceData();
      if (mounted) setState(() => _reference = reference);
    } catch (e) {
      if (mounted) setState(() => _referenceError = e.toString());
    }
  }

  Future<void> _pickDate({required bool start}) async {
    final selected = await showDatePicker(
      context: context,
      initialDate: DateTime.tryParse(start ? _start : _end) ?? DateTime.now(),
      firstDate: DateTime(1000),
      lastDate: DateTime(9999, 12, 31),
    );
    if (selected == null || !mounted) return;
    final value = DateFormat('yyyy-MM-dd').format(selected);
    setState(() {
      if (start) {
        _start = value;
      } else {
        _end = value;
      }
      _error = null;
    });
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    final original = widget.event;
    final datesChanged =
        _start != original.tanggalMulai || _end != original.tanggalSelesai;
    final audiencesChanged =
        _audiences.length != original.targetAudiences.length ||
        !_audiences.containsAll(original.targetAudiences);
    if (datesChanged && _start.compareTo(_end) > 0) {
      setState(
        () => _error = 'Tanggal selesai tidak boleh sebelum tanggal mulai.',
      );
      return;
    }
    if (audiencesChanged && _audiences.isEmpty) {
      setState(() => _error = 'Pilih minimal satu target audiens.');
      return;
    }

    final title = _title.text.trim();
    final description = _description.text.trim();
    final location = _location.text.trim();
    final participants = int.parse(_participants.text.trim());
    if (title == original.judul &&
        description == original.deskripsi &&
        location == original.lokasi &&
        participants == original.estimasiPeserta &&
        _category == original.kategori &&
        !datesChanged &&
        !audiencesChanged) {
      Navigator.pop(context);
      return;
    }

    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final event = await ApiService.updateEvent(
        idEvent: original.idEvent,
        judul: title == original.judul ? null : title,
        deskripsi: description == original.deskripsi ? null : description,
        lokasi: location == original.lokasi ? null : location,
        estimasiPeserta: participants == original.estimasiPeserta
            ? null
            : participants,
        kategori: _category == original.kategori ? null : _category,
        tanggalMulai: _start == original.tanggalMulai ? null : _start,
        tanggalSelesai: _end == original.tanggalSelesai ? null : _end,
        targetAudiences: audiencesChanged ? _audiences.toList() : null,
      );
      if (mounted) Navigator.pop(context, event);
    } catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = e.toString();
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final event = widget.event;
    final categories = {_category, ...?_reference?.categories};
    final audiences = {...?_reference?.targetAudiences, ..._audiences};

    return PopScope<EventModel>(
      canPop: !_saving,
      child: Scaffold(
        appBar: AppBar(title: const Text('Edit Event')),
        body: Form(
          key: _formKey,
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              TextFormField(
                controller: _title,
                decoration: const InputDecoration(labelText: 'Judul Event'),
                validator: (value) => value?.trim() == event.judul
                    ? null
                    : TitleValidator.validate(value),
              ),
              TextFormField(
                controller: _description,
                minLines: 2,
                maxLines: 5,
                decoration: const InputDecoration(labelText: 'Deskripsi Event'),
                validator: (value) => value?.trim() == event.deskripsi
                    ? null
                    : DescriptionValidator.validate(value),
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Tanggal mulai'),
                subtitle: Text(_start),
                trailing: const Icon(Icons.calendar_today_outlined),
                onTap: _saving ? null : () => _pickDate(start: true),
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Tanggal selesai'),
                subtitle: Text(_end),
                trailing: const Icon(Icons.calendar_today_outlined),
                onTap: _saving ? null : () => _pickDate(start: false),
              ),
              TextFormField(
                controller: _location,
                decoration: const InputDecoration(labelText: 'Lokasi'),
                validator: (value) => value == null || value.trim().isEmpty
                    ? 'Lokasi wajib diisi.'
                    : null,
              ),
              TextFormField(
                controller: _participants,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Estimasi Peserta'),
                validator: (value) {
                  final total = int.tryParse(value?.trim() ?? '');
                  return total == event.estimasiPeserta ||
                          (total != null && total >= 10)
                      ? null
                      : 'Masukkan bilangan bulat minimal 10.';
                },
              ),
              DropdownButtonFormField<String>(
                initialValue: _category,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Kategori'),
                items: [
                  for (final category in categories)
                    DropdownMenuItem(value: category, child: Text(category)),
                ],
                onChanged: _reference == null || _saving
                    ? null
                    : (value) {
                        if (value != null) setState(() => _category = value);
                      },
              ),
              const SizedBox(height: 16),
              const Text('Target audiens'),
              Wrap(
                spacing: 8,
                children: [
                  for (final audience in audiences)
                    FilterChip(
                      label: Text(audience),
                      selected: _audiences.contains(audience),
                      onSelected: _reference == null || _saving
                          ? null
                          : (selected) => setState(() {
                              if (selected) {
                                _audiences.add(audience);
                              } else {
                                _audiences.remove(audience);
                              }
                            }),
                    ),
                ],
              ),
              if (_reference == null && _referenceError == null)
                const LinearProgressIndicator(),
              if (_referenceError != null) ...[
                Text(_referenceError!),
                TextButton(
                  onPressed: _loadReference,
                  child: const Text('Muat ulang referensi'),
                ),
              ],
              if (_error != null)
                Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              const SizedBox(height: 20),
              FilledButton(
                onPressed: _saving ? null : _save,
                child: Text(_saving ? 'Menyimpan…' : 'Simpan Perubahan'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
