"""M18 phase 2 (Interoperability editing + operational tools) API tests against the tests/fixtures/HCMPDemo production.
Usage: HCMP_CONTAINER=hcmp-interop bash tests/fixtures/load-interop-demo.sh
       HCMP_CONTAINER=hcmp-interop HCMP_BASE=http://localhost:52786/api/hcmp python3 -I tests/api/interop2_test.py
Needs `docker exec` on HCMP_CONTAINER (default hcmp-interop) to make Suspended messages (HCMPDemo.Util). Starts the production if needed,
leaves it stopped, and purges ALL messages/log of HCMPDEMO at the end (keepDays=0). Creates/deletes the users zt_i2viewer/operator/admin.
Edits the production class (items ZtOp/ZtOp2 are added and removed again; the production settings are restored)."""
import json, os, subprocess, sys, time
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from api import call

NS, PROD, PW = "HCMPDEMO", "HCMPDemo.Production", "Zt-Interop2-123"
B = "/interop/" + NS
CFG = "%s/config/%s" % (B, PROD)
CONTAINER = os.environ.get("HCMP_CONTAINER", "hcmp-interop")
results = []


def check(label, cond, detail=""):
    results.append(bool(cond))
    print(("PASS " if cond else "FAIL ") + label + ("" if cond else "  -> " + str(detail)[:400]))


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


def items():
    c, r = call("GET", "%s/productions/%s" % (B, PROD))
    return {i["name"]: i for i in r["items"]} if c == 200 else {}


def update_production():
    c, r = call("POST", "%s/productions/%s/update" % (B, PROD), {})
    assert c == 202, (c, r)
    time.sleep(1)
    p = wait(settled, 90)
    return p and p["action"].get("state") == "done"


def fixture(expr):
    """Run an ObjectScript expression in HCMPDEMO inside the container; returns the last non-empty output line."""
    out = subprocess.run(["docker", "exec", "-i", CONTAINER, "iris", "session", "iris", "-U", NS], input='write "ID:"_%s,!\nhalt\n' % expr,
                         capture_output=True, text=True, timeout=60).stdout
    return next((l.split("ID:", 1)[1].strip() for l in out.splitlines() if l.startswith("ID:")), "")


def class_source():
    c, r = call("GET", "/classes/detail?namespace=%s&name=%s.cls" % (NS, PROD))
    return r["source"] if c == 200 else ""


# --- start state: production running (the editing is applied with "update production")
if state() == "Suspended":
    call("POST", "%s/productions/%s/start" % (B, PROD), {})
    wait(lambda: state() == "Running")
if state() != "Running":
    call("POST", "%s/productions/%s/start" % (B, PROD), {})
    wait(lambda: state() == "Running", 90)
check("production running", state() == "Running", prod())
for name in ("ZtOp", "ZtOp2"):  # leftovers of an aborted run
    call("DELETE", "%s/items/%s" % (CFG, name))

# =====================================================================================================  1. production editing
c, r = call("GET", "%s/classes/operation" % CFG)
names = {x["name"]: x for x in r} if c == 200 else {}
check("classes: operations list has HCMPDemo.FileOp (adapter shown) and product classes", "HCMPDemo.FileOp" in names and names["HCMPDemo.FileOp"]["adapter"] == "EnsLib.File.OutboundAdapter" and "EnsLib.File.PassthroughOperation" in names, str(r)[:200])
c, r = call("GET", "%s/classes/service" % CFG)
check("classes: services list has HCMPDemo.Service", c == 200 and any(x["name"] == "HCMPDemo.Service" for x in r), (c, str(r)[:200]))
c, r = call("GET", "%s/classes/process" % CFG)
check("classes: processes list has HCMPDemo.Router", c == 200 and any(x["name"] == "HCMPDemo.Router" for x in r), (c, str(r)[:200]))
c, r = call("GET", "%s/classes/banana" % CFG)
check("classes: unknown type -> 400", c == 400, (c, r))

c, r = call("GET", "%s/items/FileOut" % CFG)
meta = {(s["target"], s["name"]): s for s in r["settings"]} if c == 200 else {}
check("item detail: core fields + typed settings metadata (adapter FilePath overridden, Overwrite is boolean, OpenTimeout numeric with min)",
      c == 200 and r["type"] == "operation" and r["adapterClass"] == "EnsLib.File.OutboundAdapter" and r["poolSize"] == 1
      and meta[("Adapter", "FilePath")]["overridden"] == 1 and meta[("Adapter", "FilePath")]["value"] == "/tmp/hcmpdemo/"
      and "Boolean" in meta[("Adapter", "Overwrite")]["type"] and meta[("Adapter", "OpenTimeout")]["min"] != ""
      and meta[("Adapter", "Overwrite")]["description"] and ("Host", "FailureTimeout") in meta, (c, str(r)[:300]))
c, r = call("GET", "%s/items/Nope" % CFG)
check("item detail unknown item -> 404", c == 404, (c, r))
c, r = call("GET", "%s/settings" % CFG)
pmeta = {s["name"]: s for s in r["settings"]} if c == 200 else {}
check("production settings: core fields + ShutdownTimeout/UpdateTimeout metadata", c == 200 and r["actorPoolSize"] == 1 and r["testingEnabled"] == 1 and "ShutdownTimeout" in pmeta and pmeta["ShutdownTimeout"]["max"] != "", (c, str(r)[:300]))
orig_desc = r["description"] if c == 200 else ""

# add
before = class_source()
c, r = call("POST", "%s/items" % CFG, {"name": "ZtOp", "className": "HCMPDemo.FileOp", "category": "zt", "comment": "added by the test", "poolSize": 1})
check("add operation ZtOp -> 201", c == 201 and r["name"] == "ZtOp", (c, r))
it = items().get("ZtOp", {})
check("added item is listed, disabled by default, typed operation", it.get("type") == "operation" and it.get("enabled") == 0 and it.get("category") == "zt" and it.get("comment") == "added by the test", it)
check("production class XData now contains ZtOp (SaveToClass)", 'Name="ZtOp"' in class_source() and 'Name="ZtOp"' not in before, class_source()[-600:])
c, r = call("POST", "%s/items" % CFG, {"name": "ZtOp", "className": "HCMPDemo.FileOp"})
check("add duplicate name -> 400", c == 400 and "already exists" in r["error"], (c, r))
c, r = call("POST", "%s/items" % CFG, {"name": "ZtBad", "className": "Ens.Request"})
check("add with a non-host class -> 400", c == 400, (c, r))
c, r = call("POST", "%s/items" % CFG, {"name": "ZtBad", "className": "No.Such.Class"})
check("add with unknown class -> 400", c == 400, (c, r))
c, r = call("POST", "%s/items" % CFG, {"className": "HCMPDemo.FileOp"})
check("add without a name -> 400", c == 400, (c, r))
c, r = call("POST", "%s/items" % CFG, {"name": "bad,name;", "className": "HCMPDemo.FileOp"})
check("add with illegal characters in the name -> 400", c == 400, (c, r))
c, r = call("POST", "/interop/%s/config/No.Such.Prod/items" % NS, {"name": "x", "className": "HCMPDemo.FileOp"})
check("add to unknown production -> 404", c == 404, (c, r))

# edit
c, r = call("PUT", "%s/items/ZtOp" % CFG, {"poolSize": 2, "comment": "edited", "category": "zt,edit", "enabled": 1, "logTraceEvents": 1,
                                             "settings": [{"target": "Adapter", "name": "FilePath", "value": "/tmp/hcmpdemo-zt/"}, {"target": "Adapter", "name": "Overwrite", "value": "1"},
                                                          {"target": "Host", "name": "FailureTimeout", "value": "7"}]})
check("edit item: pool size, comment, category, enabled, settings", c == 200 and r.get("saved") == 1, (c, r))
c, r = call("GET", "%s/items/ZtOp" % CFG)
m = {(s["target"], s["name"]): s for s in r["settings"]} if c == 200 else {}
check("edit persisted (core fields)", c == 200 and r["poolSize"] == 2 and r["comment"] == "edited" and r["category"] == "zt,edit" and r["enabled"] == 1 and r["logTraceEvents"] == 1, r)
check("edit persisted (settings overridden, others untouched)", m[("Adapter", "FilePath")]["value"] == "/tmp/hcmpdemo-zt/" and m[("Adapter", "FilePath")]["overridden"] == 1 and
      str(m[("Adapter", "Overwrite")]["value"]) == "1" and str(m[("Host", "FailureTimeout")]["value"]) == "7" and m[("Adapter", "Charset")]["overridden"] == 0, str(m)[:300])
check("class XData carries the edit", 'FilePath">/tmp/hcmpdemo-zt/' in class_source() and 'PoolSize="2"' in class_source(), class_source()[-800:])
c, r = call("PUT", "%s/items/ZtOp" % CFG, {"settings": [{"target": "Adapter", "name": "FilePath", "value": ""}, {"target": "Adapter", "name": "Overwrite", "value": ""}]})
c, r2 = call("GET", "%s/items/ZtOp" % CFG)
m = {(s["target"], s["name"]): s for s in r2["settings"]} if c == 200 else {}
check("empty value drops the override (default applies again)", m[("Adapter", "FilePath")]["overridden"] == 0 and m[("Adapter", "Overwrite")]["overridden"] == 0 and m[("Host", "FailureTimeout")]["overridden"] == 1, str(m)[:200])
c, r = call("PUT", "%s/items/ZtOp" % CFG, {"settings": [{"target": "Adapter", "name": "FilePath", "value": "/tmp/hcmpdemo-zt/"}]})
for label, body in (("pool size not a number", {"poolSize": "many"}), ("unknown setting", {"settings": [{"target": "Host", "name": "NoSuchSetting", "value": "1"}]}),
                    ("non-numeric number setting", {"settings": [{"target": "Host", "name": "FailureTimeout", "value": "abc"}]}),
                    ("number below min", {"settings": [{"target": "Adapter", "name": "OpenTimeout", "value": "-5"}]}),
                    ("boolean not 0/1", {"settings": [{"target": "Adapter", "name": "Overwrite", "value": "maybe"}]})):
    c, r = call("PUT", "%s/items/ZtOp" % CFG, body)
    check("edit rejects: " + label + " -> 400", c == 400, (c, r))
c, r = call("PUT", "%s/items/Nope" % CFG, {"comment": "x"})
check("edit unknown item -> 404", c == 404, (c, r))
check("a rejected edit changed nothing", items().get("ZtOp", {}).get("comment") == "edited", items().get("ZtOp"))

# clone
c, r = call("POST", "%s/items/ZtOp/clone" % CFG, {"name": "ZtOp2"})
check("clone ZtOp -> ZtOp2 (201)", c == 201 and r["name"] == "ZtOp2", (c, r))
c, r = call("GET", "%s/items/ZtOp2" % CFG)
check("clone: same class and settings, starts disabled", c == 200 and r["className"] == "HCMPDemo.FileOp" and r["enabled"] == 0 and r["poolSize"] == 2 and
      any(s["name"] == "FilePath" and s["value"] == "/tmp/hcmpdemo-zt/" and s["overridden"] for s in r["settings"]), (c, str(r)[:200]))
c, r = call("POST", "%s/items/ZtOp/clone" % CFG, {"name": "ZtOp2"})
check("clone onto an existing name -> 400", c == 400, (c, r))
c, r = call("POST", "%s/items/Nope/clone" % CFG, {"name": "ZtOp3"})
check("clone unknown item -> 404", c == 404, (c, r))

# production settings
c, r = call("PUT", "%s/settings" % CFG, {"description": "edited by the test", "settings": [{"name": "ShutdownTimeout", "value": "99"}]})
check("edit production settings", c == 200 and r.get("saved") == 1, (c, r))
c, r = call("GET", "%s/settings" % CFG)
check("production settings persisted (description + ShutdownTimeout 99 overridden)", c == 200 and r["description"] == "edited by the test" and
      any(s["name"] == "ShutdownTimeout" and str(s["value"]) == "99" and s["overridden"] for s in r["settings"]), (c, str(r)[:200]))
check("class XData carries the production setting", "edited by the test" in class_source() and 'ShutdownTimeout">99' in class_source(), class_source()[:500])
c, r = call("PUT", "%s/settings" % CFG, {"settings": [{"name": "ShutdownTimeout", "value": "99999"}]})
check("production setting above max -> 400", c == 400, (c, r))
c, r = call("PUT", "%s/settings" % CFG, {"actorPoolSize": "x"})
check("actor pool size not a number -> 400", c == 400, (c, r))
c, r = call("PUT", "%s/settings" % CFG, {"settings": [{"name": "Bogus", "value": "1"}]})
check("unknown production setting -> 400", c == 400, (c, r))
call("PUT", "%s/settings" % CFG, {"description": orig_desc, "settings": [{"name": "ShutdownTimeout", "value": ""}]})

# apply to the running production
p = prod()
check("running production reports needsUpdate after the edits", p and p["needsUpdate"] == 1, p)
check("update production applied", update_production(), prod())
it = wait(lambda: (lambda i: i if i.get("status") == "running" and i.get("jobs") == 2 else None)(items().get("ZtOp", {})), 40)
check("ZtOp now runs with 2 jobs (pool size applied)", it, items().get("ZtOp"))
check("needsUpdate cleared after update", (prod() or {}).get("needsUpdate") == 0, prod())

# remove
c, r = call("DELETE", "%s/items/ZtOp2" % CFG)
check("remove ZtOp2 -> 200", c == 200 and r["removed"] == "ZtOp2", (c, r))
c, r = call("DELETE", "%s/items/ZtOp" % CFG)
check("remove ZtOp (running item) -> 200", c == 200, (c, r))
check("items gone from the configuration and from the class XData", "ZtOp" not in items() and "ZtOp2" not in items() and "ZtOp" not in class_source(), (list(items()), class_source()[-300:]))
c, r = call("DELETE", "%s/items/ZtOp" % CFG)
check("remove again -> 404", c == 404, (c, r))
check("update production applies the removal", update_production(), prod())
check("remaining items still running", all(i["status"] == "running" for i in items().values()) and len(items()) == 4, items())

# =====================================================================================================  2. credentials
SECRET = "S3cr3t-Pw-ZtCred!"
for n in ("ztcred", "ztcred2"):
    call("DELETE", "%s/credentials/%s" % (B, n))
c, r = call("POST", B + "/credentials", {"name": "ztcred", "username": "zuser", "password": SECRET})
check("credential create -> 201, no password in the answer", c == 201 and r["username"] == "zuser" and r["hasPassword"] == 1 and SECRET not in json.dumps(r) and "password" not in {k.lower() for k in r}, (c, r))
c, r = call("GET", B + "/credentials")
row = next((x for x in r if x["name"] == "ztcred"), None) if c == 200 else None
check("credential list: username, hasPassword, never the password", row and row["username"] == "zuser" and row["hasPassword"] == 1 and SECRET not in json.dumps(r) and
      all("password" not in k.lower() or k == "hasPassword" for x in r for k in x), (c, str(r)[:300]))
c, r = call("POST", B + "/credentials", {"name": "ztcred", "username": "x", "password": "y"})
check("credential duplicate -> 400", c == 400, (c, r))
c, r = call("POST", B + "/credentials", {"username": "x", "password": "y"})
check("credential without a name -> 400", c == 400, (c, r))
c, r = call("PUT", B + "/credentials/ztcred", {"username": "zuser2"})
check("credential edit without password keeps the stored one", c == 200 and r["username"] == "zuser2" and r["hasPassword"] == 1, (c, r))
c, r = call("PUT", B + "/credentials/ztcred", {"username": "zuser3", "password": SECRET + "2"})
check("credential edit with a new password", c == 200 and r["username"] == "zuser3" and SECRET not in json.dumps(r), (c, r))
c, r = call("POST", B + "/credentials", {"name": "ztcred2", "username": "nopw"})
check("credential without password: hasPassword false", c == 201 and r["hasPassword"] == 0, (c, r))
c, r = call("PUT", B + "/credentials/NoSuch", {"username": "x"})
check("credential edit unknown -> 404", c == 404, (c, r))
c, r = call("DELETE", B + "/credentials/ztcred")
check("credential delete", c == 200, (c, r))
call("DELETE", B + "/credentials/ztcred2")
c, r = call("GET", B + "/credentials")
check("credentials gone", c == 200 and not any(x["name"] in ("ztcred", "ztcred2") for x in r), r)
c, r = call("DELETE", B + "/credentials/ztcred")
check("credential delete again -> 404", c == 404, (c, r))

# =====================================================================================================  3. default settings
ds = {"production": PROD, "item": "ZtItem", "hostClass": "*", "setting": "FooBar", "value": "1", "description": "test", "deployable": 0}
c, r = call("GET", B + "/default-settings")
for x in (r if c == 200 else []):
    if x["item"] == "ZtItem":
        call("DELETE", "%s/default-settings/%s" % (B, x["id"]))
c, r = call("POST", B + "/default-settings", ds)
check("default setting create -> 201", c == 201 and r["setting"] == "FooBar" and r["item"] == "ZtItem" and r["hostClass"] == "*", (c, r))
did = r.get("id")
c, l = call("GET", B + "/default-settings")
row = next((x for x in l if x["id"] == did), None) if c == 200 else None
check("default settings list has it", row and row["production"] == PROD and row["value"] == "1" and row["description"] == "test", (c, str(l)[:200]))
c, r = call("POST", B + "/default-settings", ds)
check("default setting duplicate key -> 400", c == 400, (c, r))
c, r = call("POST", B + "/default-settings", {"value": "1"})
check("default setting without a name -> 400", c == 400, (c, r))
c, r = call("PUT", "%s/default-settings/%s" % (B, did), {"value": "2", "description": "changed", "deployable": 1})
check("default setting edit", c == 200 and r["value"] == "2" and r["description"] == "changed" and r["deployable"] == 1, (c, r))
c, r = call("POST", B + "/default-settings", {"setting": "OnlyName", "value": "x"})
check("empty scope fields default to * (any)", c == 201 and r["production"] == "*" and r["item"] == "*" and r["hostClass"] == "*", (c, r))
call("DELETE", "%s/default-settings/%s" % (B, r.get("id")))
c, r = call("PUT", B + "/default-settings/99999999", {"value": "x"})
check("default setting edit unknown -> 404", c == 404, (c, r))
c, r = call("DELETE", "%s/default-settings/%s" % (B, did))
check("default setting delete", c == 200, (c, r))
c, r = call("DELETE", "%s/default-settings/%s" % (B, did))
check("default setting delete again -> 404", c == 404, (c, r))

# =====================================================================================================  4. lookup tables
T = "ZtLookup"
call("DELETE", "%s/lookup?table=%s" % (B, T))
c, r = call("PUT", B + "/lookup/entries", {"table": T, "key": "k1", "value": "v1"})
check("lookup: add entry creates the table", c == 200 and r["key"] == "k1", (c, r))
call("PUT", B + "/lookup/entries", {"table": T, "key": "k2", "value": "a < b & \"c\""})
call("PUT", B + "/lookup/entries", {"table": T, "key": "k 3/odd", "value": "v3"})
c, r = call("GET", B + "/lookup")
t = next((x for x in r if x["name"] == T), None) if c == 200 else None
check("lookup: table list with entry count", t and t["entries"] == 3 and t["system"] == 0, (c, str(r)[:200]))
c, r = call("GET", "%s/lookup/entries?table=%s" % (B, T))
check("lookup: entries ordered by key", c == 200 and [e["key"] for e in r["entries"]] == ["k 3/odd", "k1", "k2"] and r["entries"][2]["value"] == 'a < b & "c"', (c, r))
c, r = call("PUT", B + "/lookup/entries", {"table": T, "key": "k1", "value": "changed"})
c, r = call("GET", "%s/lookup/entries?table=%s" % (B, T))
check("lookup: edit entry", c == 200 and {e["key"]: e["value"] for e in r["entries"]}["k1"] == "changed" and len(r["entries"]) == 3, (c, r))
c, r = call("PUT", B + "/lookup/entries", {"table": T, "value": "x"})
check("lookup: entry without key -> 400", c == 400, (c, r))
c, ex = call("GET", "%s/lookup/export?table=%s" % (B, T))
check("lookup: export gives the portal's XML", c == 200 and "<lookupTable>" in ex["xml"] and 'key="k1"' in ex["xml"] and "a < b" in ex["xml"], (c, str(ex)[:300]))
c, r = call("DELETE", "%s/lookup/entries?table=%s&key=k1" % (B, T))
check("lookup: delete entry", c == 200, (c, r))
c, r = call("DELETE", "%s/lookup/entries?table=%s&key=k1" % (B, T))
check("lookup: delete missing entry -> 404", c == 404, (c, r))
c, r = call("DELETE", "%s/lookup?table=%s" % (B, T))
check("lookup: delete table", c == 200 and r["entries"] == 2, (c, r))
c, r = call("GET", "%s/lookup/entries?table=%s" % (B, T))
check("lookup: entries of a deleted table -> 404", c == 404, (c, r))
c, r = call("GET", "%s/lookup/export?table=%s" % (B, T))
check("lookup: export of a deleted table -> 404", c == 404, (c, r))
c, r = call("DELETE", "%s/lookup?table=%s" % (B, T))
check("lookup: delete missing table -> 404", c == 404, (c, r))
c, r = call("POST", B + "/lookup/import", {"xml": ex["xml"]})
check("lookup: import the exported XML (round trip)", c == 200 and r["imported"] >= 3, (c, r))
c, r = call("GET", "%s/lookup/entries?table=%s" % (B, T))
check("lookup: round trip restored all entries with their values", c == 200 and {e["key"]: e["value"] for e in r["entries"]} == {"k1": "changed", "k2": 'a < b & "c"', "k 3/odd": "v3"}, (c, r))
c, r = call("POST", B + "/lookup/import", {"xml": "this is not xml"})
check("lookup: import of garbage -> 400", c == 400, (c, r))
c, r = call("POST", B + "/lookup/import", {"xml": ""})
check("lookup: import of nothing -> 400", c == 400, (c, r))
call("DELETE", "%s/lookup?table=%s" % (B, T))

# =====================================================================================================  5. visual trace
def msgs(q=""):
    c, r = call("GET", B + "/messages?pageSize=100" + q)
    return r if c == 200 else None


m = wait(lambda: (lambda r: r if r and r["total"] >= 6 else None)(msgs()), 40)
bad = wait(lambda: next((x for x in (msgs("&status=Error") or {"rows": []})["rows"] if x["target"] == "BadOut"), None), 40)
check("trace: demo traffic exists", m and bad, m)
c, tr = call("GET", "%s/trace/%s" % (B, bad["sessionId"]))
ids = [x["id"] for x in tr["messages"]] if c == 200 else []
check("trace: shape (sessionId, hosts in order of first appearance, messages ordered by id)", c == 200 and tr["sessionId"] == int(bad["sessionId"]) and tr["hosts"][:2] == ["Generator", "Router"]
      and "BadOut" in tr["hosts"] and ids == sorted(ids, key=int) and all(k in tr["messages"][0] for k in ("id", "source", "target", "status", "type", "isError", "timeCreated", "bodyClass")), (c, str(tr)[:400]))
check("trace: a message to BadOut is marked as error", any(x["target"] == "BadOut" and x["status"] == "Error" for x in tr["messages"]), [x for x in tr["messages"] if x["target"] == "BadOut"])
check("trace: carries the session's Error log entries", any("always fails" in e["text"] and e["source"] == "BadOut" for e in tr["errors"]), tr["errors"])
check("trace: no message bodies in the trace", "body" not in json.dumps(tr).lower().replace("bodyclass", "").replace("bodyid", ""), "")
c, r = call("GET", B + "/trace/999999999")
check("trace: unknown session -> 404", c == 404, (c, r))
c, r = call("GET", B + "/trace/abc")
check("trace: non-numeric session -> 400", c == 400, (c, r))

# =====================================================================================================  6. suspended messages
ok = True
try:
    sid = [fixture("##class(HCMPDemo.Util).MakeSuspended(\"edit me\")") for _ in range(1)][0]
    s_resub, s_disc, s_plain = fixture('##class(HCMPDemo.Util).MakeSuspended("resubmit me")'), fixture('##class(HCMPDemo.Util).MakeSuspended("discard me")'), fixture("##class(HCMPDemo.Util).MakeSuspendedPlain()")
    ok = all(x.isdigit() for x in (sid, s_resub, s_disc, s_plain))
except Exception as e:  # no docker access
    ok = False
    print("no docker access:", e)
check("suspended: fixture made 4 suspended messages", ok, (sid if ok else ""))
c, r = call("GET", B + "/suspended")
ids = {str(x["id"]) for x in r["rows"]} if c == 200 else set()
check("suspended list: the four, all Suspended", c == 200 and {sid, s_resub, s_disc, s_plain} <= ids and all(x["status"] == "Suspended" for x in r["rows"]), (c, str(r)[:300]))
c, r = call("GET", B + "/suspended?target=NoSuchTarget")
check("suspended list: target filter", c == 200 and r["total"] == 0, (c, r))
c, r = call("GET", "%s/suspended/%s/body" % (B, sid))
check("suspended body: XML-capable class gives editable text", c == 200 and r["kind"] == "xml" and "edit me" in r["text"] and r["class"] == "HCMPDemo.Msg.Request", (c, r))
c, r = call("GET", "%s/suspended/%s/body" % (B, s_plain))
check("suspended body: class without XML/JSON adaptor -> kind '' (resend only)", c == 200 and r["kind"] == "" and r["text"] == "", (c, r))
c, r = call("POST", "%s/suspended/%s/edit-resubmit" % (B, s_plain), {"text": "<x/>"})
check("edit-resubmit of a non-editable body -> 400", c == 400 and "cannot be edited" in r["error"], (c, r))
c, r = call("GET", "%s/suspended/999999999/body" % B)
check("suspended body unknown message -> 404", c == 404, (c, r))
c, r = call("POST", "%s/suspended/%s/resubmit" % (B, bad["id"]), {})
check("resubmit of a message that is not suspended -> 400", c == 400 and "not Suspended" in r["error"], (c, r))
c, r = call("POST", "%s/suspended/%s/discard" % (B, bad["id"]), {})
check("discard of a message that is not suspended -> 400", c == 400, (c, r))
c, r = call("POST", "%s/suspended/%s/resubmit" % (B, s_resub), {})
check("resubmit -> 200", c == 200 and r["resubmitted"] == 1, (c, r))
c, d = call("GET", "%s/messages/%s" % (B, s_resub))
st = wait(lambda: (lambda c, d: d["header"]["status"] if c == 200 and d["header"]["status"] != "Suspended" else None)(*call("GET", "%s/messages/%s" % (B, s_resub))), 30)
check("resubmitted message leaves Suspended (processed by FileOut)", st in ("Completed", "Delivered", "Queued"), st)
c, r = call("POST", "%s/suspended/%s/discard" % (B, s_disc), {})
check("discard -> 200", c == 200 and r["discarded"] == 1, (c, r))
c, d = call("GET", "%s/messages/%s" % (B, s_disc))
check("discarded message has status Discarded", c == 200 and d["header"]["status"] == "Discarded", (c, d["header"] if c == 200 else d))
c, r = call("GET", B + "/suspended")
check("suspended list no longer has the resubmitted and the discarded one", c == 200 and s_resub not in {str(x["id"]) for x in r["rows"]} and s_disc not in {str(x["id"]) for x in r["rows"]}, str(r)[:200])
c, r = call("POST", "%s/suspended/%s/edit-resubmit" % (B, sid), {"text": "<Request><Text>edited text</Text><Seq>5</Seq></Request>"})
check("edit and resubmit -> 200", c == 200 and r["resubmitted"] == 1, (c, r))
st = wait(lambda: (lambda c, d: d if c == 200 and d["header"]["status"] != "Suspended" else None)(*call("GET", "%s/messages/%s" % (B, sid))), 30)
check("edited body is what the message now carries", st and any(p["name"] == "Text" and p["value"] == "edited text" for p in st["body"]["properties"]), str(st and st["body"])[:300])
sid2 = fixture('##class(HCMPDemo.Util).MakeSuspended("bad xml")')
c, r = call("POST", "%s/suspended/%s/edit-resubmit" % (B, sid2), {"text": "<<< not xml"})
check("edit-resubmit with invalid XML -> 400, message stays Suspended", c == 400 and call("GET", "%s/messages/%s" % (B, sid2))[1]["header"]["status"] == "Suspended", (c, r))
c, r = call("POST", "%s/suspended/%s/edit-resubmit" % (B, sid2), {"text": ""})
check("edit-resubmit with empty text -> 400", c == 400, (c, r))
c, r = call("POST", "%s/suspended/%s/edit-resubmit" % (B, sid2), {"text": "<Other><Text>x</Text></Other>"})
check("edit-resubmit with the wrong root element -> 400", c == 400, (c, r))
call("POST", "%s/suspended/%s/discard" % (B, sid2), {})
call("POST", "%s/suspended/%s/discard" % (B, s_plain), {})

# =====================================================================================================  8. testing service (production still running)
c, r = call("GET", B + "/test/targets")
tg = {x["name"]: x for x in r["targets"]} if c == 200 else {}
check("test targets: processes and operations of the running production (no services)", c == 200 and r["running"] == 1 and r["testingEnabled"] == 1 and r["production"] == PROD and set(tg) == {"Router", "FileOut", "BadOut"}
      and tg["Router"]["type"] == "process" and tg["FileOut"]["type"] == "operation" and "HCMPDemo.Msg.Request" in tg["FileOut"]["requests"], (c, str(r)[:300]))
c, r = call("GET", B + "/test/classes")
check("test classes: the demo request class (product classes hidden)", c == 200 and "HCMPDemo.Msg.Request" in r and "Ens.Request" not in r, (c, str(r)[:200]))
c, r = call("GET", B + "/test/class?name=HCMPDemo.Msg.Request")
check("test class info: scalar properties and xml capability", c == 200 and r["xml"] == 1 and {p["name"] for p in r["properties"]} >= {"Text", "Seq"}, (c, r))
c, r = call("GET", B + "/test/class?name=No.Such")
check("test class info unknown class -> 400", c == 400, (c, r))
c, r = call("POST", B + "/test", {"target": "Router", "requestClass": "HCMPDemo.Msg.Request", "properties": {"Text": "from the test", "Seq": 4}})
check("test to the router (business process): sent, session id, no error", c == 200 and r["error"] == "" and str(r["sessionId"]).isdigit(), (c, r))
sess = r.get("sessionId")
c, tr2 = call("GET", "%s/trace/%s" % (B, sess))
check("the test request shows in the trace of its session (Router and FileOut)", c == 200 and "Router" in tr2["hosts"] and "FileOut" in tr2["hosts"], (c, str(tr2)[:300]))
c, r = call("POST", B + "/test", {"target": "FileOut", "requestClass": "HCMPDemo.Msg.Request", "xml": "<Request><Text>xml body</Text><Seq>1</Seq></Request>"})
check("test to an operation with a pasted XML body", c == 200 and r["error"] == "", (c, r))
c, r = call("POST", B + "/test", {"target": "BadOut", "requestClass": "HCMPDemo.Msg.Request", "properties": {"Text": "x"}})
check("test to the failing operation: the error is the result (200, error text)", c == 200 and "always fails" in r["error"], (c, r))
c, r = call("POST", B + "/test", {"target": "Router", "requestClass": "HCMPDemo.Msg.Request", "properties": {"NoSuchProp": "1"}})
check("test with an unknown property -> 400", c == 400, (c, r))
c, r = call("POST", B + "/test", {"target": "Router", "requestClass": "HCMPDemo.Msg.Request", "xml": "<<<"})
check("test with invalid XML -> 400", c == 400, (c, r))
c, r = call("POST", B + "/test", {"target": "NoSuchItem", "requestClass": "HCMPDemo.Msg.Request"})
check("test to an unknown item -> 404", c == 404, (c, r))
c, r = call("POST", B + "/test", {"target": "Router", "requestClass": "No.Such.Class"})
check("test with an unknown request class -> 400", c == 400, (c, r))

# =====================================================================================================  9. permissions
call("DELETE", "/users/zt_i2viewer")
call("DELETE", "/users/zt_i2op")
call("DELETE", "/users/zt_i2admin")
for u, role in (("zt_i2viewer", "HCMP_Viewer"), ("zt_i2op", "HCMP_Operator"), ("zt_i2admin", "HCMP_Administrator")):
    c, r = call("POST", "/users", {"Name": u, "Password": PW, "Roles": role, "PasswordNeverExpires": 1, "ChangePasswordOnNextLogin": 0})
    assert c in (200, 201), (c, r)
V, O, A = ("zt_i2viewer", PW), ("zt_i2op", PW), ("zt_i2admin", PW)
sidp = fixture('##class(HCMPDemo.Util).MakeSuspended("perm")')
WRITES = [  # (method, path, body, resource)
    ("POST", "%s/items" % CFG, {"name": "ZtP", "className": "HCMPDemo.FileOp"}, "HCMP_Config"),
    ("PUT", "%s/items/FileOut" % CFG, {"comment": ""}, "HCMP_Config"),
    ("DELETE", "%s/items/Nope" % CFG, None, "HCMP_Config"),
    ("POST", "%s/items/FileOut/clone" % CFG, {"name": "ZtP"}, "HCMP_Config"),
    ("PUT", "%s/settings" % CFG, {}, "HCMP_Config"),
    ("POST", B + "/credentials", {"name": "ztp", "username": "u"}, "HCMP_Security"),
    ("PUT", B + "/credentials/ztp", {"username": "u"}, "HCMP_Security"),
    ("DELETE", B + "/credentials/ztp", None, "HCMP_Security"),
    ("POST", B + "/default-settings", {"setting": "ZtP"}, "HCMP_Config"),
    ("PUT", B + "/default-settings/1", {"value": "x"}, "HCMP_Config"),
    ("DELETE", B + "/default-settings/99999999", None, "HCMP_Config"),
    ("PUT", B + "/lookup/entries", {"table": "ZtP", "key": "k", "value": "v"}, "HCMP_Config"),
    ("DELETE", B + "/lookup/entries?table=ZtP&key=k", None, "HCMP_Config"),
    ("DELETE", B + "/lookup?table=ZtP", None, "HCMP_Config"),
    ("POST", B + "/lookup/import", {"xml": "<lookupTable/>"}, "HCMP_Config"),
    ("POST", "%s/suspended/%s/resubmit" % (B, sidp), {}, "HCMP_Operate"),
    ("POST", "%s/suspended/%s/discard" % (B, sidp), {}, "HCMP_Operate"),
    ("POST", "%s/suspended/%s/edit-resubmit" % (B, sidp), {"text": "<Request><Text>p</Text></Request>"}, "HCMP_Messages"),
    ("POST", B + "/purge", {"types": ["log"], "keepDays": 30000, "dryRun": True}, "HCMP_Operate"),
    ("POST", B + "/test", {"target": "Router", "requestClass": "HCMPDemo.Msg.Request"}, "HCMP_Operate"),
]
try:
    for m_, p_, b_, res in WRITES:
        c, r = call(m_, p_, b_, user=V)
        check("viewer %s %s -> 403 %s" % (m_, p_.replace(B, ""), res), c == 403 and res in r["error"], (c, r))
    for m_, p_, b_, res in WRITES:
        c, r = call(m_, p_, b_, user=O)
        if res in ("HCMP_Config", "HCMP_Security"):
            check("operator %s %s -> 403 %s" % (m_, p_.replace(B, ""), res), c == 403 and res in r["error"], (c, r))
        else:
            check("operator %s %s passes the gate" % (m_, p_.replace(B, "")), c != 403, (c, r))
    for p_ in ("/credentials", "/suspended/%s/body" % sidp):
        c, r = call("GET", B + p_, user=V)
        check("viewer GET %s -> 403" % p_, c == 403, (c, r))
    c, r = call("GET", B + "/credentials", user=O)
    check("operator GET credentials -> 403 HCMP_Security (usernames are security data)", c == 403 and "HCMP_Security" in r["error"], (c, r))
    c, r = call("GET", "%s/suspended/%s/body" % (B, sidp), user=O)
    check("operator GET suspended body passes (HCMP_Messages)", c in (200, 400), (c, r))
    for p_ in ("/default-settings", "/lookup", "/suspended", "/trace/%s" % bad["sessionId"], "/test/targets", "/test/classes", "/config/%s/items/FileOut" % PROD, "/config/%s/settings" % PROD, "/config/%s/classes/service" % PROD):
        c, r = call("GET", B + p_, user=V)
        check("viewer GET %s -> 200" % p_, c == 200, (c, str(r)[:100]))
    # administrator: Config + Security + Operate all pass; 404 for unknown namespace
    for m_, p_, b_, res in WRITES[:5] + WRITES[5:8]:
        c, r = call(m_, p_.replace(NS, "NOPE"), b_, user=A)
        check("admin %s %s unknown namespace -> 404" % (m_, p_.replace(B, "").replace(NS, "NOPE")), c == 404, (c, r))
    c, r = call("GET", "/interop/NOPE/credentials", user=A)
    check("admin GET credentials unknown namespace -> 404", c == 404, (c, r))
    for p_ in ("/default-settings", "/lookup", "/suspended", "/test/targets", "/trace/1", "/config/%s/settings" % PROD):
        c, r = call("GET", ("/interop/NOPE" + p_), user=A)
        check("GET %s in an unknown namespace -> 404" % p_, c == 404, (c, r))
    c, r = call("POST", "/interop/NOPE/purge", {"types": ["log"], "keepDays": 1}, user=A)
    check("purge in an unknown namespace -> 404", c == 404, (c, r))
    c, r = call("POST", B + "/credentials", {"name": "ztadm", "username": "u", "password": "p"}, user=A)
    check("administrator creates a credential", c == 201, (c, r))
    call("DELETE", B + "/credentials/ztadm", user=A)
finally:
    for u in ("zt_i2viewer", "zt_i2op", "zt_i2admin"):
        call("DELETE", "/users/" + u)
    call("POST", "%s/suspended/%s/discard" % (B, sidp), {})

# =====================================================================================================  7. purge (last: removes all messages)
for label, body in (("no types", {"types": [], "keepDays": 1}), ("unknown type", {"types": ["everything"], "keepDays": 1}), ("keepDays not a number", {"types": ["log"], "keepDays": "x"}),
                    ("negative keepDays", {"types": ["log"], "keepDays": -1}), ("missing keepDays", {"types": ["log"]})):
    c, r = call("POST", B + "/purge", body)
    check("purge rejects: %s -> 400" % label, c == 400, (c, r))
c, r = call("POST", B + "/purge", {"types": ["messages", "log", "processes", "alerts"], "keepDays": 30000, "dryRun": True})
check("dry run, keep 30000 days: nothing would be purged", c == 200 and r["dryRun"] == 1 and r["counts"] == {"messages": 0, "log": 0, "processes": 0, "alerts": 0} and r["cutoff"].endswith("Z"), (c, r))
total = msgs()["total"]
c, r = call("POST", B + "/purge", {"types": ["messages", "log", "processes", "alerts"], "keepDays": 0, "dryRun": True})
check("dry run, keep 0 days: counts the messages and log entries there are", c == 200 and r["counts"]["messages"] == total and r["counts"]["log"] > 0 and set(r["counts"]) == {"messages", "log", "processes", "alerts"}, (c, r, total))
check("a dry run deletes nothing", msgs()["total"] == total, msgs()["total"])
dry = r["counts"]
call("POST", "%s/productions/%s/stop" % (B, PROD), {})
check("production stopped", wait(lambda: state() == "Stopped", 90), prod())
c, r = call("POST", B + "/purge", {"types": ["messages", "log", "processes", "alerts"], "keepDays": 0, "keepIntegrity": False, "bodiesToo": True})
check("real purge, keep 0: deleted counts reported", c == 200 and r["dryRun"] == 0 and r["counts"]["messages"] >= dry["messages"] and r["counts"]["log"] >= dry["log"], (c, r))
c, l = call("GET", B + "/log?type=Error,Warning,Info,Alert,Trace")
check("after the purge no message is left", msgs()["total"] == 0, msgs()["total"])
check("after the purge the log is (nearly) empty", c == 200 and l["total"] <= 5, l["total"] if c == 200 else l)
c, r = call("POST", B + "/purge", {"types": ["log"], "keepDays": 0, "dryRun": True})
check("dry run afterwards counts 0 messages' worth of old log", c == 200 and r["counts"]["log"] <= 5, (c, r))

print("\n%d/%d passed" % (sum(results), len(results)))
sys.exit(0 if all(results) else 1)
