"""Mystic 云端中转。

家里电脑上的 mystic_bridge.py 主动连过来（长轮询，只出不进，路由器不用设置），
手机 App 在户外把请求发到这里，中转原样转给那台电脑，再把结果带回来。

两边都带同一个连接密钥（请求头 X-Mystic-Key）。中转只保存密钥的哈希，用它把手机和电脑配成一对；
没有密钥、或者密钥对应的电脑不在线，请求都会被拒绝。
"""

import asyncio
import base64
import hashlib
import os
import secrets
import time

from aiohttp import web

POLL_HOLD = 25          # 电脑一次长轮询最多挂多久（秒）
REPLY_WAIT = 20         # 手机请求最多等电脑回复多久（秒）
ONLINE_GRACE = 45       # 电脑多久没来轮询就算离线（秒）
MAX_BODY = 4 * 1024 * 1024
MIN_KEY_LEN = 24


class Room:
    def __init__(self):
        self.queue: asyncio.Queue = asyncio.Queue()
        self.pending: dict[str, asyncio.Future] = {}
        self.last_seen = 0.0

    @property
    def online(self) -> bool:
        return time.time() - self.last_seen < ONLINE_GRACE


rooms: dict[str, Room] = {}


def room_id(request: web.Request) -> str | None:
    key = request.headers.get("X-Mystic-Key", "").strip()
    if len(key) < MIN_KEY_LEN:
        return None
    return hashlib.sha256(key.encode()).hexdigest()


def err(status: int, msg: str) -> web.Response:
    return web.json_response({"error": msg}, status=status)


async def index(_: web.Request) -> web.Response:
    return web.Response(text="Mystic relay is running.\n")


# ---------- 电脑这一侧 ----------

async def bridge_poll(request: web.Request) -> web.Response:
    rid = room_id(request)
    if not rid:
        return err(401, "缺少连接密钥")
    room = rooms.setdefault(rid, Room())
    room.last_seen = time.time()
    batch = []
    try:
        first = await asyncio.wait_for(room.queue.get(), timeout=POLL_HOLD)
        batch.append(first)
        while not room.queue.empty() and len(batch) < 16:
            batch.append(room.queue.get_nowait())
    except asyncio.TimeoutError:
        pass
    room.last_seen = time.time()
    # 手机那边已经放弃等待的请求就不发了
    batch = [b for b in batch if b["rid"] in room.pending and not room.pending[b["rid"]].done()]
    return web.json_response(batch)


async def bridge_reply(request: web.Request) -> web.Response:
    rid = room_id(request)
    if not rid or rid not in rooms:
        return err(401, "缺少连接密钥")
    room = rooms[rid]
    room.last_seen = time.time()
    data = await request.json()
    fut = room.pending.get(data.get("rid", ""))
    if fut and not fut.done():
        fut.set_result(data)
    return web.json_response({"ok": True})


# ---------- 手机这一侧 ----------

async def phone(request: web.Request) -> web.Response:
    rid = room_id(request)
    if not rid:
        return err(401, "缺少连接码。请在 App 里填电脑上 Mystic 显示的户外连接码。")
    room = rooms.get(rid)
    if not room or not room.online:
        return err(503, "家里电脑不在线（或连接码不对）：电脑开着吗？电脑上的 Mystic 户外连接（mystic_bridge）开着吗？")
    body = await request.read()
    if len(body) > MAX_BODY:
        return err(413, "内容太大")
    req_id = secrets.token_hex(8)
    fut = asyncio.get_running_loop().create_future()
    room.pending[req_id] = fut
    await room.queue.put({
        "rid": req_id,
        "method": request.method,
        "path": request.path,
        "query": request.rel_url.raw_query_string,
        "ctype": request.headers.get("Content-Type", ""),
        "body": base64.b64encode(body).decode(),
    })
    try:
        res = await asyncio.wait_for(fut, timeout=REPLY_WAIT)
    except asyncio.TimeoutError:
        return err(504, "家里电脑没有及时回应，稍后再试。")
    finally:
        room.pending.pop(req_id, None)
    return web.Response(
        status=int(res.get("status", 502)),
        body=base64.b64decode(res.get("body", "")),
        content_type=(res.get("ctype") or "application/json").split(";")[0],
    )


async def cleanup(_app: web.Application):
    async def loop():
        while True:
            await asyncio.sleep(300)
            now = time.time()
            for k in [k for k, r in rooms.items() if now - r.last_seen > 3600 and not r.pending]:
                rooms.pop(k, None)
    task = asyncio.create_task(loop())
    yield
    task.cancel()


def make_app() -> web.Application:
    app = web.Application(client_max_size=MAX_BODY + 1024)
    app.router.add_get("/", index)
    app.router.add_post("/bridge/poll", bridge_poll)
    app.router.add_post("/bridge/reply", bridge_reply)
    app.router.add_route("*", "/api/{tail:.*}", phone)
    app.cleanup_ctx.append(cleanup)
    return app


if __name__ == "__main__":
    web.run_app(make_app(), host="0.0.0.0", port=int(os.environ.get("PORT", "7860")))
