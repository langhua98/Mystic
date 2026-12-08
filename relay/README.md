---
title: Mystic Relay
emoji: 🔁
colorFrom: yellow
colorTo: red
sdk: docker
app_port: 7860
pinned: false
---

# Mystic 云端中转

让 iPhone 在户外也能遥控家里电脑上的 Mystic。家里电脑运行 `desktop/mystic_bridge.py` 主动连到这里，
手机把请求发到这里，中转原样转过去。中转不保存任何对话内容，只保存连接密钥的哈希用来配对。

部署：把本目录（relay.py、requirements.txt、Dockerfile、README.md）上传到一个 Docker 类型的
Hugging Face Space 即可，地址形如 `https://用户名-mystic-relay.hf.space`。
也可以放到任何能跑 Python 的服务器上：`pip install aiohttp && python relay.py`（默认端口 7860，用 PORT 改），
但前面要套 https。
