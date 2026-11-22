"""M4 node registry + baseline mirror-config sync tests.
Usage: python3 -I tests/api/sync_test.py   (3-node lab; IMPHC_BASE = the mirror PRIMARY, default :52773)
Override IMPHC_BACKUP / IMPHC_ASYNC (default :52774 / :52775). IMPHC_NODE2_HOST / IMPHC_NODE3_HOST are the
addresses the PRIMARY uses to reach the other members' Web Gateways (default: the lab's docker-network names).
Creates only ZSync* objects (resource/role/user/app/db/namespace/mapping/task) and removes them from all three nodes."""
import sys, os, json, urllib.parse
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import api

PRIMARY = os.environ.get("IMPHC_BASE", "http://localhost:52773/api/imphc")
BACKUP = os.environ.get("IMPHC_BACKUP", "http://localhost:52774/api/imphc")
ASYNC = os.environ.get("IMPHC_ASYNC", "http://localhost:52775/api/imphc")
HOST2 = os.environ.get("IMPHC_NODE2_HOST", "imphc-webgateway2")
HOST3 = os.environ.get("IMPHC_NODE3_HOST", "imphc-webgateway3")
PW = "ZsyncPw#12345"      # password of the seeded user: must never travel as plaintext
DUMMY_PW = "Zs3cretNodePw!"  # password of a throw-away registry node: must never be echoed
results = []
q = urllib.parse.quote


def call(base, method, path, body=None):
    api.BASE = base
    return api.call(method, path, body)


def check(label, cond, detail=""):
    results.append((label, bool(cond)))
    print(("PASS " if cond else "FAIL ") + label + ("" if cond else "  -> " + str(detail)[:1500]))


def ok(c, r):
    return c in (200, 201) and not (isinstance(r, dict) and (r.get("ok") in (False, 0) or r.get("error")))


def cleanup():
    for base in (PRIMARY, BACKUP, ASYNC):
        call(base, "DELETE", "/applications/detail?name=" + q("/zsyncapp"))
        call(base, "DELETE", "/mappings/global/ZSYNCNS/ZSyncG")
        call(base, "DELETE", "/namespaces/ZSYNCNS")
        call(base, "DELETE", "/databases/ZSYNCDB?deleteFile=1")
        call(base, "DELETE", "/ssl-configs/ZSyncSSL")
        call(base, "DELETE", "/users/zsyncuser")
        call(base, "DELETE", "/roles/ZSyncRole")
        call(base, "DELETE", "/roles/ZSyncDiffRole")
        call(base, "DELETE", "/resources/ZSyncRes")
        call(base, "DELETE", "/resources/ZSyncDiffRes")
        c, tasks = call(base, "GET", "/tasks")
        for t in tasks if isinstance(tasks, list) else []:
            if t.get("name") == "ZSyncTask":
                call(base, "DELETE", "/tasks/%s" % t["id"])
    c, nodes = call(PRIMARY, "GET", "/nodes")
    for n in nodes if isinstance(nodes, list) else []:
        if n["hostname"] in (HOST2, HOST3, "zsync-unreachable.invalid"):
            call(PRIMARY, "DELETE", "/nodes/%s" % n["id"])


def items_by_key(inv):
    return {(i["category"], i["key"]): i for i in inv["items"]}


cleanup()
c, s0 = call(PRIMARY, "GET", "/sync/settings")
check("primary is the mirror primary", c == 200 and s0.get("isPrimary") in (1, True), s0)
orig_keep = s0.get("keepMirrorConfigInSync") in (1, True)

# ---------------------------------------------------------------- registry CRUD
c, sug = call(PRIMARY, "GET", "/nodes/suggestions")
check("suggestions list the other mirror members", c == 200 and {x["memberName"] for x in sug} >= {"NODE2", "NODE3"}
      and all("address" in x for x in sug), sug)

c, n2 = call(PRIMARY, "POST", "/nodes", {"hostname": HOST2, "webServerPort": 80, "username": "_SYSTEM", "password": "sys"})
check("create node2", c == 201 and n2.get("hasPassword") in (1, True), (c, n2))
c, n3 = call(PRIMARY, "POST", "/nodes", {"hostname": HOST3, "webServerPort": 80, "username": "_SYSTEM", "password": "sys"})
check("create node3", c == 201, (c, n3))
c, dummy = call(PRIMARY, "POST", "/nodes", {"hostname": "zsync-unreachable.invalid", "webServerPort": 80, "username": "x", "password": DUMMY_PW})
check("create dummy node with a recognisable password", c == 201, (c, dummy))
c, r = call(PRIMARY, "POST", "/nodes", {"hostname": "", "webServerPort": 0, "username": ""})
check("create validates required fields", c == 400 and r.get("error"), (c, r))
c, r = call(PRIMARY, "PUT", "/nodes/%s" % dummy["id"], {"username": "y"})
check("edit without password keeps it", c == 200 and r.get("hasPassword") in (1, True) and r.get("username") == "y", r)

c, r = call(PRIMARY, "POST", "/nodes/%s/test" % n2["id"])
check("test connection node2 -> installed, Backup", c == 200 and r.get("ok") and r.get("installed") in (1, True)
      and r.get("mirrorRole") == "Backup" and r.get("mirrorMemberName") == "NODE2" and r.get("state") == "Ready", r)
c, r = call(PRIMARY, "POST", "/nodes/%s/test" % n3["id"])
check("test connection node3 -> installed, Async", c == 200 and r.get("ok") and r.get("mirrorRole") == "Async", r)
c, r = call(PRIMARY, "POST", "/nodes/%s/test" % dummy["id"])
check("test connection to an unreachable host fails with a reason", c == 200 and not r.get("ok") and r.get("error")
      and r.get("installed") in (0, False), r)
c, bad = call(PRIMARY, "POST", "/nodes", {"hostname": HOST2, "webServerPort": 80, "username": "_SYSTEM", "password": "wrong"})
check("duplicate hostname refused", c == 400, (c, bad))

blob = ""
for method, path in (("GET", "/nodes"), ("GET", "/nodes/%s" % dummy["id"]), ("POST", "/nodes/%s/test" % dummy["id"]), ("GET", "/sync/audit")):
    blob += json.dumps(call(PRIMARY, method, path)[1])
check("password never echoed (list/get/test/audit)", DUMMY_PW not in blob and '"password"' not in blob.lower() and "IRISPassword" not in blob, "")
c, r = call(PRIMARY, "POST", "/sql", {"namespace": "%SYS", "query": "SELECT IRISUsername, IRISPasswordEncrypted FROM IMPHC_Data.Node"})
stored = json.dumps(r)
check("stored password is not plaintext", c == 200 and DUMMY_PW not in stored and '"sys"' not in stored and "IRISPasswordEncrypted" in stored, r)
call(PRIMARY, "DELETE", "/nodes/%s" % dummy["id"])
c, r = call(PRIMARY, "GET", "/nodes/%s" % dummy["id"])
check("delete node", c == 400 or c == 404, (c, r))

# ---------------------------------------------------------------- settings toggle
c, r = call(PRIMARY, "PUT", "/sync/settings", {"keepMirrorConfigInSync": True})
check("enable without confirm refused", c == 400 and "confirm" in str(r.get("error")), (c, r))
c, r = call(BACKUP, "PUT", "/sync/settings", {"keepMirrorConfigInSync": True, "confirm": True})
check("enable on a non-primary refused with a clear error", c == 400 and "primary" in str(r.get("error")), (c, r))
c, r = call(PRIMARY, "PUT", "/sync/settings", {"keepMirrorConfigInSync": True, "confirm": True})
check("enable on primary with confirm", c == 200 and r.get("keepMirrorConfigInSync") in (1, True), (c, r))
c, r = call(PRIMARY, "PUT", "/sync/settings", {"keepMirrorConfigInSync": bool(orig_keep)})
check("toggle restored", c == 200 and (r.get("keepMirrorConfigInSync") in (1, True)) == orig_keep, (c, r))

# ---------------------------------------------------------------- seed differences (primary only, one differing object)
def mk(label, base, path, body):
    c, r = call(base, "POST", path, body)
    check(label, ok(c, r), (c, r))


mk("seed resource", PRIMARY, "/resources", {"Name": "ZSyncRes", "Description": "zsync", "PublicPermission": ""})
mk("seed role", PRIMARY, "/roles", {"Name": "ZSyncRole", "Description": "zsync", "Resources": "ZSyncRes:RW"})
mk("seed user", PRIMARY, "/users", {"Name": "zsyncuser", "Password": PW, "Roles": "ZSyncRole", "FullName": "ZSync"})
mk("seed SSL config (no files: cert file copy is M6)", PRIMARY, "/ssl-configs", {"Name": "ZSyncSSL", "Description": "zsync", "Enabled": 1})
mk("seed db", PRIMARY, "/databases", {"name": "ZSYNCDB", "directory": "/usr/irissys/mgr/zsyncdb/", "size": 1})
mk("seed namespace", PRIMARY, "/namespaces", {"name": "ZSYNCNS", "globalsDatabase": "ZSYNCDB", "routinesDatabase": "ZSYNCDB"})
mk("seed mapping", PRIMARY, "/mappings", {"type": "global", "namespace": "ZSYNCNS", "name": "ZSyncG", "database": "USER"})
mk("seed web app", PRIMARY, "/applications", {"Name": "/zsyncapp", "NameSpace": "ZSYNCNS", "Enabled": 1, "Description": "zsync"})
mk("seed task", PRIMARY, "/tasks", {"name": "ZSyncTask", "namespace": "%SYS", "taskClass": "%SYS.Task.PurgeAudit",
                                    "timePeriod": 0, "timePeriodEvery": 1, "dailyFrequency": 0, "suspended": True})
# the differing object: exists on all three, different Description on the primary
mk("seed differing resource (primary)", PRIMARY, "/resources", {"Name": "ZSyncDiffRes", "Description": "primary wording", "PublicPermission": ""})
mk("seed differing resource (backup)", BACKUP, "/resources", {"Name": "ZSyncDiffRes", "Description": "member wording", "PublicPermission": ""})
mk("seed differing resource (async)", ASYNC, "/resources", {"Name": "ZSyncDiffRes", "Description": "member wording", "PublicPermission": ""})

# ---------------------------------------------------------------- inventory
c, inv1 = call(PRIMARY, "GET", "/sync/inventory")
check("primary inventory", c == 200 and inv1["role"] == "Primary" and inv1["member"] == "NODE1" and inv1["items"], inv1 if c != 200 else c)
cats = {i["category"] for i in inv1["items"]}
check("inventory covers the plan §6 categories", cats >= {"resource", "role", "user", "webapp", "sslconfig", "database", "namespace", "mapglobal", "task"}, sorted(cats))
check("every item has category/key/hash/payload", all(i.get("hash") and i.get("payload") and i.get("key") for i in inv1["items"]), "")
k1 = items_by_key(inv1)
check("seeded objects present", all(k in k1 for k in [("resource", "ZSyncRes"), ("role", "ZSyncRole"), ("user", "zsyncuser"), ("webapp", "/zsyncapp"),
      ("database", "ZSYNCDB"), ("namespace", "ZSYNCNS"), ("mapglobal", "ZSYNCNS|ZSyncG"), ("task", "ZSyncTask")]), sorted(k for k in k1 if "ync" in k[1].lower()))
check("no plaintext password in the inventory", PW not in json.dumps(inv1), "")
check("user payload is IRIS's own export (hash + salt, no clear text)", "<Password>" in k1[("user", "zsyncuser")]["payload"] and "<Salt>" in k1[("user", "zsyncuser")]["payload"], "")
check("excluded SSL private-key password", "<PrivateKeyPassword>" not in json.dumps([i["payload"] for i in inv1["items"] if i["category"] == "sslconfig"]), "")
c, inv2 = call(BACKUP, "GET", "/sync/inventory")
check("backup inventory", c == 200 and inv2["role"] == "Backup" and inv2["member"] == "NODE2", inv2 if c != 200 else c)
k2 = items_by_key(inv2)
check("seeded objects missing on backup, differing one present", ("resource", "ZSyncRes") not in k2 and ("resource", "ZSyncDiffRes") in k2, "")
check("hash differs for the differing object only", k1[("resource", "ZSyncDiffRes")]["hash"] != k2[("resource", "ZSyncDiffRes")]["hash"]
      and k1[("resource", "%Admin_Secure")]["hash"] == k2[("resource", "%Admin_Secure")]["hash"], "")
check("stock users hash equal across nodes despite different password salts", k1[("user", "_SYSTEM")]["hash"] == k2[("user", "_SYSTEM")]["hash"], "")
c, nop = call(PRIMARY, "GET", "/sync/inventory?payload=0")
check("payload=0 returns hashes only", c == 200 and not any("payload" in i for i in nop["items"]), "")

# ---------------------------------------------------------------- preview
c, pv = call(PRIMARY, "POST", "/sync/preview")
check("preview ok", c == 200 and pv["primary"]["memberName"] == "NODE1", (c, pv if c != 200 else ""))
ids = {n["memberName"]: n["id"] for n in pv["nodes"] if n.get("ok")}
check("preview reaches both members", set(ids) == {"NODE2", "NODE3"}, pv["nodes"])
pitems = {(i["category"], i["key"]): i for i in pv["items"]}
seeded = [("resource", "ZSyncRes"), ("sslconfig", "ZSyncSSL"), ("role", "ZSyncRole"), ("user", "zsyncuser"), ("webapp", "/zsyncapp"), ("database", "ZSYNCDB"),
          ("namespace", "ZSYNCNS"), ("mapglobal", "ZSYNCNS|ZSyncG"), ("task", "ZSyncTask")]
for m in ("NODE2", "NODE3"):
    check("preview: seeded objects missing on " + m, all(pitems[k]["nodes"][ids[m]] == "missing" for k in seeded), {k: pitems[k]["nodes"] for k in seeded})
    check("preview: differing object 'different' on " + m, pitems[("resource", "ZSyncDiffRes")]["nodes"][ids[m]] == "different", "")
    check("preview: stock objects identical on " + m, pitems[("resource", "%Admin_Secure")]["nodes"][ids[m]] == "identical", "")
check("preview items follow apply order (resources before roles before users)",
      [i["category"] for i in pv["items"]][:1] == ["resource"] and [i["category"] for i in pv["items"]].index("role") < [i["category"] for i in pv["items"]].index("user"), "")

# ---------------------------------------------------------------- apply: all missing on both + the differing one on NODE2 only
sel = []
for m in ("NODE2", "NODE3"):
    for (cat, key), it in pitems.items():
        if it["nodes"][ids[m]] == "missing" and ("zsync" in key.lower()):
            sel.append({"nodeId": ids[m], "category": cat, "key": key})
sel.append({"nodeId": ids["NODE2"], "category": "resource", "key": "ZSyncDiffRes"})
c, r = call(PRIMARY, "POST", "/sync/apply", {"items": sel})
check("apply without confirm refused", c == 400 and "confirm" in str(r.get("error")), (c, r))
c, r = call(BACKUP, "POST", "/sync/apply", {"items": sel, "confirm": True})
check("apply on a non-primary refused", c == 400 and "primary" in str(r.get("error")), (c, r))
c, r = call(PRIMARY, "POST", "/sync/import", {"from": "x", "items": []})
check("import on the primary refused", c == 400 and "primary" in str(r.get("error")), (c, r))
c, ap = call(PRIMARY, "POST", "/sync/apply", {"items": sel, "confirm": True})
check("apply returns per-item results", c == 200 and len(ap["results"]) == len(sel), (c, ap))
check("apply: every selected item ok", ap["failed"] == 0 and ap["ok"] == len(sel), [x for x in ap["results"] if not x["ok"]])
check("apply: no hash-mismatch warnings", not [x for x in ap["results"] if x.get("warning")], [x for x in ap["results"] if x.get("warning")])
c, d2 = call(BACKUP, "GET", "/resources/ZSyncDiffRes")
check("differing object overwritten on NODE2", d2.get("Description") == "primary wording", d2)
c, d3 = call(ASYNC, "GET", "/resources/ZSyncDiffRes")
check("differing object left alone on NODE3 (not selected)", d3.get("Description") == "member wording", d3)
c, u = call(BACKUP, "GET", "/users/zsyncuser")
check("user exists on NODE2 with its role", c == 200 and "ZSyncRole" in str(u.get("Roles", u)), u)

# ---------------------------------------------------------------- re-diff
c, pv2 = call(PRIMARY, "POST", "/sync/preview")
p2 = {(i["category"], i["key"]): i for i in pv2["items"]}
bad = [(k, m) for k in seeded for m in ("NODE2", "NODE3") if p2[k]["nodes"][ids[m]] != "identical"]
check("re-diff: all applied items identical on both members", not bad, bad)
check("re-diff: differing object identical on NODE2, still different on NODE3",
      p2[("resource", "ZSyncDiffRes")]["nodes"][ids["NODE2"]] == "identical" and p2[("resource", "ZSyncDiffRes")]["nodes"][ids["NODE3"]] == "different", p2[("resource", "ZSyncDiffRes")]["nodes"])
c, nl = call(PRIMARY, "GET", "/nodes")
check("node last sync status recorded", all("Applied" in n["lastSyncStatus"] for n in nl if n["id"] in ids.values()), [n["lastSyncStatus"] for n in nl])

# ---------------------------------------------------------------- audit
c, au = call(PRIMARY, "GET", "/sync/audit?limit=300")
msgs = [a["message"] for a in au if a["category"] == "sync"]
check("audit: every applied item recorded (who/what/from/to/result)", all(any(x["key"] in m and "from NODE1" in m and "to " + x["hostname"] in m and ": ok" in m for m in msgs) for x in ap["results"]), msgs[:3])
check("audit: actor recorded, no secrets", all(a["actor"] for a in au) and PW not in json.dumps(au) and DUMMY_PW not in json.dumps(au), "")
c, au2 = call(BACKUP, "GET", "/sync/audit?limit=300")
check("audit on the receiving member", any("received" in a["message"] and "ZSyncRes" in a["message"] for a in au2), au2[:2])

# ---------------------------------------------------------------- cleanup
if os.environ.get("ZSYNC_KEEP"):  # debugging: leave the ZSync* objects in place
    sys.exit(0)
cleanup()
c, pv3 = call(PRIMARY, "GET", "/sync/inventory?payload=0")
check("cleanup: primary has no ZSync* left", not [i for i in pv3["items"] if "zsync" in i["key"].lower()], "")
for name, base in (("NODE2", BACKUP), ("NODE3", ASYNC)):
    c, iv = call(base, "GET", "/sync/inventory?payload=0")
    check("cleanup: %s has no ZSync* left" % name, not [i for i in iv["items"] if "zsync" in i["key"].lower()], [i["key"] for i in iv["items"] if "zsync" in i["key"].lower()])

fails = [l for l, p in results if not p]
print("\n%d/%d passed" % (len(results) - len(fails), len(results)))
sys.exit(1 if fails else 0)
