import 'dart:convert';
import 'package:flutter/services.dart';
import 'source_case.dart' show jsonMap;

const appChannel = MethodChannel('app.bechiflix.native/application');
Future<Map<String, dynamic>> appInfo() async {
  try {
    return jsonMap(await appChannel.invokeMethod('info'));
  } on MissingPluginException {
    return jsonMap(
      jsonDecode(await rootBundle.loadString('assets/build_info.json')),
    );
  }
}

bool trustedReleaseUrl(String raw) {
  final url = Uri.tryParse(raw);
  return url != null &&
      url.scheme == 'https' &&
      url.host == 'github.com' &&
      url.userInfo.isEmpty &&
      !url.hasQuery &&
      !url.hasFragment &&
      url.path.startsWith('/ChrisBechi/bechi-lab-ios/releases/');
}

Future<void> openRelease(String raw) async {
  if (!trustedReleaseUrl(raw)) {
    throw const FormatException('Endereço de atualização inválido.');
  }
  await appChannel.invokeMethod('open', raw);
}
