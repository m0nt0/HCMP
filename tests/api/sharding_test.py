"""M17 sharding tests (doc/plan.md section 15.13). Needs the 2-container lab on docker network `imphc`:
imphc-sh1 (gateway :52794, node 1 / cluster master) and imphc-sh2 (gateway :52795), both with IMPHC installed.
Usage: python3 -I tests/api/sharding_test.py     (IMPHC_BASE = sh1, IMPHC_SH2 = sh2)
Needs `docker` on PATH: enabling sharding requires an instance restart, so a fresh lab is restarted once.
Flow: status -> enable -> (restart) -> initialize on sh1 -> attach sh2 -> sharded table + rows on both
shards -> rebalance -> verify -> detach sh2 (refused without confirm, then with) -> rebalance completes the removal."""
import sys, os, subprocess, time
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import api

SH1 = os.environ.get("IMPHC_BASE", "http://localhost:52794/api/imphc")
SH2 = os.environ.get("IMPHC_SH2", "http://localhost:52795/api/imphc")
NS = "IRISCLUSTER"
URL = "IRIS://imphc-sh1:1972/" + NS
results = []


def call(base, method, path, body=None):
    api.BASE = base
    return api.call(method, path, body)


def check(label, cond, detail=""):
    results.append((label, bool(cond)))
    print(("PASS " if cond else "FAIL ") + label + ("" if cond else "  -> " + str(detail)[:1500]))


def ok(c, r):
    return c == 200 and not (isinstance(r, dict) and (r.get("ok") in (False, 0) or r.get("error")))


def sql(q):
    return call(SH1, "POST", "/sql", {"namespace": NS, "query": q})


def wait_health(base, secs=180):
    end = time.time() + secs
    while time.time() < end:
        try:
            if call(base, "GET", "/health")[0] == 200:
                return True
        except Exception:
            pass
        time.sleep(3)
    return False


def wait_rebalance(base, secs=180):
    end = time.time() + secs
    r = {}
    while time.time() < end:
        c, st = call(base, "GET", "/sharding/status")
        r = st.get("rebalance", {}) if isinstance(st, dict) else {}
        if not r.get("running"):
            return r
        time.sleep(2)
    return r


def counts():
    c, r = call(SH1, "GET", "/sharding/table-details?name=Demo.ShT")
    return {s["shard"]: int(s["rowcount"]) for s in r.get("shards", [])} if c == 200 else {}


# 1. fresh node status
c, st1 = call(SH1, "GET", "/sharding/status")
check("status: licensed", c == 200 and st1.get("licensed") is True, st1)
fresh = not st1.get("clusterNamespace")
print("INFO sh1 " + ("is fresh (not in a cluster)" if fresh else "already has a cluster: re-run, skipping initialize/attach"))
sql("DROP TABLE Demo.ShT")

# 2. enable (both) and restart once, as the portal tells the admin to
need_restart = not st1.get("enabled")
for base in (SH1, SH2):
    c, r = call(base, "POST", "/sharding/enable", {"maxConn": 64})
    check("enable sharding on " + ("sh1" if base == SH1 else "sh2"), ok(c, r) and r.get("restartRequired") is True, (c, r))
c, r = call(SH1, "POST", "/sharding/enable", {"maxConn": 999})
check("enable: maxConn out of range refused", c == 400 and "maxConn" in r.get("error", ""), (c, r))
if need_restart:
    subprocess.run(["docker", "restart", "imphc-sh1", "imphc-sh2"], check=True, capture_output=True)
    check("instances back after restart", wait_health(SH1) and wait_health(SH2))
c, st1 = call(SH1, "GET", "/sharding/status")
check("status: enabled", st1.get("enabled") is True, st1)

# 3. initialize the cluster on sh1 (IRIS may ask for another restart to activate the new databases)
restart = False
if fresh:
    c, r = call(SH1, "POST", "/sharding/initialize", {"clusterNamespace": NS, "masterNamespace": "IRISDM"})
    check("initialize cluster on sh1", ok(c, r), (c, r))
    restart = bool(r.get("restartRequired"))
c, st1 = call(SH1, "GET", "/sharding/status")
check("sh1: cluster namespace + master namespace", st1.get("clusterNamespace") == NS and st1.get("masterNamespace") == "IRISDM", st1)
check("sh1: one node, node 1 local", len(st1["nodes"]) == 1 and st1["nodes"][0]["nodeId"] == 1 and st1["nodes"][0]["local"] is True, st1.get("nodes"))

# 4. attach sh2
c, r = call(SH2, "POST", "/sharding/attach", {"clusterUrl": ""})
check("attach: clusterUrl required", c == 400, (c, r))
if not call(SH2, "GET", "/sharding/status")[1].get("clusterNamespace"):
    c, r = call(SH2, "POST", "/sharding/attach", {"clusterUrl": URL})
    check("attach sh2 as data node", ok(c, r), (c, r))
    restart = restart or bool(r.get("restartRequired"))
if restart:
    subprocess.run(["docker", "restart", "imphc-sh1", "imphc-sh2"], check=True, capture_output=True)
    check("instances back after the second restart", wait_health(SH1) and wait_health(SH2))
c, st1 = call(SH1, "GET", "/sharding/status")
c, st2 = call(SH2, "GET", "/sharding/status")
check("sh1 lists 2 data nodes, healthy", len(st1["nodes"]) == 2 and all(n["nodeType"] == "Data" and n["active"] and not n["pendingRemoval"] for n in st1["nodes"]), st1.get("nodes"))
check("sh2 sees the same cluster; its own node is local", st2.get("clusterNamespace") == NS and [n["host"] for n in st2["nodes"] if n["local"]] == ["imphc-sh2"], st2.get("nodes"))
c, r = call(SH1, "POST", "/sharding/verify")
check("verify shards", ok(c, r), (c, r))

# 5. sharded table: rows land on both shards
c, r = sql("CREATE TABLE Demo.ShT (id INT, name VARCHAR(50), SHARD)")
check("create sharded table", c == 200 and not r.get("error"), (c, r))
for i in range(1, 101):
    c, r = sql("INSERT INTO Demo.ShT (id, name) VALUES (%d, 'row%d')" % (i, i))
    if c != 200 or r.get("error"):
        check("insert row %d" % i, False, (c, r))
        break
c, r = call(SH1, "GET", "/sharding/tables")
check("tables list shows Demo.ShT", any(t["name"] == "Demo.ShT" for t in r.get("tables", [])), r)
cnt = counts()
check("rows on both shards, 100 in total", len(cnt) == 2 and all(v > 0 for v in cnt.values()) and sum(cnt.values()) == 100, cnt)
c, r = sql("SELECT COUNT(*) FROM Demo.ShT")
check("SELECT COUNT(*) through the cluster = 100", c == 200 and "100" in str(r), r)

# 6. settings round trip
c, r = call(SH1, "GET", "/sharding/settings")
old = r.get("ConnectTimeout")
c, r = call(SH1, "PUT", "/sharding/settings", {"ConnectTimeout": 61})
check("settings: ConnectTimeout 61 saved", c == 200 and str(r.get("ConnectTimeout")) == "61", (c, r))
c, r = call(SH1, "PUT", "/sharding/settings", {"ConnectTimeout": old})
check("settings: restored", c == 200 and str(r.get("ConnectTimeout")) == str(old), (c, r))

# 7. rebalance (async) on sh1
c, r = call(SH1, "POST", "/sharding/rebalance", {"timeLimit": 0})
check("rebalance started in background", ok(c, r) and r.get("started") is True, (c, r))
rb = wait_rebalance(SH1)
check("rebalance finished OK", rb.get("status") == "done" and not rb.get("running"), rb)
check("verify after rebalance", ok(*call(SH1, "POST", "/sharding/verify")))

# 8. detach sh2: refusals, then confirmed
c, r = call(SH2, "POST", "/sharding/detach", {})
check("detach without confirm refused (400)", c == 400 and "confirm" in r.get("error", ""), (c, r))
c, st2 = call(SH2, "GET", "/sharding/status")
check("sh2 still in the cluster", st2.get("clusterNamespace") == NS, st2)
c, r = call(SH1, "POST", "/sharding/detach", {"confirm": True})
check("detach node 1 refused by IRIS", c == 400 and r.get("error"), (c, r))
c, r = call(SH2, "POST", "/sharding/detach", {"confirm": True})
check("detach sh2 with confirm", ok(c, r), (c, r))
c, st1 = call(SH1, "GET", "/sharding/status")
pend = [n for n in st1["nodes"] if n["pendingRemoval"]]
check("sh1: node 2 pending removal (sharded tables exist)", len(pend) == 1 and pend[0]["nodeId"] == 2, st1.get("nodes"))
c, r = call(SH1, "POST", "/sharding/rebalance", {})
check("rebalance to complete the removal", ok(c, r), (c, r))
rb = wait_rebalance(SH1)
check("rebalance finished OK", rb.get("status") == "done", rb)
c, st1 = call(SH1, "GET", "/sharding/status")
check("sh1: single node left", [n["nodeId"] for n in st1["nodes"]] == [1], st1.get("nodes"))
check("all 100 rows now on shard 1", counts() == {"1": 100}, counts())
c, r = sql("SELECT COUNT(*) FROM Demo.ShT")
check("SELECT COUNT(*) still 100", c == 200 and "100" in str(r), r)
c, st2 = call(SH2, "GET", "/sharding/status")
check("sh2 status: no longer part of a cluster", st2.get("enabled") is True and st2.get("clusterNamespace") == "", st2)

sql("DROP TABLE Demo.ShT")
fails = [l for l, p in results if not p]
print("\n%d/%d passed" % (len(results) - len(fails), len(results)))
sys.exit(1 if fails else 0)
