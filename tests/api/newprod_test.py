"""Enable interoperability in a namespace + create a new production there (throwaway namespace ZTIXNEW, removed at the end)."""
import os, sys, time
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from api import call

passed = failed = 0


def check(name, ok, detail=None):
    global passed, failed
    if ok:
        passed += 1
    else:
        failed += 1
        print("FAIL", name, " ->", detail)


NS = "ZTIXNEW"
call("DELETE", "/namespaces/" + NS); call("DELETE", "/databases/%s?deleteFile=1" % NS)
c, r = call("POST", "/namespaces", {"name": NS, "createDatabase": True}); check("namespace created", c in (200, 201), r)

c, r = call("GET", "/interop/enableable"); check("enableable lists the new namespace, never %SYS", c == 200 and NS in r and "%SYS" not in r, r)
c, r = call("POST", "/interop/enable", {"namespace": "%SYS"}); check("%SYS refused", c == 400 and "%SYS" in r.get("error", ""), (c, r))
c, r = call("POST", "/interop/enable", {"namespace": "ZTNOPE"}); check("unknown namespace 404", c == 404, (c, r))
c, r = call("POST", "/interop/enable", {"namespace": NS}); check("enable", c == 200 and r.get("enabled") and not r.get("already"), (c, r))
c, r = call("POST", "/interop/enable", {"namespace": NS}); check("enable again = already", c == 200 and r.get("already"), (c, r))
c, r = call("GET", "/interop/namespaces"); check("now an interop namespace", c == 200 and NS in [n["name"] for n in r], r)

P = "ZtNew.MainProduction"
c, r = call("POST", "/interop/%s/productions" % NS, {"name": "bad name"}); check("invalid name 400", c == 400, (c, r))
c, r = call("POST", "/interop/%s/productions" % NS, {"name": P, "description": "a <test> & check"}); check("create production", c == 201 and r.get("compiled"), (c, r))
c, r = call("POST", "/interop/%s/productions" % NS, {"name": P}); check("duplicate 400", c == 400 and "exists" in r.get("error", ""), (c, r))
c, r = call("GET", "/interop/%s/productions" % NS); check("listed, stopped", c == 200 and any(p["name"] == P for p in r), r)
c, r = call("GET", "/interop/%s/productions/%s" % (NS, P)); check("config readable, no items, description kept", c == 200 and r.get("items") == [] and r.get("description") == "a <test> & check", r)
c, r = call("POST", "/interop/%s/productions/%s/start" % (NS, P), {"timeout": 10}); check("start accepted", c in (200, 202), (c, r))
state = ""
for _ in range(40):
    time.sleep(1)
    state = next((p["state"] for p in call("GET", "/interop/%s/productions" % NS)[1] if p["name"] == P), "")
    if state == "Running":
        break
check("running", state == "Running", state)
call("POST", "/interop/%s/productions/%s/stop" % (NS, P), {"timeout": 10, "force": True})
for _ in range(40):
    time.sleep(1)
    if next((p["state"] for p in call("GET", "/interop/%s/productions" % NS)[1] if p["name"] == P), "") == "Stopped":
        break

msgs = ""
for t in ("interoperability%20enabled", "POST%20productions"):
    c, a = call("GET", "/audit-log?text=%s&pageSize=50" % t)
    msgs += " ".join(str(x.get("message")) for x in (a.get("rows", []) if isinstance(a, dict) else a))
check("audited", "interoperability enabled in namespace " + NS in msgs and "POST productions" in msgs, msgs[:300])

c, r = call("DELETE", "/namespaces/" + NS); check("cleanup namespace", c == 200, r)
c, r = call("DELETE", "/databases/%s?deleteFile=1" % NS); check("cleanup database", c == 200, r)
# enabling created the namespace's web apps (/csp/healthshare/<ns>...), which deleting the namespace does not remove; with
# mirror config sync on, namespace and apps reached the members too, and sync never deletes there: clean all three nodes
import api, urllib.parse
for base in (api.BASE, "http://localhost:52774/api/hcmp", "http://localhost:52775/api/hcmp"):
    api.BASE = base
    for w in call("GET", "/applications")[1] or []:
        if str(w.get("name", "")).lower().startswith("/csp/healthshare/" + NS.lower()):
            call("DELETE", "/applications/detail?name=" + urllib.parse.quote(w["name"], safe=""))
    for r in call("GET", "/roles")[1] or []:  # %EnsRole_*_<NS>, also created by the enable
        if r["name"].startswith("%EnsRole_") and r["name"].endswith("_" + NS):
            call("DELETE", "/roles/" + urllib.parse.quote(r["name"], safe=""))
    call("DELETE", "/namespaces/" + NS); call("DELETE", "/databases/%s?deleteFile=1" % NS)
print("%d/%d passed" % (passed, passed + failed))
