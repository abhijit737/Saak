/// Every sentence the Flutter shell shows a person.
///
/// Widgets never invent a string inline. Putting copy here keeps wording
/// consistent, makes a later localisation pass one file, and stops a typo in one
/// screen from surviving because the same sentence is written correctly elsewhere.
library;

import 'package:nochat_core/nochat_core.dart';

/// Brand and chrome.
abstract final class BrandStrings {
  static const String tagline =
      'Team messaging that keeps working when the internet does not.';
}

/// Sign-in and registration.
abstract final class SignInStrings {
  static const String nameLabel = 'Your name';
  static const String nameRequired = 'Enter your name';
  static const String emailLabel = 'Work email';
  static const String emailRequired = 'Enter your email address';
  static const String emailInvalid = 'That does not look like an email address';
  static const String passwordLabel = 'Password';
  static const String passwordRequired = 'Enter your password';
  static const String passwordTooShort = 'Use at least 12 characters';
  static const String passwordHelper =
      'At least 12 characters. A passphrase of a few words works well.';
  static const String showPassword = 'Show password';
  static const String hidePassword = 'Hide password';
  static const String forgotPassword = 'Forgot password?';
  static const String signIn = 'Sign in';
  static const String createAccount = 'Create account';
  static const String switchToSignIn = 'Already have an account? Sign in';
  static const String switchToRegister = 'New here? Create an account';
  static const String orDivider = 'or';
  static const String continueWithGoogle = 'Continue with Google';
  static const String continueWithMicrosoft = 'Continue with Microsoft';
  static const String resetNeedsEmail = 'Enter your email address first.';
  static const String resetSent =
      'If that address has an account, a reset link is on its way.';
  static const String totpTitle = 'Two-step verification';
  static const String totpPrompt =
      'Enter the current code from your authenticator app.';
  static const String totpCodeLabel = '6-digit code';
  static const String totpCancel = 'Cancel';
  static const String totpVerify = 'Verify';
}

/// Workspace chrome: rails, sidebars, empty states.
abstract final class WorkspaceStrings {
  static const String signOut = 'Sign out';
  static const String channelsSection = 'Channels';
  static const String directMessagesSection = 'Direct messages';
  static const String suspendedBanner =
      'This organization is suspended. You can still read everything, but sending is paused.';
  static const String noChannelsTitle = 'No channels here yet';
  static const String noChannelsBody =
      'Create one, or run a Slack import to bring your history across.';
  static const String noOrganizationsTitle = 'You are not in an organization yet';
  static const String migratedFromSlack = 'Migrated from Slack';
  static const String importedBadge = 'imported';

  /// Tooltip suffix when the organization is frozen.
  static const String suspendedSuffix = ' (suspended)';

  /// Fallback when the signed-in account has no email on it.
  static const String yourAddress = 'your address';

  static const String createOrganization = 'Create organization';
  static const String acceptInvitation = 'Accept invitation';
  static const String createChannel = 'Create channel';
  static const String inviteMember = 'Invite member';
  static const String importFromSlack = 'Import from Slack';
  static const String workspaceActions = 'Workspace actions';
  static const String startDirectMessage = 'Start a direct message';
  static const String manageMembers = 'Manage members';
  static const String searchMessages = 'Search messages';
  static const String recordingPolicy = 'Recording policy';
  static const String archiveChannel = 'Archive channel';
  static const String unarchiveChannel = 'Unarchive channel';
  static const String archiveConfirmTitle = 'Archive this channel?';
  static const String archiveConfirmBody =
      'Nobody can post here until it is unarchived.';
  static const String archiveAction = 'Archive';
  static const String unarchiveAction = 'Unarchive';
  static const String channelArchived = 'Channel archived.';
  static const String channelUnarchived = 'Channel unarchived.';

  static String noOrganizationsBody(String? email) =>
      'Ask an admin to invite ${email ?? yourAddress}, or create an organization of your own.';

  static String organizationSuspendedTooltip(String name) =>
      '$name$suspendedSuffix';
}

/// Organization, invitation and Slack-import forms.
abstract final class OrganizationStrings {
  static const String createTitle = 'Create an organization';
  static const String createBody =
      'You will be its first admin. A #general channel is created with it.';
  static const String nameLabel = 'Organization name';
  static const String nameRequired = 'Enter an organization name';
  static const String nameTooShort = 'Use at least 2 characters';
  static const String createAction = 'Create';
  static const String cancel = 'Cancel';

  static const String acceptTitle = 'Accept an invitation';
  static const String acceptBody =
      'Use the organization id, invite id and token from the invitation you were sent. '
      'The address on this account must match the invited address, and it must be verified.';
  static const String organizationIdLabel = 'Organization id';
  static const String inviteIdLabel = 'Invite id';
  static const String tokenLabel = 'Invitation token';
  static const String fieldRequired = 'This is required';
  static const String acceptAction = 'Join';

  static const String inviteTitle = 'Invite a member';
  static const String inviteEmailLabel = 'Work email';
  static const String inviteEmailRequired = 'Enter an email address';
  static const String inviteEmailInvalid = 'That does not look like an email address';
  static const String inviteRoleLabel = 'Role';
  static const String inviteRoleMember = 'Member';
  static const String inviteRoleAdmin = 'Admin';
  static const String inviteAction = 'Create invitation';
  static const String inviteCreatedTitle = 'Invitation created';
  static const String inviteCreatedBody =
      'Send these values once. The token is not stored, and it will not be shown again.';
  static const String inviteEmailedBody =
      'An email was sent to that address. The token is still shown once so you can copy it if the mail does not arrive.';
  static const String copyInvite = 'Copy invitation';
  static const String done = 'Done';
  static const String copied = 'Copied';

  static const String channelTitle = 'Create a channel';
  static const String channelNameLabel = 'Channel name';
  static const String channelNameRequired = 'Enter a channel name';
  static const String channelTopicLabel = 'Topic (optional)';
  static const String channelPrivate = 'Private channel';
  static const String channelPrivateHelp =
      'Only invited members can see a private channel.';
  static const String channelCreateAction = 'Create';

  static const String slackTitle = 'Import from Slack';
  static const String slackBody =
      'Upload an unpacked Slack export (the folder that contains users.json and '
      'channels.json) to Cloud Storage at the path below, then preview. Previous '
      'chats appear in the channel list after the import finishes.';
  static const String slackPrefixLabel = 'Archive path in Cloud Storage';
  static const String slackPrefixRequired = 'Enter the storage path of the export';
  static const String slackPreview = 'Preview';
  static const String slackStart = 'Start import';
  static const String slackContinue = 'Continue import';
  static const String slackClose = 'Close';
  static const String closeFallback = 'Close';
  static const String slackNeedMfa =
      'This import needs a recent authenticator-app confirmation. Sign out, '
      'sign in with your second factor, then try again.';

  static String slackScope(String scope) => switch (scope) {
    'everything_including_dms' => 'Public channels, private channels and direct messages',
    'public_and_private_channels' => 'Public and private channels',
    _ => 'Public channels only',
  };

  static String slackCounts({
    required int channels,
    required int directMessages,
    required int matched,
    required int unmatched,
  }) =>
      '$channels channels, $directMessages direct messages. '
      '$matched people matched by email'
      '${unmatched == 0 ? '.' : '; $unmatched will be imported as placeholders.'}';

  static String slackProgress({
    required int channelsDone,
    required int channelsTotal,
    required int messagesImported,
  }) =>
      '$channelsDone of $channelsTotal channels, $messagesImported messages imported.';

  static String inviteShareText({
    required String organizationId,
    required String inviteId,
    required String token,
  }) =>
      'Join this nochat organization.\n'
      'Organization id: $organizationId\n'
      'Invite id: $inviteId\n'
      'Token: $token';
}

/// Conversation list and composer.
abstract final class ChatStrings {
  static const String loadEarlier = 'Load earlier messages';
  static const String beginningOfChannel = 'This is the beginning of the channel.';
  static const String messageDeleted = 'This message was deleted.';
  static const String editedMarker = '(edited)';
  static const String emptyChannelHint = 'Say something to get started.';
  static const String loadFailedTitle = 'These messages could not be loaded';
  static const String loadFailedBody =
      'You may no longer have access to this channel, or the connection dropped. Try reopening it.';
  static const String composerHint = 'Message';
  static const String sendTooltip = 'Send';

  /// Shown when the composer rejects a body that exceeds [MessageLimits.maxBodyLength].
  static String messageTooLong(int maxLength) =>
      'A message can be at most $maxLength characters.';
  static const String today = 'Today';
  static const String yesterday = 'Yesterday';
  static const String unknownAuthor = '?';
  static const String genericSystemEvent = 'Channel event';
  static const String replySingular = 'reply';
  static const String replyPlural = 'replies';

  static String emptyChannelTitle(String channelName) =>
      'No messages in #$channelName yet';

  static String importedTooltip(String source) =>
      'Migrated from ${source == ImportSourceValues.slack ? 'Slack' : source}';

  static String replyCount(int count) =>
      '$count ${count == 1 ? replySingular : replyPlural}';

  /// Composer placeholder that names the destination.
  static String composerHintFor(String channelName) => 'Message #$channelName';
  static const String editMessage = 'Edit message';
  static const String deleteMessage = 'Delete message';
  static const String replyInThread = 'Reply in thread';
  static const String addReaction = 'Add reaction';
  static const String saveEdit = 'Save';
  static const String cancelEdit = 'Cancel';
  static const String confirmDelete = 'Delete this message?';
  static const String attachFile = 'Attach a file';
  static const String threadTitle = 'Thread';
  static const String searchHint = 'Search this workspace';
  static const String searchEmpty = 'No messages matched.';
  static const String searchAction = 'Search';
  static const String startDmTitle = 'New direct message';
  static const String startDmHelp = 'Pick one person for a DM, or more for a group.';
  static const String startDmAction = 'Open';
  static const String membersTitle = 'Members';
  static const String makeAdmin = 'Make admin';
  static const String makeMember = 'Make member';
  static const String removeMember = 'Remove';
  static const String grantRecording = 'Allow recording';
  static const String revokeRecording = 'Remove recording';
  static const String recordingEnabled = 'Allow huddle recording';
  static const String recordingAllowDms = 'Allow recording in DMs';
  static const String typingSomeone = 'is typing…';
  static const String typingSeveral = 'are typing…';
  static const String online = 'Online';
  static const String away = 'Away';
  static const String doNotDisturb = 'Do not disturb';
  static const String offline = 'Offline';
  static const String connectJira = 'Connect Jira';
  static const String disconnectJira = 'Disconnect Jira';
  static const String jiraConnected = 'Jira connected';

  static String typingLabel(List<String> names) {
    if (names.isEmpty) return '';
    if (names.length == 1) return '${names.first} $typingSomeone';
    return '${names.join(', ')} $typingSeveral';
  }
}

/// Why the composer is disabled, keyed by [DenialReason].
///
/// The authorization service returns a reason, not a boolean. Mapping it here
/// means a disabled composer always explains itself instead of looking broken.
abstract final class DenialStrings {
  static const String notAuthenticated = 'Sign in to send a message.';
  static const String notAMember = 'You are not a member of this organization.';
  static const String wrongOrganization = 'This channel belongs to another organization.';
  static const String organizationSuspended =
      'This organization is suspended. Sending is paused.';
  static const String missingPermission = 'You do not have permission to post here.';
  static const String channelArchived = 'This channel is archived.';
  static const String notAChannelMember = 'You are not a member of this channel.';
  static const String messageDeleted = 'That message has been deleted.';
  static const String notTheAuthor = 'Only the author can change this message.';
  static const String recordingDisabled = 'Recording is switched off for this organization.';
  static const String recordingNotAllowedInDirectMessages =
      'Direct message huddles cannot be recorded.';

  static String forReason(DenialReason reason) => switch (reason) {
    DenialReason.notAuthenticated => notAuthenticated,
    DenialReason.notAMember => notAMember,
    DenialReason.wrongOrganization => wrongOrganization,
    DenialReason.organizationSuspended => organizationSuspended,
    DenialReason.missingPermission => missingPermission,
    DenialReason.channelArchived => channelArchived,
    DenialReason.notAChannelMember => notAChannelMember,
    DenialReason.messageDeleted => messageDeleted,
    DenialReason.notTheAuthor => notTheAuthor,
    DenialReason.recordingDisabled => recordingDisabled,
    DenialReason.recordingNotAllowedInDirectMessages =>
      recordingNotAllowedInDirectMessages,
  };
}

/// Generated Slack events, rendered small so they do not compete with conversation.
abstract final class SystemEventStrings {
  static String label(String? event, String authorName, String fallbackBody) {
    return switch (event) {
      SlackSystemSubtypes.channelJoin ||
      SlackSystemSubtypes.groupJoin => '$authorName joined the channel',
      SlackSystemSubtypes.channelLeave ||
      SlackSystemSubtypes.groupLeave => '$authorName left the channel',
      SlackSystemSubtypes.channelTopic ||
      SlackSystemSubtypes.groupTopic => '$authorName set the topic',
      SlackSystemSubtypes.channelPurpose ||
      SlackSystemSubtypes.groupPurpose => '$authorName set the purpose',
      SlackSystemSubtypes.channelName ||
      SlackSystemSubtypes.groupName => '$authorName renamed the channel',
      SlackSystemSubtypes.channelArchive ||
      SlackSystemSubtypes.groupArchive => '$authorName archived the channel',
      SlackSystemSubtypes.channelUnarchive ||
      SlackSystemSubtypes.groupUnarchive => '$authorName reopened the channel',
      SlackSystemSubtypes.pinnedItem => '$authorName pinned a message',
      SlackSystemSubtypes.unpinnedItem => '$authorName unpinned a message',
      _ => fallbackBody.isEmpty ? ChatStrings.genericSystemEvent : fallbackBody,
    };
  }
}

/// Date labels used as separators in the message list.
/// Local outbox and huddle chrome.
abstract final class OfflineStrings {
  static const String waitingToSend = 'Waiting for a connection…';
  static const String sendFailed = 'Could not send. Will stay on this device.';
  static const String sentNearby =
      'On nearby devices. Will sync when the internet returns.';
}

abstract final class HuddleStrings {
  static const String startHuddle = 'Start huddle';
  static const String joinHuddle = 'Join huddle';
  static const String leaveHuddle = 'Leave';
  static const String addTopic = 'Add a topic';
  static const String peopleInHuddle = 'people in the huddle';
  static const String personInHuddle = 'person in the huddle';
  static const String screenShare = 'Screen share';
  static const String mute = 'Mute';
  static const String unmute = 'Unmute';
  static const String startVideo = 'Start video';
  static const String stopVideo = 'Stop video';
  static const String shareScreen = 'Share screen';
  static const String stopShare = 'Stop sharing';
  static const String reaction = 'React';
  static const String huddleChat = 'Huddle chat';
  static const String settings = 'Settings';
  static const String startRecording = 'Start recording';
  static const String stopRecording = 'Stop recording';
  static const String recordingOn = 'Recording';
  static const String view = 'View';
  static const String chatHint = 'Message the huddle';
  static const String liveKitMissing =
      'Huddles need LiveKit credentials on the server '
      '(NOCHAT_LIVEKIT_URL, NOCHAT_LIVEKIT_API_KEY, NOCHAT_LIVEKIT_API_SECRET).';

  static String peopleCount(int count) =>
      '$count ${count == 1 ? personInHuddle : peopleInHuddle}';
}

abstract final class DateLabelStrings {
  /// How many days back still use a relative word instead of a calendar date.
  static const int yesterdayOffset = 1;

  /// Beyond this many days, the year is included because migrated history spans years.
  static const int includeYearAfterDays = 365;
}
