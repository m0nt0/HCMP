"""M18 phase 1 (Interoperability) API tests against the tests/fixtures/HCMPDemo production.
Usage: HCMP_CONTAINER=hcmp-interop bash tests/fixtures/load-interop-demo.sh
       HCMP_BASE=http://localhost:52786/api/hcmp python3 -I tests/api/interop_test.py
Leaves the production stopped. Creates/deletes the user zt_ixviewer. Unlicensed gating (403 "not licensed") cannot be provoked on a
licensed lab: it is the single Util.Licensed() check in %ZHCMP.Portal.Interop.Util:Enter/Namespaces (same bit as /license/features)."""
import os, sys, time
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from api import call

NS, PROD, PW = "HCMPDEMO", "HCMPDemo.Production", "Zt-Interop-123"
B = "/interop/" + NS
results = []


def check(label, cond, detail=""):
    results.append(bool(cond))
    print(("PASS " if cond else "FAIL ") + label + ("" if cond else "  -> " + str(detail)[:300]))


def wait(fn, timeout=60, step=2):
    end = time.time() + timeout
    while time.time() < end:
        v = fn()
        if v:
            return v
        time.sleep(step)
    return None


def prod():
    c, r = call("GET", B + "/productions")
    return next((p for p in r if p["name"] == PROD), None) if c == 200 else None


def state():
    p = prod()
    return p and p["state"]


def settled():
    p = prod()
    return p and p["action"].get("state") != "running" and p


# --- licence + namespaces
c, r = call("GET", "/license/features")
check("interoperability licensed", c == 200 and r["features"]["interoperability"] is True, r)
c, r = call("GET", "/interop/namespaces")
names = [n["name"] for n in r] if c == 200 else []
check("namespaces: HCMPDEMO listed, only interop-enabled ones (not %SYS)", NS in names and "%SYS" not in names, r)
c, r = call("GET", "/interop/NOPE/productions")
check("unknown namespace -> 404", c == 404 and "not found" in r["error"], (c, r))
c, r = call("GET", "/interop/%25SYS/queues")
check("non-interop namespace -> 404", c == 404, (c, r))
c, r = call("GET", B + "/productions/No.Such.Production")
check("unknown production (config) -> 404", c == 404, (c, r))
c, r = call("POST", B + "/productions/No.Such.Production/start", {})
check("unknown production (start) -> 404", c == 404, (c, r))
c, r = call("GET", B + "/messages/999999999")
check("unknown message -> 404", c == 404, (c, r))
c, r = call("POST", B + "/productions/" + PROD + "/explode", {})
check("unknown action -> 400", c == 400, (c, r))

# --- clean start state
if state() == "Suspended":  # an earlier force-stop kept queued messages: resume, then stop cleanly
    call("POST", B + "/productions/%s/start" % PROD, {})
    wait(lambda: state() == "Running")
    time.sleep(10)  # let the jobs and the queued messages drain, else the stop suspends again
if state() in ("Running", "Troubled"):
    call("POST", B + "/productions/%s/stop" % PROD, {})
    wait(lambda: state() == "Stopped")
c, r = call("GET", B + "/productions")
p = prod()
check("production list: fixture production Stopped", c == 200 and p and p["state"] == "Stopped" and p["stateCode"] == 2, p)
c, r = call("POST", B + "/productions/%s/stop" % PROD, {})
check("stop while stopped -> 400", c == 400, (c, r))
c, r = call("POST", B + "/productions/%s/update" % PROD, {})
check("update while stopped -> 400", c == 400, (c, r))
c, r = call("POST", B + "/productions/%s/recover" % PROD, {})
check("recover while not troubled -> 400", c == 400, (c, r))
c, r = call("GET", B + "/productions/" + PROD)
check("config (stopped): 4 items, all status stopped", c == 200 and len(r["items"]) == 4 and {i["status"] for i in r["items"]} == {"stopped"}, r)

# --- start (background job, polled)
c, r = call("POST", B + "/productions/%s/start" % PROD, {})
check("start -> 202 accepted", c == 202 and r.get("accepted") == 1, (c, r))
check("status becomes Running", wait(lambda: state() == "Running", 90), prod())
p = settled()
check("start action reports done", p and p["action"].get("action") == "start" and p["action"].get("state") == "done", p)
c, r = call("POST", B + "/productions/%s/start" % PROD, {})
check("start while running -> 400", c == 400, (c, r))

# --- configuration
c, r = call("GET", B + "/productions/" + PROD)
items = {i["name"]: i for i in r["items"]} if c == 200 else {}
check("config: services/processes/operations typed", items.get("Generator", {}).get("type") == "service" and items.get("Router", {}).get("type") == "process"
      and items.get("FileOut", {}).get("type") == "operation" and items.get("BadOut", {}).get("type") == "operation", items)
check("config: running items show jobs and status running", all(i["status"] == "running" and i["jobs"] >= 1 for i in items.values()), items)
check("config: adapter + settings", items["Generator"]["adapter"] == "Ens.InboundAdapter" and
      {"target": "Adapter", "name": "CallInterval", "value": "5"} in items["Generator"]["settings"] and items["FileOut"]["poolSize"] == 1, items.get("Generator"))

# --- messages appear (service generates one every 5 s; every third one also hits BadOut which fails)
def msgs(q=""):
    c, r = call("GET", B + "/messages?pageSize=50" + q)
    return r if c == 200 else None


m = wait(lambda: (lambda r: r if r and r["total"] >= 4 else None)(msgs()), 40)
check("messages appear (>= 4)", m, m)
check("message rows carry source/target/status", m and all(k in m["rows"][0] for k in ("id", "source", "target", "status", "timeCreated", "sessionId")), m and m["rows"][0])
g = msgs("&source=Generator")
check("filter by source", g and g["rows"] and all(r["source"] == "Generator" for r in g["rows"]) and g["total"] <= m["total"] + 5, g)
t = msgs("&target=FileOut")
check("filter by target", t and t["rows"] and all(r["target"] == "FileOut" for r in t["rows"]), t)
err = wait(lambda: (lambda r: r if r and r["rows"] else None)(msgs("&status=Error")), 40)
check("filter by status=Error finds the failing BadOut delivery", err and all(r["status"] == "Error" for r in err["rows"]) and any(r["target"] == "BadOut" for r in err["rows"]), err)
one = m["rows"][0]
s = msgs("&session=" + str(one["sessionId"]))
check("filter by session", s and s["rows"] and all(str(r["sessionId"]) == str(one["sessionId"]) for r in s["rows"]), s)
tr = msgs("&from=2000-01-01T00:00:00.000Z&to=2000-01-02T00:00:00.000Z")
check("time range filter (year 2000 -> none)", tr and tr["total"] == 0, tr)
tr = msgs("&from=2000-01-01T00:00:00.000Z")
check("time range filter (since 2000 -> all)", tr and tr["total"] >= m["total"], tr)
p1, p2 = msgs("&page=1"), call("GET", B + "/messages?pageSize=2&page=2")[1]
check("paging: pageSize 2, page 2 differs from page 1", p2["pageSize"] == 2 and p2["page"] == 2 and p2["rows"][0]["id"] != p1["rows"][0]["id"] and len(p2["rows"]) == 2, p2)
c, r = call("GET", B + "/messages?from=x%27%20OR%201=1--&session=abc")
check("hostile filter values are harmless (200, no SQL error)", c == 200 and "rows" in r, (c, r))

# --- detail + trace
bad = next(r for r in err["rows"] if r["target"] == "BadOut")
c, d = call("GET", "%s/messages/%s" % (B, bad["id"]))
check("detail: header + body property list", c == 200 and d["header"]["target"] == "BadOut" and d["body"]["kind"] in ("properties", "xml") and
      any(x["name"] == "Text" and x["value"].startswith("demo message") for x in d["body"]["properties"]), d)
check("detail: body xml", "<Text>demo message" in d["body"]["xml"] or d["body"]["kind"] == "properties", d["body"])
ids = [x["id"] for x in d["trace"]]
check("trace: the whole session, ordered by id, Generator -> Router -> FileOut/BadOut",
      c == 200 and len(ids) >= 3 and ids == sorted(ids, key=int) and [x["source"] for x in d["trace"]][:2] == ["Generator", "Router"] and
      {"FileOut", "BadOut"} <= {x["target"] for x in d["trace"]}, d["trace"])

# --- resend
before = msgs()["total"]
c, r = call("POST", "%s/messages/%s/resend" % (B, bad["id"]), {})
check("resend: new message id", c == 200 and r.get("resent") == 1 and r.get("newId"), (c, r))
c, d2 = call("GET", "%s/messages/%s" % (B, r["newId"]))
check("resent message exists, same target and body class", c == 200 and d2["header"]["target"] == "BadOut" and d2["header"]["bodyClass"] == d["header"]["bodyClass"], (c, d2))

# --- event log
lg = wait(lambda: (lambda c, r: r if c == 200 and r["total"] else None)(*call("GET", B + "/log?type=Error")), 30)
check("event log: Error entries incl. the BadOut failure", lg and any("always fails" in x["text"] and x["source"] == "BadOut" and x["type"] == "Error" for x in lg["rows"]), lg)
c, r = call("GET", B + "/log?type=Info&pageSize=5")
check("event log: Info entries, paged", c == 200 and r["total"] >= 1 and len(r["rows"]) <= 5 and all(x["type"] == "Info" for x in r["rows"]), (c, str(r)[:200]))
c, r = call("GET", B + "/log?type=Error,Warning&text=always%20fails&source=BadOut")
check("event log: text + source filters", c == 200 and r["total"] >= 1 and all(x["source"] == "BadOut" for x in r["rows"]), (c, r))
c, r = call("GET", B + "/log?type=Error&page=2&pageSize=1")
check("event log: page 2", c == 200 and r["page"] == 2 and len(r["rows"]) <= 1, (c, r))

# --- queues, jobs, rules, DTLs
c, q = call("GET", B + "/queues")
qn = {x["name"]: x for x in q} if c == 200 else {}
check("queues: item queues with counts", {"Router", "FileOut", "BadOut"} <= set(qn) and all(isinstance(x["count"], int) for x in qn.values()), q)
c, j = call("GET", B + "/jobs")
jn = {x["configName"] for x in j} if c == 200 else set()
check("jobs: one per item, alive", {"Generator", "Router", "FileOut", "BadOut"} <= jn and all(x["state"] == "Alive" for x in j), j)
c, r = call("GET", B + "/rules")
check("rules list (fixture rule, product rules hidden)", c == 200 and [x["name"] for x in r] == ["HCMPDemo.Rule"] and r[0]["lastModified"].endswith("Z"), (c, r))
c, r = call("GET", B + "/dtls")
check("DTL list (fixture transform)", c == 200 and [x["name"] for x in r] == ["HCMPDemo.Xform"], (c, r))
c, r = call("GET", B + "/dtls?system=1")
check("DTL list system=1 includes product transforms", c == 200 and len(r) > 1, (c, len(r) if isinstance(r, list) else r))

# --- per-item disable/enable
call("POST", B + "/productions/%s/items/enabled" % PROD, {"item": "BadOut", "enabled": 1})  # a failed earlier run may have left it disabled
c, r = call("POST", B + "/productions/%s/items/enabled" % PROD, {"item": "BadOut", "enabled": 0})
check("disable BadOut", c == 200 and r["enabled"] == 0, (c, r))
c, r = call("GET", B + "/productions/" + PROD)
bo = next(i for i in r["items"] if i["name"] == "BadOut")
check("BadOut now disabled", bo["enabled"] == 0 and bo["status"] == "disabled", bo)
c, r = call("POST", B + "/productions/%s/items/enabled" % PROD, {"item": "BadOut", "enabled": 1})
check("re-enable BadOut", c == 200 and r["enabled"] == 1, (c, r))
c, r = call("POST", B + "/productions/%s/items/enabled" % PROD, {"item": "NoSuchItem", "enabled": 1})
check("unknown item -> 404", c == 404, (c, r))
check("BadOut running again", wait(lambda: next((i for i in call("GET", B + "/productions/" + PROD)[1]["items"] if i["name"] == "BadOut"), {}).get("status") == "running", 40))

# --- permissions: viewer reads, cannot control
call("DELETE", "/users/zt_ixviewer")
c, r = call("POST", "/users", {"Name": "zt_ixviewer", "Password": PW, "Roles": "HCMP_Viewer", "PasswordNeverExpires": 1, "ChangePasswordOnNextLogin": 0})
assert c in (200, 201), (c, r)
V = ("zt_ixviewer", PW)
try:
    c, r = call("GET", B + "/messages?pageSize=1", user=V)
    check("viewer can read messages", c == 200 and r["total"] > 0, (c, r))
    c, r = call("GET", B + "/productions", user=V)
    check("viewer can read productions", c == 200, (c, r))
    c, r = call("GET", "%s/messages/%s" % (B, one["id"]), user=V)
    check("viewer cannot open a message body -> 403 HCMP_Messages", c == 403 and "HCMP_Messages" in r["error"], (c, r))
    call("DELETE", "/users/zt_ixop")
    call("POST", "/users", {"Name": "zt_ixop", "Password": PW, "Roles": "HCMP_Operator", "PasswordNeverExpires": 1, "ChangePasswordOnNextLogin": 0})
    c, r = call("GET", "%s/messages/%s" % (B, one["id"]), user=("zt_ixop", PW))
    check("operator opens the message body (HCMP_Messages)", c == 200 and "body" in r, (c, str(r)[:200]))
    call("DELETE", "/users/zt_ixop")
    for verb in ("start", "stop", "update", "recover"):
        c, r = call("POST", "%s/productions/%s/%s" % (B, PROD, verb), {}, user=V)
        check("viewer %s -> 403 HCMP_Operate" % verb, c == 403 and "HCMP_Operate" in r["error"], (c, r))
    c, r = call("POST", "%s/messages/%s/resend" % (B, one["id"]), {}, user=V)
    check("viewer resend -> 403", c == 403, (c, r))
    c, r = call("POST", B + "/productions/%s/items/enabled" % PROD, {"item": "BadOut", "enabled": 0}, user=V)
    check("viewer item disable -> 403", c == 403, (c, r))
    check("production still running after viewer attempts", state() == "Running", prod())
finally:
    call("DELETE", "/users/zt_ixviewer")

# --- update (no pending change: still accepted) then stop
c, r = call("POST", B + "/productions/%s/update" % PROD, {})
check("update running production -> 202", c == 202, (c, r))
p = wait(settled, 60)
check("update done", p and p["action"].get("action") == "update" and p["action"].get("state") == "done" and p["state"] == "Running", p)
c, r = call("POST", B + "/productions/%s/stop" % PROD, {})
check("stop -> 202", c == 202, (c, r))
check("status becomes Stopped", wait(lambda: state() == "Stopped", 90), prod())
p = settled()
check("stop action reports done", p and p["action"].get("action") == "stop" and p["action"].get("state") == "done", p)
c, r = call("GET", B + "/jobs")
check("no item jobs left after stop", c == 200 and not ({"Generator", "Router", "FileOut", "BadOut"} & {x["configName"] for x in r}), r)

print("\n%d/%d passed" % (sum(results), len(results)))
sys.exit(0 if all(results) else 1)
