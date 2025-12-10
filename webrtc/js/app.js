/**
 * OmniSync WebRTC 应用主逻辑
 */

class App {
    constructor() {
        this.signaling = null;
        this.webrtc = new WebRTCManager();
        this.localId = generateId();
        this.mode = null; // 'broadcast' | 'view'
        this.remotePeerId = null;
        
        this.initUI();
        this.initWebRTC();
    }
    
    /**
     * 初始化 UI
     */
    initUI() {
        // 显示本地ID
        document.getElementById('local-id').value = this.localId;
        
        // 模式选择
        document.getElementById('btn-broadcast').onclick = () => this.enterBroadcastMode();
        document.getElementById('btn-view').onclick = () => this.enterViewMode();
        
        // 广播模式
        document.getElementById('btn-start-capture').onclick = () => this.startCapture();
        document.getElementById('btn-stop-broadcast').onclick = () => this.stopBroadcast();
        document.getElementById('btn-back-broadcast').onclick = () => this.backToMain();
        
        // 观看模式
        document.getElementById('btn-connect').onclick = () => this.connectToPeer();
        document.getElementById('btn-disconnect').onclick = () => this.disconnect();
        document.getElementById('btn-back-view').onclick = () => this.backToMain();
        document.getElementById('btn-fullscreen').onclick = () => this.toggleFullscreen();
        document.getElementById('btn-pip').onclick = () => this.togglePiP();
        
        // 检查浏览器支持
        if (!WebRTCManager.isScreenShareSupported()) {
            alert('您的浏览器不支持屏幕共享');
        }
    }
    
    /**
     * 初始化 WebRTC
     */
    initWebRTC() {
        // 远程流回调
        this.webrtc.onRemoteStream = (peerId, stream) => {
            console.log('[App] Remote stream from:', peerId);
            const video = document.getElementById('remote-video');
            video.srcObject = stream;
            document.getElementById('remote-video-container').classList.remove('hidden');
            this.updateStatus('已连接，正在接收画面...', 'success');
        };
        
        // 连接状态回调
        this.webrtc.onConnectionStateChange = (peerId, state) => {
            this.updateConnectionState(state);
            
            if (state === 'connected') {
                if (this.mode === 'view') {
                    this.webrtc.startStats(peerId, (stats) => {
                        document.getElementById('connection-stats').textContent = 
                            `${stats.frameRate}fps | RTT: ${stats.roundTripTime.toFixed(0)}ms`;
                    });
                }
            } else if (state === 'disconnected' || state === 'failed') {
                this.updateStatus('连接断开', 'error');
            }
        };
        
        // 信令回调
        this.webrtc.onNeedSignaling = (peerId, data) => {
            if (this.signaling) {
                this.signaling.sendTo(peerId, data);
            }
        };
    }
    
    /**
     * 连接信令服务器
     */
    connectSignaling() {
        const serverUrl = document.getElementById('signaling-server').value || 'ws://localhost:8080';
        
        this.signaling = new SignalingClient(serverUrl, this.localId);
        
        this.signaling.onConnected = () => {
            console.log('[App] Signaling connected');
            this.updateConnectionState('connected');
        };
        
        this.signaling.onDisconnected = () => {
            console.log('[App] Signaling disconnected');
            this.updateConnectionState('disconnected');
        };
        
        this.signaling.onError = (error) => {
            console.error('[App] Signaling error:', error);
            this.updateStatus('信令服务器连接失败', 'error');
        };
        
        this.signaling.onMessage = (data) => this.handleSignalingMessage(data);
        
        this.signaling.connect();
    }
    
    /**
     * 处理信令消息
     */
    async handleSignalingMessage(data) {
        console.log('[App] Signaling message:', data.type);
        
        switch (data.type) {
            case 'offer':
                // 收到连接请求
                if (this.mode === 'broadcast') {
                    const answer = await this.webrtc.handleOffer(data.from, data.offer);
                    this.signaling.sendTo(data.from, {
                        type: 'answer',
                        answer: answer
                    });
                    this.addViewer(data.from);
                }
                break;
                
            case 'answer':
                // 收到应答
                await this.webrtc.handleAnswer(data.from, data.answer);
                break;
                
            case 'candidate':
                // 收到 ICE 候选
                await this.webrtc.addIceCandidate(data.from, data.candidate);
                break;
                
            case 'bye':
                // 对方断开
                this.webrtc.closeConnection(data.from);
                if (this.mode === 'broadcast') {
                    this.removeViewer(data.from);
                } else {
                    this.updateStatus('对方已断开', 'info');
                }
                break;
        }
    }
    
    /**
     * 进入广播模式
     */
    enterBroadcastMode() {
        this.mode = 'broadcast';
        document.getElementById('mode-select').classList.add('hidden');
        document.getElementById('broadcast-panel').classList.remove('hidden');
        this.connectSignaling();
    }
    
    /**
     * 进入观看模式
     */
    enterViewMode() {
        this.mode = 'view';
        document.getElementById('mode-select').classList.add('hidden');
        document.getElementById('view-panel').classList.remove('hidden');
        this.connectSignaling();
    }
    
    /**
     * 返回主界面
     */
    backToMain() {
        this.stopBroadcast();
        this.disconnect();
        
        document.getElementById('mode-select').classList.remove('hidden');
        document.getElementById('broadcast-panel').classList.add('hidden');
        document.getElementById('view-panel').classList.add('hidden');
        
        this.mode = null;
        
        if (this.signaling) {
            this.signaling.disconnect();
            this.signaling = null;
        }
    }
    
    /**
     * 开始捕获屏幕
     */
    async startCapture() {
        try {
            const withAudio = document.getElementById('share-audio').checked;
            const stream = await this.webrtc.captureScreen(withAudio);
            
            // 显示本地预览
            document.getElementById('local-video').srcObject = stream;
            document.getElementById('broadcast-status').textContent = '正在广播';
            document.getElementById('btn-start-capture').classList.add('hidden');
            document.getElementById('btn-stop-broadcast').classList.remove('hidden');
            
            this.updateStatus('屏幕广播已开始，等待观看者连接...', 'success');
        } catch (e) {
            console.error('[App] Capture error:', e);
            this.updateStatus('无法捕获屏幕: ' + e.message, 'error');
        }
    }
    
    /**
     * 停止广播
     */
    stopBroadcast() {
        this.webrtc.closeAll();
        
        document.getElementById('local-video').srcObject = null;
        document.getElementById('broadcast-status').textContent = '未开始';
        document.getElementById('btn-start-capture').classList.remove('hidden');
        document.getElementById('btn-stop-broadcast').classList.add('hidden');
        document.getElementById('viewers').innerHTML = '';
        document.getElementById('viewer-count').textContent = '0';
    }
    
    /**
     * 连接到广播者
     */
    async connectToPeer() {
        const remoteId = document.getElementById('remote-id').value.trim();
        if (!remoteId) {
            this.updateStatus('请输入广播者ID', 'error');
            return;
        }
        
        this.remotePeerId = remoteId;
        this.updateStatus('正在连接...', 'info');
        
        try {
            const offer = await this.webrtc.createOffer(remoteId);
            this.signaling.sendTo(remoteId, {
                type: 'offer',
                offer: offer
            });
            
            document.getElementById('btn-disconnect').classList.remove('hidden');
        } catch (e) {
            console.error('[App] Connect error:', e);
            this.updateStatus('连接失败: ' + e.message, 'error');
        }
    }
    
    /**
     * 断开连接
     */
    disconnect() {
        if (this.remotePeerId && this.signaling) {
            this.signaling.sendTo(this.remotePeerId, { type: 'bye' });
        }
        
        this.webrtc.closeAll();
        this.remotePeerId = null;
        
        document.getElementById('remote-video').srcObject = null;
        document.getElementById('remote-video-container').classList.add('hidden');
        document.getElementById('btn-disconnect').classList.add('hidden');
        document.getElementById('connection-stats').textContent = '';
        
        this.updateStatus('已断开', 'info');
    }
    
    /**
     * 添加观看者
     */
    addViewer(peerId) {
        const list = document.getElementById('viewers');
        const item = document.createElement('li');
        item.id = 'viewer-' + peerId;
        item.innerHTML = `
            <span>👤 ${peerId}</span>
            <button class="btn-icon" onclick="app.kickViewer('${peerId}')">✕</button>
        `;
        list.appendChild(item);
        this.updateViewerCount();
    }
    
    /**
     * 移除观看者
     */
    removeViewer(peerId) {
        const item = document.getElementById('viewer-' + peerId);
        if (item) item.remove();
        this.updateViewerCount();
    }
    
    /**
     * 踢出观看者
     */
    kickViewer(peerId) {
        this.signaling.sendTo(peerId, { type: 'bye' });
        this.webrtc.closeConnection(peerId);
        this.removeViewer(peerId);
    }
    
    /**
     * 更新观看者数量
     */
    updateViewerCount() {
        const count = document.getElementById('viewers').children.length;
        document.getElementById('viewer-count').textContent = count;
    }
    
    /**
     * 全屏切换
     */
    toggleFullscreen() {
        const video = document.getElementById('remote-video');
        if (document.fullscreenElement) {
            document.exitFullscreen();
        } else {
            video.requestFullscreen();
        }
    }
    
    /**
     * 画中画切换
     */
    async togglePiP() {
        const video = document.getElementById('remote-video');
        try {
            if (document.pictureInPictureElement) {
                await document.exitPictureInPicture();
            } else {
                await video.requestPictureInPicture();
            }
        } catch (e) {
            console.error('[App] PiP error:', e);
        }
    }
    
    /**
     * 更新状态
     */
    updateStatus(message, type = 'info') {
        const status = document.getElementById('view-status');
        status.textContent = message;
        status.className = 'status ' + type;
    }
    
    /**
     * 更新连接状态
     */
    updateConnectionState(state) {
        const el = document.getElementById('connection-state');
        el.className = state;
        
        const stateText = {
            'connected': '已连接',
            'connecting': '连接中...',
            'disconnected': '未连接',
            'failed': '连接失败',
            'checking': '检查中...',
            'new': '新建'
        };
        
        el.textContent = stateText[state] || state;
    }
    
    /**
     * 与 Delphi 通信
     */
    postToDelphi(action, data) {
        if (window.chrome && window.chrome.webview) {
            window.chrome.webview.postMessage(JSON.stringify({ action, data }));
        }
    }
}

// 接收 Delphi 消息
if (window.chrome && window.chrome.webview) {
    window.chrome.webview.addEventListener('message', (event) => {
        const msg = JSON.parse(event.data);
        console.log('[App] Message from Delphi:', msg);
        
        switch (msg.action) {
            case 'setSignalingServer':
                document.getElementById('signaling-server').value = msg.data;
                break;
            case 'setLocalId':
                app.localId = msg.data;
                document.getElementById('local-id').value = msg.data;
                break;
            case 'startBroadcast':
                app.enterBroadcastMode();
                break;
            case 'startView':
                app.enterViewMode();
                break;
        }
    });
}

// 启动应用
const app = new App();
