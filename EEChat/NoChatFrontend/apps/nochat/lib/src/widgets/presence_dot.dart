import 'package:flutter/material.dart';
import 'package:nochat_core/nochat_core.dart';

import '../constants/constants.dart';

/// A small status disc. Missing / stale presence is drawn as offline.
class PresenceDot extends StatelessWidget {
  const PresenceDot({required this.state, super.key});

  final String? state;

  @override
  Widget build(BuildContext context) {
    final color = switch (state) {
      PresenceStateValues.active => const Color(0xFF2BAC76),
      PresenceStateValues.away => const Color(0xFFC59A2D),
      PresenceStateValues.doNotDisturb => const Color(0xFFD14343),
      _ => Theme.of(context).colorScheme.outlineVariant,
    };
    final label = switch (state) {
      PresenceStateValues.active => ChatStrings.online,
      PresenceStateValues.away => ChatStrings.away,
      PresenceStateValues.doNotDisturb => ChatStrings.doNotDisturb,
      _ => ChatStrings.offline,
    };
    return Tooltip(
      message: label,
      child: Container(
        width: 10,
        height: 10,
        decoration: BoxDecoration(
          color: color,
          shape: BoxShape.circle,
        ),
      ),
    );
  }
}
