import 'package:nochat_core/nochat_core.dart';
import 'package:test/test.dart';

void main() {
  final message = Message(
    id: '01H00000000000000000000001',
    organizationId: '01H0000000000000000000000A',
    channelId: '01H0000000000000000000000B',
    authorId: 'author_1',
    body: 'nearby',
    createdAt: DateTime.utc(2026, 8, 23),
  );

  MeshIntake decide({
    int hops = 0,
    String localUserId = 'me',
    Set<String> organizationIds = const {'01H0000000000000000000000A'},
    Set<String> seenIds = const {},
  }) {
    return MeshPolicy.decide(
      envelope: MeshEnvelope(message: message, hops: hops),
      localUserId: localUserId,
      organizationIds: organizationIds,
      seenIds: seenIds,
    );
  }

  test('keeps and forwards a first sighting from a shared organization', () {
    expect(decide(), MeshIntake.keepAndForward);
  });

  test('refuses an organization this device does not belong to', () {
    expect(decide(organizationIds: const {}), MeshIntake.drop);
  });

  test('remembers an echo of a message this user authored', () {
    expect(decide(localUserId: 'author_1'), MeshIntake.remember);
  });

  test('drops a message id that has already been handled', () {
    expect(decide(seenIds: {message.id}), MeshIntake.drop);
  });

  test('keeps the last hop without forwarding', () {
    expect(decide(hops: MeshLimits.maxHops), MeshIntake.keep);
  });

  test('A to F through B, C, D, E still reaches F', () {
    // A sends hop 0. Each relay increments once. F is the fifth receiver.
    const relays = ['b', 'c', 'd', 'e', 'f'];
    var hops = 0;
    final seenByNode = <String, MeshIntake>{};

    for (final node in relays) {
      seenByNode[node] = MeshPolicy.decide(
        envelope: MeshEnvelope(message: message, hops: hops),
        localUserId: node,
        organizationIds: const {'01H0000000000000000000000A'},
        seenIds: const {},
      );
      hops += 1;
    }

    expect(seenByNode['b'], MeshIntake.keepAndForward);
    expect(seenByNode['c'], MeshIntake.keepAndForward);
    expect(seenByNode['d'], MeshIntake.keepAndForward);
    expect(seenByNode['e'], MeshIntake.keepAndForward);
    expect(seenByNode['f'], MeshIntake.keep);
  });
}
