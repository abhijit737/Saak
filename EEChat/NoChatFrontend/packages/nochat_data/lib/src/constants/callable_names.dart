/// HTTPS callable names exported by the Cloud Functions entry point.
///
/// Keep identical to `functions/src/constants/callable-names.ts`. A mismatch
/// presents as a not-found error rather than as anything that mentions names.
library;

/// Callable names the client invokes. Values are the exported Function ids.
abstract final class CallableNames {
  static const String createOrganization = 'createOrganization';
  static const String inviteMember = 'inviteMember';
  static const String acceptInvite = 'acceptInvite';
  static const String setRecordingPolicy = 'setRecordingPolicy';
  static const String setOrganizationSuspended = 'setOrganizationSuspended';
  static const String setMemberRole = 'setMemberRole';
  static const String setMemberPermission = 'setMemberPermission';
  static const String removeMember = 'removeMember';
  static const String startSlackImport = 'startSlackImport';
  static const String getSlackImportStatus = 'getSlackImportStatus';
  static const String executeSlackImport = 'executeSlackImport';
  static const String joinHuddle = 'joinHuddle';
  static const String leaveHuddle = 'leaveHuddle';
  static const String setHuddleTopic = 'setHuddleTopic';
  static const String startHuddleRecording = 'startHuddleRecording';
  static const String stopHuddleRecording = 'stopHuddleRecording';
  static const String archiveChannel = 'archiveChannel';
  static const String searchMessages = 'searchMessages';
  static const String startJiraOAuth = 'startJiraOAuth';
  static const String getJiraStatus = 'getJiraStatus';
  static const String disconnectJira = 'disconnectJira';
}

/// Payload and response field names shared with the callables.
///
/// Keep identical to `functions/src/constants/callable-names.ts` `CALLABLE_FIELDS`
/// and to the response keys each handler returns.
abstract final class CallableFields {
  static const String organizationId = 'organizationId';
  static const String userId = 'userId';
  static const String name = 'name';
  static const String email = 'email';
  static const String role = 'role';
  static const String inviteId = 'inviteId';
  static const String token = 'token';
  static const String archivePrefix = 'archivePrefix';
  static const String previewOnly = 'previewOnly';
  static const String importId = 'importId';
  static const String expiresAt = 'expiresAt';
  static const String generalChannelId = 'generalChannelId';
  static const String preflight = 'preflight';
  static const String completed = 'completed';
  static const String status = 'status';
  static const String channelsDone = 'channelsDone';
  static const String channelsTotal = 'channelsTotal';
  static const String messagesImported = 'messagesImported';
  static const String filesCopied = 'filesCopied';
  static const String filesSkipped = 'filesSkipped';
  static const String startedAt = 'startedAt';
  static const String finishedAt = 'finishedAt';
  static const String error = 'error';
  static const String scope = 'scope';
  static const String userCount = 'userCount';
  static const String channelCount = 'channelCount';
  static const String directMessageCount = 'directMessageCount';
  static const String matchedUserCount = 'matchedUserCount';
  static const String unmatchedUserCount = 'unmatchedUserCount';
  static const String warnings = 'warnings';
  static const String channelId = 'channelId';
  static const String topic = 'topic';
  static const String url = 'url';
  static const String roomName = 'roomName';
  static const String recording = 'recording';
  static const String recordingId = 'recordingId';
  static const String permission = 'permission';
  static const String granted = 'granted';
  static const String enabled = 'enabled';
  static const String consentMode = 'consentMode';
  static const String allowDirectMessageHuddles = 'allowDirectMessageHuddles';
  static const String archived = 'archived';
  static const String query = 'query';
  static const String limit = 'limit';
  static const String hits = 'hits';
  static const String messageId = 'messageId';
  static const String authorId = 'authorId';
  static const String body = 'body';
  static const String createdAt = 'createdAt';
  static const String connected = 'connected';
  static const String siteUrl = 'siteUrl';
  static const String redirectUri = 'redirectUri';
  static const String emailed = 'emailed';
}

/// Sentences thrown as [FunctionsFailure.message].
///
/// The repository maps Firebase Functions codes onto these so a widget never
/// shows a raw `unauthenticated` or an internal stack fragment.
abstract final class FunctionsFailureMessages {
  static const String unknown =
      'That request could not be completed. Please try again.';
  static const String unauthenticated = 'Sign in again to continue.';
  static const String permissionDenied =
      'You do not have permission to do that.';
  static const String notFound = 'That record could not be found.';
  static const String unavailable =
      'The service is temporarily unavailable. Try again in a moment.';
  static const String deadlineExceeded =
      'That is taking longer than expected. The work may still be running — '
      'check progress before starting again.';
  static const String failedPrecondition =
      'That cannot be done in the current state. Check the details and try again.';
  static const String resourceExhausted =
      'A limit was reached. Wait a moment or contact an admin.';
  static const String invalidArgument =
      'One of the values sent was not accepted. Check the form and try again.';
  static const String secondFactorRequired =
      'Confirm this with the code from your authenticator app, then try again.';
}
