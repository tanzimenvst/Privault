import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../../core/crypto/vault_crypto.dart';
import '../../core/models/vault_models.dart';
import 'merge_engine.dart';

class LanPeerInfo {
  final String deviceId;
  final String host;
  final int tcpPort;

  const LanPeerInfo({
    required this.deviceId,
    required this.host,
    required this.tcpPort,
  });
}

class LanSyncResult {
  final bool peerFound;
  final bool synced;
  final VaultMergeResult? mergeResult;
  final String? peerHost;
  final String? error;

  const LanSyncResult({
    required this.peerFound,
    required this.synced,
    this.mergeResult,
    this.peerHost,
    this.error,
  });
}

/// Option A: Local Wi-Fi direct peer-to-peer sync (100% offline / zero cloud).
///
/// Protocol:
/// 1. UDP discovery on port 48721 carrying only deviceId + non-sensitive fingerprint.
/// 2. Mutual HMAC-SHA256 challenge-response over TCP proving both devices know
///    the exact same Master Passphrase (without ever transmitting it).
/// 3. Both peers exchange their `.privault` encrypted payloads and run the
///    deterministic `VaultMerger` so Android and Windows converge identically.
class LanSyncService {
  static const int discoveryPort = 48721;

  ServerSocket? _tcpServer;
  RawDatagramSocket? _udpSocket;
  String? _deviceId;
  String? _passphrase;
  LanAuthKeys? _lanKeys;
  VaultData Function()? _vaultProvider;
  DateTime? Function()? _lastSyncedProvider;
  Future<void> Function(VaultMergeResult result)? _onIncomingMerged;

  bool get isListening => _tcpServer != null && _udpSocket != null;

  Future<void> startListener({
    required String deviceId,
    required String passphrase,
    required LanAuthKeys lanKeys,
    required VaultData Function() vaultProvider,
    required DateTime? Function() lastSyncedProvider,
    required Future<void> Function(VaultMergeResult result) onIncomingMerged,
  }) async {
    await stopListener();
    _deviceId = deviceId;
    _passphrase = passphrase;
    _lanKeys = lanKeys;
    _vaultProvider = vaultProvider;
    _lastSyncedProvider = lastSyncedProvider;
    _onIncomingMerged = onIncomingMerged;

    try {
      _tcpServer = await ServerSocket.bind(InternetAddress.anyIPv4, 0);
      _tcpServer!.listen(
        _handleIncomingTcp,
        onError: (_) {},
      );

      _udpSocket = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        discoveryPort,
        reuseAddress: true,
      );
      _udpSocket!.broadcastEnabled = true;
      _udpSocket!.listen(
        _handleUdpPacket,
        onError: (_) {},
      );
    } catch (_) {
      // Non-fatal if firewall/OS temporarily restricts UDP listener
    }
  }

  Future<void> stopListener() async {
    try {
      await _tcpServer?.close();
    } catch (_) {}
    try {
      _udpSocket?.close();
    } catch (_) {}
    _tcpServer = null;
    _udpSocket = null;
    _passphrase = null;
    _lanKeys = null;
  }

  void _handleUdpPacket(RawSocketEvent event) {
    if (event != RawSocketEvent.read) return;
    final dg = _udpSocket?.receive();
    if (dg == null ||
        _lanKeys == null ||
        _deviceId == null ||
        _tcpServer == null) {
      return;
    }
    try {
      final msg = jsonDecode(utf8.decode(dg.data)) as Map<String, dynamic>;
      if (msg['type'] != 'PVLT_DISCOVER') return;
      final remoteId = msg['deviceId'] as String?;
      final remoteFp = msg['fingerprint'] as String?;
      final myFp = _lanKeys!.fingerprint;
      if (remoteId == null || remoteId == _deviceId || remoteFp != myFp) {
        return;
      }
      final reply = utf8.encode(jsonEncode({
        'type': 'PVLT_HELLO',
        'deviceId': _deviceId,
        'fingerprint': myFp,
        'tcpPort': _tcpServer!.port,
      }));
      _udpSocket?.send(reply, dg.address, dg.port);
    } catch (_) {
      // Ignore malformed/unrelated broadcast traffic
    }
  }

  Future<void> _handleIncomingTcp(Socket socket) async {
    final pass = _passphrase;
    final lanKeys = _lanKeys;
    final getVault = _vaultProvider;
    final getLastSync = _lastSyncedProvider;
    final onMerged = _onIncomingMerged;
    if (pass == null ||
        lanKeys == null ||
        getVault == null ||
        getLastSync == null ||
        onMerged == null) {
      socket.destroy();
      return;
    }

    final reader = _FrameReader(socket);
    try {
      // 1. Send server challenge
      final serverChallenge = _bytesToHex(VaultCrypto.randomBytes(24));
      _writeFrame(socket, utf8.encode(jsonEncode({'challenge': serverChallenge})));
      await socket.flush();

      // 2. Receive client auth + client challenge
      final authRaw = await reader.readFrame(timeout: const Duration(seconds: 6));
      final authMsg = jsonDecode(utf8.decode(authRaw)) as Map<String, dynamic>;
      final clientMac = authMsg['mac'] as String? ?? '';
      final clientChallenge = authMsg['clientChallenge'] as String? ?? '';
      final expectedClientMac =
          VaultCrypto.computeLanChallengeMac(lanKeys.authKey, serverChallenge);
      if (clientMac != expectedClientMac || clientChallenge.length < 16) {
        socket.destroy();
        return;
      }

      // 3. Send server proof
      final serverMac =
          VaultCrypto.computeLanChallengeMac(lanKeys.authKey, clientChallenge);
      _writeFrame(socket, utf8.encode(jsonEncode({'mac': serverMac, 'ok': true})));
      await socket.flush();

      // 4. Receive client's encrypted `.privault` payload
      final remoteEncrypted =
          await reader.readFrame(timeout: const Duration(seconds: 15));

      // 5. Send our current encrypted `.privault` payload
      final localVault = getVault();
      final localEncrypted = await VaultCrypto.encryptVault(
        vault: localVault,
        passphrase: pass,
      );
      _writeFrame(socket, localEncrypted);
      await socket.flush();

      // 6. Decrypt remote & merge locally
      final remoteVault = await VaultCrypto.decryptVault(
        encryptedBytes: remoteEncrypted,
        passphrase: pass,
      );
      final mergeResult = VaultMerger.merge(
        local: localVault,
        remote: remoteVault,
        lastSyncedAt: getLastSync(),
      );
      await onMerged(mergeResult);

      // 7. Send completion ack
      _writeFrame(socket, utf8.encode(jsonEncode({'done': true})));
      await socket.flush();
    } catch (_) {
      // Close cleanly on auth failure or drop
    } finally {
      reader.dispose();
      try {
        await socket.close();
      } catch (_) {}
    }
  }

  /// Scans local Wi-Fi for a paired Privault device (~2.5s timeout).
  Future<LanPeerInfo?> discoverPeer({
    required String deviceId,
    required LanAuthKeys lanKeys,
    Duration timeout = const Duration(milliseconds: 2500),
  }) async {
    RawDatagramSocket? probe;
    try {
      probe = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      probe.broadcastEnabled = true;

      final completer = Completer<LanPeerInfo?>();
      final myFp = lanKeys.fingerprint;
      final payload = utf8.encode(jsonEncode({
        'type': 'PVLT_DISCOVER',
        'deviceId': deviceId,
        'fingerprint': myFp,
      }));

      probe.listen((event) {
        if (event != RawSocketEvent.read || completer.isCompleted) return;
        final dg = probe?.receive();
        if (dg == null) return;
        try {
          final msg = jsonDecode(utf8.decode(dg.data)) as Map<String, dynamic>;
          if (msg['type'] != 'PVLT_HELLO') return;
          final remoteId = msg['deviceId'] as String?;
          final remoteFp = msg['fingerprint'] as String?;
          final tcpPort = msg['tcpPort'] as int?;
          if (remoteId != null &&
              remoteId != deviceId &&
              remoteFp == myFp &&
              tcpPort != null &&
              tcpPort > 0) {
            completer.complete(
              LanPeerInfo(
                deviceId: remoteId,
                host: dg.address.address,
                tcpPort: tcpPort,
              ),
            );
          }
        } catch (_) {}
      });

      final targets = await _broadcastTargets();
      // Send 3 discovery bursts spaced across the timeout window
      for (var attempt = 0; attempt < 3; attempt++) {
        if (completer.isCompleted) break;
        for (final addr in targets) {
          try {
            probe.send(payload, addr, discoveryPort);
          } catch (_) {}
        }
        if (attempt < 2) {
          await Future.any([
            completer.future,
            Future<void>.delayed(const Duration(milliseconds: 700)),
          ]);
        }
      }

      return await completer.future.timeout(timeout, onTimeout: () => null);
    } catch (_) {
      return null;
    } finally {
      probe?.close();
    }
  }

  /// Discovers a peer on the same Wi-Fi and performs authenticated two-way merge sync.
  Future<LanSyncResult> discoverAndSync({
    required String deviceId,
    required String passphrase,
    required LanAuthKeys lanKeys,
    required VaultData localVault,
    DateTime? lastSyncedAt,
    Duration discoveryTimeout = const Duration(milliseconds: 2500),
  }) async {
    final peer = await discoverPeer(
      deviceId: deviceId,
      lanKeys: lanKeys,
      timeout: discoveryTimeout,
    );
    if (peer == null) {
      return const LanSyncResult(peerFound: false, synced: false);
    }
    return syncWithPeer(
      peer: peer,
      passphrase: passphrase,
      lanKeys: lanKeys,
      localVault: localVault,
      lastSyncedAt: lastSyncedAt,
    );
  }

  /// Directly syncs with a known [LanPeerInfo] over TCP.
  Future<LanSyncResult> syncWithPeer({
    required LanPeerInfo peer,
    required String passphrase,
    required LanAuthKeys lanKeys,
    required VaultData localVault,
    DateTime? lastSyncedAt,
  }) async {
    Socket? socket;
    _FrameReader? reader;
    try {
      socket = await Socket.connect(
        peer.host,
        peer.tcpPort,
        timeout: const Duration(seconds: 5),
      );
      reader = _FrameReader(socket);

      // 1. Receive server challenge
      final chRaw = await reader.readFrame(timeout: const Duration(seconds: 6));
      final chMsg = jsonDecode(utf8.decode(chRaw)) as Map<String, dynamic>;
      final serverChallenge = chMsg['challenge'] as String? ?? '';
      if (serverChallenge.length < 16) {
        return const LanSyncResult(
          peerFound: true,
          synced: false,
          error: 'Invalid peer handshake challenge.',
        );
      }

      // 2. Send client auth MAC + client challenge
      final clientChallenge = _bytesToHex(VaultCrypto.randomBytes(24));
      final clientMac =
          VaultCrypto.computeLanChallengeMac(lanKeys.authKey, serverChallenge);
      _writeFrame(
        socket,
        utf8.encode(jsonEncode({
          'mac': clientMac,
          'clientChallenge': clientChallenge,
        })),
      );
      await socket.flush();

      // 3. Verify server auth MAC
      final proofRaw =
          await reader.readFrame(timeout: const Duration(seconds: 6));
      final proofMsg = jsonDecode(utf8.decode(proofRaw)) as Map<String, dynamic>;
      final expectedServerMac =
          VaultCrypto.computeLanChallengeMac(lanKeys.authKey, clientChallenge);
      if (proofMsg['mac'] != expectedServerMac || proofMsg['ok'] != true) {
        return const LanSyncResult(
          peerFound: true,
          synced: false,
          error: 'Peer authentication failed (Master Passphrase mismatch).',
        );
      }

      // 4. Send our encrypted `.privault` payload
      final localEncrypted = await VaultCrypto.encryptVault(
        vault: localVault,
        passphrase: passphrase,
      );
      _writeFrame(socket, localEncrypted);
      await socket.flush();

      // 5. Receive peer's encrypted `.privault` payload
      final remoteEncrypted =
          await reader.readFrame(timeout: const Duration(seconds: 15));

      // 6. Wait briefly for peer ack
      try {
        await reader.readFrame(timeout: const Duration(seconds: 6));
      } catch (_) {}

      final remoteVault = await VaultCrypto.decryptVault(
        encryptedBytes: remoteEncrypted,
        passphrase: passphrase,
      );
      final mergeResult = VaultMerger.merge(
        local: localVault,
        remote: remoteVault,
        lastSyncedAt: lastSyncedAt,
      );

      return LanSyncResult(
        peerFound: true,
        synced: true,
        mergeResult: mergeResult,
        peerHost: peer.host,
      );
    } catch (e) {
      return LanSyncResult(
        peerFound: true,
        synced: false,
        peerHost: peer.host,
        error: 'LAN sync failed: $e',
      );
    } finally {
      reader?.dispose();
      try {
        await socket?.close();
      } catch (_) {}
    }
  }

  Future<List<InternetAddress>> _broadcastTargets() async {
    final targets = <InternetAddress>[InternetAddress('255.255.255.255')];
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
      );
      for (final iface in interfaces) {
        for (final addr in iface.addresses) {
          final parts = addr.address.split('.');
          if (parts.length == 4) {
            final bcast = '${parts[0]}.${parts[1]}.${parts[2]}.255';
            targets.add(InternetAddress(bcast));
          }
        }
      }
    } catch (_) {}
    return targets;
  }

  static void _writeFrame(Socket socket, List<int> data) {
    final lenHeader = ByteData(4)..setUint32(0, data.length, Endian.big);
    socket.add(lenHeader.buffer.asUint8List());
    socket.add(data);
  }

  static String _bytesToHex(Uint8List bytes) =>
      bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
}

class _FrameReader {
  final List<int> _buffer = [];
  late final StreamSubscription<Uint8List> _sub;
  Completer<void>? _waiter;
  bool _closed = false;

  _FrameReader(Socket socket) {
    _sub = socket.listen(
      (chunk) {
        _buffer.addAll(chunk);
        _wake();
      },
      onDone: () {
        _closed = true;
        _wake();
      },
      onError: (_) {
        _closed = true;
        _wake();
      },
    );
  }

  void _wake() {
    if (_waiter != null && !_waiter!.isCompleted) {
      _waiter!.complete();
    }
  }

  Future<Uint8List> readFrame({required Duration timeout}) async {
    final deadline = DateTime.now().add(timeout);
    await _ensureBytes(4, deadline);
    final header = Uint8List.fromList(_buffer.sublist(0, 4));
    final length = ByteData.sublistView(header).getUint32(0, Endian.big);
    if (length > 50 * 1024 * 1024) {
      throw const FormatException('Frame too large');
    }
    await _ensureBytes(4 + length, deadline);
    final payload = Uint8List.fromList(_buffer.sublist(4, 4 + length));
    _buffer.removeRange(0, 4 + length);
    return payload;
  }

  Future<void> _ensureBytes(int count, DateTime deadline) async {
    while (_buffer.length < count) {
      if (_closed) {
        throw const SocketException('Connection closed while reading frame');
      }
      final remaining = deadline.difference(DateTime.now());
      if (remaining <= Duration.zero) {
        throw TimeoutException('Timed out reading LAN sync frame');
      }
      _waiter = Completer<void>();
      await _waiter!.future.timeout(remaining);
    }
  }

  void dispose() {
    _sub.cancel();
  }
}
