import 'package:flutter/material.dart';
import 'package:nochat_core/nochat_core.dart';
import 'package:nochat_data/nochat_data.dart';

import '../constants/constants.dart';
import '../widgets/presence_dot.dart';

Future<String?> showStartDmDialog({
  required BuildContext context,
  required ChatRepository chat,
  required SessionRepository session,
  required String organizationId,
  required String creatorId,
  required Map<String, String> memberNames,
}) {
  return showDialog<String>(
    context: context,
    builder: (context) => _StartDmDialog(
      chat: chat,
      session: session,
      organizationId: organizationId,
      creatorId: creatorId,
      memberNames: memberNames,
    ),
  );
}

class _StartDmDialog extends StatefulWidget {
  const _StartDmDialog({
    required this.chat,
    required this.session,
    required this.organizationId,
    required this.creatorId,
    required this.memberNames,
  });

  final ChatRepository chat;
  final SessionRepository session;
  final String organizationId;
  final String creatorId;
  final Map<String, String> memberNames;

  @override
  State<_StartDmDialog> createState() => _StartDmDialogState();
}

class _StartDmDialogState extends State<_StartDmDialog> {
  final Set<String> _selected = {};
  bool _busy = false;
  String? _error;

  Future<void> _open() async {
    if (_busy || _selected.isEmpty) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final others = _selected.toList(growable: false);
      final names = [
        for (final id in others) widget.memberNames[id] ?? id,
      ];
      final channelId = await widget.chat.createChannel(
        organizationId: widget.organizationId,
        creatorId: widget.creatorId,
        name: names.join(', '),
        kind: others.length == 1 ? ChannelKind.direct : ChannelKind.groupDirect,
        memberIds: {...others, widget.creatorId},
      );
      if (mounted) Navigator.of(context).pop(channelId);
    } catch (_) {
      if (mounted) {
        setState(() => _error = FunctionsFailureMessages.unknown);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text(ChatStrings.startDmTitle),
      content: SizedBox(
        width: WorkspaceLayout.formMaxWidth,
        height: 360,
        child: StreamBuilder<Map<String, String>>(
          stream: widget.chat.watchPresence(widget.organizationId),
          builder: (context, presenceSnapshot) {
            final presence = presenceSnapshot.data ?? const <String, String>{};
            return StreamBuilder<List<Membership>>(
          stream: widget.session.watchMembers(widget.organizationId),
          builder: (context, snapshot) {
            final members = (snapshot.data ?? const <Membership>[])
                .where(
                  (member) =>
                      !member.deactivated &&
                      member.userId != widget.creatorId &&
                      !PlaceholderIds.isPlaceholder(member.userId),
                )
                .toList(growable: false);
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(ChatStrings.startDmHelp),
                const SizedBox(height: AppSpacing.lg),
                Expanded(
                  child: ListView(
                    children: [
                      for (final member in members)
                        CheckboxListTile(
                          value: _selected.contains(member.userId),
                          secondary: PresenceDot(state: presence[member.userId]),
                          title: Text(
                            widget.memberNames[member.userId] ?? member.userId,
                          ),
                          onChanged: _busy
                              ? null
                              : (checked) => setState(() {
                                  if (checked == true) {
                                    _selected.add(member.userId);
                                  } else {
                                    _selected.remove(member.userId);
                                  }
                                }),
                        ),
                    ],
                  ),
                ),
                if (_error != null)
                  Text(
                    _error!,
                    style: TextStyle(color: Theme.of(context).colorScheme.error),
                  ),
              ],
            );
          },
            );
          },
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: const Text(OrganizationStrings.cancel),
        ),
        FilledButton(
          onPressed: _busy || _selected.isEmpty ? null : _open,
          child: const Text(ChatStrings.startDmAction),
        ),
      ],
    );
  }
}
