import 'package:nochat_core/nochat_core.dart';
import 'package:test/test.dart';

void main() {
  final message = Message(
    id: '01H00000000000000000000001',
    organizationId: '01H0000000000000000000000A',
    channelId: '01H0000000000000000000000B',
    authorId: 'u1',
    body: 'hello nearby',
    createdAt: DateTime.utc(2026, 8, 23),
  );

  test('round-trips a valid envelope', () {
    final parsed = MeshEnvelope.tryParse(
      MeshEnvelope(message: message, hops: 0).toJson(),
    );
    expect(parsed, isNotNull);
    expect(parsed!.message.body, 'hello nearby');
    expect(parsed.message.id, message.id);
    expect(parsed.hops, 0);
  });

  test('refuses a hop count past the flood ceiling', () {
    final json = MeshEnvelope(message: message, hops: 0).toJson();
    json[MeshEnvelopeFields.hops] = MeshLimits.maxHops + 1;
    expect(MeshEnvelope.tryParse(json), isNull);
  });

  test('refuses a body that is not a nochat id shape for the channel', () {
    final json = MeshEnvelope(message: message, hops: 0).toJson();
    final inner = json[MeshEnvelopeFields.message]! as Map<String, Object?>;
    inner[MeshEnvelopeFields.channelId] = '../other';
    expect(MeshEnvelope.tryParse(json), isNull);
  });

  test('canForward is false on the last hop', () {
    expect(MeshEnvelope(message: message, hops: MeshLimits.maxHops).canForward, isFalse);
    expect(MeshEnvelope(message: message, hops: 0).canForward, isTrue);
  });
}
