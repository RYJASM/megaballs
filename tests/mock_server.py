"""Local stand-in for the YouTube Data API and a Discord webhook. mock_server.py PORT [clock skew in seconds]"""
import sys, json, time, threading
from http.server import ThreadingHTTPServer, BaseHTTPRequestHandler
from urllib.parse import urlparse, parse_qs
PORT, SKEW = int(sys.argv[1]), float(sys.argv[2]) if len(sys.argv) > 2 else 0.0
polls, last_hook = 0, None
now = lambda off=0: time.strftime("%Y-%m-%dT%H:%M:%S.123456+00:00", time.gmtime(time.time() + SKEW + off))
def msg(n, text, off=0, **who):
    return {"kind": "youtube#liveChatMessage", "id": f"m{n}{text}", "snippet": {"type": "textMessageEvent", "publishedAt": now(off), "displayMessage": text},
            "authorDetails": {"channelId": f"UCviewer{n:016d}", "displayName": f"@Viewer{n}", "isChatOwner": False, "isChatModerator": False, "isChatSponsor": False, **who}}
class H(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    def date_time_string(self, timestamp=None): return time.strftime("%a, %d %b %Y %H:%M:%S GMT", time.gmtime(time.time() + SKEW))
    def log_message(self, *a): pass
    def out(self, code, obj=None):
        b = b"" if obj is None else json.dumps(obj).encode()
        self.send_response(code); self.send_header("Content-Type", "application/json"); self.send_header("Content-Length", str(len(b))); self.end_headers(); self.wfile.write(b)
    def do_GET(self):
        global polls
        u = urlparse(self.path); q = {k: v[0] for k, v in parse_qs(u.query).items()}
        if u.path == "/hook/last": return self.out(200, last_hook)
        key = self.headers.get("X-Goog-Api-Key")
        if "key" in q or not key: return self.out(400, {"error": {"code": 400, "errors": [{"reason": "badRequest"}]}})
        if key == "no-quota": return self.out(403, {"error": {"code": 403, "errors": [{"reason": "quotaExceeded"}]}})
        if u.path == "/channels": return self.out(200, {"items": [{"contentDetails": {"relatedPlaylists": {"uploads": "UUx"}}}]} if q.get("forHandle") == "@streamer" else {"pageInfo": {"totalResults": 0}})
        if u.path == "/playlistItems": return self.out(200, {"items": [{"contentDetails": {"videoId": v}} for v in ("oldvideo001", "livestream1")]})
        if u.path == "/videos": return self.out(200, {"items": [{"id": "oldvideo001"}, {"id": "livestream1", "liveStreamingDetails": {"activeLiveChatId": "CHAT"}}]})
        if u.path == "/liveChat/messages":
            polls += 1
            page = {1: [msg(1, "!play", -600), msg(2, "hello"), msg(3, "!play")], 2: [msg(4, "!PLAY please", isChatSponsor=True), msg(3, "!play"), msg(5, "!player")],
                    3: [msg(n, "!play") for n in range(100, 1100)]}.get(polls, [])
            if polls > 1 and q.get("pageToken") != f"P{polls - 1}": return self.out(400, {"error": {"errors": [{"reason": "pageTokenInvalid"}]}})
            return self.out(200, {"pollingIntervalMillis": 1500, "nextPageToken": f"P{polls}", "items": page})
        self.out(404, {})
    def do_POST(self):
        global last_hook
        body = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        if self.path != "/hook": return self.out(404, {"message": "Unknown Webhook"})
        last_hook = body; self.out(204)
s = ThreadingHTTPServer(("127.0.0.1", PORT), H)
threading.Timer(60, s.shutdown).start()
s.serve_forever()
