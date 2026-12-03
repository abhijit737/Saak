/// Safe reads from a database record.
///
/// Every model used to repeat the same defensive casting: `json['x'] as String? ??
/// fallback`, `(json['y'] as num?)?.toInt() ?? 0`, and a nested null check for
/// each map. That pattern is easy to get subtly wrong in one place out of thirty,
/// and the failure mode is not an exception but a field that silently reads as
/// absent.
///
/// Realtime Database returns loosely typed maps and can hand back a number where a
/// string is expected, or a `Map<Object?, Object?>` where a `Map<String, Object?>`
/// is expected. Concentrating those conversions here means each model reads as a
/// list of fields rather than as a list of casts.
library;

import 'package:meta/meta.dart';

/// Reads typed values from a decoded database record.
///
/// Every accessor takes a fallback or returns null. Nothing throws on a missing or
/// wrongly typed field: a record written by an older release must stay readable,
/// and one bad field should not make a whole channel unloadable.
@immutable
class JsonReader {
  /// Wraps a decoded record.
  const JsonReader(this._json);

  /// The record being read.
  final Map<String, Object?> _json;

  /// Returns the string at [key], or null if absent or not a string.
  String? stringOrNull(String key) {
    final value = _json[key];
    return value is String ? value : null;
  }

  /// Returns the string at [key], or [fallback].
  String stringOr(String key, String fallback) => stringOrNull(key) ?? fallback;

  /// Returns the boolean at [key], or [fallback].
  ///
  /// Only a genuine `true` or `false` counts. A truthy value of another type is
  /// treated as absent, so a corrupt record cannot accidentally read as `true` for
  /// a field such as `deactivated`.
  bool boolOr(String key, bool fallback) {
    final value = _json[key];
    return value is bool ? value : fallback;
  }

  /// Returns the integer at [key], or [fallback].
  ///
  /// Accepts any [num], because Realtime Database returns a double for a value
  /// that arrived as one even when it holds a whole number.
  int intOr(String key, int fallback) {
    final value = _json[key];
    return value is num ? value.toInt() : fallback;
  }

  /// Returns the integer at [key], or null if absent.
  int? intOrNull(String key) {
    final value = _json[key];
    return value is num ? value.toInt() : null;
  }

  /// Returns the millisecond timestamp at [key] as a UTC [DateTime], or null.
  DateTime? timestampOrNull(String key) {
    final millis = intOrNull(key);
    return millis == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(millis, isUtc: true);
  }

  /// Returns the millisecond timestamp at [key], or the Unix epoch.
  ///
  /// The epoch is used rather than the current time because a missing timestamp
  /// should sort a record to the start of history, not present it as brand new.
  DateTime timestampOrEpoch(String key) =>
      timestampOrNull(key) ?? DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);

  /// Returns the nested object at [key], or an empty map.
  ///
  /// Handles the `Map<Object?, Object?>` that the Realtime Database SDK returns,
  /// which does not satisfy `Map<String, Object?>` without a cast.
  Map<String, Object?> objectOrEmpty(String key) {
    final value = _json[key];
    if (value is! Map) return const {};
    return value.cast<String, Object?>();
  }

  /// Returns the keys of the nested object at [key] as a set.
  ///
  /// The representation for sets throughout the schema is an object of member to
  /// `true`, because Realtime Database has no set type and an array would make
  /// adding one member a rewrite of the whole list.
  Set<String> keySet(String key) {
    final value = _json[key];
    if (value is! Map) return const {};
    return value.keys.map((entry) => entry.toString()).toSet();
  }

  /// Returns the nested list at [key] as records, skipping any non-object entry.
  List<Map<String, Object?>> objectList(String key) {
    final value = _json[key];
    if (value is! List) return const [];
    return value
        .whereType<Map>()
        .map((entry) => entry.cast<String, Object?>())
        .toList(growable: false);
  }

  /// Returns a nested map of key to set of member ids.
  ///
  /// The shape reactions use: emoji name to the set of user ids who reacted.
  Map<String, Set<String>> keySetMap(String key) {
    final value = _json[key];
    if (value is! Map) return const {};

    final result = <String, Set<String>>{};
    for (final entry in value.entries) {
      final members = entry.value;
      if (members is! Map) continue;
      result[entry.key.toString()] = members.keys
          .map((member) => member.toString())
          .toSet();
    }
    return result;
  }
}
