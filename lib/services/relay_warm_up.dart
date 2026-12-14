import 'dart:async';
import 'dart:io';

/// Sends one request, for the address it is asked about.
typedef WarmUpSender = Future<void> Function(Uri url);

/// Asks the relay to wake up before anyone needs it.
///
/// A free relay stops after fifteen minutes without traffic, and the first
/// request after that waits for the machine to start — long enough to be felt
/// as the editor being slow. This sends one `/health` request when the editor
/// opens, so the wait usually happens while the user is reading their code
/// instead of while they watch the run sheet.
///
/// It never holds anything up: [wake] returns before the request is answered,
/// a relay that is asleep, unreachable or slow changes nothing, and each
/// address is asked for once per run of the app however many times it is
/// called.
class RelayWarmUp {
  RelayWarmUp({WarmUpSender? send, this.timeout = const Duration(seconds: 30)})
    : _send = send ?? _http;

  final WarmUpSender _send;

  /// How long the request may take before it is given up on. Nobody is
  /// waiting for it, so this only stops a dead connection from sitting open.
  final Duration timeout;

  final Set<String> _asked = <String>{};

  /// Whether this address has already been asked for in this run of the app.
  bool asked(String address) => _asked.contains(normalize(address));

  /// Asks the relay at [address] to be awake, unless it already was asked.
  void wake(String address) {
    final key = normalize(address);
    if (key.isEmpty || !_asked.add(key)) return;
    unawaited(_ask(key));
  }

  Future<void> _ask(String key) async {
    try {
      await _send(Uri.parse('$key/health')).timeout(timeout);
    } on Object {
      // A relay that cannot be reached is not a reason to say anything: the run
      // asks it properly when it needs an answer, and says what went wrong then.
    }
  }

  /// The address without the spaces around it or the slashes at its end, so
  /// `https://relay/` and `https://relay` are the same relay.
  static String normalize(String address) =>
      address.trim().replaceAll(RegExp(r'/+$'), '');

  static Future<void> _http(Uri url) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 20);
    try {
      final request = await client.getUrl(url);
      request.headers.set(HttpHeaders.userAgentHeader, 'Dartia/0.9');
      final response = await request.close();
      await response.drain<void>();
    } finally {
      client.close(force: true);
    }
  }
}
