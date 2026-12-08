"""Mystic 户外连接（在家里电脑上运行）。

它主动连到云端中转，把手机在户外发来的请求转给本机的 Mystic（默认 http://127.0.0.1:8765），
再把结果送回去。只往外连，路由器不用做端口映射。只用 Python 自带的库，不用装任何东西。

用法：
    python mystic_bridge.py --relay https://你的中转地址

第一次运行会生成一个连接密钥（存在 ~/.mystic/remote_key），并打印「户外连接码」，
把它填到 iPhone App 的「户外连接码」里即可。想作废旧的连接码：加 --new-key 重新生成。
"""

import argparse
import base64
import json
import secrets
import sys
import threading
import time
import urllib.error
import urllib.request
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

KEY_FILE = Path.home() / ".mystic" / "remote_key"
CONFIG_FILE = Path.home() / ".mystic" / "remote_relay"


def load_key(renew: bool) -> str:
    if KEY_FILE.exists() and not renew:
        key = KEY_FILE.read_text().strip()
        if len(key) >= 24:
            return key
    key = secrets.token_urlsafe(24)
    KEY_FILE.parent.mkdir(parents=True, exist_ok=True)
    KEY_FILE.write_text(key)
    try:
        KEY_FILE.chmod(0o600)
    except OSError:
        pass
    return key


class Bridge:
    def __init__(self, relay: str, local: str, key: str):
        self.relay = relay.rstrip("/")
        self.local = local.rstrip("/")
        self.key = key
        self.pool = ThreadPoolExecutor(max_workers=8)
        self.stop = threading.Event()

    def _relay(self, path: str, body: bytes | None, timeout: float):
        req = urllib.request.Request(
            self.relay + path, data=body or b"", method="POST",
            headers={"X-Mystic-Key": self.key, "Content-Type": "application/json",
                     "User-Agent": "mystic-bridge"},
        )
        with urllib.request.urlopen(req, timeout=timeout) as r:
            return json.loads(r.read() or b"null")

    def _forward(self, job: dict):
        url = self.local + job["path"] + (("?" + job["query"]) if job.get("query") else "")
        body = base64.b64decode(job.get("body") or "")
        req = urllib.request.Request(url, data=body if job["method"] != "GET" else None, method=job["method"])
        if job.get("ctype"):
            req.add_header("Content-Type", job["ctype"])
        try:
            with urllib.request.urlopen(req, timeout=18) as r:
                status, data, ctype = r.status, r.read(), r.headers.get("Content-Type", "")
        except urllib.error.HTTPError as e:
            status, data, ctype = e.code, e.read(), e.headers.get("Content-Type", "")
        except Exception as e:  # 本机 Mystic 没开
            status, ctype = 502, "application/json"
            data = json.dumps({"error": f"电脑上的 Mystic 没开或没响应（{e.__class__.__name__}）"},
                              ensure_ascii=False).encode()
        reply = {"rid": job["rid"], "status": status, "ctype": ctype,
                 "body": base64.b64encode(data).decode()}
        try:
            self._relay("/bridge/reply", json.dumps(reply).encode(), timeout=15)
        except Exception as e:
            print(f"[bridge] 回传结果失败：{e}", file=sys.stderr, flush=True)

    def run(self):
        backoff = 1
        announced = False
        while not self.stop.is_set():
            try:
                if not announced:  # 先快速确认中转能连上（长轮询要挂 25 秒才返回）
                    urllib.request.urlopen(self.relay + "/", timeout=10).read()
                    print("[bridge] 已连上中转，手机在户外可以用了。", flush=True)
                    announced = True
                jobs = self._relay("/bridge/poll", None, timeout=40) or []
                backoff = 1
                for job in jobs:
                    self.pool.submit(self._forward, job)
            except Exception as e:
                announced = False
                print(f"[bridge] 连不上中转（{e}），{backoff} 秒后重试", file=sys.stderr, flush=True)
                self.stop.wait(backoff)
                backoff = min(backoff * 2, 30)


def main():
    ap = argparse.ArgumentParser(description="Mystic 户外连接")
    ap.add_argument("--relay", help="云端中转地址，比如 https://xxx.hf.space（记住后下次可省略）")
    ap.add_argument("--local", default="http://127.0.0.1:8765", help="本机 Mystic 地址")
    ap.add_argument("--new-key", action="store_true", help="重新生成连接密钥，旧连接码作废")
    args = ap.parse_args()

    relay = args.relay or (CONFIG_FILE.read_text().strip() if CONFIG_FILE.exists() else "")
    if not relay:
        ap.error("第一次运行要用 --relay 指定中转地址")
    if not relay.startswith("https://") and not relay.startswith("http://127.") \
            and not relay.startswith("http://localhost"):
        ap.error("中转地址必须是 https:// 开头，否则连接码会被明文传输")
    CONFIG_FILE.parent.mkdir(parents=True, exist_ok=True)
    CONFIG_FILE.write_text(relay)

    key = load_key(args.new_key)
    code = f"{relay.rstrip('/')}#{key}"
    print("=" * 60, flush=True)
    print("户外连接码（填到 iPhone App 里，别发给别人）：", flush=True)
    print(code, flush=True)
    print("=" * 60, flush=True)
    Bridge(relay, args.local, key).run()


if __name__ == "__main__":
    try:
        main()
    except KeyboardInterrupt:
        pass
