/**
 * DeepSync 信令客户�? * 支持 WebSocket �?HTTP 轮询两种模式
 */

class SignalingClient {
    constructor(serverUrl, localId) {
        this.serverUrl = serverUrl;
        this.localId = localId;
        this.ws = null;
        this.connected = false;
        this.useWebSocket = true;
        this.pollInterval = null;
        
        // 事件回调
        this.onMessage = null;
        this.onConnected = null;
        this.onDisconnected = null;
        this.onError = null;
        this.onPeerList = null;
    }
    
    /**
     * 连接到信令服务器
     */
    connect() {
        if (this.serverUrl.startsWith('ws://') || this.serverUrl.startsWith('wss://')) {
            this.connectWebSocket();
        } else {
            this.connectHTTP();
        }
    }
    
    /**
     * WebSocket 连接
     */
    connectWebSocket() {
        try {
            this.ws = new WebSocket(this.serverUrl);
            
            this.ws.onopen = () => {
                console.log('[Signaling] WebSocket connected');
                this.connected = true;
                
                // 注册自己
                this.send({
                    type: 'register',
                    id: this.localId
                });
                
                if (this.onConnected) this.onConnected();
            };
            
            this.ws.onmessage = (event) => {
                try {
                    const data = JSON.parse(event.data);
                    this.handleMessage(data);
                } catch (e) {
                    console.error('[Signaling] Parse error:', e);
                }
            };
            
            this.ws.onerror = (error) => {
                console.error('[Signaling] WebSocket error:', error);
                if (this.onError) this.onError(error);
            };
            
            this.ws.onclose = () => {
                console.log('[Signaling] WebSocket closed');
                this.connected = false;
                if (this.onDisconnected) this.onDisconnected();
            };
        } catch (e) {
            console.error('[Signaling] Connect error:', e);
            if (this.onError) this.onError(e);
        }
    }
    
    /**
     * HTTP 轮询模式
     */
    connectHTTP() {
        this.useWebSocket = false;
        
        // 注册
        fetch(`${this.serverUrl}/register`, {
            method: 'POST',
            headers: { 'Content-Type': 'application/json' },
            body: JSON.stringify({ id: this.localId })
        }).then(res => {
            if (res.ok) {
                this.connected = true;
                if (this.onConnected) this.onConnected();
                this.startPolling();
            }
        }).catch(e => {
            if (this.onError) this.onError(e);
        });
    }
    
    /**
     * 开始轮�?     */
    startPolling() {
        this.pollInterval = setInterval(() => {
            fetch(`${this.serverUrl}/poll?id=${this.localId}`)
                .then(res => res.json())
                .then(data => {
                    if (data.from && data.message) {
                        this.handleMessage({
                            from: data.from,
                            ...JSON.parse(data.message)
                        });
                    }
                })
                .catch(() => {});
        }, 1000);
    }
    
    /**
     * 停止轮询
     */
    stopPolling() {
        if (this.pollInterval) {
            clearInterval(this.pollInterval);
            this.pollInterval = null;
        }
    }
    
    /**
     * 处理收到的消�?     */
    handleMessage(data) {
        console.log('[Signaling] Received:', data.type || 'message');
        
        switch (data.type) {
            case 'peer-list':
                if (this.onPeerList) this.onPeerList(data.peers);
                break;
            case 'offer':
            case 'answer':
            case 'candidate':
            case 'bye':
                if (this.onMessage) this.onMessage(data);
                break;
            default:
                if (this.onMessage) this.onMessage(data);
        }
    }
    
    /**
     * 发送消�?     */
    send(data) {
        if (this.useWebSocket && this.ws && this.ws.readyState === WebSocket.OPEN) {
            this.ws.send(JSON.stringify(data));
        } else if (!this.useWebSocket) {
            fetch(`${this.serverUrl}/signal`, {
                method: 'POST',
                headers: { 'Content-Type': 'application/json' },
                body: JSON.stringify({
                    from: this.localId,
                    to: data.to,
                    message: JSON.stringify(data)
                })
            }).catch(e => console.error('[Signaling] Send error:', e));
        }
    }
    
    /**
     * 发送给指定对等�?     */
    sendTo(peerId, data) {
        this.send({
            ...data,
            from: this.localId,
            to: peerId
        });
    }
    
    /**
     * 断开连接
     */
    disconnect() {
        this.stopPolling();
        if (this.ws) {
            this.ws.close();
            this.ws = null;
        }
        this.connected = false;
    }
    
    /**
     * 获取在线用户列表
     */
    getPeerList() {
        if (this.useWebSocket) {
            this.send({ type: 'get-peers' });
        } else {
            fetch(`${this.serverUrl}/users`)
                .then(res => res.json())
                .then(data => {
                    if (this.onPeerList) this.onPeerList(data.users);
                })
                .catch(() => {});
        }
    }
}

// 生成随机ID
function generateId() {
    return 'omni-' + Math.random().toString(36).substr(2, 8);
}

// 导出
window.SignalingClient = SignalingClient;
window.generateId = generateId;
