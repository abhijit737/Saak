/// LAN transport selected by the available libraries.
///
/// Web has no `dart:io` sockets. The stub keeps the coordinator compiling
/// there; phones, tablets and Windows use the real UDP/HTTP implementation.
library;

export 'lan_transport_stub.dart' if (dart.library.io) 'lan_transport_io.dart';
