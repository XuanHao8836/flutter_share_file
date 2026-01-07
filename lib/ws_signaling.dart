import 'dart:convert';
import 'package:web_socket_channel/web_socket_channel.dart';

class WsSignaling {
  late WebSocketChannel channel;

  /// Callback khi nhận Offer
  void Function(dynamic sdp)? onOffer;

  /// Callback khi nhận Answer
  void Function(dynamic sdp)? onAnswer;

  /// Callback khi nhận ICE Candidate
  void Function(dynamic candidate)? onIceCandidate;

  /// Callback khi peer mới join room
  void Function(String peerId)? onPeerJoined;

  /// Callback nhận tin nhắn P2P (nếu bạn gửi qua server trước)
  void Function(String msg)? onMessageReceived;

  /// Kết nối WebSocket
  void connect({String serverUrl = 'ws://192.168.1.46:3000'}) {
    channel = WebSocketChannel.connect(Uri.parse(serverUrl));
    print('✅ Connected to signaling server');

    channel.stream.listen(
      (message) {
        if (message is String) {
          final data = jsonDecode(message);
          _handleMessage(data);
        } else {
          print('⚠️ Unsupported message type: ${message.runtimeType}');
        }
      },
      onError: (err) => print('❌ WebSocket error: $err'),
      onDone: () => print('❌ WebSocket disconnected'),
    );
  }

  /// CREATE ROOM
  void createRoom(String roomId) {
    _send({
      'type': 'create-room',
      'roomId': roomId,
    });
  }

  /// JOIN ROOM
  void joinRoom(String roomId) {
    _send({
      'type': 'join-room',
      'roomId': roomId,
    });
  }

  /// SEND OFFER
  void sendOffer(String roomId, dynamic sdp) {
    _send({
      'type': 'offer',
      'roomId': roomId,
      'sdp': sdp,
    });
  }

  /// SEND ANSWER
  void sendAnswer(String roomId, dynamic sdp) {
    _send({
      'type': 'answer',
      'roomId': roomId,
      'sdp': sdp,
    });
  }

  /// SEND ICE
  void sendIceCandidate(String roomId, dynamic candidate) {
    _send({
      'type': 'ice-candidate',
      'roomId': roomId,
      'candidate': candidate,
    });
  }

  /// SEND MESSAGE (P2P / optional)
  void sendMessage(String msg) {
    // Nếu bạn muốn gửi tin nhắn qua server trước
    onMessageReceived?.call(msg);
  }

  /// Xử lý tin nhắn từ server
  void _handleMessage(dynamic data) {
    final type = data['type'];
    switch (type) {
      case 'peer-joined':
        if (onPeerJoined != null) {
          onPeerJoined!((data['peerId'] ?? '') as String);
        }
        break;
      case 'offer':
        if (data['sdp'] != null && onOffer != null) {
          final sdp = Map<String, dynamic>.from(data['sdp'] as Map);
          onOffer!(sdp);
        }
        break;
      case 'answer':
        if (data['sdp'] != null && onAnswer != null) {
          final sdp = Map<String, dynamic>.from(data['sdp'] as Map);
          onAnswer!(sdp);
        }
        break;
      case 'ice-candidate':
        if (data['candidate'] != null && onIceCandidate != null) {
          final candidate = Map<String, dynamic>.from(data['candidate'] as Map);
          onIceCandidate!(candidate);
        }
        break;
      default:
        print('⚠️ Unknown message type: $type');
    }
  }

  /// Gửi JSON
  void _send(Map<String, dynamic> data) {
    channel.sink.add(jsonEncode(data));
  }

  /// Đóng kết nối
  void dispose() {
    channel.sink.close();
  }
}
