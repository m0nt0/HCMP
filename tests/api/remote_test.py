"""Instance proxy /remote/:id/<path> (doc/authorization.md "Remote instances"): needs the lab, primary :52773 and node2 :52774
(reached from the primary as hcmp-webgateway2:80, override HCMP_NODE2_HOST). Usage: python3 -I tests/api/remote_test.py
Creates and deletes users zt_rview (on both instances), zt_ronly1 (primary only) and one node registration."""
import sys, os
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import api
from api import call

PW = "Zt-Remote-123"
HOST2 = os.environ.get("HCMP_NODE2_HOST", "hcmp-webgateway2")
REMOTE2 = os.environ.get("HCMP_BACKUP", "http://localhost:52774/api/hcmp")
PRIMARY = api.BASE
results = []


def check(label, cond, detail=""):
    results.append(bool(cond))
    print(("PASS " if cond else "FAIL ") + label + ("" if cond else "  -> " + str(detail)[:300]))


def on(base, fn, *a, **k):
    old, api.BASE = api.BASE, base
    try:
        return fn(*a, **k)
    finally:
        api.BASE = old


def mkuser(name, role):
    c, r = call("POST", "/users", {"Name": name, "Password": PW, "Roles": role, "PasswordNeverExpires": 1, "ChangePasswordOnNextLogin": 0})
    assert c in (200, 201), (name, c, r)


for u in ("zt_rview", "zt_ronly1"):
    call("DELETE", "/users/" + u)
    on(REMOTE2, call, "DELETE", "/users/" + u)
on(REMOTE2, call, "DELETE", "/resources/zt_rres")
for n in call("GET", "/nodes")[1]:
    if n["hostname"] == HOST2:
        call("DELETE", "/nodes/" + n["id"])
mkuser("zt_rview", "HCMP_Viewer")
on(REMOTE2, mkuser, "zt_rview", "HCMP_Viewer")
mkuser("zt_ronly1", "HCMP_Viewer")
VIEW, ONLY1 = ("zt_rview", PW), ("zt_ronly1", PW)
nid = None
try:
    # registry: no service credentials needed, optional display name, a Viewer cannot register
    c, r = call("POST", "/nodes", {"hostname": HOST2, "webServerPort": 80, "displayName": "Node 2"}, user=VIEW)
    check("Viewer cannot register an instance (403)", c == 403, (c, r))
    c, r = call("POST", "/nodes", {"hostname": HOST2, "webServerPort": 80, "displayName": "Node 2"})
    nid = r.get("id") if isinstance(r, dict) else None
    check("register instance without credentials", c == 201 and nid and r["displayName"] == "Node 2" and r["hasPassword"] in (0, False), (c, r))
    R = "/remote/%s" % nid

    c, r = call("GET", R + "/health")
    check("proxy GET /health as _SYSTEM", c == 200 and r.get("status") == "ok", (c, r))
    c, r = call("GET", R + "/me")
    check("proxy /me carries the caller's identity", c == 200 and r["username"] == "_SYSTEM", (c, r))
    c, r = call("POST", "/nodes/%s/test" % nid)
    check("Test works through the caller's identity (no stored credentials)", c == 200 and r.get("ok") in (1, True), (c, r))
    c, r = call("GET", R + "/databases?x=1")
    check("query string forwarded", c == 200 and isinstance(r, list) and len(r) > 0, (c, r))

    # a harmless write on the remote
    c, r = call("POST", R + "/resources", {"Name": "zt_rres"})
    check("proxy write: create resource on the remote", c in (200, 201) and r.get("ok") in (1, True), (c, r))
    c, r = on(REMOTE2, call, "GET", "/resources")
    check("...and it exists on the remote only", any(x.get("name") == "zt_rres" for x in r) and
          not any(x.get("name") == "zt_rres" for x in call("GET", "/resources")[1]), c)
    c, r = call("DELETE", R + "/resources/zt_rres")
    check("proxy write: delete it", c == 200 and r.get("ok") in (1, True), (c, r))
    c, r = call("POST", R + "/no/such/route", {})
    check("remote rejection passes through (403 default-deny)", c == 403 and "denied by default" in str(r), (c, r))

    # same username on both, Viewer only
    c, r = call("GET", R + "/me", user=VIEW)
    check("viewer: GET works on the remote as that user", c == 200 and r["username"].lower() == "zt_rview" and r["permissions"] == ["HCMP_View"], (c, r))
    c, r = call("POST", R + "/resources", {"Name": "zt_rres"}, user=VIEW)
    check("viewer: write gets 403 from the remote", c == 403 and "Requires" in str(r), (c, r))
    # user that exists only on the primary
    c, r = call("GET", R + "/me", user=ONLY1)
    check("user missing on the remote: 401 passed through", c == 401, (c, r))
    c, r = call("GET", "/me", user=ONLY1)
    check("...while locally fine", c == 200, (c, r))
    # per-instance login: the account of THAT instance travels in X-HCMP-Remote-Authorization, the local login stays
    import base64
    remote_login = lambda u, p: {"X-HCMP-Remote-Authorization": "Basic " + base64.b64encode(("%s:%s" % (u, p)).encode()).decode()}
    c, r = call("GET", R + "/me", user=ONLY1, headers=remote_login("_SYSTEM", "sys"))
    check("per-instance login: a local-only user reaches the remote as the remote account", c == 200 and r.get("username") == "_SYSTEM", (c, r))
    c, r = call("GET", R + "/me", user=ONLY1, headers=remote_login("_SYSTEM", "wrong"))
    check("per-instance login with a wrong password: 401 from the remote", c == 401, (c, r))
    c, r = call("GET", R + "/me", user=("nouser", "x"), headers=remote_login("_SYSTEM", "sys"))
    check("a valid remote login never replaces the LOCAL login (local auth still required)", c == 401, (c, r))
    c, r = call("GET", R + "/health", user=("nouser", "x"))
    check("unknown local user: 401", c == 401, (c, r))

    # rejected paths (no SSRF / traversal)
    for label, p in (("dot-dot", "/a/../../x"), ("encoded dot-dot", "/a/%2e%2e/x"), ("double encoded", "/a/%252e%252e/x"),
                     ("backslash", "/a/..%5cx"), ("absolute URL", "/http://evil.example/x"), ("scheme in path", "/x/http://evil.example"),
                     ("protocol-relative", "//evil.example/x"), ("another hop", "/remote/1/health"), ("CRLF", "/x%0d%0aHost:evil"),
                     ("at-sign host", "/@evil.example/x")):
        c, r = call("GET", R + p)
        check("path rejected: %s" % label, c in (400, 404) and not (isinstance(r, dict) and r.get("status") == "ok"), (c, r))
    c, r = call("GET", "/remote/99999/health")
    check("unknown instance -> 404", c == 404, (c, r))
    c, r = call("GET", "/remote/abc/health")
    check("non-numeric instance -> 404", c == 404, (c, r))

    # audit: a local line for the write (user, node, method, path, status), none for reads
    c, r = call("POST", "/sql", {"namespace": "%SYS", "query": "SELECT Actor, Message, TargetNode FROM %ZHCMP_Data.AuditLog WHERE Category = 'remote' ORDER BY ID DESC"})
    flat = str(r)
    check("local audit line for the write", c == 200 and "POST /resources -> " in flat and HOST2 in flat and "_SYSTEM" in flat, (c, flat[:200]))
    check("no audit line for reads, no credentials in it", "GET /health" not in flat and "Basic" not in flat and PW not in flat, flat[:200])
    # one host, two instances on different web ports (e.g. two IRIS on one server): both registrable, exact dupes not
    c1, a = call("POST", "/nodes", {"hostname": "zt-samehost", "webServerPort": 57001})
    c2, b = call("POST", "/nodes", {"hostname": "zt-samehost", "webServerPort": 57002})
    c3, d = call("POST", "/nodes", {"hostname": "zt-samehost", "webServerPort": 57001})
    check("same host, different ports: both registered", c1 in (200, 201) and c2 in (200, 201), (c1, a, c2, b))
    check("same host and port twice: refused with a clear message", c3 >= 400 and "already registered" in str(d), (c3, d))
    for x in (a, b):
        if isinstance(x, dict) and x.get("id"):
            call("DELETE", "/nodes/%s" % x["id"])
    c, r = call("GET", "/nodes")
    check("node projection never exposes credentials", c == 200 and all("password" not in str(n).lower().replace("haspassword", "") for n in r), r)
finally:
    if nid:
        call("DELETE", "/nodes/" + nid)
    for u in ("zt_rview", "zt_ronly1"):
        call("DELETE", "/users/" + u)
    on(REMOTE2, call, "DELETE", "/users/zt_rview")
    on(REMOTE2, call, "DELETE", "/resources/zt_rres")

print("%d/%d passed" % (sum(results), len(results)))
sys.exit(0 if all(results) else 1)
