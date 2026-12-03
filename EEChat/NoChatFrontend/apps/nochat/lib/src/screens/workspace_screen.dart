import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:nochat_core/nochat_core.dart';
import 'package:nochat_data/nochat_data.dart';
import 'package:url_launcher/url_launcher.dart';

import '../constants/constants.dart';
import '../dialogs/accept_invite_dialog.dart';
import '../dialogs/create_channel_dialog.dart';
import '../dialogs/create_organization_dialog.dart';
import '../dialogs/edit_message_dialog.dart';
import '../dialogs/invite_member_dialog.dart';
import '../dialogs/members_dialog.dart';
import '../dialogs/search_dialog.dart';
import '../dialogs/slack_import_dialog.dart';
import '../dialogs/start_dm_dialog.dart';
import '../dialogs/thread_sheet.dart';
import '../huddle/huddle_overlay.dart';
import '../widgets/composer.dart';
import '../widgets/message_list.dart';

/// The main screen: organizations on the left, channels beside them, the selected
/// conversation filling the rest.
///
/// Authority is resolved once per organization and passed down. Every control that
/// could be refused asks the authorization service rather than checking a role, so
/// a disabled button and a server-side refusal always agree about why.
class WorkspaceScreen extends StatefulWidget {
  const WorkspaceScreen({
    required this.auth,
    required this.session,
    required this.chat,
    required this.functions,
    required this.huddles,
    required this.user,
    super.key,
  });

  final AuthRepository auth;
  final SessionRepository session;
  final ChatRepository chat;
  final FunctionsRepository functions;
  final HuddleRepository huddles;
  final NoChatUser user;

  @override
  State<WorkspaceScreen> createState() => _WorkspaceScreenState();
}

class _WorkspaceScreenState extends State<WorkspaceScreen> {
  static const AuthorizationService _authorization = AuthorizationService();

  String? _selectedOrganizationId;
  String? _selectedChannelId;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<OrganizationSession>>(
      stream: widget.session.watchOrganizations(widget.user.uid),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting &&
            !snapshot.hasData) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }

        final organizations = snapshot.data ?? const <OrganizationSession>[];
        if (organizations.isEmpty) {
          return _NoOrganizations(
            auth: widget.auth,
            functions: widget.functions,
            user: widget.user,
          );
        }

        // Falls back to the first organization when the selected one disappears,
        // which happens when an admin removes the member while they are looking at
        // it. Holding a stale id would leave the screen permanently empty.
        final selected = organizations.firstWhere(
          (session) => session.id == _selectedOrganizationId,
          orElse: () => organizations.first,
        );

        return _OrganizationView(
          key: ValueKey(selected.id),
          auth: widget.auth,
          session: widget.session,
          chat: widget.chat,
          functions: widget.functions,
          huddles: widget.huddles,
          user: widget.user,
          organizations: organizations,
          selected: selected,
          authorization: _authorization,
          selectedChannelId: _selectedChannelId,
          onSelectOrganization: (id) => setState(() {
            _selectedOrganizationId = id;
            // Cleared deliberately: a channel id belongs to one organization, and
            // carrying it across would request a channel the new tenant does not
            // have.
            _selectedChannelId = null;
          }),
          onSelectChannel: (id) => setState(() => _selectedChannelId = id),
        );
      },
    );
  }
}

class _OrganizationView extends StatelessWidget {
  const _OrganizationView({
    required this.auth,
    required this.session,
    required this.chat,
    required this.functions,
    required this.huddles,
    required this.user,
    required this.organizations,
    required this.selected,
    required this.authorization,
    required this.selectedChannelId,
    required this.onSelectOrganization,
    required this.onSelectChannel,
    super.key,
  });

  final AuthRepository auth;
  final SessionRepository session;
  final ChatRepository chat;
  final FunctionsRepository functions;
  final HuddleRepository huddles;
  final NoChatUser user;
  final List<OrganizationSession> organizations;
  final OrganizationSession selected;
  final AuthorizationService authorization;
  final String? selectedChannelId;
  final void Function(String organizationId) onSelectOrganization;
  final void Function(String channelId) onSelectChannel;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<Map<String, String>>(
      stream: session.watchMemberNames(selected.id),
      builder: (context, namesSnapshot) {
        final memberNames = {
          ...?namesSnapshot.data,
          // The signed-in user's own name comes from their account rather than
          // their member record, which only carries a name for imported
          // placeholders.
          if (user.displayName != null) user.uid: user.displayName!,
        };

        return StreamBuilder<List<Channel>>(
          stream: chat.watchChannels(selected.id),
          builder: (context, channelSnapshot) {
            final channels = channelSnapshot.data ?? const <Channel>[];
            final channelNames = {
              for (final channel in channels) channel.id: channel.name,
            };

            final activeChannel = channels.isEmpty
                ? null
                : channels.firstWhere(
                    (channel) => channel.id == selectedChannelId,
                    orElse: () => channels.first,
                  );

            return Scaffold(
              body: Row(
                children: [
                  if (organizations.length > 1)
                    _OrganizationRail(
                      organizations: organizations,
                      selectedId: selected.id,
                      onSelect: onSelectOrganization,
                    ),
                  _ChannelSidebar(
                    session: selected,
                    channels: channels,
                    activeChannelId: activeChannel?.id,
                    onSelectChannel: onSelectChannel,
                    onSignOut: auth.signOut,
                    canCreateChannel: authorization
                        .canCreateChannel(selected.authority, selected.id)
                        .isAllowed,
                    canInvite: authorization
                        .canInviteMember(selected.authority, selected.id)
                        .isAllowed,
                    canImport: authorization
                        .canRunMigration(selected.authority, selected.id)
                        .isAllowed,
                    canManageMembers: selected.authority.can(
                      Permission.changeMemberRole,
                    ) ||
                        selected.authority.can(Permission.removeMember) ||
                        selected.authority.can(
                          Permission.manageOrganizationSettings,
                        ),
                    onCreateChannel: () async {
                      final channelId = await showCreateChannelDialog(
                        context: context,
                        chat: chat,
                        organizationId: selected.id,
                        creatorId: selected.authority.userId,
                      );
                      if (channelId != null) onSelectChannel(channelId);
                    },
                    onInvite: () => showInviteMemberDialog(
                      context: context,
                      functions: functions,
                      organizationId: selected.id,
                    ),
                    onImportSlack: () => showSlackImportDialog(
                      context: context,
                      functions: functions,
                      organizationId: selected.id,
                    ),
                    onStartDm: () async {
                      final channelId = await showStartDmDialog(
                        context: context,
                        chat: chat,
                        session: session,
                        organizationId: selected.id,
                        creatorId: selected.authority.userId,
                        memberNames: memberNames,
                      );
                      if (channelId != null) onSelectChannel(channelId);
                    },
                    onManageMembers: () => showMembersDialog(
                      context: context,
                      functions: functions,
                      session: session,
                      chat: chat,
                      organization: selected,
                      memberNames: memberNames,
                    ),
                    onSearch: () => showSearchDialog(
                      context: context,
                      chat: chat,
                      functions: functions,
                      organizationId: selected.id,
                      channels: channels,
                      memberNames: memberNames,
                      onOpenChannel: onSelectChannel,
                    ),
                    loading:
                        channelSnapshot.connectionState ==
                            ConnectionState.waiting &&
                        !channelSnapshot.hasData,
                  ),
                  Expanded(
                    child: activeChannel == null
                        ? _NoChannels(
                            canCreateChannel: authorization
                                .canCreateChannel(
                                  selected.authority,
                                  selected.id,
                                )
                                .isAllowed,
                            canImport: authorization
                                .canRunMigration(
                                  selected.authority,
                                  selected.id,
                                )
                                .isAllowed,
                            onCreateChannel: () async {
                              final channelId = await showCreateChannelDialog(
                                context: context,
                                chat: chat,
                                organizationId: selected.id,
                                creatorId: selected.authority.userId,
                              );
                              if (channelId != null) {
                                onSelectChannel(channelId);
                              }
                            },
                            onImportSlack: () => showSlackImportDialog(
                              context: context,
                              functions: functions,
                              organizationId: selected.id,
                            ),
                          )
                        : _ChannelView(
                            key: ValueKey(activeChannel.id),
                            chat: chat,
                            huddles: huddles,
                            functions: functions,
                            session: selected,
                            channel: activeChannel,
                            authorization: authorization,
                            memberNames: memberNames,
                            channelNames: channelNames,
                            onSelectChannel: onSelectChannel,
                          ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}

class _OrganizationRail extends StatelessWidget {
  const _OrganizationRail({
    required this.organizations,
    required this.selectedId,
    required this.onSelect,
  });

  final List<OrganizationSession> organizations;
  final String selectedId;
  final void Function(String organizationId) onSelect;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      width: WorkspaceLayout.organizationRailWidth,
      color: theme.colorScheme.surfaceContainerHighest,
      child: SafeArea(
        child: ListView(
          padding: const EdgeInsets.symmetric(vertical: 12),
          children: [
            for (final organization in organizations)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 12),
                child: Tooltip(
                  message: organization.organization.suspended
                      ? WorkspaceStrings.organizationSuspendedTooltip(
                          organization.organization.name,
                        )
                      : organization.organization.name,
                  child: InkWell(
                    onTap: () => onSelect(organization.id),
                    borderRadius: BorderRadius.circular(10),
                    child: Container(
                      height: 40,
                      decoration: BoxDecoration(
                        color: organization.id == selectedId
                            ? theme.colorScheme.primary
                            : theme.colorScheme.surface,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        organization.organization.name
                            .substring(0, 1)
                            .toUpperCase(),
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: organization.id == selectedId
                              ? theme.colorScheme.onPrimary
                              : theme.colorScheme.onSurface,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _ChannelSidebar extends StatelessWidget {
  const _ChannelSidebar({
    required this.session,
    required this.channels,
    required this.activeChannelId,
    required this.onSelectChannel,
    required this.onSignOut,
    required this.canCreateChannel,
    required this.canInvite,
    required this.canImport,
    required this.canManageMembers,
    required this.onCreateChannel,
    required this.onInvite,
    required this.onImportSlack,
    required this.onStartDm,
    required this.onManageMembers,
    required this.onSearch,
    required this.loading,
  });

  final OrganizationSession session;
  final List<Channel> channels;
  final String? activeChannelId;
  final void Function(String channelId) onSelectChannel;
  final Future<void> Function() onSignOut;
  final bool canCreateChannel;
  final bool canInvite;
  final bool canImport;
  final bool canManageMembers;
  final Future<void> Function() onCreateChannel;
  final Future<void> Function() onInvite;
  final Future<void> Function() onImportSlack;
  final Future<void> Function() onStartDm;
  final Future<void> Function() onManageMembers;
  final Future<void> Function() onSearch;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final conversations = channels
        .where((channel) => !channel.kind.isDirect)
        .toList(growable: false);
    final directMessages = channels
        .where((channel) => channel.kind.isDirect)
        .toList(growable: false);

    return Container(
      width: WorkspaceLayout.channelSidebarWidth,
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        border: Border(
          right: BorderSide(color: theme.dividerColor.withValues(alpha: 0.5)),
        ),
      ),
      child: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          session.organization.name,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                        Text(
                          session.membership.role.wireName,
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  PopupMenuButton<_WorkspaceAction>(
                    tooltip: WorkspaceStrings.workspaceActions,
                    icon: const Icon(Icons.more_vert, size: AppIconSizes.regular),
                    onSelected: (action) {
                      switch (action) {
                        case _WorkspaceAction.createChannel:
                          onCreateChannel();
                        case _WorkspaceAction.invite:
                          onInvite();
                        case _WorkspaceAction.importSlack:
                          onImportSlack();
                        case _WorkspaceAction.startDm:
                          onStartDm();
                        case _WorkspaceAction.manageMembers:
                          onManageMembers();
                        case _WorkspaceAction.search:
                          onSearch();
                        case _WorkspaceAction.signOut:
                          onSignOut();
                      }
                    },
                    itemBuilder: (context) => [
                      if (canCreateChannel)
                        const PopupMenuItem(
                          value: _WorkspaceAction.createChannel,
                          child: Text(WorkspaceStrings.createChannel),
                        ),
                      if (canInvite)
                        const PopupMenuItem(
                          value: _WorkspaceAction.invite,
                          child: Text(WorkspaceStrings.inviteMember),
                        ),
                      if (canImport)
                        const PopupMenuItem(
                          value: _WorkspaceAction.importSlack,
                          child: Text(WorkspaceStrings.importFromSlack),
                        ),
                      const PopupMenuItem(
                        value: _WorkspaceAction.startDm,
                        child: Text(WorkspaceStrings.startDirectMessage),
                      ),
                      const PopupMenuItem(
                        value: _WorkspaceAction.search,
                        child: Text(WorkspaceStrings.searchMessages),
                      ),
                      if (canManageMembers)
                        const PopupMenuItem(
                          value: _WorkspaceAction.manageMembers,
                          child: Text(WorkspaceStrings.manageMembers),
                        ),
                      const PopupMenuItem(
                        value: _WorkspaceAction.signOut,
                        child: Text(WorkspaceStrings.signOut),
                      ),
                    ],
                  ),
                ],
              ),
            ),

            // Shown prominently rather than in a settings page: while suspended
            // every write fails, and a person seeing failures needs to know why
            // before they conclude the app is broken.
            if (session.organization.suspended)
              Container(
                width: double.infinity,
                margin: const EdgeInsets.symmetric(horizontal: 12),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: theme.colorScheme.errorContainer,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  WorkspaceStrings.suspendedBanner,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onErrorContainer,
                  ),
                ),
              ),

            if (loading) const LinearProgressIndicator(minHeight: 2),

            Expanded(
              child: ListView(
                padding: const EdgeInsets.symmetric(vertical: 8),
                children: [
                  const _SidebarSection(title: WorkspaceStrings.channelsSection),
                  for (final channel in conversations)
                    _ChannelTile(
                      channel: channel,
                      selected: channel.id == activeChannelId,
                      onTap: () => onSelectChannel(channel.id),
                    ),
                  if (directMessages.isNotEmpty) ...[
                    const _SidebarSection(
                      title: WorkspaceStrings.directMessagesSection,
                    ),
                    for (final channel in directMessages)
                      _ChannelTile(
                        channel: channel,
                        selected: channel.id == activeChannelId,
                        onTap: () => onSelectChannel(channel.id),
                      ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SidebarSection extends StatelessWidget {
  const _SidebarSection({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Text(
        title.toUpperCase(),
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
          fontWeight: FontWeight.w700,
          letterSpacing: 0.6,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

class _ChannelTile extends StatelessWidget {
  const _ChannelTile({
    required this.channel,
    required this.selected,
    required this.onTap,
  });

  final Channel channel;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final icon = switch (channel.kind) {
      ChannelKind.public => Icons.tag,
      ChannelKind.private => Icons.lock_outline,
      ChannelKind.direct => Icons.person_outline,
      ChannelKind.groupDirect => Icons.people_outline,
    };

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
      child: Material(
        color: selected
            ? theme.colorScheme.primary.withValues(alpha: 0.12)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(6),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(6),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
            child: Row(
              children: [
                Icon(icon, size: 15, color: theme.colorScheme.onSurfaceVariant),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    channel.name,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w400,
                      // Archived channels are dimmed but still listed. Migrated
                      // workspaces are full of them, and their history is often
                      // exactly what somebody is looking for.
                      color: channel.archived
                          ? theme.disabledColor
                          : theme.colorScheme.onSurface,
                    ),
                  ),
                ),
                if (channel.archived)
                  Icon(
                    Icons.archive_outlined,
                    size: 13,
                    color: theme.disabledColor,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ChannelView extends StatefulWidget {
  const _ChannelView({
    required this.chat,
    required this.huddles,
    required this.functions,
    required this.session,
    required this.channel,
    required this.authorization,
    required this.memberNames,
    required this.channelNames,
    required this.onSelectChannel,
    super.key,
  });

  final ChatRepository chat;
  final HuddleRepository huddles;
  final FunctionsRepository functions;
  final OrganizationSession session;
  final Channel channel;
  final AuthorizationService authorization;
  final Map<String, String> memberNames;
  final Map<String, String> channelNames;
  final void Function(String channelId) onSelectChannel;

  @override
  State<_ChannelView> createState() => _ChannelViewState();
}

class _ChannelViewState extends State<_ChannelView> {
  Attachment? _pendingAttachment;

  ChatRepository get chat => widget.chat;
  OrganizationSession get session => widget.session;
  Channel get channel => widget.channel;
  AuthorizationService get authorization => widget.authorization;

  Future<void> _pickAttachment() async {
    final result = await FilePicker.platform.pickFiles(withData: true);
    final file = result?.files.single;
    if (file?.bytes == null) return;
    final attachment = await chat.uploadAttachment(
      organizationId: session.id,
      channelId: channel.id,
      fileName: file!.name,
      bytes: file.bytes!,
      mimeType: file.extension == null ? null : 'application/${file.extension}',
    );
    if (mounted) setState(() => _pendingAttachment = attachment);
  }

  Future<void> _setArchived(bool archived) async {
    if (archived) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text(WorkspaceStrings.archiveConfirmTitle),
          content: const Text(WorkspaceStrings.archiveConfirmBody),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text(OrganizationStrings.cancel),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text(WorkspaceStrings.archiveAction),
            ),
          ],
        ),
      );
      if (confirmed != true) return;
    }

    try {
      await widget.functions.archiveChannel(
        organizationId: session.id,
        channelId: channel.id,
        archived: archived,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            archived
                ? WorkspaceStrings.channelArchived
                : WorkspaceStrings.channelUnarchived,
          ),
        ),
      );
    } on FunctionsFailure catch (failure) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(failure.message)),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final postDecision = authorization.canPostToChannel(
      session.authority,
      channel,
    );

    return Column(
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                color: theme.dividerColor.withValues(alpha: 0.5),
              ),
            ),
          ),
          child: Row(
            children: [
              Icon(
                channel.kind == ChannelKind.private ? Icons.lock_outline : Icons.tag,
                size: 18,
              ),
              const SizedBox(width: 8),
              Text(
                channel.name,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (channel.topic != null) ...[
                const SizedBox(width: 16),
                Expanded(
                  child: Text(
                    channel.topic!,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ] else
                const Spacer(),
              if (channel.importedFromSlackId != null)
                Tooltip(
                  message: WorkspaceStrings.migratedFromSlack,
                  child: Icon(
                    Icons.move_to_inbox_outlined,
                    size: 16,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              if (authorization.canStartHuddle(session.authority, channel).isAllowed)
                StreamBuilder<Huddle?>(
                  stream: widget.huddles.watchHuddle(session.id, channel.id),
                  builder: (context, huddleSnapshot) {
                    final huddle = huddleSnapshot.data;
                    final inHuddle = huddle != null;
                    return Padding(
                      padding: const EdgeInsets.only(left: 8),
                      child: FilledButton.tonalIcon(
                        onPressed: () => showHuddleOverlay(
                          context: context,
                          functions: widget.functions,
                          organizationId: session.id,
                          channel: channel,
                          organization: session.organization,
                          authority: session.authority,
                          authorization: authorization,
                          memberNames: widget.memberNames,
                        ),
                        icon: const Icon(Icons.headphones, size: 16),
                        label: Text(
                          inHuddle
                              ? HuddleStrings.joinHuddle
                              : HuddleStrings.startHuddle,
                        ),
                      ),
                    );
                  },
                ),
              if (authorization.canArchiveChannel(session.authority, channel).isAllowed)
                PopupMenuButton<_ChannelAction>(
                  tooltip: WorkspaceStrings.workspaceActions,
                  onSelected: (action) {
                    switch (action) {
                      case _ChannelAction.archive:
                        _setArchived(true);
                      case _ChannelAction.unarchive:
                        _setArchived(false);
                    }
                  },
                  itemBuilder: (context) => [
                    if (channel.archived)
                      const PopupMenuItem(
                        value: _ChannelAction.unarchive,
                        child: Text(WorkspaceStrings.unarchiveChannel),
                      )
                    else
                      const PopupMenuItem(
                        value: _ChannelAction.archive,
                        child: Text(WorkspaceStrings.archiveChannel),
                      ),
                  ],
                ),
            ],
          ),
        ),

        Expanded(
          child: MessageList(
            repository: chat,
            organizationId: session.id,
            channel: channel,
            authority: session.authority,
            memberNames: widget.memberNames,
            channelNames: widget.channelNames,
            onChannelTap: widget.onSelectChannel,
            onOpenThread: (message) => showThreadSheet(
              context: context,
              chat: chat,
              session: session,
              channel: channel,
              root: message,
              authorization: authorization,
              memberNames: widget.memberNames,
              channelNames: widget.channelNames,
            ),
            onEdit: (message) {
              if (!authorization
                  .canEditMessage(session.authority, channel, message)
                  .isAllowed) {
                return;
              }
              showEditMessageDialog(
                context: context,
                chat: chat,
                message: message,
              );
            },
            onDelete: (message) async {
              if (!authorization
                  .canDeleteMessage(session.authority, channel, message)
                  .isAllowed) {
                return;
              }
              final confirmed = await showDialog<bool>(
                context: context,
                builder: (context) => AlertDialog(
                  title: const Text(ChatStrings.deleteMessage),
                  content: const Text(ChatStrings.confirmDelete),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(context, false),
                      child: const Text(ChatStrings.cancelEdit),
                    ),
                    FilledButton(
                      onPressed: () => Navigator.pop(context, true),
                      child: const Text(ChatStrings.deleteMessage),
                    ),
                  ],
                ),
              );
              if (confirmed == true) {
                await chat.deleteMessage(
                  organizationId: session.id,
                  channelId: channel.id,
                  messageId: message.id,
                );
              }
            },
            onReact: (message, emoji) => chat.toggleReaction(
              organizationId: session.id,
              channelId: channel.id,
              messageId: message.id,
              emoji: emoji,
              userId: session.authority.userId,
              add: !(message.reactions[emoji]?.contains(
                    session.authority.userId,
                  ) ??
                  false),
            ),
            onOpenAttachment: (attachment) async {
              final uri = await chat.attachmentDownloadUri(
                attachment.storagePath,
              );
              await launchUrl(uri, mode: LaunchMode.externalApplication);
            },
          ),
        ),
        StreamBuilder<List<String>>(
          stream: chat.watchTyping(
            organizationId: session.id,
            channelId: channel.id,
            localUserId: session.authority.userId,
          ),
          builder: (context, snapshot) {
            final names = [
              for (final id in snapshot.data ?? const <String>[])
                widget.memberNames[id] ?? id,
            ];
            if (names.isEmpty) return const SizedBox.shrink();
            return Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  ChatStrings.typingLabel(names),
                  style: theme.textTheme.bodySmall,
                ),
              ),
            );
          },
        ),
        Composer(
          channel: channel,
          denial: postDecision is Denied ? postDecision : null,
          attachmentName: _pendingAttachment?.name,
          onTyping: () => chat.setTyping(
            organizationId: session.id,
            channelId: channel.id,
            userId: session.authority.userId,
          ),
          onAttach: _pickAttachment,
          onSend: (body) async {
            await chat.sendMessage(
              organizationId: session.id,
              channelId: channel.id,
              authorId: session.authority.userId,
              body: body,
              attachments: [
                ?_pendingAttachment,
              ],
            );
            if (mounted) setState(() => _pendingAttachment = null);
          },
        ),
      ],
    );
  }
}

class _NoChannels extends StatelessWidget {
  const _NoChannels({
    required this.canCreateChannel,
    required this.canImport,
    required this.onCreateChannel,
    required this.onImportSlack,
  });

  final bool canCreateChannel;
  final bool canImport;
  final Future<void> Function() onCreateChannel;
  final Future<void> Function() onImportSlack;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.tag, size: 48, color: Colors.grey),
            const SizedBox(height: 12),
            const Text(WorkspaceStrings.noChannelsTitle),
            const SizedBox(height: 6),
            const Text(
              WorkspaceStrings.noChannelsBody,
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.grey),
            ),
            const SizedBox(height: AppSpacing.xxxl),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: AppSpacing.lg,
              runSpacing: AppSpacing.lg,
              children: [
                if (canCreateChannel)
                  FilledButton(
                    onPressed: onCreateChannel,
                    child: const Text(WorkspaceStrings.createChannel),
                  ),
                if (canImport)
                  OutlinedButton(
                    onPressed: onImportSlack,
                    child: const Text(WorkspaceStrings.importFromSlack),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _NoOrganizations extends StatelessWidget {
  const _NoOrganizations({
    required this.auth,
    required this.functions,
    required this.user,
  });

  final AuthRepository auth;
  final FunctionsRepository functions;
  final NoChatUser user;

  @override
  Widget build(BuildContext context) {
    // A valid state, not an error: somebody has signed up but has not been invited
    // anywhere yet, or has just been removed from their only organization.
    return Scaffold(
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            maxWidth: WorkspaceLayout.emptyStateMaxWidth,
          ),
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(Icons.groups_outlined, size: 56, color: Colors.grey),
                const SizedBox(height: 16),
                Text(
                  WorkspaceStrings.noOrganizationsTitle,
                  style: Theme.of(context).textTheme.titleLarge,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 10),
                Text(
                  WorkspaceStrings.noOrganizationsBody(user.email),
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.grey),
                ),
                const SizedBox(height: 24),
                FilledButton(
                  onPressed: () => showCreateOrganizationDialog(
                    context: context,
                    functions: functions,
                  ),
                  child: const Text(WorkspaceStrings.createOrganization),
                ),
                const SizedBox(height: AppSpacing.lg),
                OutlinedButton(
                  onPressed: () => showAcceptInviteDialog(
                    context: context,
                    functions: functions,
                  ),
                  child: const Text(WorkspaceStrings.acceptInvitation),
                ),
                const SizedBox(height: AppSpacing.lg),
                TextButton(
                  onPressed: auth.signOut,
                  child: const Text(WorkspaceStrings.signOut),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

enum _WorkspaceAction {
  createChannel,
  invite,
  importSlack,
  startDm,
  search,
  manageMembers,
  signOut,
}

enum _ChannelAction {
  archive,
  unarchive,
}
