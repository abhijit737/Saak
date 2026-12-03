/// Splits and reassembles a mesh payload so it fits a BLE ATT write.
///
/// A characteristic write is tens to a few hundred bytes. A nochat body can be
/// 16 KiB. The envelope is therefore cut into frames with a four-byte header
/// that names the piece and how many pieces there are. LAN UDP does not use
/// this; it either fits in one datagram or goes over HTTP instead.
library;

import 'dart:typed_data';

import '../constants/limits.dart';

/// Header constants for a mesh BLE/UDP-sized frame.
abstract final class MeshChunk {
  /// First magic byte, ASCII `N`.
  static const int magic0 = 0x4E;

  /// Second magic byte, ASCII `C`.
  static const int magic1 = 0x43;

  /// Bytes occupied by magic, index and total.
  static const int headerLength = 4;

  /// Largest number of frames one envelope may occupy.
  static const int maxFrames = 255;
}

/// Cuts [payload] into frames that each fit in [maxFrameBytes].
List<Uint8List> splitMeshPayload(
  Uint8List payload, {
  int maxFrameBytes = MeshLimits.bleDefaultFrameBytes,
}) {
  final bodyBudget = maxFrameBytes - MeshChunk.headerLength;
  if (bodyBudget <= 0) {
    throw ArgumentError.value(maxFrameBytes, 'maxFrameBytes');
  }

  if (payload.isEmpty) {
    return [
      Uint8List.fromList([
        MeshChunk.magic0,
        MeshChunk.magic1,
        0,
        1,
      ]),
    ];
  }

  final total = (payload.length + bodyBudget - 1) ~/ bodyBudget;
  if (total > MeshChunk.maxFrames) {
    throw ArgumentError.value(
      payload.length,
      'payload',
      'Envelope is too large to carry over BLE',
    );
  }

  final frames = <Uint8List>[];
  for (var index = 0; index < total; index++) {
    final start = index * bodyBudget;
    final end = start + bodyBudget > payload.length
        ? payload.length
        : start + bodyBudget;
    final frame = Uint8List(MeshChunk.headerLength + (end - start));
    frame[0] = MeshChunk.magic0;
    frame[1] = MeshChunk.magic1;
    frame[2] = index;
    frame[3] = total;
    frame.setRange(MeshChunk.headerLength, frame.length, payload, start);
    frames.add(frame);
  }
  return frames;
}

/// Collects frames from one peer until the original payload is complete.
class MeshChunkAssembler {
  final Map<int, Uint8List> _parts = {};
  int? _total;

  /// Adds one frame. Returns the payload when every index has arrived.
  Uint8List? add(Uint8List frame) {
    if (frame.length < MeshChunk.headerLength) return null;
    if (frame[0] != MeshChunk.magic0 || frame[1] != MeshChunk.magic1) {
      return null;
    }

    final index = frame[2];
    final total = frame[3];
    if (total == 0 || index >= total) return null;

    if (_total != null && _total != total) {
      _parts.clear();
    }
    _total = total;
    _parts[index] = Uint8List.sublistView(
      frame,
      MeshChunk.headerLength,
    );

    if (_parts.length != total) return null;
    final builder = BytesBuilder(copy: false);
    for (var i = 0; i < total; i++) {
      final part = _parts[i];
      if (part == null) return null;
      builder.add(part);
    }
    _parts.clear();
    _total = null;
    return builder.takeBytes();
  }
}
