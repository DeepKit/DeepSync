#!/usr/bin/env python3
"""
OmniSync P2P 信令服务器
用于交换 WebRTC/P2P 连接的 SDP 和 ICE 候选信息

部署方式:
1. pip install flask flask-cors
2. python signaling_server.py
3. 默认监听 0.0.0.0:8080

生产环境建议:
- 使用 gunicorn: gunicorn -w 4 -b 0.0.0.0:8080 signaling_server:app
- 配置 nginx 反向代理
- 添加 HTTPS 支持
"""

from flask import Flask, request, jsonify
from flask_cors import CORS
from collections import defaultdict
from threading import Lock
import time
import uuid

app = Flask(__name__)
CORS(app)

# 存储待处理的信令消息
# messages[to_id] = [(from_id, message, timestamp), ...]
messages = defaultdict(list)
messages_lock = Lock()

# 在线用户列表
# users[user_id] = {'last_seen': timestamp, 'info': {...}}
users = {}
users_lock = Lock()

# 消息过期时间（秒）
MESSAGE_EXPIRE_TIME = 60
USER_EXPIRE_TIME = 120


def cleanup_expired():
    """清理过期的消息和用户"""
    now = time.time()
    
    with messages_lock:
        for to_id in list(messages.keys()):
            messages[to_id] = [
                m for m in messages[to_id] 
                if now - m[2] < MESSAGE_EXPIRE_TIME
            ]
            if not messages[to_id]:
                del messages[to_id]
    
    with users_lock:
        for user_id in list(users.keys()):
            if now - users[user_id]['last_seen'] > USER_EXPIRE_TIME:
                del users[user_id]


@app.route('/register', methods=['POST'])
def register():
    """注册/更新用户在线状态"""
    data = request.json
    user_id = data.get('id')
    user_info = data.get('info', {})
    
    if not user_id:
        return jsonify({'error': 'Missing user id'}), 400
    
    with users_lock:
        users[user_id] = {
            'last_seen': time.time(),
            'info': user_info
        }
    
    cleanup_expired()
    return jsonify({'success': True, 'id': user_id})


@app.route('/users', methods=['GET'])
def list_users():
    """获取在线用户列表"""
    cleanup_expired()
    
    with users_lock:
        user_list = [
            {'id': uid, 'info': u['info']} 
            for uid, u in users.items()
        ]
    
    return jsonify({'users': user_list})


@app.route('/signal', methods=['POST'])
def signal():
    """发送信令消息"""
    data = request.json
    from_id = data.get('from')
    to_id = data.get('to')
    message = data.get('message')
    
    if not all([from_id, to_id, message]):
        return jsonify({'error': 'Missing required fields'}), 400
    
    with messages_lock:
        messages[to_id].append((from_id, message, time.time()))
    
    return jsonify({'success': True})


@app.route('/poll', methods=['GET'])
def poll():
    """轮询获取待处理的信令消息"""
    user_id = request.args.get('id')
    
    if not user_id:
        return jsonify({'error': 'Missing user id'}), 400
    
    # 更新用户在线状态
    with users_lock:
        if user_id in users:
            users[user_id]['last_seen'] = time.time()
    
    # 获取消息
    with messages_lock:
        if user_id in messages and messages[user_id]:
            msg = messages[user_id].pop(0)
            return jsonify({
                'from': msg[0],
                'message': msg[1]
            })
    
    return jsonify({})


@app.route('/offer', methods=['POST'])
def create_offer():
    """创建 Offer（发起方调用）"""
    data = request.json
    from_id = data.get('from')
    to_id = data.get('to')
    offer_sdp = data.get('sdp')
    
    if not all([from_id, to_id, offer_sdp]):
        return jsonify({'error': 'Missing required fields'}), 400
    
    # 存储 Offer
    with messages_lock:
        messages[to_id].append((from_id, f'offer:{offer_sdp}', time.time()))
    
    return jsonify({'success': True})


@app.route('/answer', methods=['POST'])
def create_answer():
    """创建 Answer（接收方调用）"""
    data = request.json
    from_id = data.get('from')
    to_id = data.get('to')
    answer_sdp = data.get('sdp')
    
    if not all([from_id, to_id, answer_sdp]):
        return jsonify({'error': 'Missing required fields'}), 400
    
    # 存储 Answer
    with messages_lock:
        messages[to_id].append((from_id, f'answer:{answer_sdp}', time.time()))
    
    return jsonify({'success': True})


@app.route('/candidate', methods=['POST'])
def add_candidate():
    """添加 ICE 候选"""
    data = request.json
    from_id = data.get('from')
    to_id = data.get('to')
    candidate = data.get('candidate')
    
    if not all([from_id, to_id, candidate]):
        return jsonify({'error': 'Missing required fields'}), 400
    
    with messages_lock:
        messages[to_id].append((from_id, f'candidate:{candidate}', time.time()))
    
    return jsonify({'success': True})


@app.route('/health', methods=['GET'])
def health():
    """健康检查"""
    return jsonify({
        'status': 'ok',
        'users_online': len(users),
        'pending_messages': sum(len(m) for m in messages.values())
    })


@app.route('/', methods=['GET'])
def index():
    """首页"""
    return '''
    <html>
    <head><title>OmniSync Signaling Server</title></head>
    <body>
        <h1>OmniSync P2P Signaling Server</h1>
        <p>Status: Running</p>
        <h2>API Endpoints:</h2>
        <ul>
            <li>POST /register - 注册用户</li>
            <li>GET /users - 获取在线用户</li>
            <li>POST /signal - 发送信令消息</li>
            <li>GET /poll?id=xxx - 轮询消息</li>
            <li>POST /offer - 发送 Offer</li>
            <li>POST /answer - 发送 Answer</li>
            <li>POST /candidate - 发送 ICE 候选</li>
            <li>GET /health - 健康检查</li>
        </ul>
    </body>
    </html>
    '''


if __name__ == '__main__':
    print("=" * 50)
    print("OmniSync P2P Signaling Server")
    print("=" * 50)
    print("Listening on http://0.0.0.0:8080")
    print("Press Ctrl+C to stop")
    print("=" * 50)
    app.run(host='0.0.0.0', port=8080, debug=False)
