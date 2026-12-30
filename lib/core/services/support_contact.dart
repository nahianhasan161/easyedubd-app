import 'package:flutter/foundation.dart';
import 'package:url_launcher/url_launcher.dart';

/// WhatsApp chat with support, with [message] already typed in. The user
/// still has to press send. [number] may contain `+` or spaces.
Uri whatsappUri(String number, String message) {
  final digits = number.replaceAll(RegExp(r'\D'), '');
  return Uri.parse(
    'https://wa.me/$digits?text=${Uri.encodeComponent(message)}',
  );
}

/// Opens [whatsappUri]. Returns false when nothing could open it.
Future<bool> openWhatsApp(String number, String message) async {
  try {
    return await launchUrl(
      whatsappUri(number, message),
      mode: LaunchMode.externalApplication,
    );
  } catch (e) {
    debugPrint('WhatsApp could not be opened: $e');
    return false;
  }
}
