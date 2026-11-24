"""M6 ongoing auto-sync + SSL file replication tests (3-node lab, uses docker exec and a real failover).
Usage: python3 -I tests/api/autosync_test.py      (HCMP_BASE = the mirror PRIMARY, default :52773; NODE1 must be primary)
Env: HCMP_BACKUP / HCMP_ASYNC (default :52774 / :52775), HCMP_NODE2_HOST / HCMP_NODE3_HOST (how the primary reaches the
other Web Gateways), HCMP_C1 / HCMP_C2 / HCMP_C3 (container names), AUTOSYNC_NO_FAILOVER=1 to skip the failover phase.
AUTOSYNC_HTTPS=1: register the nodes over https (port 443, verifying client SSL config ZAutoClient with <mgr>/certs/ca.pem), see
scripts/tls/lab-up.sh and doc/plan.md 15.19 (then HCMP_NODE2_HOST/HCMP_NODE3_HOST = hcmp-t2-gw / hcmp-t3-gw, C1/C2/C3 = hcmp-t1/2/3).
Creates only ZAuto* objects and zauto* cert files and removes them from all three nodes. Ends with NODE1 primary, flag off."""
import sys, os, json, time, subprocess, urllib.parse
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import api

N1 = os.environ.get("HCMP_BASE", "http://localhost:52773/api/hcmp")
N2 = os.environ.get("HCMP_BACKUP", "http://localhost:52774/api/hcmp")
N3 = os.environ.get("HCMP_ASYNC", "http://localhost:52775/api/hcmp")
HOST2 = os.environ.get("HCMP_NODE2_HOST", "hcmp-node2")
HOST3 = os.environ.get("HCMP_NODE3_HOST", "hcmp-node3")
C1, C2, C3 = (os.environ.get("HCMP_C1", "hcmp-discovery"), os.environ.get("HCMP_C2", "hcmp-node2"), os.environ.get("HCMP_C3", "hcmp-node3"))
CERTS = "/usr/irissys/mgr/certs/"
OUTSIDE_CA = "/tmp/zautoca.pem"
q = urllib.parse.quote
HTTPS = os.environ.get("AUTOSYNC_HTTPS")
NODE_EXTRA = {"webServerPort": 443, "useHttps": 1, "sslConfig": "ZAutoClient"} if HTTPS else {"webServerPort": 80}
results = []


def call(base, method, path, body=None):
    api.BASE = base
    return api.call(method, path, body)


def check(label, cond, detail=""):
    results.append((label, bool(cond)))
    print(("PASS " if cond else "FAIL ") + label + ("" if cond else "  -> " + str(detail)[:1500]), flush=True)


def ok(c, r):
    return c in (200, 201) and not (isinstance(r, dict) and (r.get("ok") in (False, 0) or r.get("error")))


def dx(container, cmd, check_rc=False):
    p = subprocess.run(["docker", "exec", container, "sh", "-c", cmd], capture_output=True, text=True)
    return p.stdout.strip()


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


def sha(container, path):
    return dx(container, "sha1sum %s 2>/dev/null | cut -d' ' -f1" % path)


def inv(base):
    c, r = call(base, "GET", "/sync/inventory?payload=0")
    return {(i["category"], i["key"]): i["hash"] for i in r["items"]} if c == 200 else {}


def exists(base, path):
    return call(base, "GET", path)[0] == 200


def make_pair(prefix, cn):
    dx(C1, "mkdir -p %s; openssl req -x509 -newkey rsa:2048 -nodes -keyout %s%skey.pem -out %s%scert.pem -subj /CN=%s -days 2 2>/dev/null; chmod 644 %s%scert.pem"
       % (CERTS, CERTS, prefix, CERTS, prefix, cn, CERTS, prefix))


def cleanup(everywhere=True):
    for base in (N1, N2, N3):
        call(base, "DELETE", "/applications/detail?name=" + q("/zautoapp"))
        call(base, "DELETE", "/ssl-configs/ZAutoSSL")
        call(base, "DELETE", "/ssl-configs/ZAutoClient")
        call(base, "DELETE", "/users/zautouser")
        call(base, "DELETE", "/roles/ZAutoRole")
        for r in ("ZAutoRes", "ZAutoBackupOnly", "ZAutoFail", "ZAutoBack"):
            call(base, "DELETE", "/resources/" + r)
    for c in (C1, C2, C3):
        dx(c, "rm -f %szauto* %s" % (CERTS, OUTSIDE_CA))
    for base in (N1, N2, N3):
        c, nodes = call(base, "GET", "/nodes")
        for n in nodes if isinstance(nodes, list) else []:
            if n["hostname"] in (HOST2, HOST3, "zsync-unreachable.invalid", "zauto-unreachable.invalid"):
                call(base, "DELETE", "/nodes/%s" % n["id"])


def restart_gateway(iris, base):
    """The lab's gateway shares its IRIS container's network namespace: after `docker start <iris>` it must be restarted too."""
    subprocess.run(["docker", "restart", iris.replace("hcmp-discovery", "hcmp-webgateway").replace("hcmp-node2", "hcmp-webgateway2")], capture_output=True)
    wait(lambda: call(base, "GET", "/health")[0] in (200, 401, 503), 120, 3)


def role(base):
    c, r = call(base, "GET", "/sync/settings")
    return r.get("role") if c == 200 and isinstance(r, dict) else None


def mirror_caught_up(primary_base, other):
    c, m = call(primary_base, "GET", "/mirror/monitor")
    if c != 200:
        return False
    for x in m["members"]:
        if x["MemberName"] == other:
            return x["CurrentRole"] == "Backup" and x["CurrentStatus"] == "Active" and x["DatabaseTimeLatency"] == "Caught up"
    return False


cleanup()
c, s0 = call(N1, "GET", "/sync/settings")
check("NODE1 is the mirror primary", c == 200 and s0.get("isPrimary") in (1, True), s0)
check("flag starts off", not s0.get("keepMirrorConfigInSync"), s0)

# ---------------------------------------------------------------- registry + interval
if HTTPS:
    c, r = call(N1, "POST", "/ssl-configs", {"Name": "ZAutoClient", "Enabled": 1, "Type": 0, "VerifyPeer": 1, "CAFile": CERTS + "ca.pem"})
    check("verifying client SSL config for the https nodes", ok(c, r), (c, r))
c, n2 = call(N1, "POST", "/nodes", dict({"hostname": HOST2, "username": "_SYSTEM", "password": "sys"}, **NODE_EXTRA))
c, n3 = call(N1, "POST", "/nodes", dict({"hostname": HOST3, "username": "_SYSTEM", "password": "sys"}, **NODE_EXTRA))
call(N1, "POST", "/nodes/%s/test" % n2["id"])
c, r = call(N1, "POST", "/nodes/%s/test" % n3["id"])
check("nodes registered and Ready", r.get("state") == "Ready", r)
c, r = call(N1, "PUT", "/sync/auto/interval", {"seconds": 3})
check("interval below the minimum refused", c == 400, (c, r))
c, r = call(N1, "PUT", "/sync/auto/interval", {"seconds": 15})
check("interval 15 s accepted", c == 200 and r.get("intervalSeconds") == 15, (c, r))
c, st = call(N1, "GET", "/sync/auto/status")
check("status while off: not enabled, no task yet or suspended", c == 200 and not st["enabled"] and not st["activeHere"], st)

# ---------------------------------------------------------------- files for the SSL config
make_pair("zauto", "zauto-test")
dx(C1, "openssl req -x509 -newkey rsa:2048 -nodes -keyout /tmp/zautoca.key -out %s -subj /CN=zauto-ca -days 2 2>/dev/null; chmod 644 %s; rm -f /tmp/zautoca.key" % (OUTSIDE_CA, OUTSIDE_CA))
h_cert, h_key, h_ca = sha(C1, CERTS + "zautocert.pem"), sha(C1, CERTS + "zautokey.pem"), sha(C1, OUTSIDE_CA)
check("test cert/key/CA created on NODE1", h_cert and h_key and h_ca, (h_cert, h_key, h_ca))

# ---------------------------------------------------------------- enable (no confirm refused, then confirm)
N2_LAST = call(N2, "GET", "/sync/auto/status")[1].get("lastRun", {}).get("startUTC")  # a previous failover run may have left one
c, r = call(N1, "PUT", "/sync/settings", {"keepMirrorConfigInSync": True})
check("enable without confirm refused", c == 400, (c, r))
c, r = call(N1, "PUT", "/sync/settings", {"keepMirrorConfigInSync": True, "confirm": True})
check("enable with confirm", c == 200 and r.get("keepMirrorConfigInSync"), (c, r))
check("enable response carries auto-sync status, task exists and runs", r["autoSync"]["taskExists"] and r["autoSync"]["taskSuspended"] in (0, False) and r["autoSync"]["activeHere"], r.get("autoSync"))
check("settings reached NODE2 and NODE3 (flag on, task created there)",
      wait(lambda: all(call(b, "GET", "/sync/settings")[1].get("keepMirrorConfigInSync") and call(b, "GET", "/sync/auto/status")[1]["taskExists"] for b in (N2, N3)), 60),
      [call(b, "GET", "/sync/auto/status")[1] for b in (N2, N3)])
c, nl2 = call(N2, "GET", "/nodes")
check("registry reached NODE2: NODE3 row, no row for itself, password never echoed",
      [n["hostname"] for n in nl2] == [HOST3] and nl2[0]["hasPassword"] and '"sys"' not in json.dumps(nl2), nl2)
c, nl3 = call(N3, "GET", "/nodes")
check("registry reached NODE3: NODE2 row only", [n["hostname"] for n in nl3] == [HOST2], nl3)

# ---------------------------------------------------------------- create on NODE1 -> appears on NODE2/NODE3 (push hook)
t0 = time.time()
for label, path, body in (
    ("resource", "/resources", {"Name": "ZAutoRes", "Description": "zauto", "PublicPermission": ""}),
    ("role", "/roles", {"Name": "ZAutoRole", "Description": "zauto v1", "Resources": "ZAutoRes:RW"}),
    ("user", "/users", {"Name": "zautouser", "Password": "ZautoPw#12345", "Roles": "ZAutoRole", "FullName": "ZAuto"}),
    ("web app", "/applications", {"Name": "/zautoapp", "NameSpace": "USER", "Enabled": 1, "Description": "zauto"}),
    ("SSL config with cert/key/CA", "/ssl-configs", {"Name": "ZAutoSSL", "Description": "zauto", "Enabled": 1, "CertificateFile": CERTS + "zautocert.pem",
                                                      "PrivateKeyFile": CERTS + "zautokey.pem", "CAFile": OUTSIDE_CA}),
):
    c, r = call(N1, "POST", path, body)
    check("create " + label + " on NODE1", ok(c, r), (c, r))
want = [("resource", "ZAutoRes"), ("role", "ZAutoRole"), ("user", "zautouser"), ("webapp", "/zautoapp"), ("sslconfig", "ZAutoSSL")]


def all_there():
    i1 = inv(N1)
    return all(k in inv(b) and inv(b)[k] == i1[k] for b in (N2, N3) for k in want)


got = wait(all_there, 60, 2)
check("push hook: all 5 objects on NODE2 and NODE3 with identical hashes (took %ds, interval is 15 s)" % (time.time() - t0), got, {k: [inv(b).get(k) for b in (N1, N2, N3)] for k in want})
check("no confirmation involved: apply was automatic", got, "")
for name, c_ in (("NODE2", C2), ("NODE3", C3)):
    check("%s: cert/key/CA copied into mgr/certs with equal sha1" % name,
          sha(c_, CERTS + "zautocert.pem") == h_cert and sha(c_, CERTS + "zautokey.pem") == h_key and sha(c_, CERTS + "zautoca.pem") == h_ca,
          (sha(c_, CERTS + "zautocert.pem"), sha(c_, CERTS + "zautokey.pem"), sha(c_, CERTS + "zautoca.pem")))
    check("%s: private key is owner-only (600), certs 644" % name,
          dx(c_, "stat -c %a " + CERTS + "zautokey.pem") == "600" and dx(c_, "stat -c %a " + CERTS + "zautocert.pem") == "644", dx(c_, "stat -c %a " + CERTS + "zauto*"))
base_ssl = call(N2, "GET", "/ssl-configs/ZAutoSSL")[1]
check("NODE2 SSL config paths rewritten to its own mgr/certs", base_ssl.get("CertificateFile") == CERTS + "zautocert.pem"
      and base_ssl.get("PrivateKeyFile") == CERTS + "zautokey.pem" and base_ssl.get("CAFile") == CERTS + "zautoca.pem", base_ssl)
c, au = call(N1, "GET", "/sync/audit?limit=300")
blob = json.dumps(au)
check("audit mentions the file copy (CA from outside mgr/certs) and no key material / password", "outside mgr/certs" in blob and "BEGIN" not in blob and "ZautoPw" not in blob, blob[:500])
c, st = call(N1, "GET", "/sync/auto/status")
lr = st["lastRun"]
check("status: last automatic run recorded with times, per-node counts, ok", lr.get("startUTC") and lr.get("endUTC") and len(lr["nodes"]) == 2 and lr.get("ok")
      and sum(n["applied"] for n in lr["nodes"]) >= 0 and st["nextRunUTC"], st)

# ---------------------------------------------------------------- modify -> propagated
call(N1, "PUT", "/roles/ZAutoRole", {"Description": "zauto v2", "Resources": "ZAutoRes:RW"})
check("modified role propagated to NODE2 and NODE3", wait(lambda: all(call(b, "GET", "/roles/ZAutoRole")[1].get("Description") == "zauto v2" for b in (N2, N3)), 60, 2), "")
# changed certificate file outside HCMP (no hook): found by the interval/task poll, counts as "different"
make_pair("zauto", "zauto-test-2")
h_cert2 = sha(C1, CERTS + "zautocert.pem")
h_key2 = sha(C1, CERTS + "zautokey.pem")
check("changed cert on NODE1 differs", h_cert2 != h_cert, "")
check("changed cert/key files replicated by the poll (content hash includes the files)",
      wait(lambda: all(sha(c_, CERTS + "zautocert.pem") == h_cert2 and sha(c_, CERTS + "zautokey.pem") == h_key2 for c_ in (C2, C3)), 150, 5),
      [(sha(c_, CERTS + "zautocert.pem"), h_cert2) for c_ in (C2, C3)])
check("SSL config hash identical on all nodes after the file change", wait(lambda: all(inv(b).get(("sslconfig", "ZAutoSSL")) == inv(N1).get(("sslconfig", "ZAutoSSL")) for b in (N2, N3)), 60, 3), "")

# ---------------------------------------------------------------- delete on NODE1 -> deleted on the members (synced from here before)
call(N1, "DELETE", "/users/zautouser")
call(N1, "DELETE", "/applications/detail?name=" + q("/zautoapp"))
c, r = call(N1, "POST", "/sync/auto/run")
check("Sync now accepted", c == 202, (c, r))
gone = wait(lambda: all(not exists(b, "/users/zautouser") and call(b, "GET", "/applications/detail?name=" + q("/zautoapp"))[0] != 200 for b in (N2, N3)), 120, 3)
check("objects deleted on the primary are deleted on NODE2 and NODE3 (they were synced from here)", gone, "")
c, s_ = call(N1, "GET", "/sync/auto/status")
check("last run: no failures, nothing left over as 'extra' for the deleted objects", s_["lastRun"].get("failed") == 0
      and not [x for n in s_["lastRun"]["nodes"] for x in (n.get("extraItems") or []) if x["key"] in ("zautouser", "/zautoapp")], s_["lastRun"])

# ---------------------------------------------------------------- backup / async do nothing
c, s2 = call(N2, "GET", "/sync/auto/status")
check("NODE2 (backup): enabled but not active, never ran", s2["enabled"] and not s2["activeHere"] and s2["role"] == "Backup" and s2["lastRun"].get("startUTC") == N2_LAST, s2)
call(N2, "POST", "/resources", {"Name": "ZAutoBackupOnly", "Description": "only on backup", "PublicPermission": ""})  # the write hook fires on the backup too
time.sleep(40)  # > interval + task cycle
check("write on the backup was not pushed anywhere (NODE3 has no ZAutoBackupOnly)", not exists(N3, "/resources/ZAutoBackupOnly") and not exists(N1, "/resources/ZAutoBackupOnly"), "")
c, s2 = call(N2, "GET", "/sync/auto/status")
check("NODE2 still never ran", s2["lastRun"].get("startUTC") == N2_LAST and not s2["running"], s2)
call(N2, "DELETE", "/resources/ZAutoBackupOnly")

# ---------------------------------------------------------------- failover
if os.environ.get("AUTOSYNC_NO_FAILOVER"):
    print("failover phase skipped")
else:
    subprocess.run(["docker", "stop", "-t", "60", C1], capture_output=True)
    check("failover: NODE2 became primary", wait(lambda: role(N2) == "Primary", 150, 3), role(N2))
    c, s2 = call(N2, "GET", "/sync/auto/status")
    check("NODE2 now active (flag and task came from the old primary)", s2["activeHere"] and s2["taskExists"] and not s2["taskSuspended"], s2)
    c, r = call(N2, "POST", "/resources", {"Name": "ZAutoFail", "Description": "created on the new primary", "PublicPermission": ""})
    check("create ZAutoFail on the new primary", ok(c, r), (c, r))
    check("new primary pushed it to NODE3 automatically", wait(lambda: exists(N3, "/resources/ZAutoFail"), 120, 3),
          call(N2, "GET", "/sync/auto/status")[1])
    c, s2 = call(N2, "GET", "/sync/auto/status")
    check("NODE2 run recorded (NODE3 applied or already identical; NODE1 down reported as error)", s2["lastRun"].get("startUTC") and s2["lastRun"]["nodes"], s2["lastRun"])
    call(N2, "DELETE", "/resources/ZAutoFail")
    call(N3, "DELETE", "/resources/ZAutoFail")
    # fail back
    subprocess.run(["docker", "start", C1], capture_output=True)
    restart_gateway(C1, N1)
    check("NODE1 back as Backup", wait(lambda: role(N1) == "Backup", 240, 5), role(N1))
    check("NODE1 caught up", wait(lambda: mirror_caught_up(N2, "NODE1"), 240, 5), call(N2, "GET", "/mirror/monitor")[1].get("members"))
    subprocess.run(["docker", "stop", "-t", "60", C2], capture_output=True)
    check("fail back: NODE1 primary again", wait(lambda: role(N1) == "Primary", 150, 3), role(N1))
    subprocess.run(["docker", "start", C2], capture_output=True)
    restart_gateway(C2, N2)
    check("NODE2 back as Backup", wait(lambda: role(N2) == "Backup", 240, 5), role(N2))
    check("NODE1 auto-sync active again", call(N1, "GET", "/sync/auto/status")[1].get("activeHere"), call(N1, "GET", "/sync/auto/status")[1])
    call(N1, "POST", "/resources", {"Name": "ZAutoBack", "Description": "after fail back", "PublicPermission": ""})
    check("NODE1 (primary again) pushes to NODE2 and NODE3", wait(lambda: exists(N2, "/resources/ZAutoBack") and exists(N3, "/resources/ZAutoBack"), 120, 3), "")

# ---------------------------------------------------------------- disable -> task suspended everywhere
c, r = call(N1, "PUT", "/sync/settings", {"keepMirrorConfigInSync": False})
check("disable flag", c == 200 and not r.get("keepMirrorConfigInSync") and r["autoSync"]["taskSuspended"] in (1, True), (c, r))
check("NODE2/NODE3 got flag off and task suspended", wait(lambda: all(not call(b, "GET", "/sync/settings")[1].get("keepMirrorConfigInSync")
                                                                       and call(b, "GET", "/sync/auto/status")[1]["taskSuspended"] in (1, True) for b in (N2, N3)), 60),
      [call(b, "GET", "/sync/auto/status")[1] for b in (N2, N3)])
call(N1, "PUT", "/sync/auto/interval", {"seconds": 60})
t1 = call(N1, "GET", "/sync/auto/status")[1]["lastRun"].get("startUTC")
call(N1, "POST", "/resources", {"Name": "ZAutoRes2off", "Description": "flag off", "PublicPermission": ""})
time.sleep(10)
check("flag off: a new write is not pushed", not exists(N2, "/resources/ZAutoRes2off") and call(N1, "GET", "/sync/auto/status")[1]["lastRun"].get("startUTC") == t1, "")
call(N1, "DELETE", "/resources/ZAutoRes2off")

# ---------------------------------------------------------------- cleanup
cleanup()
for b in (N1, N2, N3):
    iv = inv(b)
    left = [k for k in iv if "zauto" in k[1].lower()]
    check("cleanup: no ZAuto* left on " + b.split("//")[1].split("/")[0], not left, left)
check("cleanup: cert files gone", not dx(C1, "ls %szauto* 2>/dev/null") and not dx(C2, "ls %szauto* 2>/dev/null") and not dx(C3, "ls %szauto* 2>/dev/null"), "")

fails = [l for l, p in results if not p]
print("\n%d/%d passed" % (len(results) - len(fails), len(results)))
sys.exit(1 if fails else 0)
