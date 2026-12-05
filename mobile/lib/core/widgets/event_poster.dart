import 'package:flutter/material.dart';

import '../constants/api_constants.dart';

class EventPoster extends StatelessWidget {
  final String? url;

  const EventPoster({super.key, required this.url});

  static Uri? parseUrl(String value) {
    final uri = Uri.tryParse(value.trim());
    if (uri == null ||
        (uri.scheme != 'http' && uri.scheme != 'https') ||
        uri.host.isEmpty) {
      return null;
    }
    return uri;
  }

  static Uri? resolveUrl(String value) {
    final reference = value.trim();
    if (RegExp(r'^event-posters/[a-f0-9-]{36}\.(jpg|png)$')
        .hasMatch(reference)) {
      return parseUrl('${ApiConstants.baseUrl}/$reference');
    }
    return parseUrl(reference);
  }

  @override
  Widget build(BuildContext context) {
    final value = url?.trim() ?? '';
    final uri = resolveUrl(value);
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: SizedBox(
        width: double.infinity,
        height: 160,
        child: uri == null
            ? _placeholder(
                context,
                value.isEmpty
                    ? 'Belum ada poster'
                    : 'Poster tidak dapat dimuat',
              )
            : Image.network(
                uri.toString(),
                fit: BoxFit.cover,
                semanticLabel: 'Poster event',
                loadingBuilder: (context, child, progress) => progress == null
                    ? child
                    : _placeholder(context, 'Memuat poster…'),
                errorBuilder: (context, _, stackTrace) =>
                    _placeholder(context, 'Poster tidak dapat dimuat'),
              ),
      ),
    );
  }

  Widget _placeholder(BuildContext context, String message) {
    return ColoredBox(
      color: Theme.of(context).colorScheme.surfaceContainerLow,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(Icons.image_outlined),
          const SizedBox(height: 8),
          Text(message, textAlign: TextAlign.center),
        ],
      ),
    );
  }
}
