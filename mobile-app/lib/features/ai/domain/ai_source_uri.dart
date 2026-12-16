Uri? safeAiSourceUri(String value) {
  final uri = Uri.tryParse(value);
  if (uri == null ||
      value.length > 2048 ||
      uri.scheme != 'https' ||
      uri.userInfo.isNotEmpty ||
      (uri.hasPort && uri.port != 443)) {
    return null;
  }
  final host = uri.host.toLowerCase();
  if (!host.contains('.') ||
      !RegExp(r'^[a-z0-9.-]+$').hasMatch(host) ||
      RegExp(r'^(?:0x[0-9a-f]+|\d+)(?:\.(?:0x[0-9a-f]+|\d+))*$')
          .hasMatch(host) ||
      RegExp(
        r'(?:^|\.)(?:localhost|local|internal|lan|home|test|invalid|onion)$',
      ).hasMatch(host)) {
    return null;
  }
  return uri;
}
