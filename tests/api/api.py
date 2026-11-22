"""Tiny IMPHC REST client for smoke tests: python3 -I api.py METHOD PATH [json-body]"""
import base64, json, os, sys, urllib.request, urllib.error


BASE = os.environ.get("IMPHC_BASE", "http://localhost:52773/api/imphc")
AUTH = "Basic " + base64.b64encode(b"_SYSTEM:sys").decode()


def call(method, path, body=None, user=None, headers=None):
    """user = (name, password) to act as someone else than _SYSTEM; headers = extra request headers."""
    data = None if body is None else json.dumps(body).encode()
    auth = AUTH if user is None else "Basic " + base64.b64encode(("%s:%s" % user).encode()).decode()
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Authorization": auth, "Content-Type": "application/json", **(headers or {})})
    try:
        with urllib.request.urlopen(req, timeout=60) as r:
            raw = r.read().decode("utf-8", "replace")
            code = r.status
    except urllib.error.HTTPError as e:
        raw, code = e.read().decode("utf-8", "replace"), e.code
    try:
        return code, json.loads(raw) if raw else None
    except ValueError:
        return code, raw


if __name__ == "__main__":
    m, p = sys.argv[1], sys.argv[2]
    b = json.loads(sys.argv[3]) if len(sys.argv) > 3 else None
    c, r = call(m, p, b)
    print(c, json.dumps(r, indent=1)[:4000] if not isinstance(r, str) else r[:2000])
