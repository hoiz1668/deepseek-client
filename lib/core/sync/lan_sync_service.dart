import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:bonsoir/bonsoir.dart';

import 'lan_crypto.dart';
import 'lan_protocol.dart';

const String kLanServiceType = '_ownkey._tcp';
const int kLanChunkSize = 64 * 1024;
const int kLanMaxTransferBytes = 64 * 1024 * 1024;

class LanPeer {
  const LanPeer({
    required this.id,
    required this.name,
    required this.host,
    required this.port,
  });

  final String id;
  final String name;
  final String host;
  final int port;
}

class LanSyncException implements Exception {
  const LanSyncException(this.message);

  final String message;

  @override
  String toString() => 'LanSyncException($message)';
}

class LanReceiveResult {
  const LanReceiveResult({required this.imported, required this.peerName});

  final int imported;
  final String peerName;
}

class LanSendResult {
  const LanSendResult({required this.imported, required this.peerName});

  final int imported;
  final String peerName;
}

String lanDeviceName() {
  // Не раскрываем hostname устройства в mDNS: достаточно нейтрального имени
  // со случайным номером в рамках сеанса.
  final suffix = 1000 + Random.secure().nextInt(9000);
  return 'Ownkey $suffix';
}

String _cleanPeerName(Object? value) {
  if (value is! String) return '';
  final cleaned = value.replaceAll(RegExp(r'[\x00-\x1f\x7f]'), ' ').trim();
  if (cleaned.isEmpty) return 'Ownkey';
  return cleaned.length > 80 ? cleaned.substring(0, 80) : cleaned;
}

String _newLanId() {
  final random = Random.secure();
  final bytes = List<int>.generate(6, (_) => random.nextInt(256));
  return bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
}

/// Поиск устройств Ownkey в локальной сети через mDNS.
class LanDiscovery {
  LanDiscovery({required this.localId});

  final String localId;
  BonsoirDiscovery? _discovery;
  StreamSubscription<BonsoirDiscoveryEvent>? _subscription;
  final Map<String, LanPeer> _peers = {};

  Future<void> start(void Function(List<LanPeer> peers) onChanged) async {
    final discovery = BonsoirDiscovery(type: kLanServiceType);
    _discovery = discovery;
    await discovery.initialize();
    _subscription = discovery.eventStream?.listen((event) {
      switch (event) {
        case BonsoirDiscoveryServiceFoundEvent():
          event.service.resolve(discovery.serviceResolver);
        case BonsoirDiscoveryServiceResolvedEvent():
          final peer = _peerFromService(event.service);
          if (peer != null && !_peers.containsKey(peer.id)) {
            _peers[peer.id] = peer;
            onChanged(_peers.values.toList(growable: false));
          }
        case BonsoirDiscoveryServiceLostEvent():
          final service = event.service;
          _peers.removeWhere((_, peer) => peer.name == service.name);
          onChanged(_peers.values.toList(growable: false));
        default:
          break;
      }
    });
    await discovery.start();
  }

  LanPeer? _peerFromService(BonsoirService? service) {
    if (service == null) return null;
    final attributes = service.attributes;
    if (attributes['app'] != 'ownkey') return null;
    final id = attributes['id'];
    if (id == null || id.isEmpty || id == localId) return null;
    final host = _pickHost(service.hostAddresses);
    if (host == null || service.port <= 0) return null;
    return LanPeer(id: id, name: service.name, host: host, port: service.port);
  }

  static String? _pickHost(List<String> addresses) {
    if (addresses.isEmpty) return null;
    for (final address in addresses) {
      if (InternetAddress.tryParse(address)?.type == InternetAddressType.IPv4) {
        return address;
      }
    }
    return addresses.first;
  }

  Future<void> stop() async {
    await _subscription?.cancel();
    _subscription = null;
    try {
      await _discovery?.stop();
    } catch (_) {
      // Поиск мог уже остановиться.
    }
    _discovery = null;
  }
}

/// Принимает одно соединение, расшифровывает экспорт и импортирует его.
class LanReceiver {
  static Future<LanReceiveResult> receive({
    required String deviceName,
    required Future<int> Function(File exportFile) importExport,
    required Future<bool> Function(String sasCode, String peerLabel) confirmCode,
    void Function(String peerName, int received, int total)? onProgress,
    void Function(int port)? onListening,
    bool advertise = true,
    Duration timeout = const Duration(seconds: 60),
  }) async {
    final id = _newLanId();
    final server = await ServerSocket.bind(InternetAddress.anyIPv4, 0);
    onListening?.call(server.port);
    BonsoirBroadcast? broadcast;
    LanConnection? connection;
    try {
      if (advertise) {
        broadcast = BonsoirBroadcast(
          service: BonsoirService(
            name: deviceName,
            type: kLanServiceType,
            port: server.port,
            attributes: {'app': 'ownkey', 'v': '1', 'id': id},
          ),
        );
        await broadcast.initialize();
        await broadcast.start();
      }

      final socket = await server.first.timeout(timeout);
      connection = LanConnection(socket);
      final hello = await connection.readJson().timeout(timeout);
      final peerName = _cleanPeerName(hello['name']);
      final peerKey = _readPublicKey(hello['pub']);
      final local = await LanKeyExchange.create();
      await connection.writeJson({
        't': 'hello',
        'v': 1,
        'name': deviceName,
        'pub': base64Encode(local.publicKey),
      });
      final keys = await local.complete(peerKey);
      final cipher = LanFrameCipher(
        keys.encryptionKey,
        sendDirection: 'receiver',
        receiveDirection: 'sender',
      );

      final confirmed = await confirmCode(
        keys.sasCode,
        '$peerName (${socket.remoteAddress.address})',
      );
      if (!confirmed) {
        await _sendControl(connection, cipher, {
          't': 'error',
          'message': 'declined',
        });
        throw const LanSyncException('declined');
      }
      await _sendControl(connection, cipher, {'t': 'ready'});

      File? target;
      IOSink? sink;
      var expected = 0;
      var received = 0;
      var frames = 0;
      final deadline = DateTime.now().add(const Duration(minutes: 5));
      try {
        while (true) {
          if (DateTime.now().isAfter(deadline)) {
            throw const LanSyncException('timeout');
          }
          final raw = await connection.readFrame().timeout(timeout);
          if (++frames > 20000) {
            throw const LanSyncException('too_many_frames');
          }
          final frame = LanFrame.decode(await cipher.open(raw));
          if (frame.isData) {
            final chunk = frame.data!;
            if (chunk.isEmpty) {
              throw const LanSyncException('empty_chunk');
            }
            if (sink == null) {
              throw const LanSyncException('chunk_before_meta');
            }
            received += chunk.length;
            if (received > kLanMaxTransferBytes || received > expected) {
              throw const LanSyncException('too_large');
            }
            sink.add(chunk);
            onProgress?.call(peerName, received, expected);
            continue;
          }
          final message = frame.json!;
          switch (message['t']) {
            case 'meta':
              if (sink != null) {
                throw const LanSyncException('duplicate_meta');
              }
              final size = message['size'];
              if (size is! int || size <= 0 || size > kLanMaxTransferBytes) {
                throw const LanSyncException('too_large');
              }
              expected = size;
              final directory = await Directory.systemTemp.createTemp(
                'ownkey_sync_',
              );
              target = File('${directory.path}/lan-import.json');
              sink = target.openWrite();
            case 'end':
              if (sink == null || target == null) {
                throw const LanSyncException('end_before_meta');
              }
              if (received != expected) {
                throw const LanSyncException('incomplete');
              }
              await sink.flush();
              await sink.close();
              sink = null;
              final imported = await importExport(target);
              await _sendControl(connection, cipher, {
                't': 'done',
                'imported': imported,
              });
              return LanReceiveResult(imported: imported, peerName: peerName);
            case 'error':
              throw LanSyncException(
                message['message'] as String? ?? 'peer_error',
              );
            default:
              throw const LanSyncException('unknown_message');
          }
        }
      } finally {
        try {
          await sink?.close();
        } catch (_) {}
        try {
          await target?.parent.delete(recursive: true);
        } catch (_) {}
      }
    } on TimeoutException {
      throw const LanSyncException('timeout');
    } finally {
      await connection?.close();
      try {
        await broadcast?.stop();
      } catch (_) {}
      await server.close();
    }
  }

  static Future<void> _sendControl(
    LanConnection connection,
    LanFrameCipher cipher,
    Map<String, dynamic> message,
  ) async {
    await connection.writeFrame(await cipher.seal(LanFrame.control(message)));
  }
}

/// Отправляет экспорт на выбранное устройство.
class LanSender {
  static Future<LanSendResult> send({
    required LanPeer peer,
    required String deviceName,
    required Future<File> Function() createExport,
    required Future<bool> Function(String sasCode, String peerLabel) confirmCode,
    void Function(int sent, int total)? onProgress,
    Duration timeout = const Duration(seconds: 60),
  }) async {
    LanConnection? connection;
    try {
      final socket = await Socket.connect(
        peer.host,
        peer.port,
        timeout: const Duration(seconds: 12),
      );
      connection = LanConnection(socket);
      final local = await LanKeyExchange.create();
      await connection.writeJson({
        't': 'hello',
        'v': 1,
        'name': deviceName,
        'pub': base64Encode(local.publicKey),
      });
      final hello = await connection.readJson().timeout(timeout);
      final remoteName = _cleanPeerName(hello['name']);
      final keys = await local.complete(_readPublicKey(hello['pub']));
      final cipher = LanFrameCipher(
        keys.encryptionKey,
        sendDirection: 'sender',
        receiveDirection: 'receiver',
      );

      final confirmed = await confirmCode(
        keys.sasCode,
        '$remoteName (${peer.host})',
      );
      if (!confirmed) {
        await connection.writeFrame(
          await cipher.seal(
            LanFrame.control({'t': 'error', 'message': 'declined'}),
          ),
        );
        throw const LanSyncException('declined');
      }

      final ready = LanFrame.decode(
        await cipher.open(await connection.readFrame().timeout(timeout)),
      );
      if (ready.json?['t'] == 'error') {
        throw LanSyncException(
          ready.json?['message'] as String? ?? 'peer_error',
        );
      }
      if (ready.json?['t'] != 'ready') {
        throw const LanSyncException('receiver_not_ready');
      }

      final export = await createExport();
      final declaredLength = await export.length();
      if (declaredLength <= 0 || declaredLength > kLanMaxTransferBytes) {
        throw const LanSyncException('too_large');
      }
      final bytes = await export.readAsBytes();
      if (bytes.isEmpty ||
          bytes.length > kLanMaxTransferBytes ||
          bytes.length != declaredLength) {
        throw const LanSyncException('too_large');
      }
      await connection.writeFrame(
        await cipher.seal(
          LanFrame.control({
            't': 'meta',
            'size': bytes.length,
            'name': export.uri.pathSegments.last,
          }),
        ),
      );
      var sent = 0;
      while (sent < bytes.length) {
        final end = min(sent + kLanChunkSize, bytes.length);
        final chunk = bytes.sublist(sent, end);
        await connection.writeFrame(await cipher.seal(LanFrame.chunk(chunk)));
        sent = end;
        onProgress?.call(sent, bytes.length);
      }
      await connection.writeFrame(
        await cipher.seal(LanFrame.control({'t': 'end'})),
      );

      final done = LanFrame.decode(
        await cipher.open(await connection.readFrame().timeout(timeout * 4)),
      );
      if (done.json?['t'] == 'error') {
        throw LanSyncException(
          done.json?['message'] as String? ?? 'peer_error',
        );
      }
      final imported = done.json?['imported'];
      return LanSendResult(
        imported: imported is int ? imported : 0,
        peerName: remoteName,
      );
    } on TimeoutException {
      throw const LanSyncException('timeout');
    } finally {
      await connection?.close();
    }
  }
}

List<int> _readPublicKey(Object? value) {
  if (value is! String) throw const LanSyncException('bad_key');
  try {
    final bytes = base64Decode(value);
    if (bytes.length != LanKeyExchange.publicKeyLength) {
      throw const LanSyncException('bad_key');
    }
    return bytes;
  } on FormatException {
    throw const LanSyncException('bad_key');
  }
}
