"""M6 sync edge cases (task-ID conflicts, database-name conflicts, case, references, partial failure, unreachable node).
Usage: python3 -I tests/api/sync_edge_test.py     (3-node lab, HCMP_BASE = the PRIMARY; flag may be on or off - uses preview/apply)
Only ZAuto* objects / zauto* files; everything is removed from all three nodes. Containers: HCMP_C1/C2/C3."""
import sys, os, json, subprocess, urllib.parse
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import api

N1 = os.environ.get("HCMP_BASE", "http://localhost:52773/api/hcmp")
N2 = os.environ.get("HCMP_BACKUP", "http://localhost:52774/api/hcmp")
N3 = os.environ.get("HCMP_ASYNC", "http://localhost:52775/api/hcmp")
HOST2 = os.environ.get("HCMP_NODE2_HOST", "hcmp-webgateway2")
HOST3 = os.environ.get("HCMP_NODE3_HOST", "hcmp-webgateway3")
C1, C2, C3 = (os.environ.get("HCMP_C1", "hcmp-discovery"), os.environ.get("HCMP_C2", "hcmp-node2"), os.environ.get("HCMP_C3", "hcmp-node3"))
MGR = "/usr/irissys/mgr/"
q = urllib.parse.quote
results = []


def call(base, method, path, body=None):
    api.BASE = base
    return api.call(method, path, body)


def check(label, cond, detail=""):
    results.append((label, bool(cond)))
    print(("PASS " if cond else "FAIL ") + label + ("" if cond else "  -> " + str(detail)[:1500]), flush=True)


def ok(c, r):
    return c in (200, 201) and not (isinstance(r, dict) and (r.get("ok") in (False, 0) or r.get("error")))


def sh(container, cmd):
    return subprocess.run(["docker", "exec", container, "sh", "-c", cmd], capture_output=True, text=True).stdout.strip()


def iris(container, code):
    subprocess.run(["docker", "exec", "-i", container, "iris", "session", "iris", "-U", "%SYS"], input=code + "\nhalt\n", capture_output=True, text=True)


TASK_BODY = {"namespace": "%SYS", "taskClass": "%SYS.Task.PurgeAudit", "timePeriod": 0, "timePeriodEvery": 1, "dailyFrequency": 0, "suspended": True}


def mktask(base, name, keep):
    c, r = call(base, "POST", "/tasks", dict(TASK_BODY, name=name, typeSettings={"KeepDays": keep}))
    return r.get("id") if ok(c, r) else None


def task_named(base, name):
    c, tl = call(base, "GET", "/tasks")
    for t in tl if isinstance(tl, list) else []:
        if t["name"] == name:
            c, d = call(base, "GET", "/tasks/%s" % t["id"])
            return d
    return None


def keep(d):
    return str((d or {}).get("typeSettings", {}).get("KeepDays"))


def cleanup():
    for base in (N1, N2, N3):
        c, tl = call(base, "GET", "/tasks")
        for t in tl if isinstance(tl, list) else []:
            if t["name"].startswith("ZAuto"):
                call(base, "DELETE", "/tasks/%s" % t["id"])
        call(base, "DELETE", "/applications/detail?name=" + q("/zautoedge"))
        call(base, "DELETE", "/applications/detail?name=" + q("/zautobadapp"))
        call(base, "DELETE", "/mappings/global/ZAUTONSL/ZAutoLG")
        call(base, "DELETE", "/mappings/global/ZAUTOEDGENS/ZAutoEG")
        for ns in ("ZAUTONSL", "ZAUTOEDGENS"):
            call(base, "DELETE", "/namespaces/" + ns)
        for db in ("ZAUTODB", "ZAUTODB_LOCAL", "ZAUTODB_LOCAL2", "ZAUTODBX", "ZAUTOEDGEDB"):
            call(base, "DELETE", "/databases/%s?deleteFile=1" % db)
        call(base, "DELETE", "/ssl-configs/ZAutoSSLX")
        call(base, "DELETE", "/ssl-configs/ZAutoSSL")
        call(base, "DELETE", "/users/zautouser")
        call(base, "DELETE", "/roles/ZAutoRole")
        call(base, "DELETE", "/resources/ZAutoRes")
        call(base, "DELETE", "/applications/detail?name=" + q("/zautoapp"))
        call(base, "DELETE", "/users/zautoedgeuser")
        call(base, "DELETE", "/roles/ZAutoEdgeRole")
        call(base, "DELETE", "/roles/ZAutoOnlyRole")
        for r in ("ZAutoEdgeRes", "ZAutoCaseRes", "zautocaseres", "ZAutoOnlyRes"):
            call(base, "DELETE", "/resources/" + r)
    for cn in (C1, C2, C3):
        sh(cn, "rm -rf %s/zauto*; for d in %szauto*/; do [ -f $d/IRIS.DAT ] || rm -rf $d; done" % (MGR + "certs", MGR))
    for base in (N1,):
        c, nodes = call(base, "GET", "/nodes")
        for n in nodes if isinstance(nodes, list) else []:
            if n["hostname"] in (HOST2, HOST3, "zauto-unreachable.invalid"):
                call(base, "DELETE", "/nodes/%s" % n["id"])


def preview():
    c, pv = call(N1, "POST", "/sync/preview")
    ids = {n["memberName"]: n["id"] for n in pv["nodes"] if n.get("ok")}
    return pv, ids, {(i["category"], i["key"]): i for i in pv["items"]}


def apply(items):
    c, r = call(N1, "POST", "/sync/apply", {"confirm": True, "items": items})
    return r.get("results", []) if c == 200 else [{"ok": False, "error": str(r)}]


cleanup()
call(N1, "POST", "/nodes", {"hostname": HOST2, "webServerPort": 80, "username": "_SYSTEM", "password": "sys"})
call(N1, "POST", "/nodes", {"hostname": HOST3, "webServerPort": 80, "username": "_SYSTEM", "password": "sys"})
c, nodes = call(N1, "GET", "/nodes")
for n in nodes:
    call(N1, "POST", "/nodes/%s/test" % n["id"])
pv, ids, pit = preview()
check("both members reachable", set(ids) == {"NODE2", "NODE3"}, pv["nodes"])
I2, I3 = ids["NODE2"], ids["NODE3"]

# ===================================================== 1. tasks by ID
P = mktask(N1, "ZAutoTask", 30)
check("primary task created", P, P)
occ_code = ('set ctr=$NAME(^SYS("Task","TaskD")) set old=+$GET(@ctr) set @ctr=%s-1 set r=##class(%%ZHCMP.Portal.Tasks).Create({}.%%FromJSON("%s")) set @ctr=$SELECT(old>%s:old,1:%s)'
            % (P, json.dumps(dict(TASK_BODY, name="ZAutoOcc", typeSettings={"KeepDays": 33})).replace('"', '""'), P, P))
iris(C2, occ_code)
occ = task_named(N2, "ZAutoOcc")
check("setup: a different task (ZAutoOcc) sits on the primary's task ID #%s on NODE2" % P, occ and str(occ["id"]) == str(P), occ)
occ_before = {k: occ.get(k) for k in ("taskClass", "suspended", "timePeriod", "dailyFrequency", "typeSettings", "namespace")}
q3 = mktask(N3, "ZAutoTask", 99)  # same name, other ID and content on NODE3
d3 = task_named(N3, "ZAutoTask")
if str(d3["id"]) == str(P):  # make sure the IDs differ
    call(N3, "DELETE", "/tasks/%s" % d3["id"])
    mktask(N3, "ZAutoPad", 1)
    mktask(N3, "ZAutoTask", 99)
    d3 = task_named(N3, "ZAutoTask")
check("setup: NODE3 has ZAutoTask under another ID with other settings", str(d3["id"]) != str(P) and keep(d3) == "99", d3)

pv, ids, pit = preview()
row = pit[("task", "ZAutoTask")]
check("preview: task ZAutoTask different on both", row["nodes"][I2] == "missing" and row["nodes"][I3] == "different", row["nodes"])
check("preview: explicit action - member task #%s 'ZAutoOcc' will move to a new ID" % P, "ZAutoOcc" in row["actions"].get(I2, "") and "new ID" in row["actions"].get(I2, ""), row.get("actions"))
check("preview: explicit action - NODE3's ZAutoTask will move to the primary's ID", "will move to the primary's ID #%s" % P in row["actions"].get(I3, ""), row.get("actions"))
res = apply([{"nodeId": I2, "category": "task", "key": "ZAutoTask"}, {"nodeId": I3, "category": "task", "key": "ZAutoTask"}])
check("apply tasks ok", all(r.get("ok") for r in res) and len(res) == 2, res)
check("apply result tells what moved", any("moved to new ID" in r.get("info", "") for r in res if r["hostname"] == HOST2) and any("replaced" in r.get("info", "") for r in res if r["hostname"] == HOST3), res)
t2, o2, t3 = task_named(N2, "ZAutoTask"), task_named(N2, "ZAutoOcc"), task_named(N3, "ZAutoTask")
check("NODE2: primary's task now has the primary's ID with the primary's settings", t2 and str(t2["id"]) == str(P) and keep(t2) == "30", t2)
check("NODE2: the displaced task has a NEW ID and still the same class/settings/schedule/suspended state",
      o2 and str(o2["id"]) != str(P) and {k: o2.get(k) for k in occ_before} == occ_before, (o2, occ_before))
check("NODE3: same-name task now under the primary's ID, primary's settings, exactly one", t3 and str(t3["id"]) == str(P) and keep(t3) == "30"
      and len([t for t in call(N3, "GET", "/tasks")[1] if t["name"] == "ZAutoTask"]) == 1, t3)
pv, ids, pit = preview()
check("re-diff: task identical on both (ID is part of identity)", pit[("task", "ZAutoTask")]["nodes"][I2] == "identical" and pit[("task", "ZAutoTask")]["nodes"][I3] == "identical", pit[("task", "ZAutoTask")]["nodes"])
check("audit records the move on the member", any("moved to new ID" in a["message"] for a in call(N2, "GET", "/sync/audit?limit=50")[1]), "")

# failure while placing: the displaced task must come back on its original ID
oid = o2["id"]
t2id = t2["id"]
c, r = call(N2, "POST", "/sync/import", {"from": "NODE1", "items": [{"category": "task", "key": "ZAutoBad", "taskId": oid, "hash": "x", "payload": "<Tasks><Task><Name>ZAutoBad</Name>"}]})
rr = r["results"][0] if c == 200 else {}
o3 = task_named(N2, "ZAutoOcc")
check("import failure: item reported failed with a reason", c == 200 and not rr.get("ok") and rr.get("error"), (c, r))
check("import failure: the task on that ID is restored on its original ID, unchanged", o3 and str(o3["id"]) == str(oid) and keep(o3) == "33" and not task_named(N2, "ZAutoBad"), o3)

# ===================================================== 2. databases by name
call(N1, "POST", "/databases", {"name": "ZAUTODB", "directory": MGR + "zautodb/", "size": 1})
call(N2, "POST", "/databases", {"name": "ZAUTODB", "directory": MGR + "zautodblocal/", "size": 1, "mountAtStartup": True})
call(N2, "POST", "/namespaces", {"name": "ZAUTONSL", "globalsDatabase": "ZAUTODB", "routinesDatabase": "ZAUTODB"})
call(N2, "POST", "/mappings", {"type": "global", "namespace": "ZAUTONSL", "name": "ZAutoLG", "database": "ZAUTODB"})
call(N3, "POST", "/databases", {"name": "ZAUTODB", "directory": MGR + "zautodbl3/", "size": 1, "mountAtStartup": True})
call(N3, "POST", "/databases", {"name": "ZAUTODB_LOCAL", "directory": MGR + "zautodbl3b/", "size": 1})
sh(C2, "touch %szautodblocal/zauto-marker.txt" % MGR)
pv, ids, pit = preview()
row = pit[("database", "ZAUTODB")]
check("preview: DB differs on both members", row["nodes"][I2] == "different" and row["nodes"][I3] == "different", row["nodes"])
check("preview: explicit action - member DB will be renamed, namespaces/mappings listed, data untouched",
      "renamed ZAUTODB_LOCAL" in row["actions"].get(I2, "") and "ZAUTONSL" in row["actions"].get(I2, "") and "untouched" in row["actions"].get(I2, ""), row.get("actions"))
res = apply([{"nodeId": I2, "category": "database", "key": "ZAUTODB"}, {"nodeId": I3, "category": "database", "key": "ZAUTODB"}])
check("apply DB ok on both", all(r.get("ok") for r in res), res)
check("apply result reports the rename + updated users", any("renamed ZAUTODB_LOCAL;" in r.get("info", "") and "ZAUTONSL" in r.get("info", "") for r in res if r["hostname"] == HOST2), res)
c, d = call(N2, "GET", "/databases/ZAUTODB_LOCAL")
check("NODE2: member DB renamed ZAUTODB_LOCAL, directory and data untouched", c == 200 and "zautodblocal" in json.dumps(d) and sh(C2, "ls %szautodblocal/" % MGR).count("zauto-marker.txt") == 1
      and "stream" in sh(C2, "ls %szautodblocal/" % MGR), (c, d))
c, d = call(N2, "GET", "/databases/ZAUTODB")
check("NODE2: primary's DB created under the original name at the primary's directory", c == 200 and "zautodb/" in json.dumps(d).replace("zautodblocal", ""), d)
c, ns = call(N2, "GET", "/namespaces/ZAUTONSL")
check("NODE2: namespace that used the old name now uses ZAUTODB_LOCAL", "ZAUTODB_LOCAL" in json.dumps(ns) and '"ZAUTODB"' not in json.dumps(ns), ns)
c, mp = call(N2, "GET", "/mappings/ZAUTONSL/globals")
check("NODE2: global mapping now points to ZAUTODB_LOCAL", "ZAUTODB_LOCAL" in json.dumps(mp), mp)
c, d = call(N3, "GET", "/databases/ZAUTODB_LOCAL2")
check("NODE3: ZAUTODB_LOCAL was taken -> renamed ZAUTODB_LOCAL2 (existing ZAUTODB_LOCAL untouched)", c == 200 and "zautodbl3/" in json.dumps(d) and call(N3, "GET", "/databases/ZAUTODB_LOCAL")[0] == 200, d)
# refusals (sent straight to the member's import channel: the primary never exports these)
def imp(base, key, directory):
    c, r = call(base, "POST", "/sync/import", {"from": "NODE1", "items": [{"category": "database", "key": key, "hash": "x", "payload": json.dumps({"Directory": directory, "MountAtStartup": 0})}]})
    return r["results"][0] if c == 200 else {"ok": True, "error": str(r)}
r = imp(N2, "IRISLIB", MGR + "zautofake/")
check("system DB (IRIS*) conflict refused, not renamed", not r["ok"] and "system database" in r["error"] and call(N2, "GET", "/databases/IRISLIB")[0] == 200, r)
r = imp(N2, "ZAUTODBX", MGR + "zautodblocal/")
check("directory already used by another member DB -> refused before anything is renamed", not r["ok"] and "already used" in r["error"] and call(N2, "GET", "/databases/ZAUTODBX")[0] != 200, r)
c, dl = call(N2, "GET", "/databases/ZAUTODB_LOCAL2")
check("no stray rename happened on NODE2 after the refusals", c != 200 or "zautodblocal" not in json.dumps(dl), dl)

# ===================================================== 3. edge audit
# a. same key, different case
call(N1, "POST", "/resources", {"Name": "ZAutoCaseRes", "Description": "primary", "PublicPermission": ""})
call(N2, "POST", "/resources", {"Name": "zautocaseres", "Description": "member", "PublicPermission": ""})
pv, ids, pit = preview()
row = pit[("resource", "ZAutoCaseRes")]
check("case: member's different-case twin is matched (different, not missing) with an explicit action", row["nodes"][I2] == "different" and "different case" in row["actions"].get(I2, ""), row)
res = apply([{"nodeId": I2, "category": "resource", "key": "ZAutoCaseRes"}])
c, rl = call(N2, "GET", "/resources")
names = [x.get("Name", x.get("name", "")) for x in rl] if isinstance(rl, list) else []
check("case: IRIS refuses to import over the different-case twin: item fails with that reason, no duplicate created, twin untouched",
      not res[0]["ok"] and "different case" in res[0].get("error", "") and len([n for n in names if n.lower() == "zautocaseres"]) == 1
      and call(N2, "GET", "/resources/zautocaseres")[1].get("Description") == "member", (res, [n for n in names if "zauto" in n.lower()]))

# b/i. web app whose namespace does not exist on the member + partial failure
call(N1, "POST", "/databases", {"name": "ZAUTOEDGEDB", "directory": MGR + "zautoedgedb/", "size": 1})
call(N1, "POST", "/namespaces", {"name": "ZAUTOEDGENS", "globalsDatabase": "ZAUTOEDGEDB", "routinesDatabase": "ZAUTOEDGEDB"})
call(N1, "POST", "/applications", {"Name": "/zautobadapp", "NameSpace": "ZAUTOEDGENS", "Enabled": 1})
call(N1, "POST", "/resources", {"Name": "ZAutoEdgeRes", "Description": "edge", "PublicPermission": ""})
res = apply([{"nodeId": I2, "category": "resource", "key": "ZAutoEdgeRes"}, {"nodeId": I2, "category": "webapp", "key": "/zautobadapp"}])
byk = {r["key"]: r for r in res}
check("partial failure: item without its namespace is not applied and says why (waiting for the namespace, not a failure)", not byk["/zautobadapp"]["ok"] and byk["/zautobadapp"].get("pending")
      and "waiting for namespace ZAUTOEDGENS" in byk["/zautobadapp"]["error"], res)
check("partial failure: the other item still applied; each reported separately", byk["ZAutoEdgeRes"]["ok"] and call(N2, "GET", "/resources/ZAutoEdgeRes")[0] == 200
      and call(N2, "GET", "/applications/detail?name=" + q("/zautobadapp"))[0] != 200, res)

# f/g. namespace and mapping referencing a missing DB
res = apply([{"nodeId": I2, "category": "namespace", "key": "ZAUTOEDGENS"}])
check("namespace whose DB is missing on the member: refused with a reason (or applied) - never silent", res[0]["ok"] or res[0].get("error"), res)
print("   info: namespace-without-DB ->", res[0].get("ok"), res[0].get("error", "")[:160])
call(N1, "POST", "/mappings", {"type": "global", "namespace": "ZAUTOEDGENS", "name": "ZAutoEG", "database": "ZAUTOEDGEDB"})
res = apply([{"nodeId": I3, "category": "mapglobal", "key": "ZAUTOEDGENS|ZAutoEG"}])
check("mapping to a missing DB/namespace: refused with a reason (or applied) - never silent", res[0]["ok"] or res[0].get("error"), res)
print("   info: mapping-without-DB ->", res[0].get("ok"), res[0].get("error", "")[:160])
res = apply([{"nodeId": I2, "category": "database", "key": "ZAUTOEDGEDB"}, {"nodeId": I2, "category": "namespace", "key": "ZAUTOEDGENS"}, {"nodeId": I2, "category": "mapglobal", "key": "ZAUTOEDGENS|ZAutoEG"},
            {"nodeId": I2, "category": "webapp", "key": "/zautobadapp"}])
check("full chain DB -> namespace -> mapping -> web app applies in dependency order", all(r["ok"] for r in res), res)

# c. web app exists with another namespace
call(N1, "POST", "/applications", {"Name": "/zautoedge", "NameSpace": "USER", "Enabled": 1, "Description": "edge"})
call(N2, "POST", "/applications", {"Name": "/zautoedge", "NameSpace": "%SYS", "Enabled": 1, "Description": "edge", "Path": MGR + "../csp/zautoedge/"})
res = apply([{"nodeId": I2, "category": "webapp", "key": "/zautoedge"}])
c, wa = call(N2, "GET", "/applications/detail?name=" + q("/zautoedge"))
check("web app with other namespace: overwritten with the primary's namespace, member keeps its own physical path", res[0]["ok"] and wa.get("NameSpace") == "USER" and "zautoedge" in wa.get("Path", ""), (res, wa))

# d. user exists with different roles; e. role referencing a resource missing on the member
call(N1, "POST", "/resources", {"Name": "ZAutoOnlyRes", "Description": "only primary", "PublicPermission": ""})
call(N1, "POST", "/roles", {"Name": "ZAutoEdgeRole", "Description": "e", "Resources": "ZAutoOnlyRes:RW"})
res = apply([{"nodeId": I3, "category": "role", "key": "ZAutoEdgeRole"}])
c, rg = call(N3, "GET", "/roles/ZAutoEdgeRole")
check("role referencing a resource missing on the member: applied or refused with a reason, never silent", res[0]["ok"] or res[0].get("error"), res)
print("   info: role-without-resource ->", res[0].get("ok"), (res[0].get("error") or json.dumps(rg))[:200])
call(N1, "POST", "/users", {"Name": "zautoedgeuser", "Password": "ZautoPw#12345", "Roles": "ZAutoEdgeRole", "FullName": "E"})
call(N3, "POST", "/users", {"Name": "zautoedgeuser", "Password": "ZautoPw#12345", "Roles": "%Operator", "FullName": "E"})
res = apply([{"nodeId": I3, "category": "resource", "key": "ZAutoOnlyRes"}, {"nodeId": I3, "category": "role", "key": "ZAutoEdgeRole"}, {"nodeId": I3, "category": "user", "key": "zautoedgeuser"}])
c, ur = call(N3, "GET", "/users/zautoedgeuser")
check("user existing with different roles: roles replaced by the primary's", all(r["ok"] for r in res) and "ZAutoEdgeRole" in json.dumps(ur) and "%Operator" not in json.dumps(ur.get("Roles", "")), (res, ur.get("Roles")))

# h. SSL config, same name, different cert file already on the member
sh(C1, "mkdir -p %scerts; openssl req -x509 -newkey rsa:2048 -nodes -keyout %scerts/zautoedgekey.pem -out %scerts/zautoedgecert.pem -subj /CN=p -days 2 2>/dev/null" % (MGR, MGR, MGR))
sh(C2, "mkdir -p %scerts; openssl req -x509 -newkey rsa:2048 -nodes -keyout %scerts/zautoedgekey.pem -out %scerts/zautoedgecert.pem -subj /CN=m -days 2 2>/dev/null" % (MGR, MGR, MGR))
h_p = sh(C1, "sha1sum %scerts/zautoedgecert.pem | cut -d' ' -f1" % MGR)
h_m = sh(C2, "sha1sum %scerts/zautoedgecert.pem | cut -d' ' -f1" % MGR)
c, r = call(N1, "POST", "/ssl-configs", {"Name": "ZAutoSSLX", "Enabled": 1, "CertificateFile": MGR + "certs/zautoedgecert.pem", "PrivateKeyFile": MGR + "certs/zautoedgekey.pem"})
check("SSL setup on primary", ok(c, r), (c, r))
res = apply([{"nodeId": I2, "category": "sslconfig", "key": "ZAutoSSLX"}])
check("SSL: different file of the same name on the member is replaced, the old one is kept as .replaced-*", res[0]["ok"] and sh(C2, "sha1sum %scerts/zautoedgecert.pem | cut -d' ' -f1" % MGR) == h_p
      and sh(C2, "sha1sum %scerts/zautoedgecert.pem.replaced-* | cut -d' ' -f1" % MGR) == h_m and "was kept as" in res[0].get("info", ""), (res, sh(C2, "ls %scerts" % MGR)))

# k. unreachable node
c, dn = call(N1, "POST", "/nodes", {"hostname": "zauto-unreachable.invalid", "webServerPort": 80, "username": "x", "password": "y"})
pv, ids, pit = preview()
bad = [n for n in pv["nodes"] if n["hostname"] == "zauto-unreachable.invalid"][0]
check("unreachable node: preview reports it as skipped with a reason, others unaffected", not bad["ok"] and bad.get("error") and len(ids) == 2, bad)
res = apply([{"nodeId": dn["id"], "category": "resource", "key": "ZAutoEdgeRes"}])
check("node not Ready: apply reports the item as failed with the reason, without blocking", not res[0]["ok"] and "not Ready" in res[0].get("error", ""), res)

# j. refusal when the target is the primary
c, r = call(N1, "POST", "/sync/import", {"from": "x", "items": []})
check("a primary refuses node-to-node imports (also covers 'two primaries' / target promoted mid-apply)", c == 400 and "primary" in str(r.get("error")), (c, r))

cleanup()
for b in (N1, N2, N3):
    c, iv = call(b, "GET", "/sync/inventory?payload=0")
    left = [i["key"] for i in iv["items"] if "zauto" in i["key"].lower()]
    check("cleanup: nothing ZAuto* left on " + b.split("//")[1].split("/")[0], not left, left)
check("cleanup: directories/files gone", not sh(C2, "ls -d %szauto* 2>/dev/null" % MGR) and not sh(C3, "ls -d %szauto* 2>/dev/null" % MGR), sh(C2, "ls -d %szauto*" % MGR))
fails = [l for l, p in results if not p]
print("\n%d/%d passed" % (len(results) - len(fails), len(results)))
sys.exit(1 if fails else 0)
