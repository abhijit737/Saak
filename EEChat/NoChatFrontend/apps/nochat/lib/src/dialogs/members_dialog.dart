import 'package:flutter/material.dart';
import 'package:nochat_core/nochat_core.dart';
import 'package:nochat_data/nochat_data.dart';
import 'package:url_launcher/url_launcher.dart';

import '../constants/constants.dart';
import '../widgets/presence_dot.dart';

Future<void> showMembersDialog({
  required BuildContext context,
  required FunctionsRepository functions,
  required SessionRepository session,
  required ChatRepository chat,
  required OrganizationSession organization,
  required Map<String, String> memberNames,
}) {
  return showDialog<void>(
    context: context,
    builder: (context) => _MembersDialog(
      functions: functions,
      session: session,
      chat: chat,
      organization: organization,
      memberNames: memberNames,
    ),
  );
}

class _MembersDialog extends StatelessWidget {
  const _MembersDialog({
    required this.functions,
    required this.session,
    required this.chat,
    required this.organization,
    required this.memberNames,
  });

  final FunctionsRepository functions;
  final SessionRepository session;
  final ChatRepository chat;
  final OrganizationSession organization;
  final Map<String, String> memberNames;

  @override
  Widget build(BuildContext context) {
    final canManage = organization.authority.can(Permission.changeMemberRole);
    final canRemove = organization.authority.can(Permission.removeMember);
    final canSettings = organization.authority.can(
      Permission.manageOrganizationSettings,
    );
    final canInstall = organization.authority.can(Permission.installApp);

    return AlertDialog(
      title: const Text(ChatStrings.membersTitle),
      content: SizedBox(
        width: WorkspaceLayout.formMaxWidth,
        height: 460,
        child: Column(
          children: [
            if (canSettings)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text(ChatStrings.recordingEnabled),
                value: organization.organization.recording.enabled,
                onChanged: (value) => functions.setRecordingPolicy(
                  organizationId: organization.id,
                  enabled: value,
                ),
              ),
            if (canSettings)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text(ChatStrings.recordingAllowDms),
                value: organization.organization.recording.allowDirectMessageHuddles,
                onChanged: (value) => functions.setRecordingPolicy(
                  organizationId: organization.id,
                  allowDirectMessageHuddles: value,
                ),
              ),
            if (canInstall)
              _JiraConnectTile(
                functions: functions,
                organizationId: organization.id,
              ),
            Expanded(
              child: StreamBuilder<Map<String, String>>(
                stream: chat.watchPresence(organization.id),
                builder: (context, presenceSnapshot) {
                  final presence = presenceSnapshot.data ?? const <String, String>{};
                  return StreamBuilder<List<Membership>>(
                stream: session.watchMembers(organization.id),
                builder: (context, snapshot) {
                  final members = snapshot.data ?? const <Membership>[];
                  return ListView(
                    children: [
                      for (final member in members)
                        ListTile(
                          leading: PresenceDot(state: presence[member.userId]),
                          title: Text(
                            memberNames[member.userId] ??
                                member.displayName ??
                                member.userId,
                          ),
                          subtitle: Text(
                            member.deactivated
                                ? '${member.role.wireName} · removed'
                                : member.role.wireName,
                          ),
                          trailing: member.deactivated ||
                                  member.userId == organization.authority.userId
                              ? null
                              : PopupMenuButton<String>(
                                  onSelected: (action) async {
                                    try {
                                      switch (action) {
                                        case 'admin':
                                          await functions.setMemberRole(
                                            organizationId: organization.id,
                                            userId: member.userId,
                                            role: RoleValues.admin,
                                          );
                                        case 'member':
                                          await functions.setMemberRole(
                                            organizationId: organization.id,
                                            userId: member.userId,
                                            role: RoleValues.member,
                                          );
                                        case 'record':
                                          await functions.setMemberPermission(
                                            organizationId: organization.id,
                                            userId: member.userId,
                                            permission:
                                                Permission.startRecording.name,
                                            granted: true,
                                          );
                                        case 'unrecord':
                                          await functions.setMemberPermission(
                                            organizationId: organization.id,
                                            userId: member.userId,
                                            permission:
                                                Permission.startRecording.name,
                                            granted: false,
                                          );
                                        case 'remove':
                                          await functions.removeMember(
                                            organizationId: organization.id,
                                            userId: member.userId,
                                          );
                                      }
                                    } on FunctionsFailure catch (error) {
                                      if (context.mounted) {
                                        ScaffoldMessenger.of(context)
                                            .showSnackBar(
                                          SnackBar(content: Text(error.message)),
                                        );
                                      }
                                    }
                                  },
                                  itemBuilder: (context) => [
                                    if (canManage && member.role != Role.admin)
                                      const PopupMenuItem(
                                        value: 'admin',
                                        child: Text(ChatStrings.makeAdmin),
                                      ),
                                    if (canManage && member.role == Role.admin)
                                      const PopupMenuItem(
                                        value: 'member',
                                        child: Text(ChatStrings.makeMember),
                                      ),
                                    if (canManage)
                                      const PopupMenuItem(
                                        value: 'record',
                                        child: Text(ChatStrings.grantRecording),
                                      ),
                                    if (canManage)
                                      const PopupMenuItem(
                                        value: 'unrecord',
                                        child: Text(ChatStrings.revokeRecording),
                                      ),
                                    if (canRemove)
                                      const PopupMenuItem(
                                        value: 'remove',
                                        child: Text(ChatStrings.removeMember),
                                      ),
                                  ],
                                ),
                        ),
                    ],
                  );
                },
                  );
                },
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text(OrganizationStrings.cancel),
        ),
      ],
    );
  }
}

class _JiraConnectTile extends StatefulWidget {
  const _JiraConnectTile({
    required this.functions,
    required this.organizationId,
  });

  final FunctionsRepository functions;
  final String organizationId;

  @override
  State<_JiraConnectTile> createState() => _JiraConnectTileState();
}

class _JiraConnectTileState extends State<_JiraConnectTile> {
  JiraStatus? _status;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    try {
      final status = await widget.functions.getJiraStatus(
        organizationId: widget.organizationId,
      );
      if (mounted) setState(() => _status = status);
    } on FunctionsFailure {
      if (mounted) setState(() => _status = const JiraStatus(connected: false));
    }
  }

  Future<void> _connect() async {
    setState(() => _busy = true);
    try {
      final start = await widget.functions.startJiraOAuth(
        organizationId: widget.organizationId,
      );
      await launchUrl(Uri.parse(start.url), mode: LaunchMode.externalApplication);
    } on FunctionsFailure catch (failure) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(failure.message)),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _disconnect() async {
    setState(() => _busy = true);
    try {
      await widget.functions.disconnectJira(
        organizationId: widget.organizationId,
      );
      await _refresh();
    } on FunctionsFailure catch (failure) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(failure.message)),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final connected = _status?.connected == true;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(
        connected
            ? (_status?.siteUrl ?? ChatStrings.jiraConnected)
            : ChatStrings.connectJira,
      ),
      trailing: TextButton(
        onPressed: _busy ? null : (connected ? _disconnect : _connect),
        child: Text(
          connected ? ChatStrings.disconnectJira : ChatStrings.connectJira,
        ),
      ),
    );
  }
}
