/// Port of the backend's URL normalization and destination policy (SSRF
/// protection). The two implementations must remain behaviorally identical;
/// parity is enforced by mirroring the backend test corpus in
/// `test/features/quick_check/url_policy_test.dart`.
///
/// Two stages, both mandatory:
/// 1. [normalizeUrl] — pure, offline checks: length, scheme, credentials,
///    host syntax (IDNA), IP-literal encodings, ports, blocked hostnames.
/// 2. [checkDestination] — DNS resolution; every resolved address must be
///    public. The fetcher repeats this for every redirect hop, because
///    validating only the submitted URL is insufficient.
library;

import 'dart:io';
import 'dart:typed_data';

/// Stable error codes mirrored from the backend contract.
enum UrlRejectionCode {
  invalidUrl,
  urlTooLong,
  unsupportedUrlScheme,
  urlCredentialsNotAllowed,
  destinationPolicyBlocked,
  destinationUnresolvable,
}

/// A URL was rejected; carries a stable code the UI can present distinctly.
class UrlPolicyException implements Exception {
  const new(this.code, this.message);

  final UrlRejectionCode code;
  final String message;

  @override
  String toString() => 'UrlPolicyException(${code.name}): $message';
}

UrlPolicyException _invalid([String message = 'The URL could not be parsed.']) =>
    UrlPolicyException(UrlRejectionCode.invalidUrl, message);

UrlPolicyException _blocked([String message = 'The destination is not allowed by the network policy.']) =>
    UrlPolicyException(UrlRejectionCode.destinationPolicyBlocked, message);

/// Destination policy settings, mirroring `ssrf_policy` in the backend configuration.
class DestinationPolicy {
  const new({
    this.allowedSchemes = const {'http', 'https'},
    this.allowedPorts = const {80, 443},
    this.blockedHostnames = const {'localhost', 'metadata.google.internal', 'metadata'},
    this.blockedHostnameSuffixes = const {'.localhost', '.local', '.internal', '.lan', '.home', '.corp'},
    this.requireDottedHostname = true,
    this.blockedNetworks = defaultBlockedNetworks,
    this.maxUrlLength = 2048,
  });

  final Set<String> allowedSchemes;
  final Set<int> allowedPorts;
  final Set<String> blockedHostnames;
  final Set<String> blockedHostnameSuffixes;
  final bool requireDottedHostname;
  final List<IpNetwork> blockedNetworks;
  final int maxUrlLength;

  /// The same networks the backend blocks (from `config_file.json`). The list
  /// covers the complete special-purpose registries relevant to SSRF:
  /// loopback, private, link-local, CGNAT, documentation, benchmarking,
  /// multicast, reserved, and the IPv6 equivalents including the transition
  /// mechanisms (v4-mapped, 6to4, Teredo inside 2001::/23) that could smuggle
  /// an embedded IPv4 address past the filter.
  static const defaultBlockedNetworks = <IpNetwork>[
    IpNetwork.v4(0x00000000, 8), // 0.0.0.0/8
    IpNetwork.v4(0x0A000000, 8), // 10.0.0.0/8
    IpNetwork.v4(0x64400000, 10), // 100.64.0.0/10
    IpNetwork.v4(0x7F000000, 8), // 127.0.0.0/8
    IpNetwork.v4(0xA9FE0000, 16), // 169.254.0.0/16
    IpNetwork.v4(0xAC100000, 12), // 172.16.0.0/12
    IpNetwork.v4(0xC0000000, 24), // 192.0.0.0/24
    IpNetwork.v4(0xC0000200, 24), // 192.0.2.0/24
    IpNetwork.v4(0xC0586300, 24), // 192.88.99.0/24
    IpNetwork.v4(0xC0A80000, 16), // 192.168.0.0/16
    IpNetwork.v4(0xC6120000, 15), // 198.18.0.0/15
    IpNetwork.v4(0xC6336400, 24), // 198.51.100.0/24
    IpNetwork.v4(0xCB007100, 24), // 203.0.113.0/24
    IpNetwork.v4(0xE0000000, 4), // 224.0.0.0/4 (multicast)
    IpNetwork.v4(0xF0000000, 4), // 240.0.0.0/4 (reserved; includes 255.255.255.255)
    // IPv6 networks are added below in [v6Networks] because they need byte lists.
  ];

  /// IPv6 half of the default blocked list (kept separate for construction ergonomics).
  static final List<IpNetwork> v6Networks = [
    IpNetwork.v6Bytes(_v6(0, 0, 0, 0, 0, 0, 0, 0), 128), // ::/128
    IpNetwork.v6Bytes(_v6(0, 0, 0, 0, 0, 0, 0, 1), 128), // ::1/128
    IpNetwork.v6Bytes(_v6(0, 0, 0, 0, 0, 0xFFFF, 0, 0), 96), // ::ffff:0:0/96
    IpNetwork.v6Bytes(_v6(0x0064, 0xFF9B, 0, 0, 0, 0, 0, 0), 96), // 64:ff9b::/96
    IpNetwork.v6Bytes(_v6(0x0100, 0, 0, 0, 0, 0, 0, 0), 64), // 100::/64
    IpNetwork.v6Bytes(_v6(0x2001, 0, 0, 0, 0, 0, 0, 0), 23), // 2001::/23 (incl. Teredo)
    IpNetwork.v6Bytes(_v6(0x2001, 0x0DB8, 0, 0, 0, 0, 0, 0), 32), // 2001:db8::/32
    IpNetwork.v6Bytes(_v6(0x2002, 0, 0, 0, 0, 0, 0, 0), 16), // 2002::/16 (6to4)
    IpNetwork.v6Bytes(_v6(0xFC00, 0, 0, 0, 0, 0, 0, 0), 7), // fc00::/7 (unique local)
    IpNetwork.v6Bytes(_v6(0xFE80, 0, 0, 0, 0, 0, 0, 0), 10), // fe80::/10 (link-local)
    IpNetwork.v6Bytes(_v6(0xFF00, 0, 0, 0, 0, 0, 0, 0), 8), // ff00::/8 (multicast)
  ];

  static List<int> _v6(int a, int b, int c, int d, int e, int f, int g, int h) => [
    for (final group in [a, b, c, d, e, f, g, h]) ...[(group >> 8) & 0xFF, group & 0xFF],
  ];

  /// Complete default list: IPv4 constants plus IPv6 networks.
  static List<IpNetwork> allDefault() => [...defaultBlockedNetworks, ...v6Networks];
}

/// An IP network in CIDR form, matching both IPv4 and IPv6 addresses by bytes.
class IpNetwork {
  /// IPv4 network from a 32-bit integer (host bits zeroed by the caller's care) and prefix length.
  const new v4(int network, this.prefixBits) : bytes = const [], v4Network = network, isV4 = true;

  /// IPv6 (or generic) network from network bytes and prefix length.
  const new v6Bytes(this.bytes, this.prefixBits) : v4Network = 0, isV4 = false;

  final List<int> bytes;
  final int v4Network;
  final int prefixBits;
  final bool isV4;

  /// Whether [address] (raw bytes, 4 or 16 long) falls inside this network.
  bool containsBytes(List<int> address) {
    if (isV4) {
      if (address.length != 4) {
        return false;
      }
      final value = (address[0] << 24) | (address[1] << 16) | (address[2] << 8) | address[3];
      final hostBits = 32 - prefixBits;
      final mask = hostBits >= 32 ? 0 : (0xFFFFFFFF << hostBits) & 0xFFFFFFFF;
      return (value & mask) == (v4Network & mask);
    }
    if (address.length != bytes.length) {
      return false;
    }
    final fullBytes = prefixBits ~/ 8;
    final remainingBits = prefixBits % 8;
    for (var i = 0; i < fullBytes; i++) {
      if (address[i] != bytes[i]) {
        return false;
      }
    }
    if (remainingBits == 0) {
      return true;
    }
    final mask = (0xFF << (8 - remainingBits)) & 0xFF;
    return (address[fullBytes] & mask) == (bytes[fullBytes] & mask);
  }
}

/// A URL that passed offline validation.
class NormalizedUrl {
  const new({required this.url, required this.scheme, required this.host, required this.port, this.ipLiteral});

  final String url;
  final String scheme;
  final String host;
  final int port;

  /// Raw bytes when the host is an IP literal (4 or 16 bytes), else null.
  final List<int>? ipLiteral;
}

const _defaultPorts = {'http': 80, 'https': 443};

final _forbiddenCharacters = RegExp(r'[\x00-\x20\x7f\\]');
final _numericHost = RegExp(r'^[0-9a-fx.]+$', caseSensitive: false);
final _hostLabel = RegExp(r'^[a-z0-9_-]{1,63}$');
final _numericFinalLabel = RegExp(r'^[0-9]+$|^0x[0-9a-f]*$', caseSensitive: false);

/// Parses IPv4 notations accepted by inet_aton-style parsers: decimal
/// (`2130706433`), hexadecimal (`0x7f000001`), octal (`0177.0.0.1`), and
/// shortened (`127.1`) forms attackers use to disguise internal addresses.
///
/// Returns the address as 4 bytes, or null when [host] is not numeric.
/// Throws [UrlPolicyException] when it looks numeric but is malformed.
List<int>? parseLegacyIpv4(String host) {
  if (!_numericHost.hasMatch(host) || !host.runes.any((unit) => unit >= 48 && unit <= 57)) {
    return null;
  }
  final parts = host.split('.');
  if (host.endsWith('.') || parts.length > 4) {
    throw _invalid('The URL host is not a valid address.');
  }
  final values = <int>[];
  for (final part in parts) {
    final lower = part.toLowerCase();
    try {
      if (lower.startsWith('0x')) {
        values.add(int.parse(lower.substring(2).isEmpty ? '0' : lower.substring(2), radix: 16));
      } else if (part.length > 1 && part.startsWith('0')) {
        values.add(int.parse(part, radix: 8));
      } else {
        values.add(int.parse(part));
      }
    } on FormatException {
      final allNumeric = parts.every((p) => RegExp(r'^[0-9]+$|^0x[0-9a-f]*$', caseSensitive: false).hasMatch(p));
      if (allNumeric) {
        throw _invalid('The URL host is not a valid address.');
      }
      return null;
    }
  }
  final last = values.removeLast();
  final head = values;
  if (head.any((value) => value > 255) || last >= _pow(256, 5 - (head.length + 1))) {
    throw _invalid('The URL host is not a valid address.');
  }
  var number = 0;
  for (final value in head) {
    number = number * 256 + value;
  }
  number = number * _pow(256, 5 - (head.length + 1)) + last;
  return [(number >> 24) & 0xFF, (number >> 16) & 0xFF, (number >> 8) & 0xFF, number & 0xFF];
}

int _pow(int base, int exponent) {
  var result = 1;
  for (var i = 0; i < exponent; i++) {
    result *= base;
  }
  return result;
}

/// Punycode encoder (RFC 3492) for one host label; enough for IDNA encoding.
String punycodeEncode(String input) {
  const base = 36;
  const tmin = 1;
  const tmax = 26;
  const skew = 38;
  const damp = 700;
  const initialBias = 72;
  const initialN = 128;
  var output = '';
  void emit(int codePoint) => output += String.fromCharCode(codePoint);
  final codePoints = input.runes.toList();
  final basic = codePoints.where((cp) => cp < 0x80).toList();
  final basicCount = basic.length;
  basic.forEach(emit);
  var handled = basicCount;
  if (handled > 0 && handled < codePoints.length) {
    emit(45); // '-'
  }
  var n = initialN;
  var delta = 0;
  var bias = initialBias;
  while (handled < codePoints.length) {
    var minCp = 0x7FFFFFFF;
    for (final cp in codePoints) {
      if (cp >= n && cp < minCp) {
        minCp = cp;
      }
    }
    delta += (minCp - n) * (handled + 1);
    n = minCp;
    for (final cp in codePoints) {
      if (cp < n) {
        delta++;
      } else if (cp == n) {
        var q = delta;
        for (var k = base; ; k += base) {
          final t = k <= bias ? tmin : (k >= bias + tmax ? tmax : k - bias);
          if (q < t) {
            break;
          }
          emit(_digit(t + ((q - t) % (base - t))));
          q = (q - t) ~/ (base - t);
        }
        emit(_digit(q));
        // RFC 3492 bias adaptation
        final firstTime = handled == basicCount;
        var d = firstTime ? delta ~/ damp : delta ~/ 2;
        d += d ~/ (handled + 1);
        var adaptationStep = 0;
        while (d > ((base - tmin) * tmax) ~/ 2) {
          d ~/= base - tmin;
          adaptationStep += base;
        }
        bias = adaptationStep + ((base - tmin + 1) * d) ~/ (d + skew);
        delta = 0;
        handled++;
      }
    }
    delta++;
    n++;
  }
  return output;
}

int _digit(int value) => value < 26 ? 97 + value : 48 + value - 26;

/// IDNA-encodes one hostname label-by-label (punycode for non-ASCII labels).
String idnaEncode(String host) {
  final labels = host.split('.');
  final encoded = <String>[];
  for (final label in labels) {
    if (label.runes.every((cp) => cp < 0x80)) {
      encoded.add(label);
    } else if (label.isEmpty) {
      encoded.add(label);
    } else {
      encoded.add('xn--${punycodeEncode(label)}');
    }
  }
  return encoded.join('.');
}

String _normalizeHostname(String rawHost) {
  var host = rawHost.toLowerCase();
  while (host.endsWith('.')) {
    host = host.substring(0, host.length - 1);
  }
  if (host.isEmpty) {
    throw _invalid('The URL has no host.');
  }
  String asciiHost;
  try {
    asciiHost = idnaEncode(host);
  } on Object {
    throw _invalid('The URL host is not a valid domain name.');
  }
  if (asciiHost.length > 253) {
    throw _invalid('The URL host is too long.');
  }
  for (final label in asciiHost.split('.')) {
    if (!_hostLabel.hasMatch(label) || label.startsWith('-') || label.endsWith('-')) {
      throw _invalid('The URL host is not a valid domain name.');
    }
  }
  // Per the WHATWG URL standard a host ending in a numeric label is an IPv4
  // address, never a domain; reaching here means it was not a valid one.
  if (_numericFinalLabel.hasMatch(asciiHost.split('.').last)) {
    throw _invalid('The URL host is not a valid address.');
  }
  return asciiHost;
}

void _checkHostnamePolicy(String host, DestinationPolicy policy) {
  if (policy.blockedHostnames.contains(host)) {
    throw _blocked();
  }
  if (policy.blockedHostnameSuffixes.any(host.endsWith)) {
    throw _blocked();
  }
  if (policy.requireDottedHostname && !host.contains('.')) {
    throw _blocked('Single-label hostnames are not allowed.');
  }
}

/// Parses an IPv6 literal (without brackets) to 16 bytes, or null when invalid.
List<int>? parseIpv6Bytes(String host) {
  try {
    final address = InternetAddress(host);
    if (address.type != InternetAddressType.IPv6) {
      return null;
    }
    return address.rawAddress;
  } on Object {
    return null;
  }
}

/// Whether raw address bytes (4 or 16) name a prohibited destination.
bool isAddressBlockedBytes(List<int> addressBytes, List<IpNetwork> networks) =>
    networks.any((network) => network.containsBytes(addressBytes));

/// Validates and canonicalizes a submitted URL without network access.
/// Throws [UrlPolicyException] when malformed or prohibited.
NormalizedUrl normalizeUrl(String rawUrl, [DestinationPolicy policy = const DestinationPolicy()]) {
  final url = rawUrl.trim();
  if (url.length > policy.maxUrlLength) {
    throw UrlPolicyException(
      UrlRejectionCode.urlTooLong,
      'The URL exceeds the maximum length of ${policy.maxUrlLength} characters.',
    );
  }
  if (url.isEmpty || _forbiddenCharacters.hasMatch(url)) {
    throw _invalid('The URL contains characters that are not allowed.');
  }

  final schemeEnd = url.indexOf(':');
  if (schemeEnd <= 0) {
    throw _invalid('The URL must include a scheme such as https://.');
  }
  final scheme = url.substring(0, schemeEnd).toLowerCase();
  if (!policy.allowedSchemes.contains(scheme)) {
    throw const UrlPolicyException(UrlRejectionCode.unsupportedUrlScheme, 'Only http and https URLs are supported.');
  }
  if (!url.substring(scheme.length).startsWith('://')) {
    throw _invalid('The URL must include a scheme such as https://.');
  }

  // Manual parsing: Dart's Uri percent-encodes non-ASCII hosts and decodes
  // percent-encoded ones, neither of which matches the Python urlsplit
  // semantics the backend policy is written against.
  final rest = url.substring(scheme.length + 3);
  var authorityEnd = rest.length;
  for (final delimiter in ['/', '?', '#']) {
    final index = rest.indexOf(delimiter);
    if (index >= 0 && index < authorityEnd) {
      authorityEnd = index;
    }
  }
  final authority = rest.substring(0, authorityEnd);
  var remainder = rest.substring(authorityEnd);
  final fragmentIndex = remainder.indexOf('#');
  if (fragmentIndex >= 0) {
    remainder = remainder.substring(0, fragmentIndex);
  }
  var pathPart = remainder;
  var queryPart = '';
  var hasQuery = false;
  final queryIndex = remainder.indexOf('?');
  if (queryIndex >= 0) {
    pathPart = remainder.substring(0, queryIndex);
    queryPart = remainder.substring(queryIndex + 1);
    hasQuery = true;
  }

  if (authority.isEmpty) {
    throw _invalid('The URL has no host.');
  }
  if (authority.contains('@')) {
    throw const UrlPolicyException(
      UrlRejectionCode.urlCredentialsNotAllowed,
      'URLs containing embedded usernames or passwords are not allowed.',
    );
  }
  if (authority.contains('%')) {
    throw _invalid('The URL host contains encoded characters.');
  }

  final String rawHost;
  final int explicitPort;
  final portDigits = RegExp(r'^[0-9]+$');
  final wasBracketed = authority.startsWith('[');
  if (wasBracketed) {
    final close = authority.indexOf(']');
    if (close < 0) {
      throw _invalid('The URL host is not a valid address.');
    }
    rawHost = authority.substring(1, close);
    final tail = authority.substring(close + 1);
    if (tail.isEmpty) {
      explicitPort = -1;
    } else if (tail.startsWith(':') && portDigits.hasMatch(tail.substring(1))) {
      explicitPort = int.parse(tail.substring(1));
    } else {
      throw _invalid('The URL port is not valid.');
    }
  } else {
    final colons = ':'.allMatches(authority).length;
    if (colons > 1) {
      throw _invalid('The URL host is not a valid address.');
    }
    if (colons == 1) {
      final split = authority.split(':');
      rawHost = split[0];
      if (!portDigits.hasMatch(split[1])) {
        throw _invalid('The URL port is not valid.');
      }
      explicitPort = int.parse(split[1]);
    } else {
      rawHost = authority;
      explicitPort = -1;
    }
  }
  if (rawHost.isEmpty) {
    throw _invalid('The URL has no host.');
  }
  final port = explicitPort >= 0 ? explicitPort : _defaultPorts[scheme]!;
  if (port < 1 || port > 65535) {
    throw _invalid('The URL port is not valid.');
  }
  if (!policy.allowedPorts.contains(port)) {
    throw _blocked('The destination port is not allowed.');
  }

  final networks = [...policy.blockedNetworks, ...DestinationPolicy.v6Networks];
  List<int>? ipLiteral;
  String hostForUrl;
  String host;
  if (wasBracketed) {
    final bytes = parseIpv6Bytes(rawHost);
    if (bytes == null) {
      throw _invalid('The URL host is not a valid address.');
    }
    ipLiteral = bytes;
    host = InternetAddress.fromRawAddress(Uint8List.fromList(bytes), type: InternetAddressType.IPv6).address;
    hostForUrl = host;
  } else {
    var trimmed = rawHost;
    while (trimmed.endsWith('.')) {
      trimmed = trimmed.substring(0, trimmed.length - 1);
    }
    final legacy = parseLegacyIpv4(trimmed);
    if (legacy != null) {
      ipLiteral = legacy;
      host = legacy.join('.');
      hostForUrl = host;
    } else {
      // Standard dotted-quad IPv4?
      final v4 = _parseDottedIpv4(trimmed);
      if (v4 != null) {
        ipLiteral = v4;
        host = v4.join('.');
        hostForUrl = host;
      } else {
        host = hostForUrl = _normalizeHostname(rawHost);
        _checkHostnamePolicy(host, policy);
      }
    }
  }

  if (ipLiteral != null && isAddressBlockedBytes(ipLiteral, networks)) {
    throw _blocked();
  }

  final netloc = port == _defaultPorts[scheme]
      ? (ipLiteral != null && ipLiteral.length == 16 ? '[$hostForUrl]' : hostForUrl)
      : (ipLiteral != null && ipLiteral.length == 16 ? '[$hostForUrl]:$port' : '$hostForUrl:$port');
  final path = pathPart.isEmpty ? '/' : pathPart;
  final canonical = '$scheme://$netloc$path${hasQuery ? '?$queryPart' : ''}';
  return NormalizedUrl(url: canonical, scheme: scheme, host: host, port: port, ipLiteral: ipLiteral);
}

List<int>? _parseDottedIpv4(String host) {
  final parts = host.split('.');
  if (parts.length != 4) {
    return null;
  }
  final bytes = <int>[];
  for (final part in parts) {
    if (part.isEmpty || part.length > 3 || !RegExp(r'^[0-9]+$').hasMatch(part)) {
      return null;
    }
    final value = int.parse(part);
    if (value > 255) {
      return null;
    }
    bytes.add(value);
  }
  return bytes;
}

/// Resolves the destination and ensures every address is public.
/// Returns the validated addresses as raw byte lists.
Future<List<List<int>>> checkDestination(
  NormalizedUrl target, {
  DestinationPolicy policy = const DestinationPolicy(),
  Future<List<InternetAddress>> Function(String host)? resolver,
  Duration timeout = const Duration(seconds: 3),
}) async {
  final networks = [...policy.blockedNetworks, ...DestinationPolicy.v6Networks];
  final literal = target.ipLiteral;
  if (literal != null) {
    if (isAddressBlockedBytes(literal, networks)) {
      throw _blocked();
    }
    return [literal];
  }

  final resolve = resolver ?? InternetAddress.lookup;
  final List<InternetAddress> results;
  try {
    results = await resolve(target.host).timeout(timeout);
  } on Object {
    throw const UrlPolicyException(
      UrlRejectionCode.destinationUnresolvable,
      'The destination host could not be resolved.',
    );
  }
  final addresses = <List<int>>[];
  for (final result in results) {
    // Strip any zone identifier; zone indices have no meaning here
    final bytes = result.rawAddress;
    addresses.add(bytes);
  }
  if (addresses.isEmpty) {
    throw const UrlPolicyException(
      UrlRejectionCode.destinationUnresolvable,
      'The destination host could not be resolved.',
    );
  }
  if (addresses.any((bytes) => isAddressBlockedBytes(bytes, networks))) {
    throw _blocked();
  }
  return addresses;
}
