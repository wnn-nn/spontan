import 'package:flutter/material.dart';

import '../models/event_model.dart';
import '../models/kebutuhan_model.dart';
import 'form_kebutuhan_screen.dart';

class EditKebutuhanScreen extends StatelessWidget {
  final EventModel event;
  final KebutuhanModel kebutuhan;

  const EditKebutuhanScreen({
    super.key,
    required this.event,
    required this.kebutuhan,
  });

  @override
  Widget build(BuildContext context) {
    return FormKebutuhanScreen(
      event: event,
      existingKebutuhan: kebutuhan,
    );
  }
}
