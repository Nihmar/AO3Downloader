/// Normalizes a server address entered by the user.
///
/// Accepts `host:port`, `http://host:port`, and `https://host:port`, strips
/// trailing slashes, and removes any query or fragment. Only HTTP(S) is
/// supported because the local server is reached over LAN or Tailscale.
library;

final class ServerUrl {
  const ServerUrl._();

  static String normalize(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      throw const FormatException('Enter the server address.');
    }
    final withScheme = trimmed.contains('://') ? trimmed : 'http://$trimmed';
    final Uri uri;
    try {
      uri = Uri.parse(withScheme);
    } on FormatException {
      throw const FormatException('Enter a valid server address.');
    }
    if (uri.scheme != 'http' && uri.scheme != 'https') {
      throw const FormatException('Only http:// and https:// addresses are supported.');
    }
    if (uri.host.isEmpty) {
      throw const FormatException('Enter the server host or IP address.');
    }
    if (uri.userInfo.isNotEmpty) {
      throw const FormatException('Do not include credentials in the server address.');
    }
    final path = uri.path.replaceAll(RegExp(r'/+$'), '');
    final normalized = Uri(
      scheme: uri.scheme.toLowerCase(),
      userInfo: uri.userInfo.isEmpty ? null : uri.userInfo,
      host: uri.host,
      port: uri.hasPort ? uri.port : null,
      path: path,
    );
    return normalized.toString();
  }

  static String? tryNormalize(String raw) {
    try {
      return normalize(raw);
    } on FormatException {
      return null;
    }
  }
}
