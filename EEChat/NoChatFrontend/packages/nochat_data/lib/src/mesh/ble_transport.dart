/// Bluetooth Low Energy transport selected by the available libraries.
///
/// Web has no BLE stack we can bind. The stub keeps the coordinator compiling
/// there. Mobile and desktop use GATT write + notify.
library;

export 'ble_transport_stub.dart' if (dart.library.io) 'ble_transport_io.dart';
