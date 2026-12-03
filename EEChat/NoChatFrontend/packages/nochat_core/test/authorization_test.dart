import 'package:nochat_core/nochat_core.dart';
import 'package:test/test.dart';

final DateTime _epoch = DateTime.utc(2026, 1, 1);

Organization _org({
  bool suspended = false,
  RecordingSettings recording = const RecordingSettings(),
}) => Organization(
  id: 'org1',
  name: 'Acme',
  createdAt: _epoch,
  suspended: suspended,
  recording: recording,
);

Membership _membership(Role role, {String userId = 'u1', bool deactivated = false}) =>
    Membership(
      userId: userId,
      organizationId: 'org1',
      role: role,
      joinedAt: _epoch,
      deactivated: deactivated,
    );

Channel _channel({
  ChannelKind kind = ChannelKind.public,
  bool archived = false,
  Set<String> memberIds = const {},
}) => Channel(
  id: 'c1',
  organizationId: 'org1',
  kind: kind,
  name: 'general',
  createdAt: _epoch,
  archived: archived,
  memberIds: memberIds,
);

Message _message({String authorId = 'u1', DateTime? deletedAt}) => Message(
  id: 'm1',
  organizationId: 'org1',
  channelId: 'c1',
  authorId: authorId,
  body: 'hello',
  createdAt: _epoch,
  deletedAt: deletedAt,
);

void main() {
  const service = AuthorizationService();

  group('membership resolution', () {
    test('resolves an active membership into an authority', () {
      final authority = service.resolve(
        userId: 'u1',
        organization: _org(),
        membership: _membership(Role.admin),
      );
      expect(authority, isNotNull);
      expect(authority!.role, Role.admin);
    });

    test('refuses access when there is no membership', () {
      // The important property: absence of a membership must not fall through
      // to a default member role.
      expect(
        service.resolve(userId: 'u1', organization: _org(), membership: null),
        isNull,
      );
    });

    test('refuses a deactivated member', () {
      expect(
        service.resolve(
          userId: 'u1',
          organization: _org(),
          membership: _membership(Role.admin, deactivated: true),
        ),
        isNull,
      );
    });

    test('refuses a membership belonging to another organization', () {
      final foreign = Membership(
        userId: 'u1',
        organizationId: 'org2',
        role: Role.admin,
        joinedAt: _epoch,
      );
      expect(
        service.resolve(
          userId: 'u1',
          organization: _org(),
          membership: foreign,
        ),
        isNull,
      );
    });
  });

  group('tenant isolation', () {
    test('a member of one organization cannot act in another', () {
      final authority = _membership(Role.admin).toAuthority();
      final decision = service.canActInOrganization(authority, 'org2');
      expect(decision, isA<Denied>());
      expect((decision as Denied).reason, DenialReason.wrongOrganization);
    });

    test('a superadmin holds no organization-scoped access', () {
      // This is the whole point of separating platform staff from tenants:
      // support staff can see that a tenant exists without being able to read
      // anything inside it.
      const platform = Authority.platform(userId: 'staff1');
      expect(
        service.canActInOrganization(platform, 'org1'),
        isA<Denied>(),
      );
      expect(platform.can(Permission.readMessages), isFalse);
      expect(platform.can(Permission.postMessages), isFalse);
      expect(platform.can(Permission.viewPlatformUsage), isTrue);
    });
  });

  group('channel access', () {
    test('any member may read a public channel without a member record', () {
      final authority = _membership(Role.member).toAuthority();
      expect(service.canReadChannel(authority, _channel()).isAllowed, isTrue);
    });

    test('a private channel requires an explicit member record', () {
      final authority = _membership(Role.member).toAuthority();
      final channel = _channel(kind: ChannelKind.private, memberIds: {'u2'});
      final decision = service.canReadChannel(authority, channel);
      expect((decision as Denied).reason, DenialReason.notAChannelMember);
    });

    test('an admin is not implicitly inside every private channel', () {
      // Role does not substitute for membership. An admin who wants to read a
      // private channel has to join it, which is an auditable act.
      final authority = _membership(Role.admin).toAuthority();
      final channel = _channel(kind: ChannelKind.private, memberIds: {'u2'});
      expect(service.canReadChannel(authority, channel), isA<Denied>());
    });

    test('an archived channel is readable but not postable', () {
      final authority = _membership(Role.member).toAuthority();
      final channel = _channel(archived: true);
      expect(service.canReadChannel(authority, channel).isAllowed, isTrue);
      final decision = service.canPostToChannel(authority, channel);
      expect((decision as Denied).reason, DenialReason.channelArchived);
    });
  });

  group('suspended organization', () {
    test('freezes writes but preserves reads', () {
      final authority = _membership(
        Role.member,
      ).toAuthority(organizationSuspended: true);
      expect(service.canReadChannel(authority, _channel()).isAllowed, isTrue);
      expect(service.canPostToChannel(authority, _channel()), isA<Denied>());
    });

    test('leaves administration available so an admin can resolve it', () {
      final authority = _membership(
        Role.admin,
      ).toAuthority(organizationSuspended: true);
      expect(authority.can(Permission.manageOrganizationSettings), isTrue);
      expect(authority.can(Permission.viewAuditLog), isTrue);
    });
  });

  group('message mutation', () {
    test('an author may edit their own message', () {
      final authority = _membership(Role.member).toAuthority();
      expect(
        service.canEditMessage(authority, _channel(), _message()).isAllowed,
        isTrue,
      );
    });

    test('an admin may not edit somebody else\'s message', () {
      // Deletion is visible; silent rewriting would make the transcript
      // untrustworthy.
      final authority = _membership(Role.admin).toAuthority();
      final decision = service.canEditMessage(
        authority,
        _channel(),
        _message(authorId: 'u2'),
      );
      expect((decision as Denied).reason, DenialReason.notTheAuthor);
    });

    test('an admin may delete somebody else\'s message', () {
      final authority = _membership(Role.admin).toAuthority();
      expect(
        service
            .canDeleteMessage(authority, _channel(), _message(authorId: 'u2'))
            .isAllowed,
        isTrue,
      );
    });

    test('a member may not delete somebody else\'s message', () {
      final authority = _membership(Role.member).toAuthority();
      expect(
        service.canDeleteMessage(authority, _channel(), _message(authorId: 'u2')),
        isA<Denied>(),
      );
    });

    test('an already deleted message cannot be deleted again', () {
      final authority = _membership(Role.admin).toAuthority();
      final decision = service.canDeleteMessage(
        authority,
        _channel(),
        _message(deletedAt: _epoch),
      );
      expect((decision as Denied).reason, DenialReason.messageDeleted);
    });
  });

  group('role changes', () {
    test('an admin may promote a member', () {
      final actor = _membership(Role.admin).toAuthority();
      expect(
        service
            .canChangeRole(
              actor: actor,
              target: _membership(Role.member, userId: 'u2'),
              newRole: Role.admin,
              currentAdminCount: 1,
            )
            .isAllowed,
        isTrue,
      );
    });

    test('a member may not change roles', () {
      final actor = _membership(Role.member).toAuthority();
      expect(
        service.canChangeRole(
          actor: actor,
          target: _membership(Role.member, userId: 'u2'),
          newRole: Role.admin,
          currentAdminCount: 2,
        ),
        isA<Denied>(),
      );
    });

    test('nobody may mint platform staff from inside an organization', () {
      // Otherwise compromising any single admin account escalates to the whole
      // platform.
      final actor = _membership(Role.admin).toAuthority();
      expect(
        service.canChangeRole(
          actor: actor,
          target: _membership(Role.member, userId: 'u2'),
          newRole: Role.superadmin,
          currentAdminCount: 2,
        ),
        isA<Denied>(),
      );
    });

    test('the last admin cannot be demoted', () {
      // Otherwise the customer locks themselves out and only we can help.
      final actor = _membership(Role.admin).toAuthority();
      final decision = service.canChangeRole(
        actor: actor,
        target: _membership(Role.admin, userId: 'u1'),
        newRole: Role.member,
        currentAdminCount: 1,
      );
      expect(decision, isA<Denied>());
      expect((decision as Denied).detail, contains('at least one admin'));
    });

    test('an admin may be demoted while another admin remains', () {
      final actor = _membership(Role.admin).toAuthority();
      expect(
        service
            .canChangeRole(
              actor: actor,
              target: _membership(Role.admin, userId: 'u2'),
              newRole: Role.member,
              currentAdminCount: 2,
            )
            .isAllowed,
        isTrue,
      );
    });
  });

  group('recording', () {
    const enabled = RecordingSettings(enabled: true);

    test('is refused while the organization has it switched off', () {
      final authority = _membership(Role.admin).toAuthority();
      final decision = service.canStartRecording(
        authority: authority,
        organization: _org(),
        channel: _channel(),
      );
      expect((decision as Denied).reason, DenialReason.recordingDisabled);
    });

    test('an admin may record once enabled', () {
      final authority = _membership(Role.admin).toAuthority();
      expect(
        service
            .canStartRecording(
              authority: authority,
              organization: _org(recording: enabled),
              channel: _channel(),
            )
            .isAllowed,
        isTrue,
      );
    });

    test('an ordinary member may not record by default', () {
      final authority = _membership(Role.member).toAuthority();
      expect(
        service.canStartRecording(
          authority: authority,
          organization: _org(recording: enabled),
          channel: _channel(),
        ),
        isA<Denied>(),
      );
    });

    test('an admin may grant recording to a named member', () {
      final authority = _membership(Role.member).toAuthority();
      const granted = RecordingSettings(
        enabled: true,
        allowedRecorders: {'u1'},
      );
      expect(
        service
            .canStartRecording(
              authority: authority,
              organization: _org(recording: granted),
              channel: _channel(),
            )
            .isAllowed,
        isTrue,
      );
    });

    test('direct message huddles are not recordable by default', () {
      final authority = _membership(Role.admin).toAuthority();
      final decision = service.canStartRecording(
        authority: authority,
        organization: _org(recording: enabled),
        channel: _channel(kind: ChannelKind.direct, memberIds: {'u1', 'u2'}),
      );
      expect(
        (decision as Denied).reason,
        DenialReason.recordingNotAllowedInDirectMessages,
      );
    });

    test('the member who started a recording may always stop it', () {
      final authority = _membership(Role.member).toAuthority();
      expect(
        service
            .canStopRecording(authority: authority, startedByUserId: 'u1')
            .isAllowed,
        isTrue,
      );
    });

    test('an admin may stop a recording somebody else started', () {
      // The case that matters: somebody starts recording and walks away.
      final authority = _membership(Role.admin).toAuthority();
      expect(
        service
            .canStopRecording(authority: authority, startedByUserId: 'u2')
            .isAllowed,
        isTrue,
      );
    });

    test('a member may not stop a recording somebody else started', () {
      final authority = _membership(Role.member).toAuthority();
      expect(
        service.canStopRecording(authority: authority, startedByUserId: 'u2'),
        isA<Denied>(),
      );
    });

    test('defaults to all-party consent', () {
      // A wrong default here is a legal problem, not an inconvenience.
      expect(const RecordingSettings().consentMode, ConsentMode.allParty);
      expect(const RecordingSettings().enabled, isFalse);
    });
  });

  group('role serialisation', () {
    test('round-trips through the wire name', () {
      for (final role in Role.values) {
        expect(Role.tryParse(role.wireName), role);
      }
    });

    test('an unknown role does not silently become an admin', () {
      expect(Role.tryParse('owner'), isNull);
      expect(Role.tryParse(null), isNull);
    });

    test('an unparseable stored role falls back to member', () {
      final membership = Membership.fromJson('org1', 'u1', {
        'r': 'wizard',
        'j': 0,
      });
      expect(membership.role, Role.member);
    });
  });

  group('channel and invite', () {
    test('a member may create a channel', () {
      final authority = _membership(Role.member).toAuthority();
      expect(service.canCreateChannel(authority, 'org1').isAllowed, isTrue);
    });

    test('a member may not invite', () {
      final authority = _membership(Role.member).toAuthority();
      expect(service.canInviteMember(authority, 'org1'), isA<Denied>());
    });

    test('an admin may invite', () {
      final authority = _membership(Role.admin).toAuthority();
      expect(service.canInviteMember(authority, 'org1').isAllowed, isTrue);
      expect(service.canRunMigration(authority, 'org1').isAllowed, isTrue);
    });

    test('a member may start a huddle in a public channel', () {
      final authority = _membership(Role.member).toAuthority();
      expect(service.canStartHuddle(authority, _channel()).isAllowed, isTrue);
    });

    test('an admin may archive a channel a member may not', () {
      final channel = _channel();
      expect(
        service
            .canArchiveChannel(_membership(Role.admin).toAuthority(), channel)
            .isAllowed,
        isTrue,
      );
      expect(
        service.canArchiveChannel(
          _membership(Role.member).toAuthority(),
          channel,
        ),
        isA<Denied>(),
      );
    });
  });
}
