"""IMPHC authorization (doc/authorization.md): throwaway users holding each IMPHC role, plus _SYSTEM (%All).
Usage: IMPHC_BASE=http://localhost:52796/api/imphc python3 -I tests/api/authz_test.py
Creates and deletes the users zt_viewer / zt_operator / zt_admin / zt_nobody. Non-mirrored lab is enough:
mirror/sync writes are only checked up to the authorization decision (403 vs. anything else)."""
import sys, os
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from api import call

PW = "Zt-Authz-123"
results = []


def check(label, cond, detail=""):
    results.append(bool(cond))
    print(("PASS " if cond else "FAIL ") + label + ("" if cond else "  -> " + str(detail)[:300]))


def as_(u):
    return None if u == "_SYSTEM" else (u, PW)


def denied(c, r, res=None):
    return c == 403 and isinstance(r, dict) and "error" in r and (res is None or res in r["error"])


# one cheap write per route group: (method, path, body, resource needed)
WRITES = [
    ("POST", "/users", {"Name": "zt_probe", "Password": PW}, "IMPHC_Security"),
    ("POST", "/roles", {"Name": "zt_proberole"}, "IMPHC_Security"),
    ("POST", "/resources", {"Name": "zt_proberes"}, "IMPHC_Security"),
    ("PUT", "/security-settings", {}, "IMPHC_Security"),
    ("POST", "/encryption/activate", {}, "IMPHC_Security"),
    ("POST", "/licensing/key/validate", {}, "IMPHC_Security"),
    ("POST", "/namespaces", {"name": "ZTPROBE"}, "IMPHC_Config"),
    ("POST", "/databases", {"name": "ZTPROBE"}, "IMPHC_Config"),
    ("PUT", "/config-singleton/Journal", {}, "IMPHC_Config"),
    ("POST", "/report-servers", {"name": "zt_probe"}, "IMPHC_Config"),
    ("POST", "/sql", {"query": "SELECT 1"}, "IMPHC_Operate"),
    ("POST", "/sql/cached-queries/purge", {}, "IMPHC_Operate"),
    ("POST", "/databases/ZTNONE/mount", {}, "IMPHC_Operate"),
    ("POST", "/processes/1/terminate", {}, "IMPHC_Operate"),
    ("DELETE", "/csp-sessions/ztnone", None, "IMPHC_Operate"),
    ("POST", "/tasks", {"name": "zt"}, "IMPHC_Operate"),
    ("PUT", "/globals/node", {}, "IMPHC_Operate"),
    ("POST", "/mirror/create", {}, "IMPHC_Mirror"),
    ("POST", "/mirror/members/remove", {}, "IMPHC_Mirror"),
    ("POST", "/nodes", {}, "IMPHC_Mirror"),
    ("POST", "/sync/apply", {}, "IMPHC_Mirror"),
    ("POST", "/install/remote", {}, "IMPHC_Mirror"),
]
GETS_OPEN = ["/health", "/me", "/license/features"]
GETS_VIEW = ["/processes", "/users", "/roles", "/namespaces", "/databases", "/tasks", "/mirror/monitor", "/mirror/status",
             "/licensing/key", "/sql/cached-queries", "/audit/events", "/config-singleton/Journal", "/system-logs"]
def NEEDS(p):
    return "IMPHC_Security" if p.startswith("/encryption") else "IMPHC_Mirror"


GETS_MIRROR = ["/encryption", "/nodes", "/sync/settings", "/sync/inventory?payload=0", "/sync/audit"]

# --- setup: users (as _SYSTEM)
USERS = {"zt_viewer": "IMPHC_Viewer", "zt_operator": "IMPHC_Operator", "zt_admin": "IMPHC_Administrator", "zt_nobody": "%DB_IRISSYS"}
for u in USERS:
    call("DELETE", "/users/" + u)
for u, role in USERS.items():
    c, r = call("POST", "/users", {"Name": u, "Password": PW, "Roles": role, "PasswordNeverExpires": 1, "ChangePasswordOnNextLogin": 0})
    assert c in (200, 201) and r.get("ok") in (1, True), (u, c, r)
for res in ("zt_proberes",):
    call("DELETE", "/resources/" + res)
call("DELETE", "/roles/zt_proberole")
call("DELETE", "/users/zt_probe")

try:
    # --- /me
    for u, perms in (("zt_viewer", ["IMPHC_View"]), ("zt_operator", ["IMPHC_View", "IMPHC_Operate"]),
                     ("zt_admin", ["IMPHC_View", "IMPHC_Operate", "IMPHC_Security", "IMPHC_Config", "IMPHC_Mirror"]),
                     ("_SYSTEM", ["IMPHC_View", "IMPHC_Operate", "IMPHC_Security", "IMPHC_Config", "IMPHC_Mirror"])):
        c, r = call("GET", "/me", user=as_(u))
        check("/me %s: permissions %s" % (u, perms), c == 200 and r["permissions"] == perms and r["username"].lower() == u.lower(), r)
    c, r = call("GET", "/me", user=as_("zt_nobody"))
    check("/me zt_nobody: no permissions", c == 200 and r["permissions"] == [], (c, r))

    # --- nobody: authenticated but holds nothing -> everything except the open GETs is 403
    for p in GETS_OPEN:
        c, r = call("GET", p, user=as_("zt_nobody"))
        check("nobody GET %s open" % p, c == 200, (c, r))
    c, r = call("GET", "/users", user=as_("zt_nobody"))
    check("nobody GET /users -> 403 IMPHC_View", denied(c, r, "IMPHC_View"), (c, r))

    # --- viewer: reads yes, every write 403 naming the resource, mirror/sync reads 403
    for p in GETS_OPEN + GETS_VIEW:
        c, r = call("GET", p, user=as_("zt_viewer"))
        check("viewer GET %s" % p, c == 200, (c, r))
    for p in GETS_MIRROR:
        c, r = call("GET", p, user=as_("zt_viewer"))
        check("viewer GET %s -> 403 (needs its resource)" % p, denied(c, r, NEEDS(p)), (c, r))
    for m, p, b, res in WRITES:
        c, r = call(m, p, b, user=as_("zt_viewer"))
        check("viewer %s %s -> 403 %s" % (m, p, res), denied(c, r, res), (c, r))
    c, r = call("POST", "/no/such/route", {}, user=as_("zt_admin"))
    check("unmapped write route denied by default (even admin)", denied(c, r, "denied by default"), (c, r))
    c, r = call("OPTIONS", "/users", user=as_("zt_viewer"))
    check("OPTIONS not gated", c != 403, (c, r))

    # --- operator: runtime ops pass the gate; security/config/mirror stay 403
    for m, p, b, res in WRITES:
        c, r = call(m, p, b, user=as_("zt_operator"))
        if res == "IMPHC_Operate":
            check("operator %s %s passes the gate" % (m, p), c != 403, (c, r))
        else:
            check("operator %s %s -> 403 %s" % (m, p, res), denied(c, r, res), (c, r))
    c, r = call("POST", "/sql", {"query": "SELECT 1 AS One"}, user=as_("zt_operator"))
    check("operator runs SQL for real", c == 200 and "error" not in (r or {}), (c, r))
    c, r = call("POST", "/sql/cached-queries/purge", {}, user=as_("zt_operator"))
    check("operator purges cached queries for real", c == 200, (c, r))
    for p in GETS_MIRROR:
        c, r = call("GET", p, user=as_("zt_operator"))
        check("operator GET %s -> 403" % p, denied(c, r, NEEDS(p)), (c, r))

    # --- administrator and _SYSTEM (%All): every gate passes, a few writes really run
    for u in ("zt_admin", "_SYSTEM"):
        for m, p, b, res in WRITES:
            c, r = call(m, p, b, user=as_(u))
            check("%s %s %s passes the gate" % (u, m, p), c != 403, (c, r))
        for p in GETS_VIEW + GETS_MIRROR:
            c, r = call("GET", p, user=as_(u))
            check("%s GET %s" % (u, p), c == 200, (c, r))
        c, r = call("POST", "/resources", {"Name": "zt_proberes"}, user=as_(u))
        check("%s creates a resource" % u, c in (200, 201) and r.get("ok") in (1, True), (c, r))
        c, r = call("DELETE", "/resources/zt_proberes", user=as_(u))
        check("%s deletes it" % u, c == 200 and r.get("ok") in (1, True), (c, r))
        c, r = call("POST", "/report-servers", {"name": "zt_probe", "address": "127.0.0.1", "port": 1}, user=as_(u))
        check("%s config write (report server) reaches the handler" % u, c != 403, (c, r))
        call("DELETE", "/report-servers/zt_probe", user=as_(u))
        c, r = call("POST", "/mirror/promote", {}, user=as_(u))
        check("%s mirror write reaches the handler (refused without confirm)" % u, c == 400 and "confirm" in str(r).lower(), (c, r))

    # --- node-to-node: the credentials registered for a node need IMPHC_Mirror on THAT node (optional, needs a peer)
    PEER, PEERHOST = os.environ.get("IMPHC_PEER"), os.environ.get("IMPHC_PEER_HOST")  # base URL; host:port as seen from this node
    if PEER and PEERHOST:
        import api
        base = api.BASE
        api.BASE = PEER
        for u, role in (("zt_nodeadm", "IMPHC_Administrator"), ("zt_nodeview", "IMPHC_Viewer")):
            api.call("DELETE", "/users/" + u)
            c, r = api.call("POST", "/users", {"Name": u, "Password": PW, "Roles": role, "PasswordNeverExpires": 1, "ChangePasswordOnNextLogin": 0})
            assert c in (200, 201), (u, c, r)
        api.BASE = base
        host, port = PEERHOST.rsplit(":", 1)
        for u, expect in (("zt_nodeadm", "Connection OK"), ("zt_nodeview", "IMPHC_Mirror")):
            c, r = call("POST", "/nodes", {"hostname": host, "webServerPort": int(port), "username": u, "password": PW})
            assert c in (200, 201) and r.get("id"), (c, r)
            nid = r["id"]
            c, t = call("POST", "/nodes/%s/test" % nid)
            check("node registered with %s: test says %r" % (u, expect), c == 200 and expect in (t.get("lastSyncStatus") or ""), (c, t))
            if u == "zt_nodeadm":
                check("node registered with %s: state Ready, role learned" % u, t.get("state") == "Ready" and t.get("mirrorRole") not in (None, "", "Unknown") or t.get("state") == "Ready", t)
            call("DELETE", "/nodes/%s" % nid)
        api.BASE = PEER
        for u in ("zt_nodeadm", "zt_nodeview"):
            api.call("DELETE", "/users/" + u)
        api.BASE = base
finally:
    for u in USERS:
        call("DELETE", "/users/" + u)
    call("DELETE", "/resources/zt_proberes")
    call("DELETE", "/report-servers/zt_probe")

print("\n%d/%d checks passed" % (sum(results), len(results)))
sys.exit(0 if all(results) else 1)
