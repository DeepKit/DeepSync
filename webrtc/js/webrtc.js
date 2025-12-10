/**
 * OmniSync WebRTC 封装
 */

class WebRTCManager {
    constructor() {
        this.localStream = null;
        this.peerConnections = new Map(); // peerId -> RTCPeerConnection
        this.dataChannels = new Map();
        
        // ICE 服务器配置
        this.iceServers = [
            { urls: 'stun:stun.l.google.com:19302' },
            { urls: 'stun:stun1.l.google.com:19302' },
            { urls: 'stun:stun.stunprotocol.org:3478' }
        ];
        
        // 事件回调
        this.onRemoteStream = null;
        this.onConnectionStateChange = null;
        this.onDataChannelMessage = null;
        this.onStats = null;
        this.onNeedSignaling = null;
        
        // 统计
        this.statsInterval = null;
    }
    
    /**
     * 捕获屏幕
     */
    async captureScreen(withAudio = true) {
        try {
            const constraints = {
                video: {
                    cursor: 'always',
                    displaySurface: 'monitor'
                },
                audio: withAudio ? {
                    echoCancellation: true,
                    noiseSuppression: true
                } : false
            };
            
            this.localStream = await navigator.mediaDevices.getDisplayMedia(constraints);
            
            // 监听停止共享
            this.localStream.getVideoTracks()[0].onended = () => {
                console.log('[WebRTC] Screen sharing stopped');
                this.stopCapture();
            };
            
            return this.localStream;
        } catch (e) {
            console.error('[WebRTC] Capture error:', e);
            throw e;
        }
    }
    
    /**
     * 停止捕获
     */
    stopCapture() {
        if (this.localStream) {
            this.localStream.getTracks().forEach(track => track.stop());
            this.localStream = null;
        }
    }
    
    /**
     * 创建对等连接
     */
    createPeerConnection(peerId, isInitiator = false) {
        const config = {
            iceServers: this.iceServers,
            iceCandidatePoolSize: 10
        };
        
        const pc = new RTCPeerConnection(config);
        this.peerConnections.set(peerId, pc);
        
        // ICE 候选
        pc.onicecandidate = (event) => {
            if (event.candidate) {
                console.log('[WebRTC] ICE candidate:', event.candidate.type);
                if (this.onNeedSignaling) {
                    this.onNeedSignaling(peerId, {
                        type: 'candidate',
                        candidate: event.candidate
                    });
                }
            }
        };
        
        // ICE 连接状态
        pc.oniceconnectionstatechange = () => {
            console.log('[WebRTC] ICE state:', pc.iceConnectionState);
            if (this.onConnectionStateChange) {
                this.onConnectionStateChange(peerId, pc.iceConnectionState);
            }
        };
        
        // 连接状态
        pc.onconnectionstatechange = () => {
            console.log('[WebRTC] Connection state:', pc.connectionState);
        };
        
        // 远程流
        pc.ontrack = (event) => {
            console.log('[WebRTC] Remote track received');
            if (this.onRemoteStream) {
                this.onRemoteStream(peerId, event.streams[0]);
            }
        };
        
        // 数据通道 (接收方)
        pc.ondatachannel = (event) => {
            this.setupDataChannel(peerId, event.channel);
        };
        
        // 如果是发起方，添加本地流
        if (isInitiator && this.localStream) {
            this.localStream.getTracks().forEach(track => {
                pc.addTrack(track, this.localStream);
            });
            
            // 创建数据通道
            const dc = pc.createDataChannel('control');
            this.setupDataChannel(peerId, dc);
        }
        
        return pc;
    }
    
    /**
     * 设置数据通道
     */
    setupDataChannel(peerId, channel) {
        this.dataChannels.set(peerId, channel);
        
        channel.onopen = () => {
            console.log('[WebRTC] Data channel open');
        };
        
        channel.onmessage = (event) => {
            if (this.onDataChannelMessage) {
                this.onDataChannelMessage(peerId, event.data);
            }
        };
        
        channel.onclose = () => {
            console.log('[WebRTC] Data channel closed');
        };
    }
    
    /**
     * 创建 Offer
     */
    async createOffer(peerId) {
        let pc = this.peerConnections.get(peerId);
        if (!pc) {
            pc = this.createPeerConnection(peerId, true);
        }
        
        const offer = await pc.createOffer({
            offerToReceiveAudio: true,
            offerToReceiveVideo: true
        });
        
        await pc.setLocalDescription(offer);
        
        return offer;
    }
    
    /**
     * 处理 Offer，创建 Answer
     */
    async handleOffer(peerId, offer) {
        let pc = this.peerConnections.get(peerId);
        if (!pc) {
            pc = this.createPeerConnection(peerId, false);
        }
        
        await pc.setRemoteDescription(new RTCSessionDescription(offer));
        
        const answer = await pc.createAnswer();
        await pc.setLocalDescription(answer);
        
        return answer;
    }
    
    /**
     * 处理 Answer
     */
    async handleAnswer(peerId, answer) {
        const pc = this.peerConnections.get(peerId);
        if (pc) {
            await pc.setRemoteDescription(new RTCSessionDescription(answer));
        }
    }
    
    /**
     * 添加 ICE 候选
     */
    async addIceCandidate(peerId, candidate) {
        const pc = this.peerConnections.get(peerId);
        if (pc) {
            try {
                await pc.addIceCandidate(new RTCIceCandidate(candidate));
            } catch (e) {
                console.error('[WebRTC] Add ICE candidate error:', e);
            }
        }
    }
    
    /**
     * 关闭指定连接
     */
    closeConnection(peerId) {
        const pc = this.peerConnections.get(peerId);
        if (pc) {
            pc.close();
            this.peerConnections.delete(peerId);
        }
        
        const dc = this.dataChannels.get(peerId);
        if (dc) {
            dc.close();
            this.dataChannels.delete(dc);
        }
    }
    
    /**
     * 关闭所有连接
     */
    closeAll() {
        this.stopCapture();
        this.stopStats();
        
        this.peerConnections.forEach((pc, peerId) => {
            pc.close();
        });
        this.peerConnections.clear();
        
        this.dataChannels.forEach(dc => dc.close());
        this.dataChannels.clear();
    }
    
    /**
     * 发送数据
     */
    sendData(peerId, data) {
        const dc = this.dataChannels.get(peerId);
        if (dc && dc.readyState === 'open') {
            dc.send(data);
        }
    }
    
    /**
     * 开始统计
     */
    startStats(peerId, callback) {
        this.statsInterval = setInterval(async () => {
            const pc = this.peerConnections.get(peerId);
            if (!pc) return;
            
            const stats = await pc.getStats();
            let result = {
                bitrate: 0,
                packetsLost: 0,
                roundTripTime: 0,
                frameRate: 0
            };
            
            stats.forEach(report => {
                if (report.type === 'outbound-rtp' && report.kind === 'video') {
                    result.bytesSent = report.bytesSent;
                    result.frameRate = report.framesPerSecond || 0;
                }
                if (report.type === 'inbound-rtp' && report.kind === 'video') {
                    result.bytesReceived = report.bytesReceived;
                    result.packetsLost = report.packetsLost || 0;
                    result.frameRate = report.framesPerSecond || 0;
                }
                if (report.type === 'candidate-pair' && report.state === 'succeeded') {
                    result.roundTripTime = report.currentRoundTripTime * 1000 || 0;
                }
            });
            
            if (callback) callback(result);
            if (this.onStats) this.onStats(peerId, result);
        }, 1000);
    }
    
    /**
     * 停止统计
     */
    stopStats() {
        if (this.statsInterval) {
            clearInterval(this.statsInterval);
            this.statsInterval = null;
        }
    }
    
    /**
     * 获取连接数量
     */
    getConnectionCount() {
        return this.peerConnections.size;
    }
    
    /**
     * 检查是否支持屏幕共享
     */
    static isScreenShareSupported() {
        return !!(navigator.mediaDevices && navigator.mediaDevices.getDisplayMedia);
    }
}

// 导出
window.WebRTCManager = WebRTCManager;
