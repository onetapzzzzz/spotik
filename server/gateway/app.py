"""Spotik gateway: auth + raw PCM audio over WebSocket + proxy to go-librespot."""
import asyncio
import fcntl
import json
import hmac
import os
import stat
import threading
import time
from dataclasses import dataclass, field
from urllib.parse import urlparse

import httpx
import websockets
from fastapi import FastAPI, HTTPException, Request, Response, WebSocket, WebSocketDisconnect

USERS_FILE = os.environ.get("USERS_FILE", "/app/users.json")

RATE, CHANNELS, SAMPLE_BYTES = 44100, 2, 2
FRAME = CHANNELS * SAMPLE_BYTES
BYTES_PER_SEC = RATE * FRAME
CHUNK_MS = 100  # big, rare WebSocket frames: far fewer cellular-radio wakeups on the phone
CHUNK = BYTES_PER_SEC * CHUNK_MS // 1000
F_SETPIPE_SZ = 1031
PIPE_BYTES = 65536  # ~370 ms of slack so go-librespot can ride out scheduling hiccups
CLIENT_QUEUE_CHUNKS = 12  # ~1.2 s; slower clients drop oldest audio instead of lagging

DRAIN_ACTIONS = {"play", "pause", "next", "prev", "seek", "stop"}

app = FastAPI(title="spotik-gateway")


@dataclass
class User:
    name: str
    token: str
    librespot: str  # http://host:port of this user's go-librespot
    pipe: str  # fifo with this user's PCM
    clients: set = field(default_factory=set)
    drain: bool = False  # set after seek/skip/pause: discard stale audio still sitting in the fifo
    http: httpx.AsyncClient | None = None


users: list[User] = []
web_http = httpx.AsyncClient(base_url="https://api.spotify.com", timeout=15)


def load_users() -> None:
    for u in json.load(open(USERS_FILE)):
        user = User(u["name"], u["token"], u["librespot"], u["pipe"])
        user.http = httpx.AsyncClient(base_url=user.librespot, timeout=15)
        users.append(user)


def find_user(token: str | None) -> User | None:
    """Constant-time lookup of the user owning this token."""
    found = None
    for u in users:
        if token and hmac.compare_digest(token, u.token):
            found = u
    return found


def bearer(request: Request) -> str | None:
    h = request.headers.get("authorization", "")
    return h[7:] if h.lower().startswith("bearer ") else None


def broadcast(user: User, data: bytes) -> None:
    for q in list(user.clients):
        if q.full():
            q.get_nowait()
        q.put_nowait(data)


def clear_queues(user: User) -> None:
    for q in list(user.clients):
        while not q.empty():
            q.get_nowait()


def ensure_fifo(path: str) -> None:
    os.makedirs(os.path.dirname(path), exist_ok=True)
    if not os.path.exists(path):
        os.mkfifo(path, 0o666)
    elif not stat.S_ISFIFO(os.stat(path).st_mode):
        raise RuntimeError(f"{path} exists and is not a fifo")


def pump(user: User, loop: asyncio.AbstractEventLoop) -> None:
    """Read PCM from the fifo at real-time pace.

    Pacing makes the fifo back-pressure go-librespot so it never decodes ahead of
    the pipe size; on seek/skip/pause the gateway asks us to drain what is queued.
    """
    fd = os.open(user.pipe, os.O_RDWR | os.O_NONBLOCK)  # RDWR: never sees EOF, never blocks
    try:
        fcntl.fcntl(fd, F_SETPIPE_SZ, PIPE_BYTES)
    except OSError:
        pass
    rest = b""
    deadline = time.monotonic()
    while True:
        if user.drain:
            user.drain = False
            loop.call_soon_threadsafe(clear_queues, user)
            rest = b""
            try:
                while os.read(fd, 65536):
                    pass
            except BlockingIOError:
                pass
        try:
            data = rest + os.read(fd, CHUNK)
        except BlockingIOError:
            data = rest
        cut = len(data) - len(data) % FRAME
        data, rest = data[:cut], data[cut:]
        now = time.monotonic()
        if not data:
            deadline = now
            time.sleep(0.004)
            continue
        loop.call_soon_threadsafe(broadcast, user, data)
        deadline = max(deadline, now - 0.1) + len(data) / BYTES_PER_SEC
        if deadline > now:
            time.sleep(deadline - now)


@app.on_event("startup")
async def startup() -> None:
    load_users()
    loop = asyncio.get_running_loop()
    for u in users:
        ensure_fifo(u.pipe)
        threading.Thread(target=pump, args=(u, loop), daemon=True).start()


@app.get("/health")
async def health() -> dict:
    return {"ok": True, "users": {u.name: len(u.clients) for u in users}}


@app.websocket("/audio")
async def audio(ws: WebSocket) -> None:
    user = find_user(ws.query_params.get("token"))
    if not user:
        await ws.close(code=4401)
        return
    await ws.accept()
    await ws.send_json({"format": "s16le", "rate": RATE, "channels": CHANNELS, "chunk_ms": CHUNK_MS})
    q: asyncio.Queue = asyncio.Queue(maxsize=CLIENT_QUEUE_CHUNKS)
    user.clients.add(q)
    try:
        while True:
            await ws.send_bytes(await q.get())
    except (WebSocketDisconnect, RuntimeError):
        pass
    finally:
        user.clients.discard(q)


@app.websocket("/events")
async def events(ws: WebSocket) -> None:
    """Relay go-librespot player events (track changes, play/pause, seek...)."""
    user = find_user(ws.query_params.get("token"))
    if not user:
        await ws.close(code=4401)
        return
    await ws.accept()
    upstream_url = user.librespot.replace("http", "ws", 1) + "/events"
    try:
        async with websockets.connect(upstream_url) as up:
            async def down() -> None:
                async for msg in up:
                    await ws.send_text(msg if isinstance(msg, str) else msg.decode())

            task = asyncio.create_task(down())
            try:
                while not task.done():
                    await asyncio.wait_for(ws.receive_text(), timeout=1)
            except asyncio.TimeoutError:
                pass
            finally:
                task.cancel()
    except (WebSocketDisconnect, OSError, RuntimeError):
        pass


@app.api_route("/api/{path:path}", methods=["GET", "POST", "PUT", "DELETE", "PATCH"])
async def proxy(path: str, request: Request) -> Response:
    """Authenticated passthrough to go-librespot: /api/status, /api/player/*, /api/web-api/*."""
    user = find_user(bearer(request))
    if not user:
        raise HTTPException(401, "bad token")
    try:
        r = await user.http.request(
            request.method, "/" + path,
            params=request.query_params, content=await request.body(),
            headers={"content-type": request.headers.get("content-type", "application/json")},
        )
    except httpx.HTTPError as e:
        raise HTTPException(502, f"librespot unreachable: {e}")
    if path.startswith("player/") and path.split("/")[1] in DRAIN_ACTIONS and r.status_code < 300:
        # go-librespot keeps writing the old position for a moment, so drain twice
        user.drain = True
        asyncio.get_running_loop().call_later(0.25, setattr, user, "drain", True)
    return Response(r.content, r.status_code, media_type=r.headers.get("content-type"))


@app.get("/web/{path:path}")
async def web_api(path: str, request: Request) -> Response:
    """Spotify Web API called from the server (so it works regardless of the phone's VPN)
    with the access token of this user's librespot session. Retries once on 429."""
    user = find_user(bearer(request))
    if not user:
        raise HTTPException(401, "bad token")
    for attempt in range(2):
        t = await user.http.post("/token")
        if t.status_code != 200:
            raise HTTPException(503, "librespot has no active session")
        r = await web_http.get(
            "/" + path, params=request.query_params,
            headers={"Authorization": "Bearer " + t.json()["token"]},
        )
        if r.status_code != 429 or attempt:
            break
        await asyncio.sleep(min(float(r.headers.get("retry-after", 2)), 5))
    return Response(r.content, r.status_code, media_type=r.headers.get("content-type"),
                    headers={k: v for k, v in r.headers.items() if k.lower() == "retry-after"})


IMG_HOSTS = ("scdn.co", "spotifycdn.com", "spotifycdn.net")
img_http = httpx.AsyncClient(timeout=15, follow_redirects=False)


@app.get("/img")
async def image(u: str, request: Request) -> Response:
    """Cover art through the server (only Spotify CDN hosts), so it works regardless of the phone's VPN."""
    if not find_user(bearer(request)):
        raise HTTPException(401, "bad token")
    parsed = urlparse(u)
    host = parsed.hostname or ""
    if parsed.scheme != "https" or not any(host == h or host.endswith("." + h) for h in IMG_HOSTS):
        raise HTTPException(400, "host not allowed")
    r = await img_http.get(u)
    return Response(r.content, r.status_code, media_type=r.headers.get("content-type"),
                    headers={"Cache-Control": "public, max-age=86400"})
