const express = require('express');
const http = require('http');
const WebSocket = require('ws');

const app = express();
const server = http.createServer(app);
const wss = new WebSocket.Server({ server });

/**
 * rooms: Map<roomId, Set<WebSocket>>
 */
const rooms = new Map();

function broadcast(roomId, data, exceptWs = null) {
    const clients = rooms.get(roomId);
    if (!clients) return;

    for (const client of clients) {
        if (client !== exceptWs && client.readyState === WebSocket.OPEN) {
            client.send(JSON.stringify(data));
        }
    }
}

wss.on('connection', (ws) => {
    ws.id = Math.random().toString(36).slice(2);
    ws.roomId = null;

    console.log('✅ Client connected:', ws.id);

    ws.on('message', (message) => {
        let data;
        try {
            data = JSON.parse(message);
        } catch {
            return;
        }

        const { type } = data;

        switch (type) {
            case 'create-room': {
                const { roomId } = data;
                ws.roomId = roomId;

                if (!rooms.has(roomId)) {
                    rooms.set(roomId, new Set());
                }

                rooms.get(roomId).add(ws);
                console.log(`🏠 Room created: ${roomId}`);
                break;
            }

            case 'join-room': {
                const { roomId } = data;
                ws.roomId = roomId;

                if (!rooms.has(roomId)) {
                    rooms.set(roomId, new Set());
                }

                rooms.get(roomId).add(ws);

                broadcast(roomId, {
                    type: 'peer-joined',
                    peerId: ws.id
                }, ws);

                console.log(`🚪 ${ws.id} joined room ${roomId}`);
                break;
            }

            case 'offer': {
                const { roomId, sdp } = data;
                broadcast(roomId, {
                    type: 'offer',
                    from: ws.id,
                    sdp
                }, ws);
                break;
            }

            case 'answer': {
                const { roomId, sdp } = data;
                broadcast(roomId, {
                    type: 'answer',
                    from: ws.id,
                    sdp
                }, ws);
                break;
            }

            case 'ice-candidate': {
                const { roomId, candidate } = data;
                broadcast(roomId, {
                    type: 'ice-candidate',
                    from: ws.id,
                    candidate
                }, ws);
                break;
            }
        }
    });

    ws.on('close', () => {
        console.log('❌ Client disconnected:', ws.id);

        if (ws.roomId && rooms.has(ws.roomId)) {
            rooms.get(ws.roomId).delete(ws);
            if (rooms.get(ws.roomId).size === 0) {
                rooms.delete(ws.roomId);
            }
        }
    });
});

const PORT = process.env.PORT || 3000;
server.listen(PORT, '0.0.0.0', () => {
    console.log(`🚀 WebSocket signaling server running on ${PORT}`);
});