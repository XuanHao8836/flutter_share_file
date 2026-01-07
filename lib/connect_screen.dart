import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:share_file/file_saver.dart';
import 'package:share_plus/share_plus.dart';
import '../ws_signaling.dart';
import '../webrtc_service.dart';

class ConnectScreen extends StatefulWidget {
  const ConnectScreen({super.key});

  @override
  State<ConnectScreen> createState() => _ConnectScreenState();
}

class _ConnectScreenState extends State<ConnectScreen> {
  final TextEditingController roomController = TextEditingController(
    text: 'room123',
  );

  late WsSignaling signaling;
  late WebrtcService webrtc;

  bool isConnected = false;
  bool isP2PConnected = false;
  bool isRoomOwner = false;

  bool isSendingFile = false;
  bool isReceivingFile = false;

  double sendProgress = 0;
  double receiveProgress = 0;
  String? sendingFileName;
  List<ReceivedFile> receivedFiles = [];

  final List<GlobalKey> _shareButtonKeys = [];
  bool _isSharing = false;

  Future<void> shareFile(
    File file,
    GlobalKey<State<StatefulWidget>> key,
  ) async {
    if (_isSharing) return; // chặn spam
    _isSharing = true;

    try {
      Rect? origin;
      final box = key.currentContext?.findRenderObject() as RenderBox?;
      if (box != null && box.hasSize) {
        origin = box.localToGlobal(Offset.zero) & box.size;
      }

      // fallback
      origin ??= Rect.fromLTWH(
        0,
        0,
        MediaQuery.of(context).size.width,
        MediaQuery.of(context).size.height / 2,
      );

      await SharePlus.instance.share(
        ShareParams(files: [XFile(file.path)], sharePositionOrigin: origin),
      );
    } catch (e) {
      debugPrint("Error sharing file: $e");
    } finally {
      _isSharing = false; // reset trạng thái sau khi share xong
    }
  }

  @override
  void dispose() {
    signaling.dispose();
    deleteTempFiles(receivedFiles);
    super.dispose();
  }

  @override
  void initState() {
    super.initState();

    signaling = WsSignaling();
    signaling.connect();

    webrtc = WebrtcService(
      onIceCandidateSend: (candidate) {
        signaling.sendIceCandidate(roomController.text, candidate);
      },
      onOfferSend: (sdp) {
        signaling.sendOffer(roomController.text, sdp);
      },
      onAnswerSend: (sdp) {
        signaling.sendAnswer(roomController.text, sdp);
      },
      onConnectionChanged: (connected) {
        setState(() => isP2PConnected = connected);
      },
      onReceiveProgress: (progress) {
        setState(() => receiveProgress = progress);
      },
      onFileReceived: (file, fileName) {
        setState(() {
          _shareButtonKeys.add(GlobalKey());
          receivedFiles.add(
            ReceivedFile(
              file: file,
              name: fileName,
              size: file.lengthSync(),
              receivedAt: DateTime.now(),
            ),
          );
        });
      },
    );

    webrtc.initPeerConnection();

    signaling.onOffer = (sdp) async {
      await webrtc.handleOffer(sdp);
      setState(() => isConnected = true);
    };

    signaling.onAnswer = (sdp) async {
      await webrtc.handleAnswer(sdp);
      setState(() => isConnected = true);
    };

    signaling.onIceCandidate = (candidate) async {
      await webrtc.handleIceCandidate(candidate);
    };

    signaling.onPeerJoined = (peerId) async {
      if (!isRoomOwner) return;
      await webrtc.createDataChannel();
      await webrtc.createOffer();
    };
  }

  void createRoom() {
    isRoomOwner = true;
    signaling.createRoom(roomController.text.trim());
  }

  void joinRoom() {
    signaling.joinRoom(roomController.text.trim());
  }

  // ================= FILE SEND =================

  Future<void> pickAndSendFile() async {
    final result = await FilePicker.platform.pickFiles(withData: true);
    if (result == null) return;

    final file = result.files.single;
    if (file.bytes == null) return;

    setState(() {
      sendingFileName = file.name;
      sendProgress = 0;
    });

    await webrtc.sendFile(file.bytes!, file.name, (progress) {
      setState(() => sendProgress = progress);
    });

    setState(() {
      sendingFileName = null;
      sendProgress = 0;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text("Connect 2 Devices")),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            TextField(
              controller: roomController,
              decoration: const InputDecoration(
                labelText: "Room ID",
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: ElevatedButton(
                    onPressed: createRoom,
                    child: const Text("Create Room"),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: ElevatedButton(
                    onPressed: joinRoom,
                    child: const Text("Join Room"),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 24),

            Text(
              isP2PConnected ? "🟢 P2P CONNECTED" : "🔴 WAITING P2P",
              style: TextStyle(
                fontSize: 18,
                color: isP2PConnected ? Colors.green : Colors.red,
              ),
            ),

            const SizedBox(height: 24),

            // ===== SEND FILE UI =====
            if (isP2PConnected) ...[
              ElevatedButton.icon(
                onPressed: pickAndSendFile,
                icon: const Icon(Icons.upload_file),
                label: const Text("Send File"),
              ),
            ],

            const SizedBox(height: 24),
            if (receiveProgress > 0 && receiveProgress < 1) ...[
              const Text("Receiving File"),
              const SizedBox(height: 8),
              LinearProgressIndicator(value: receiveProgress),
              Text("${(receiveProgress * 100).toStringAsFixed(0)}%"),
            ],

            const SizedBox(height: 24),
            if (sendingFileName != null) ...[
              const SizedBox(height: 16),
              Text("Sending: $sendingFileName"),
              const SizedBox(height: 8),
              LinearProgressIndicator(value: sendProgress),
              Text("${(sendProgress * 100).toStringAsFixed(0)}%"),
            ],
            const Divider(),
            const Text(
              "📁 Received file",
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: ListView.builder(
                itemCount: receivedFiles.length,
                itemBuilder: (context, index) {
                  final item = receivedFiles[index];
                  final key = _shareButtonKeys[index];

                  return ListTile(
                    leading: const Icon(Icons.insert_drive_file),
                    title: Text(item.name),
                    subtitle: Text(
                      "${(item.size / 1024 / 1024).toStringAsFixed(2)} MB",
                    ),
                    trailing: ElevatedButton(
                      key: key,
                      onPressed: () => shareFile(item.file, key),
                      child: const Text("Share"),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class ReceivedFile {
  final File file;
  final String name;
  final int size;
  final DateTime receivedAt;

  ReceivedFile({
    required this.file,
    required this.name,
    required this.size,
    required this.receivedAt,
  });
}
