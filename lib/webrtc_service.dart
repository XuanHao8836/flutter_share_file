import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:share_file/file_saver.dart';

class WebrtcService {
  late RTCPeerConnection _peerConnection;
  RTCDataChannel? _dataChannel;

  final void Function(dynamic) onIceCandidateSend;
  final void Function(dynamic) onOfferSend;
  final void Function(dynamic) onAnswerSend;
  final void Function(bool connected)? onConnectionChanged;
  final void Function(double progress)? onReceiveProgress;
  final void Function(File file, String fileName)? onFileReceived;

  WebrtcService({
    required this.onIceCandidateSend,
    required this.onOfferSend,
    required this.onAnswerSend,
    this.onConnectionChanged,
    required this.onReceiveProgress,
    this.onFileReceived,
  });

  Future<void> initPeerConnection() async {
    final config = {
      'iceServers': [
        {'urls': 'stun:stun.l.google.com:19302'},
      ],
    };

    _peerConnection = await createPeerConnection(config);

    // Khi có ICE → gửi qua signaling
    _peerConnection.onIceCandidate = (dynamic candidate) {
      if (candidate == null) return;
      final iceCandidate = candidate as RTCIceCandidate?;
      if (iceCandidate == null) return;

      final map = iceCandidate.toMap();
      final safeMap = map.map<String, dynamic>(
        (k, v) => MapEntry(k.toString(), v),
      );
      onIceCandidateSend(safeMap);
    };

    // Khi nhận DataChannel (bên join)
    _peerConnection.onDataChannel = (channel) {
      _dataChannel = channel;
      _setupDataChannel();
    };
    _peerConnection.onConnectionState = (state) {
      debugPrint('🔗 PeerConnection state: $state');
      if (state == RTCPeerConnectionState.RTCPeerConnectionStateConnected) {
        onConnectionChanged?.call(true);
      } else {
        onConnectionChanged?.call(false);
      }
    };
    _dataChannel?.onDataChannelState = (state) {
      debugPrint('📡 DataChannel state: $state');
    };

    _peerConnection.onIceConnectionState = (state) {
      debugPrint('🧊 ICE Connection state: $state');
    };

    _peerConnection.onSignalingState = (state) {
      debugPrint('📡 Signaling state: $state');
    };

    _peerConnection.onIceGatheringState = (state) {
      debugPrint('🧊 ICE Gathering state: $state');
    };
  }

  Future<void> createDataChannel() async {
    _dataChannel = await _peerConnection.createDataChannel(
      'data',
      RTCDataChannelInit(),
    );
    _setupDataChannel();
  }

  void _setupDataChannel() {
    _dataChannel?.onMessage = (msg) {
      _onDataMessage(msg);
    };

    _dataChannel?.onDataChannelState = (state) {
      debugPrint('📡 DataChannel state: $state');
    };
  }

  Future<void> createOffer() async {
    final offer = await _peerConnection.createOffer();
    await _peerConnection.setLocalDescription(offer);
    onOfferSend(offer.toMap());
  }

  Future<void> handleOffer(dynamic offerMap) async {
    final offer = RTCSessionDescription(
      (offerMap['sdp'] ?? '') as String,
      (offerMap['type'] ?? '') as String,
    );
    await _peerConnection.setRemoteDescription(offer);

    final answer = await _peerConnection.createAnswer();
    await _peerConnection.setLocalDescription(answer);

    onAnswerSend(answer.toMap());
  }

  Future<void> handleAnswer(dynamic answerMap) async {
    final answer = RTCSessionDescription(
      (answerMap['sdp'] ?? '') as String,
      (answerMap['type'] ?? '') as String,
    );
    await _peerConnection.setRemoteDescription(answer);
  }

  Future<void> handleIceCandidate(dynamic candidateMap) async {
    final candidate = RTCIceCandidate(
      (candidateMap['candidate'] ?? '') as String,
      (candidateMap['sdpMid'] ?? '') as String,
      (candidateMap['sdpMLineIndex'] ?? 0) as int,
    );
    await _peerConnection.addCandidate(candidate);
  }

  void sendMessage(String text) {
    _dataChannel?.send(RTCDataChannelMessage(text));
  }

  // ==================================================
  // ================= FILE TRANSFER ==================
  // ==================================================

  static const int chunkSize = 64 * 1024; // 16KB

  Uint8List? _receivingBuffer;
  int _receivedBytes = 0;
  int _expectedSize = 0;
  String? _receivingFileName;

  /// 🔼 SEND FILE
  Future<void> sendFile(
    Uint8List bytes,
    String fileName,
    Function(double progress) onProgress,
  ) async {
    if (_dataChannel == null ||
        _dataChannel!.state != RTCDataChannelState.RTCDataChannelOpen) {
      throw Exception('DataChannel not open');
    }

    int offset = 0;

    // ===== META =====
    final meta = {'type': 'meta', 'name': fileName, 'size': bytes.length};

    _dataChannel!.send(RTCDataChannelMessage(jsonEncode(meta)));

    // ===== CHUNKS =====
    while (offset < bytes.length) {
      final end = (offset + chunkSize > bytes.length)
          ? bytes.length
          : offset + chunkSize;

      final chunk = bytes.sublist(offset, end);

      _dataChannel!.send(RTCDataChannelMessage.fromBinary(chunk));

      offset = end;
      onProgress(offset / bytes.length);
      debugPrint('Progress: ${offset / bytes.length}');

      await Future.delayed(const Duration(milliseconds: 1));
    }

    // ===== DONE =====
    _dataChannel!.send(RTCDataChannelMessage(jsonEncode({'type': 'done'})));
  }

  /// 🔽 RECEIVE FILE
  void _onDataMessage(RTCDataChannelMessage msg) async {
    // ================= BINARY CHUNK =================
    if (msg.isBinary) {
      if (_receivingBuffer == null) return;

      final Uint8List chunk = msg.binary;
      _receivingBuffer!.setRange(
        _receivedBytes,
        _receivedBytes + chunk.length,
        chunk,
      );
      _receivedBytes += chunk.length;
      final progress = _receivedBytes / _expectedSize;
      debugPrint('📥 Receive progress: $progress');

      onReceiveProgress?.call(progress);

      return;
    }

    // ================= TEXT CONTROL =================
    final String text = msg.text; // ✅ CHỈ DÙNG text
    final data = jsonDecode(text);

    switch (data['type']) {
      case 'meta':
        _expectedSize = data['size'] as int;
        _receivingFileName = data['name'] as String;
        _receivingBuffer = Uint8List(_expectedSize);
        _receivedBytes = 0;

        debugPrint('📥 Receiving $_receivingFileName ($_expectedSize bytes)');
        break;

      case 'done':
        debugPrint('✅ File received: $_receivingFileName');
        debugPrint('📦 Bytes received: $_receivedBytes');
        if (_receivingBuffer != null && _receivingFileName != null) {
          final savedFile = await saveReceivedFile(
            _receivingBuffer!,
            _receivingFileName!,
          );
          onFileReceived?.call(savedFile, _receivingFileName!);

          debugPrint('💾 File saved to: ${savedFile.path}');
        }
        _receivingBuffer = null;
        break;
    }
  }
}
