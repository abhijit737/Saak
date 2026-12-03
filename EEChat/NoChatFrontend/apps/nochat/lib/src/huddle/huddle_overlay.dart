import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:livekit_client/livekit_client.dart';
import 'package:nochat_core/nochat_core.dart';
import 'package:nochat_data/nochat_data.dart';

import '../constants/constants.dart';

/// Opens the Slack-style huddle window and connects to LiveKit.
Future<void> showHuddleOverlay({
  required BuildContext context,
  required FunctionsRepository functions,
  required String organizationId,
  required Channel channel,
  required Organization organization,
  required Authority authority,
  required AuthorizationService authorization,
  required Map<String, String> memberNames,
}) {
  return showDialog<void>(
    context: context,
    barrierColor: Colors.black54,
    builder: (context) => _HuddleOverlay(
      functions: functions,
      organizationId: organizationId,
      channel: channel,
      organization: organization,
      authority: authority,
      authorization: authorization,
      memberNames: memberNames,
    ),
  );
}

class _HuddleOverlay extends StatefulWidget {
  const _HuddleOverlay({
    required this.functions,
    required this.organizationId,
    required this.channel,
    required this.organization,
    required this.authority,
    required this.authorization,
    required this.memberNames,
  });

  final FunctionsRepository functions;
  final String organizationId;
  final Channel channel;
  final Organization organization;
  final Authority authority;
  final AuthorizationService authorization;
  final Map<String, String> memberNames;

  @override
  State<_HuddleOverlay> createState() => _HuddleOverlayState();
}

class _HuddleOverlayState extends State<_HuddleOverlay> {
  final Room _room = Room();
  final TextEditingController _topicController = TextEditingController();
  final TextEditingController _chatController = TextEditingController();
  final List<String> _chatLines = [];
  final List<String> _floatingReactions = [];

  bool _connecting = true;
  String? _error;
  bool _micOn = true;
  bool _camOn = false;
  bool _sharing = false;
  bool _chatOpen = false;
  bool _settingsOpen = false;
  bool _recording = false;
  EventsListener<RoomEvent>? _listener;

  @override
  void initState() {
    super.initState();
    _connect();
  }

  @override
  void dispose() {
    _listener?.dispose();
    _topicController.dispose();
    _chatController.dispose();
    widget.functions.leaveHuddle(
      organizationId: widget.organizationId,
      channelId: widget.channel.id,
    );
    _room.disconnect();
    _room.dispose();
    super.dispose();
  }

  Future<void> _connect() async {
    try {
      final credentials = await widget.functions.joinHuddle(
        organizationId: widget.organizationId,
        channelId: widget.channel.id,
      );
      await _room.connect(credentials.url, credentials.token);
      await _room.localParticipant?.setMicrophoneEnabled(true);
      _listener = _room.createListener()
        ..on<DataReceivedEvent>(_onData)
        ..on<RoomDisconnectedEvent>((_) {
          if (mounted) Navigator.of(context).maybePop();
        });
      _topicController.text = credentials.topic ?? '';
      if (mounted) {
        setState(() {
          _connecting = false;
          _recording = credentials.recording;
        });
      }
    } on FunctionsFailure catch (failure) {
      if (mounted) {
        setState(() {
          _connecting = false;
          _error = failure.message;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _connecting = false;
          _error = error.toString();
        });
      }
    }
  }

  void _onData(DataReceivedEvent event) {
    final text = utf8.decode(event.data);
    if (event.topic == HuddleDataTopics.chat) {
      setState(() => _chatLines.add(text));
    } else if (event.topic == HuddleDataTopics.reaction) {
      setState(() => _floatingReactions.add(text));
      Future<void>.delayed(HuddleUiTimings.reactionVisible, () {
        if (mounted) {
          setState(() {
            if (_floatingReactions.isNotEmpty) {
              _floatingReactions.removeAt(0);
            }
          });
        }
      });
    }
  }

  Future<void> _leave() async {
    try {
      await widget.functions.leaveHuddle(
        organizationId: widget.organizationId,
        channelId: widget.channel.id,
      );
    } on FunctionsFailure {
      // Leaving LiveKit still happens so the person is not stuck in the room.
    }
    await _room.disconnect();
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _toggleMic() async {
    final next = !_micOn;
    await _room.localParticipant?.setMicrophoneEnabled(next);
    if (mounted) setState(() => _micOn = next);
  }

  Future<void> _toggleCam() async {
    final next = !_camOn;
    await _room.localParticipant?.setCameraEnabled(next);
    if (mounted) setState(() => _camOn = next);
  }

  Future<void> _toggleShare() async {
    final next = !_sharing;
    await _room.localParticipant?.setScreenShareEnabled(next);
    if (mounted) setState(() => _sharing = next);
  }

  Future<void> _saveTopic(String topic) async {
    try {
      await widget.functions.setHuddleTopic(
        organizationId: widget.organizationId,
        channelId: widget.channel.id,
        topic: topic,
      );
    } on FunctionsFailure catch (failure) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(failure.message)));
      }
    }
  }

  Future<void> _sendChat() async {
    final body = _chatController.text.trim();
    if (body.isEmpty) return;
    final name =
        widget.memberNames[widget.authority.userId] ?? widget.authority.userId;
    final line = '$name: $body';
    await _room.localParticipant?.publishData(
      utf8.encode(line),
      topic: HuddleDataTopics.chat,
    );
    _chatController.clear();
    setState(() => _chatLines.add(line));
  }

  Future<void> _react(String emoji) async {
    await _room.localParticipant?.publishData(
      utf8.encode(emoji),
      topic: HuddleDataTopics.reaction,
    );
    setState(() => _floatingReactions.add(emoji));
  }

  Future<void> _toggleRecording() async {
    try {
      if (_recording) {
        await widget.functions.stopHuddleRecording(
          organizationId: widget.organizationId,
          channelId: widget.channel.id,
        );
        if (mounted) setState(() => _recording = false);
      } else {
        await widget.functions.startHuddleRecording(
          organizationId: widget.organizationId,
          channelId: widget.channel.id,
        );
        if (mounted) setState(() => _recording = true);
      }
    } on FunctionsFailure catch (failure) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(failure.message)));
      }
    }
  }

  List<Participant> get _participants {
    final local = _room.localParticipant;
    return [
      ?local,
      ..._room.remoteParticipants.values,
    ];
  }

  List<VideoTrack> _cameraTracks() {
    final tracks = <VideoTrack>[];
    for (final participant in _participants) {
      for (final publication in participant.videoTrackPublications) {
        final track = publication.track;
        if (track is VideoTrack &&
            publication.source != TrackSource.screenShareVideo &&
            !publication.muted) {
          tracks.add(track);
        }
      }
    }
    return tracks;
  }

  List<(String, VideoTrack)> _screenTracks() {
    final tracks = <(String, VideoTrack)>[];
    for (final participant in _participants) {
      for (final publication in participant.videoTrackPublications) {
        final track = publication.track;
        if (track is VideoTrack &&
            publication.source == TrackSource.screenShareVideo &&
            !publication.muted) {
          tracks.add((participant.identity, track));
        }
      }
    }
    return tracks;
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      insetPadding: const EdgeInsets.all(AppSpacing.huge),
      backgroundColor: Colors.transparent,
      child: AnimatedBuilder(
        animation: _room,
        builder: (context, _) {
          final people = _participants;
          return ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: HuddleLayout.windowMaxWidth,
              maxHeight: HuddleLayout.windowMaxHeight,
            ),
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(HuddleLayout.radius),
                gradient: const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    Color(HuddleLayout.gradientStart),
                    Color(HuddleLayout.gradientMid),
                    Color(HuddleLayout.gradientEnd),
                  ],
                ),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(HuddleLayout.radius),
                child: _connecting
                    ? const Center(child: CircularProgressIndicator())
                    : _error != null
                    ? _ErrorPane(message: _error!, onClose: () => Navigator.pop(context))
                    : Column(
                        children: [
                          _Header(
                            topicController: _topicController,
                            peopleCount: people.length,
                            recording: _recording,
                            onTopicSubmitted: _saveTopic,
                          ),
                          Expanded(
                            child: Stack(
                              children: [
                                _ParticipantGrid(
                                  participants: people,
                                  cameraTracks: _cameraTracks(),
                                  memberNames: widget.memberNames,
                                ),
                                if (_screenTracks().isNotEmpty)
                                  Align(
                                    alignment: Alignment.bottomCenter,
                                    child: _ScreenShareRow(
                                      shares: _screenTracks(),
                                      memberNames: widget.memberNames,
                                    ),
                                  ),
                                if (_floatingReactions.isNotEmpty)
                                  Align(
                                    alignment: Alignment.center,
                                    child: Text(
                                      _floatingReactions.join('  '),
                                      style: const TextStyle(fontSize: 40),
                                    ),
                                  ),
                                if (_chatOpen)
                                  Align(
                                    alignment: Alignment.centerRight,
                                    child: _ChatPane(
                                      lines: _chatLines,
                                      controller: _chatController,
                                      onSend: _sendChat,
                                    ),
                                  ),
                                if (_settingsOpen)
                                  Align(
                                    alignment: Alignment.bottomRight,
                                    child: _SettingsPane(
                                      recording: _recording,
                                      canRecord: widget.authorization
                                          .canStartRecording(
                                            authority: widget.authority,
                                            organization: widget.organization,
                                            channel: widget.channel,
                                          )
                                          .isAllowed,
                                      onToggleRecording: _toggleRecording,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          _Controls(
                            micOn: _micOn,
                            camOn: _camOn,
                            sharing: _sharing,
                            chatOpen: _chatOpen,
                            onMic: _toggleMic,
                            onCam: _toggleCam,
                            onShare: _toggleShare,
                            onReact: () => _react(HuddleReactions.defaultEmoji),
                            onChat: () =>
                                setState(() => _chatOpen = !_chatOpen),
                            onSettings: () =>
                                setState(() => _settingsOpen = !_settingsOpen),
                            onLeave: _leave,
                          ),
                        ],
                      ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({
    required this.topicController,
    required this.peopleCount,
    required this.recording,
    required this.onTopicSubmitted,
  });

  final TextEditingController topicController;
  final int peopleCount;
  final bool recording;
  final void Function(String topic) onTopicSubmitted;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              controller: topicController,
              decoration: const InputDecoration(
                hintText: HuddleStrings.addTopic,
                border: InputBorder.none,
                isDense: true,
              ),
              onSubmitted: onTopicSubmitted,
            ),
          ),
          Text(HuddleStrings.peopleCount(peopleCount)),
          if (recording) ...[
            const SizedBox(width: 12),
            const Icon(Icons.fiber_manual_record, color: Colors.red, size: 14),
            const SizedBox(width: 4),
            const Text(HuddleStrings.recordingOn),
          ],
          const SizedBox(width: 12),
          OutlinedButton.icon(
            onPressed: () {},
            icon: const Icon(Icons.grid_view, size: 16),
            label: const Text(HuddleStrings.view),
          ),
        ],
      ),
    );
  }
}

class _ParticipantGrid extends StatelessWidget {
  const _ParticipantGrid({
    required this.participants,
    required this.cameraTracks,
    required this.memberNames,
  });

  final List<Participant> participants;
  final List<VideoTrack> cameraTracks;
  final Map<String, String> memberNames;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Wrap(
        spacing: 12,
        runSpacing: 12,
        children: [
          for (var index = 0; index < participants.length; index++)
            _PersonCard(
              name:
                  memberNames[participants[index].identity] ??
                  (participants[index].name.isNotEmpty
                      ? participants[index].name
                      : participants[index].identity),
              track: index < cameraTracks.length ? cameraTracks[index] : null,
            ),
        ],
      ),
    );
  }
}

class _PersonCard extends StatelessWidget {
  const _PersonCard({required this.name, this.track});

  final String name;
  final VideoTrack? track;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: HuddleLayout.tileWidth,
      height: HuddleLayout.tileHeight,
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(16),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (track != null)
            VideoTrackRenderer(track!)
          else
            Center(
              child: CircleAvatar(
                radius: 28,
                child: Text(name.isEmpty ? '?' : name.substring(0, 1).toUpperCase()),
              ),
            ),
          Align(
            alignment: Alignment.bottomLeft,
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: Text(
                name,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ScreenShareRow extends StatelessWidget {
  const _ScreenShareRow({required this.shares, required this.memberNames});

  final List<(String, VideoTrack)> shares;
  final Map<String, String> memberNames;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          for (final share in shares)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    width: HuddleLayout.shareWidth,
                    height: HuddleLayout.shareHeight,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: VideoTrackRenderer(share.$2),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${HuddleStrings.screenShare} · ${memberNames[share.$1] ?? share.$1}',
                    style: Theme.of(context).textTheme.labelSmall,
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _Controls extends StatelessWidget {
  const _Controls({
    required this.micOn,
    required this.camOn,
    required this.sharing,
    required this.chatOpen,
    required this.onMic,
    required this.onCam,
    required this.onShare,
    required this.onReact,
    required this.onChat,
    required this.onSettings,
    required this.onLeave,
  });

  final bool micOn;
  final bool camOn;
  final bool sharing;
  final bool chatOpen;
  final VoidCallback onMic;
  final VoidCallback onCam;
  final VoidCallback onShare;
  final VoidCallback onReact;
  final VoidCallback onChat;
  final VoidCallback onSettings;
  final VoidCallback onLeave;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          _RoundButton(
            icon: micOn ? Icons.mic : Icons.mic_off,
            tooltip: micOn ? HuddleStrings.mute : HuddleStrings.unmute,
            onPressed: onMic,
          ),
          _RoundButton(
            icon: camOn ? Icons.videocam : Icons.videocam_off,
            tooltip: camOn ? HuddleStrings.stopVideo : HuddleStrings.startVideo,
            onPressed: onCam,
          ),
          _RoundButton(
            icon: Icons.desktop_windows_outlined,
            tooltip: sharing ? HuddleStrings.stopShare : HuddleStrings.shareScreen,
            onPressed: onShare,
          ),
          _RoundButton(
            icon: Icons.emoji_emotions_outlined,
            tooltip: HuddleStrings.reaction,
            onPressed: onReact,
          ),
          _RoundButton(
            icon: Icons.chat_bubble_outline,
            tooltip: HuddleStrings.huddleChat,
            selected: chatOpen,
            onPressed: onChat,
          ),
          _RoundButton(
            icon: Icons.settings_outlined,
            tooltip: HuddleStrings.settings,
            onPressed: onSettings,
          ),
          const SizedBox(width: 8),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red.shade700),
            onPressed: onLeave,
            child: const Text(HuddleStrings.leaveHuddle),
          ),
        ],
      ),
    );
  }
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.selected = false,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Tooltip(
        message: tooltip,
        child: Material(
          color: selected
              ? Theme.of(context).colorScheme.primaryContainer
              : Colors.white.withValues(alpha: 0.7),
          borderRadius: BorderRadius.circular(12),
          child: InkWell(
            onTap: onPressed,
            borderRadius: BorderRadius.circular(12),
            child: SizedBox(
              width: HuddleLayout.controlSize,
              height: HuddleLayout.controlSize,
              child: Icon(icon, size: 22),
            ),
          ),
        ),
      ),
    );
  }
}

class _ChatPane extends StatelessWidget {
  const _ChatPane({
    required this.lines,
    required this.controller,
    required this.onSend,
  });

  final List<String> lines;
  final TextEditingController controller;
  final VoidCallback onSend;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: HuddleLayout.chatWidth,
      margin: const EdgeInsets.all(12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        children: [
          Expanded(
            child: ListView(
              children: [for (final line in lines) Text(line)],
            ),
          ),
          TextField(
            controller: controller,
            decoration: const InputDecoration(
              hintText: HuddleStrings.chatHint,
              isDense: true,
            ),
            onSubmitted: (_) => onSend(),
          ),
        ],
      ),
    );
  }
}

class _SettingsPane extends StatelessWidget {
  const _SettingsPane({
    required this.recording,
    required this.canRecord,
    required this.onToggleRecording,
  });

  final bool recording;
  final bool canRecord;
  final VoidCallback onToggleRecording;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: HuddleLayout.settingsWidth,
      margin: const EdgeInsets.all(16),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.95),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            HuddleStrings.settings,
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: 8),
          FilledButton.tonal(
            onPressed: canRecord ? onToggleRecording : null,
            child: Text(
              recording
                  ? HuddleStrings.stopRecording
                  : HuddleStrings.startRecording,
            ),
          ),
        ],
      ),
    );
  }
}

class _ErrorPane extends StatelessWidget {
  const _ErrorPane({required this.message, required this.onClose});

  final String message;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(message, textAlign: TextAlign.center),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: onClose,
            child: const Text(OrganizationStrings.closeFallback),
          ),
        ],
      ),
    );
  }
}
