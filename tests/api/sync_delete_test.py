"""Config sync: deletions, pending (waiting for a database) and interoperability-enabled namespaces (3-node lab).
Usage: python3 -I tests/api/sync_delete_test.py     (HCMP_BASE = the mirror PRIMARY, default :52773; NODE1 must be primary)
Env as autosync_test.py: HCMP_BACKUP / HCMP_ASYNC, HCMP_NODE2_HOST / HCMP_NODE3_HOST, HCMP_C1 / HCMP_C2 / HCMP_C3 (container names).
Creates only ZDel* objects (a mirrored test database for the pending part: added to the mirror and copied like mirror_test /
mirror_copy_test do) and removes them from all three nodes. Leaves keepMirrorConfigInSync as it found it."""
import sys, os, json, time, subprocess, urllib.parse
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import api

N1 = os.environ.get("HCMP_BASE", "http://localhost:52773/api/hcmp")
N2 = os.environ.get("HCMP_BACKUP", "http://localhost:52774/api/hcmp")
N3 = os.environ.get("HCMP_ASYNC", "http://localhost:52775/api/hcmp")
HOST2 = os.environ.get("HCMP_NODE2_HOST", "hcmp-node2")
HOST3 = os.environ.get("HCMP_NODE3_HOST", "hcmp-node3")
C1, C2, C3 = (os.environ.get("HCMP_C1", "hcmp-discovery"), os.environ.get("HCMP_C2", "hcmp-node2"), os.environ.get("HCMP_C3", "hcmp-node3"))
SUF = str(int(time.time()))[-6:]
MIRDB = "ZDELMIR" + SUF            # mirrored on the primary, copied to the members later
MIRDIR = "/usr/irissys/mgr/zdelmir%s/" % SUF
q = urllib.parse.quote
results = []


def call(base, method, path, body=None):
    api.BASE = base
    return api.call(method, path, body)


def check(label, cond, detail=""):
    results.append((label, bool(cond)))
    print(("PASS " if cond else "FAIL ") + label + ("" if cond else "  -> " + str(detail)[:1500]), flush=True)


def ok(c, r):
    return c in (200, 201, 202) and not (isinstance(r, dict) and (r.get("ok") in (False, 0) or r.get("error")))


def dx(container, cmd):
    return subprocess.run(["docker", "exec", container, "sh", "-c", cmd], capture_output=True, text=True).stdout.strip()


def wait(cond, timeout=90, step=3):
    end = time.time() + timeout
    while time.time() < end:
        try:
            v = cond()
            if v:
                return v
        except Exception:
            pass
        time.sleep(step)
    return None


def inv(base):
    c, r = call(base, "GET", "/sync/inventory?payload=0")
    return {(i["category"], i["key"]): i["hash"] for i in r["items"]} if c == 200 else {}


def has(base, cat, key):
    return (cat, key) in inv(base)


def gone_everywhere(keys):
    return all(not has(b, c, k) for b in (N2, N3) for c, k in keys)


def ns_list(base):
    c, r = call(base, "GET", "/interop/namespaces")
    return [n["name"].upper() for n in r] if c == 200 and isinstance(r, list) else []


def auto_status():
    return call(N1, "GET", "/sync/auto/status")[1]


def cleanup():
    for base in (N1, N2, N3):
        for app in ("/zdelapp", "/zdelnsapp", "/zdelmanapp", "/zdelpnapp"):
            call(base, "DELETE", "/applications/detail?name=" + q(app))
        for ns in ("ZDELNS", "ZDELIX", "ZDELMANNS", "ZDELPN"):
            call(base, "DELETE", "/namespaces/" + ns, {"removeDependents": True})
        for db in ("ZDELDB", "ZDELIX", "ZDELMANDB", MIRDB):
            call(base, "DELETE", "/databases/%s?deleteFile=1" % db)
        call(base, "DELETE", "/users/zdeluser")
        for r in ("ZDelRole", "ZDelMemberOnly", "ZDelManRole", "%HS_DB_ZDELIX"):
            call(base, "DELETE", "/roles/" + q(r))
        for r in ("ZDelRes", "ZDelManRes", "%DB_ZDELIX"):
            call(base, "DELETE", "/resources/" + q(r))
    for c in (C1, C2, C3):  # through IRIS (off the mirror, dismount, DeleteDatabase): never rm -rf a database IRIS still has
        kept = api.drop_databases(c, "/usr/irissys/mgr/zdel")
        if kept: print("WARNING %s: test databases kept (still mounted/mirrored): %s" % (c, kept))
    c, nodes = call(N1, "GET", "/nodes")
    for n in nodes if isinstance(nodes, list) else []:
        if n["hostname"] in (HOST2, HOST3):
            call(N1, "DELETE", "/nodes/%s" % n["id"])


cleanup()
c, s0 = call(N1, "GET", "/sync/settings")
check("NODE1 is the mirror primary", c == 200 and s0.get("isPrimary") in (1, True), s0)
orig_keep = s0.get("keepMirrorConfigInSync") in (1, True)
orig_interval = (s0.get("autoSync") or {}).get("intervalSeconds", 60)

c, n2 = call(N1, "POST", "/nodes", {"hostname": HOST2, "webServerPort": 80, "username": "_SYSTEM", "password": "sys"})
c, n3 = call(N1, "POST", "/nodes", {"hostname": HOST3, "webServerPort": 80, "username": "_SYSTEM", "password": "sys"})
call(N1, "POST", "/nodes/%s/test" % n2["id"])
c, r = call(N1, "POST", "/nodes/%s/test" % n3["id"])
check("nodes registered and Ready", r.get("state") == "Ready", r)
call(N1, "PUT", "/sync/auto/interval", {"seconds": 15})
c, r = call(N1, "PUT", "/sync/settings", {"keepMirrorConfigInSync": True, "confirm": True})
check("auto-sync on", c == 200 and r.get("keepMirrorConfigInSync"), (c, r))


def mk(label, base, path, body):
    c, r = call(base, "POST", path, body)
    check(label, ok(c, r), (c, r))


# ---------------------------------------------------------------- 1. create everything on the primary, it reaches both members
mk("resource", N1, "/resources", {"Name": "ZDelRes", "Description": "zdel", "PublicPermission": ""})
mk("role", N1, "/roles", {"Name": "ZDelRole", "Description": "zdel", "Resources": "ZDelRes:RW"})
mk("user", N1, "/users", {"Name": "zdeluser", "Password": "ZdelPw#12345", "Roles": "ZDelRole", "FullName": "ZDel"})
mk("web app in USER", N1, "/applications", {"Name": "/zdelapp", "NameSpace": "USER", "Enabled": 1, "Description": "zdel"})
mk("database", N1, "/databases", {"name": "ZDELDB", "directory": "/usr/irissys/mgr/zdeldb/", "size": 1})
mk("namespace", N1, "/namespaces", {"name": "ZDELNS", "globalsDatabase": "ZDELDB", "routinesDatabase": "ZDELDB"})
mk("web app of the namespace", N1, "/applications", {"Name": "/zdelnsapp", "NameSpace": "ZDELNS", "Enabled": 1, "Description": "zdel"})
mk("member-only role on NODE2", N2, "/roles", {"Name": "ZDelMemberOnly", "Description": "only here"})
keys1 = [("resource", "ZDelRes"), ("role", "ZDelRole"), ("user", "zdeluser"), ("webapp", "/zdelapp"), ("database", "ZDELDB"), ("namespace", "ZDELNS"), ("webapp", "/zdelnsapp")]


def all_there(keys):
    i1 = inv(N1)
    return all(k in inv(b) and inv(b)[k] == i1[k] for b in (N2, N3) for k in keys)


check("everything reached NODE2 and NODE3 with identical hashes", wait(lambda: all_there(keys1), 120, 3), {k: [inv(b).get(k) for b in (N1, N2, N3)] for k in keys1})
files_before = {c_: dx(c_, "ls /usr/irissys/mgr/zdeldb/") for c_ in (C2, C3)}

# ---------------------------------------------------------------- 2. interoperability-enabled namespace is enabled on the members
mk("namespace ZDELIX + its database", N1, "/namespaces", {"name": "ZDELIX", "createDatabase": True})
c, r = call(N1, "POST", "/interop/enable", {"namespace": "ZDELIX"})
check("interoperability enabled on the primary", c == 200 and r.get("enabled"), (c, r))
check("namespace item carries the interop flag (hash includes it)", wait(lambda: has(N1, "namespace", "ZDELIX"), 20, 2), "")
c, inv_full = call(N1, "GET", "/sync/inventory")
nsit = [i for i in inv_full["items"] if i["category"] == "namespace" and i["key"] == "ZDELIX"]
check("inventory: ZDELIX has interop = true, ZDELNS false", nsit and nsit[0].get("interop") in (1, True)
      and [i for i in inv_full["items"] if i["key"] == "ZDELNS" and i["category"] == "namespace"][0].get("interop") in (0, False), nsit)
check("ZDELIX is interop-enabled on NODE2 and NODE3 (/interop/namespaces)", wait(lambda: all("ZDELIX" in ns_list(b) for b in (N2, N3)), 300, 5), [ns_list(b) for b in (N2, N3)])


def settled():
    c, pv = call(N1, "POST", "/sync/preview")
    ids = [n["id"] for n in pv["nodes"] if n.get("ok")]
    bad = [(i["category"], i["key"], i["nodes"]) for i in pv["items"] if ("zdelix" in i["key"].lower()) and any(i["nodes"].get(n) not in ("identical", None) for n in ids)]
    return not bad, bad


good, bad = settled()
if not good:   # a cycle may be in flight: one more try after the next run
    time.sleep(40)
    good, bad = settled()
check("no endless 'different' loop: ZDELIX namespace/web apps/roles settle as identical", good, bad)
st = auto_status()
check("last run: nothing failed", st["lastRun"].get("failed") == 0 and not st["lastRun"].get("errors"), st["lastRun"])

# ---------------------------------------------------------------- 3. deletions propagate (automatic)
call(N1, "DELETE", "/users/zdeluser")
call(N1, "DELETE", "/roles/ZDelRole")
call(N1, "DELETE", "/applications/detail?name=" + q("/zdelapp"))
c, r = call(N1, "DELETE", "/namespaces/ZDELNS", {"removeDependents": True})   # takes /zdelnsapp with it on the primary
check("namespace ZDELNS deleted on the primary with its web app", ok(c, r) and any("zdelnsapp" in x for x in r.get("removed", [])), (c, r))
call(N1, "DELETE", "/databases/ZDELDB")
call(N1, "DELETE", "/resources/ZDelRes")
gone = [("user", "zdeluser"), ("role", "ZDelRole"), ("webapp", "/zdelapp"), ("namespace", "ZDELNS"), ("webapp", "/zdelnsapp"), ("database", "ZDELDB"), ("resource", "ZDelRes")]
check("user, role, web app, namespace (+ its web app), database, resource deleted on NODE2 and NODE3", wait(lambda: gone_everywhere(gone), 150, 3),
      {b: [k for k in gone if has(b, *k)] for b in (N2, N3)})
for name, c_ in (("NODE2", C2), ("NODE3", C3)):
    check("%s: the database directory and its content stay (configuration entry removed only)" % name,
          dx(c_, "ls /usr/irissys/mgr/zdeldb/") == files_before[c_] and dx(c_, "test -d /usr/irissys/mgr/zdeldb && echo yes") == "yes", dx(c_, "ls /usr/irissys/mgr/zdeldb/"))
check("member-only role is NOT deleted (never synced from the primary)", has(N2, "role", "ZDelMemberOnly"), "")
c, pv = call(N1, "POST", "/sync/preview")
n2id = [n for n in pv["nodes"] if n.get("memberName") == "NODE2"][0]
check("member-only role reported as extra on NODE2", {"category": "role", "key": "ZDelMemberOnly"} in (n2id.get("extraItems") or []), n2id.get("extraItems"))
c, au = call(N1, "GET", "/sync/audit?limit=400")
blob = " ".join(a["message"] for a in au)
check("deletions audited on the primary (who/what/where)", all(x in blob for x in ("user zdeluser", "role ZDelRole", "namespace ZDELNS")) and "deleted (gone from the primary)" in blob, blob[:400])
c, au2 = call(N2, "GET", "/sync/audit?limit=400")
check("deletions audited on the member", "received user zdeluser" in " ".join(a["message"] for a in au2), "")

# the interop namespace goes with its web apps / roles
c, r = call(N1, "DELETE", "/namespaces/ZDELIX", {"removeDependents": True})
call(N1, "DELETE", "/databases/ZDELIX?deleteFile=1")
check("ZDELIX (interop) deleted on both members", wait(lambda: all("ZDELIX" not in ns_list(b) and not has(b, "namespace", "ZDELIX") for b in (N2, N3)), 150, 3), [ns_list(b) for b in (N2, N3)])
left = [(b, w["name"]) for b in (N2, N3) for w in call(b, "GET", "/applications")[1] if "zdelix" in str(w.get("namespace", "")).lower() or "zdelix" in w["name"].lower()]
check("no ZDELIX web app left on the members", wait(lambda: not [1 for b in (N2, N3) for w in call(b, "GET", "/applications")[1] if "zdelix" in w["name"].lower()], 60, 3), left)

# ---------------------------------------------------------------- 4. pending: a namespace on a database mirrored on the primary, not yet copied
c, r = call(N1, "POST", "/databases", {"name": MIRDB, "directory": MIRDIR, "size": 1})
check("mirror test database created on the primary", ok(c, r), (c, r))
c, r = call(N1, "POST", "/mirror/databases", {"directory": MIRDIR, "mirrorDBName": MIRDB, "copy": "manual"})
check("added to the mirror (copy to the members still to come)", ok(c, r), (c, r))
mk("namespace on the mirrored database", N1, "/namespaces", {"name": "ZDELPN", "globalsDatabase": MIRDB, "routinesDatabase": MIRDB})
mk("web app of that namespace", N1, "/applications", {"Name": "/zdelpnapp", "NameSpace": "ZDELPN", "Enabled": 1, "Description": "zdel"})


def pending_ok():
    s = auto_status()
    by = {p["memberName"]: p for p in s.get("pending", [])}
    if set(by) != {"NODE2", "NODE3"}:
        return None
    return s if all({"namespace", "webapp"} <= {i["category"] for i in p["items"]} for p in by.values()) else None


s = wait(pending_ok, 90, 3)
check("/sync/auto/status lists the namespace and its web app as pending on NODE2 and NODE3", s, auto_status())
if s:
    p2 = [p for p in s["pending"] if p["memberName"] == "NODE2"][0]
    check("pending carries count and a reason naming the database and the node", p2["count"] >= 2 and all(MIRDB in i["reason"] and "NODE2" in i["reason"] for i in p2["items"]), p2)
    check("pending is not failed", s["lastRun"].get("failed") == 0 and s["lastRun"].get("ok"), s["lastRun"])
check("nothing applied on the members while the database is missing", not any(has(b, "namespace", "ZDELPN") or has(b, "webapp", "/zdelpnapp") for b in (N2, N3)), "")
c, pv = call(N1, "POST", "/sync/preview")
row = [i for i in pv["items"] if i["category"] == "namespace" and i["key"] == "ZDELPN"]
check("preview shows status 'pending' with the reason", row and set(row[0]["nodes"].values()) == {"pending"} and all(MIRDB in v for v in row[0]["pending"].values()), row)
# a cycle later: still pending, still not failed (retried, not failing)
time.sleep(35)
s = auto_status()
check("still pending after further cycles, never failed", s["lastRun"].get("failed") == 0 and len(s.get("pending", [])) == 2, s["lastRun"])

# the initial copy brings the database to the members; the primary's to-do list then goes through by itself
c, r = call(N1, "POST", "/mirror/copy", {"directory": MIRDIR})
check("mirror copy started", ok(c, r) and r.get("copyId"), (c, r))
cid = r.get("copyId")
job = wait(lambda: (lambda x: x if x.get("state") in ("Done", "Partial", "Failed") else None)(call(N1, "GET", "/mirror/copy/%s" % cid)[1]), 240, 3)
check("copy job finished", job and job["state"] in ("Done", "Partial"), job)
check("pending namespace and web app applied automatically on both members",
      wait(lambda: all(has(b, "namespace", "ZDELPN") and has(b, "webapp", "/zdelpnapp") for b in (N2, N3)), 180, 3), [(has(b, "namespace", "ZDELPN"), has(b, "webapp", "/zdelpnapp")) for b in (N2, N3)])
s = wait(lambda: (lambda x: x if not x.get("pending") and not x["running"] else None)(auto_status()), 60, 3)
check("pending list empty afterwards, nothing failed", s and s["lastRun"].get("failed") == 0, auto_status())

# ---------------------------------------------------------------- 5. manual sync: deleted items selectable, reverse order
call(N1, "PUT", "/sync/settings", {"keepMirrorConfigInSync": False})
time.sleep(5)
mk("man: resource", N1, "/resources", {"Name": "ZDelManRes", "Description": "zdel", "PublicPermission": ""})
mk("man: role", N1, "/roles", {"Name": "ZDelManRole", "Description": "zdel", "Resources": "ZDelManRes:RW"})
mk("man: database", N1, "/databases", {"name": "ZDELMANDB", "directory": "/usr/irissys/mgr/zdelmandb/", "size": 1})
mk("man: namespace", N1, "/namespaces", {"name": "ZDELMANNS", "globalsDatabase": "ZDELMANDB", "routinesDatabase": "ZDELMANDB"})
mk("man: web app", N1, "/applications", {"Name": "/zdelmanapp", "NameSpace": "ZDELMANNS", "Enabled": 1, "Description": "zdel"})
mkeys = [("resource", "ZDelManRes"), ("role", "ZDelManRole"), ("database", "ZDELMANDB"), ("namespace", "ZDELMANNS"), ("webapp", "/zdelmanapp")]
c, pv = call(N1, "POST", "/sync/preview")
ids = {n["memberName"]: n["id"] for n in pv["nodes"] if n.get("ok")}
sel = [{"nodeId": ids[m], "category": i["category"], "key": i["key"]} for i in pv["items"] if (i["category"], i["key"]) in mkeys for m in ids]
c, ap = call(N1, "POST", "/sync/apply", {"items": sel, "confirm": True})
check("manual apply of the 5 new items to both members", c == 200 and ap["failed"] == 0 and ap["ok"] == len(sel) == 10, (c, ap))
for k in reversed(mkeys):  # referenced objects last
    call(N1, "DELETE", {"resource": "/resources/ZDelManRes", "role": "/roles/ZDelManRole", "database": "/databases/ZDELMANDB", "namespace": "/namespaces/ZDELMANNS", "webapp": "/applications/detail?name=" + q("/zdelmanapp")}[k[0]])
time.sleep(20)
check("flag off: nothing deleted by itself", all(has(b, *k) for b in (N2, N3) for k in mkeys), "")
c, pv = call(N1, "POST", "/sync/preview")
drows = [i for i in pv["items"] if i["nodes"] and "deleted" in i["nodes"].values() and "zdelman" in i["key"].lower()]
check("preview: all 5 items are 'deleted' on both nodes", len(drows) == 5 and all(set(i["nodes"].values()) == {"deleted"} and len(i["nodes"]) == 2 for i in drows), [(i["category"], i["key"], i["nodes"]) for i in pv["items"] if "zdelman" in i["key"].lower()])
order = [i["category"] for i in drows]
rank = ["resource", "role", "user", "sslconfig", "x509", "database", "namespace", "mapglobal", "maproutine", "mappackage", "webapp", "task", "interop"]
check("deleted rows in reverse dependency order (web app, namespace, database, role, resource)", [rank.index(o) for o in order] == sorted([rank.index(o) for o in order], reverse=True), order)
sel = [{"nodeId": nid, "category": i["category"], "key": i["key"]} for i in drows for nid in ids.values()]
c, ap = call(N1, "POST", "/sync/apply", {"items": sel, "confirm": True})
check("manual apply of the deletions: 10 ok, 0 failed", c == 200 and ap["failed"] == 0 and ap["ok"] == 10, (c, ap))
check("deleted on both members", gone_everywhere(mkeys), {b: [k for k in mkeys if has(b, *k)] for b in (N2, N3)})
check("database directory kept on the members after a manual deletion too", all(dx(c_, "test -d /usr/irissys/mgr/zdelmandb && echo yes") == "yes" for c_ in (C2, C3)), "")
# a protected / never-synced object cannot be deleted through apply
c, ap = call(N1, "POST", "/sync/apply", {"items": [{"nodeId": ids["NODE2"], "category": "role", "key": "ZDelMemberOnly"}], "confirm": True})
check("apply refuses to delete a member-only object", c == 200 and ap["failed"] == 1 and ap["ok"] == 0, (c, ap))
check("... and it is still there", has(N2, "role", "ZDelMemberOnly"), "")
# the member refuses by itself too (never trusts the primary): protected objects
c, r = call(N2, "POST", "/sync/import", {"from": "test", "items": [{"category": "user", "key": "_SYSTEM", "delete": True}, {"category": "role", "key": "%All", "delete": True},
                                                                  {"category": "namespace", "key": "USER", "delete": True}, {"category": "database", "key": "USER", "delete": True},
                                                                  {"category": "webapp", "key": "/api/hcmp", "delete": True}]})
check("member refuses to delete _SYSTEM, %All, namespace USER, database HCMP/USER, the HCMP web app",
      c == 200 and [x["ok"] for x in r["results"]] == [False] * 5 and all("protected" in x["error"] or "system" in x["error"] for x in r["results"][:3]) and has(N2, "user", "_SYSTEM"), (c, r))

# ---------------------------------------------------------------- cleanup
call(N1, "PUT", "/sync/settings", {"keepMirrorConfigInSync": False})
for b in (N2, N3, N1):
    call(b, "DELETE", "/applications/detail?name=" + q("/zdelpnapp"))
    call(b, "DELETE", "/namespaces/ZDELPN", {"removeDependents": True})
for b in (N2, N3, N1):
    c, r = call(b, "POST", "/mirror/databases/remove", {"directory": MIRDIR, "confirm": True})
for b in (N2, N3, N1):
    call(b, "DELETE", "/databases/%s?deleteFile=1" % MIRDB)
cleanup()
call(N1, "PUT", "/sync/auto/interval", {"seconds": max(10, int(orig_interval))})
if orig_keep:
    call(N1, "PUT", "/sync/settings", {"keepMirrorConfigInSync": True, "confirm": True})
for b in (N1, N2, N3):
    left = [k for k in inv(b) if "zdel" in k[1].lower()]
    check("cleanup: no ZDel* left on " + b.split("//")[1].split("/")[0], not left, left)
c, s = call(N1, "GET", "/sync/settings")
check("keepMirrorConfigInSync as found", (s.get("keepMirrorConfigInSync") in (1, True)) == orig_keep, s)

fails = [l for l, p in results if not p]
print("\n%d/%d passed" % (len(results) - len(fails), len(results)))
sys.exit(1 if fails else 0)
