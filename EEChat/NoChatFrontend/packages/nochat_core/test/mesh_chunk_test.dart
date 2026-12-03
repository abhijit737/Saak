import 'dart:typed_data';

import 'package:nochat_core/nochat_core.dart';
import 'package:test/test.dart';

void main() {
  test('round-trips a payload that spans several frames', () {
    final payload = Uint8List.fromList(
      List<int>.generate(400, (index) => index % 256),
    );
    final frames = splitMeshPayload(payload, maxFrameBytes: 80);
    expect(frames.length, greaterThan(1));

    final assembler = MeshChunkAssembler();
    Uint8List? complete;
    for (final frame in frames) {
      complete = assembler.add(frame);
    }
    expect(complete, payload);
  });

  test('ignores a frame that is not ours', () {
    final assembler = MeshChunkAssembler();
    expect(assembler.add(Uint8List.fromList([1, 2, 3, 4])), isNull);
  });

  test('reassembles frames that arrive out of order', () {
    final payload = Uint8List.fromList(
      List<int>.generate(120, (index) => index),
    );
    final frames = splitMeshPayload(payload, maxFrameBytes: 50);
    final assembler = MeshChunkAssembler();
    Uint8List? complete;
    for (final frame in frames.reversed) {
      complete = assembler.add(frame);
    }
    expect(complete, payload);
  });
}
