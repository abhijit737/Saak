/// Identifier generation.
///
/// See [IdFormat] for why identifiers are ULID-shaped and what depends on that
/// shape.
library;

import 'dart:math';

import '../constants/patterns.dart';

/// Generates sortable, collision-resistant identifiers.
///
/// Hold one instance per application rather than constructing one per call: the
/// monotonic counter that keeps identifiers ordered within a single millisecond is
/// instance state, and a fresh instance per call would lose it.
class IdGenerator {
  /// Creates a generator.
  ///
  /// [random] exists for tests, which need reproducible output. Production uses
  /// [Random.secure]: identifiers appear in URLs and in attachment paths, where a
  /// predictable value would make somebody else's resource guessable.
  IdGenerator({Random? random}) : _random = random ?? Random.secure();

  /// Source of the random component.
  final Random _random;

  /// The millisecond the last identifier was generated in.
  ///
  /// Compared against the current time so that repeated calls inside one
  /// millisecond can be made monotonic rather than arbitrary.
  int _lastTimestampMillis = -1;

  /// The random component of the last identifier, as base32 digit values.
  ///
  /// Incremented rather than regenerated for a repeat call in the same
  /// millisecond, which is what preserves generation order.
  final List<int> _lastRandomDigits = List<int>.filled(
    IdFormat.randomChars,
    0,
  );

  /// Returns the next identifier.
  ///
  /// [at] overrides the clock, for tests and for encoding a known timestamp.
  String next({DateTime? at}) {
    final timestampMillis =
        (at ?? DateTime.now().toUtc()).millisecondsSinceEpoch;

    if (timestampMillis == _lastTimestampMillis) {
      _incrementRandomDigits();
    } else {
      _lastTimestampMillis = timestampMillis;
      for (var index = 0; index < IdFormat.randomChars; index++) {
        _lastRandomDigits[index] = _random.nextInt(IdFormat.radix);
      }
    }

    final buffer = StringBuffer(encodeTimestamp(timestampMillis));
    for (final digit in _lastRandomDigits) {
      buffer.write(IdFormat.alphabet[digit]);
    }
    return buffer.toString();
  }

  /// Adds one to the random component, treating it as a base32 integer.
  ///
  /// Carries from the least significant digit upward, so two identifiers generated
  /// in the same millisecond still sort in the order they were created.
  void _incrementRandomDigits() {
    for (var index = IdFormat.randomChars - 1; index >= 0; index--) {
      if (_lastRandomDigits[index] < IdFormat.radix - 1) {
        _lastRandomDigits[index]++;
        return;
      }
      _lastRandomDigits[index] = 0;
    }
  }
}

/// Encodes [millis] as the fixed-width timestamp prefix of an identifier.
///
/// Fixed width matters more than it looks: a variable-width encoding would break
/// lexicographic ordering at every digit boundary, and ordering is the entire
/// reason for this format.
String encodeTimestamp(int millis) {
  final digits = List<int>.filled(IdFormat.timestampChars, 0);
  var remaining = millis;
  for (var index = IdFormat.timestampChars - 1; index >= 0; index--) {
    digits[index] = remaining % IdFormat.radix;
    remaining = remaining ~/ IdFormat.radix;
  }
  return digits.map((digit) => IdFormat.alphabet[digit]).join();
}

/// Recovers the creation time encoded in an identifier, or null if [id] is not a
/// nochat identifier.
///
/// Works for identifiers minted during a Slack import too, because the importer
/// encodes the original Slack timestamp in the same leading characters. That is
/// what makes imported history interleave correctly with messages written since.
DateTime? timestampFromId(String id) {
  if (id.length != IdFormat.totalChars) return null;

  var millis = 0;
  for (var index = 0; index < IdFormat.timestampChars; index++) {
    final digit = IdFormat.alphabet.indexOf(id[index].toUpperCase());
    if (digit < 0) return null;
    millis = millis * IdFormat.radix + digit;
  }
  return DateTime.fromMillisecondsSinceEpoch(millis, isUtc: true);
}

/// Whether [id] was minted by a migration rather than composed in nochat.
///
/// Deriving Slack identifiers is deliberately not implemented on the client. Only
/// the server imports, and a second implementation of that encoding would be free
/// to drift from the first; when the two disagree, a re-run duplicates history
/// instead of overwriting it. The single implementation lives in
/// `functions/src/util/ids.ts`.
bool isImportedId(String id) =>
    id.length == IdFormat.totalChars &&
    id[IdFormat.timestampChars] == IdFormat.importedMarker;

/// Whether [id] is well formed, using the same pattern the security rules apply.
bool isValidId(String id) => Patterns.id.hasMatch(id);
