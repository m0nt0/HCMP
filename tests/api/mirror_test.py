"""Mirror management tests (M16): monitor endpoints, confirm-flag refusals, add-DB-to-mirror round trip
(primary -> visible on backup -> removed), async join/edit/remove against the spare node3.
Usage: python3 -I tests/api/mirror_test.py   (needs the lab: primary :52773, backup :52774, spare :52775)
Override with HCMP_BASE (primary), HCMP_BACKUP, HCMP_ASYNC. Role of the nodes is checked, not assumed.
TLS lab (doc/plan.md 15.19): HCMP_BASE=http://localhost:52801/api/hcmp HCMP_BACKUP=...:52802/api/hcmp HCMP_ASYNC=...:52803/api/hcmp
HCMP_PRIMARY_HOST=hcmp-t1 HCMP_ASYNC_HOST=hcmp-t3 HCMP_SSL=1 (joins with the <mgr>/certs/node.* files, then the primary authorizes the DN)."""
import sys, os, time
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import api

PRIMARY = os.environ.get("HCMP_BASE", "http://localhost:52773/api/hcmp")
BACKUP = os.environ.get("HCMP_BACKUP", "http://localhost:52774/api/hcmp")
ASYNC = os.environ.get("HCMP_ASYNC", "http://localhost:52775/api/hcmp")
PRIMARY_HOST = os.environ.get("HCMP_PRIMARY_HOST", "hcmp-discovery")
ASYNC_HOST = os.environ.get("HCMP_ASYNC_HOST", "hcmp-node3")
SSL = os.environ.get("HCMP_SSL") and {"CertificateFile": "/usr/irissys/mgr/certs/node.pem", "PrivateKeyFile": "/usr/irissys/mgr/certs/node.key", "CAFile": "/usr/irissys/mgr/certs/ca.pem"}
SUF = str(int(time.time()))  # fresh names per run: a mirrored DB dir cannot be reused once removed from the mirror
DIR = "/usr/irissys/mgr/ztmir" + SUF + "/"
NAME = "ZTMIR" + SUF
results = []


def call(base, method, path, body=None):
    api.BASE = base
    return api.call(method, path, body)


def check(label, cond, detail=""):
    results.append((label, bool(cond)))
    print(("PASS " if cond else "FAIL ") + label + ("" if cond else "  -> " + str(detail)[:300]))


def ok(c, r):
    return c in (200, 201) and isinstance(r, dict) and not r.get("error") and r.get("ok") in (1, True)


def wait(fn, tries=30):
    for _ in range(tries):
        v = fn()
        if v:
            return v
        time.sleep(2)
    return None


def join_async():
    body = {"mirrorName": mirror, "systemName": "NODE3", "instanceName": "IRIS", "remoteAgentAddress": PRIMARY_HOST,
            "asyncType": 0, "ECPAddress": ASYNC_HOST, "MirrorAddress": ASYNC_HOST, "AgentAddress": ASYNC_HOST}
    if SSL:
        body["ssl"] = SSL
    c, r = call(ASYNC, "POST", "/mirror/join/async", body)
    def member():
        m = call(PRIMARY, "GET", "/mirror/monitor")[1]
        # SSL mirror: the joiner waits in the primary's pending list until its DN is authorized. Authorize on every poll:
        # on a rejoin the first authorize can hit the previous join's stale pending entry and the new request stays pending.
        pend = [p for p in m.get("pendingMembers", []) if p["Name"] == "NODE3"] if SSL else []
        if pend:
            call(PRIMARY, "POST", "/mirror/members/authorize", {"dns": sorted({p["SSLComputerName"] for p in pend})})
        return any(x["MemberName"] == "NODE3" for x in m.get("members", []))
    if ok(c, r):  # leave only once NODE3 is really a member (SSL or not), so later suites see a full mirror
        wait(member, 120)
    return c, r


def db_row(base, name):
    c, r = call(base, "GET", "/mirror/monitor")
    return next((d for d in r.get("databases", []) if d["Name"] == name), None), r


# --- monitor endpoints
c, m = call(PRIMARY, "GET", "/mirror/monitor")
check("primary monitor: member + Primary", c == 200 and m.get("isMember") and m.get("role") == "Primary", m)
check("primary monitor: >=2 members with latency columns",
      len(m.get("members", [])) >= 2 and all("JournalLatency" in x and "DatabaseLatency" in x for x in m["members"]), m)
for k in ("databases", "missingDatabases", "asyncMembers"):
    check("primary monitor has " + k, isinstance(m.get(k), list), m)
mirror = m["mirrorName"]
c, b = call(BACKUP, "GET", "/mirror/monitor")
check("backup monitor: Backup", c == 200 and b.get("role") == "Backup", b)
c, s = call(PRIMARY, "GET", "/mirror/config")
check("config GET has QOSTimeout + member props", c == 200 and "QOSTimeout" in s and "memberSystemName" in s, s)
c, d = call(PRIMARY, "GET", "/mirror/databases")
check("databases list has mirrored flag", c == 200 and d and "mirrored" in d[0], d)
c, r = call(PRIMARY, "PUT", "/mirror/config", {"QOSTimeout": s["QOSTimeout"]})
check("config PUT (no-op value)", ok(c, r), (c, r))

# --- every destructive action refuses without confirm: true
for path, body in (("/mirror/promote", {}), ("/mirror/demote", {}), ("/mirror/remove", {}),
                   ("/mirror/members/remove", {"name": "NODEX"}), ("/mirror/databases/remove", {"directory": DIR}),
                   ("/mirror/promote", {"confirm": False})):
    c, r = call(PRIMARY, "POST", path, body)
    check("refuses without confirm: " + path, c == 400 and "confirm" in str(r.get("error", "")), (c, r))

# --- add DB to mirror -> visible on backup -> remove
c, r = call(PRIMARY, "POST", "/databases", {"name": NAME, "directory": DIR, "size": 1})
check("create local DB on primary", ok(c, r), (c, r))
c, r = call(PRIMARY, "POST", "/mirror/databases", {"directory": DIR, "mirrorDBName": NAME + "M"})
check("add DB to mirror on primary", ok(c, r), (c, r))
row, _ = db_row(PRIMARY, NAME)
check("primary lists mirrored DB", row and row["MirrorName"] == mirror, row)
miss = wait(lambda: [x for x in call(BACKUP, "GET", "/mirror/monitor")[1].get("missingDatabases", []) if NAME + "M" in x["Name"]])
check("backup reports it as missing (visible)", miss, "")
c, r = call(BACKUP, "POST", "/mirror/databases", {"directory": DIR, "name": NAME, "mirrorDBName": NAME + "M"})
if c == 400 and "must be copied from the primary" in str(r.get("error", "")):
    # before 2025.1 IRIS refuses an empty copy of a DB made mirrored after creation (#2105); the initial copy covers it (mirror_copy_test)
    check("add DB on backup refused with the copy hint (IRIS < 2025.1)", True)
else:
    check("add DB on backup (create + catchup)", ok(c, r), (c, r))
    row = wait(lambda: (lambda x: x if x and x["MirrorStatus"] == "Dejournaling" and x["Latency"] == "Caught up" else None)(db_row(BACKUP, NAME)[0]))
    check("backup DB dejournaling, caught up (the backup's steady state)", row, row)
    check("backup no longer missing it", not [x for x in call(BACKUP, "GET", "/mirror/monitor")[1]["missingDatabases"] if NAME + "M" in x["Name"]])
    c, r = call(BACKUP, "POST", "/mirror/databases/remove", {"directory": DIR, "confirm": True})
    check("remove DB from mirror on backup", ok(c, r), (c, r))
c, r = call(PRIMARY, "POST", "/mirror/databases/remove", {"directory": DIR, "confirm": True})
check("remove DB from mirror on primary", ok(c, r), (c, r))
check("primary no longer lists it", db_row(PRIMARY, NAME)[0] is None)
check("backup has no leftover missing entry",
      wait(lambda: not [x for x in call(BACKUP, "GET", "/mirror/monitor")[1]["missingDatabases"] if NAME + "M" in x["Name"]]))
for base in (BACKUP, PRIMARY):
    call(base, "DELETE", "/databases/" + NAME)

# --- async member on node3: join, monitor, edit, refuse-promote, remove
c, a = call(ASYNC, "GET", "/mirror/monitor")
if a.get("isMember"):  # leftover from an earlier run
    call(ASYNC, "POST", "/mirror/remove", {"confirm": True})
    time.sleep(10)
c, r = join_async()
check("join async (DR) on node3", ok(c, r), (c, r))
c, a = call(ASYNC, "GET", "/mirror/monitor")
check("node3 role Async, tracks mirror", a.get("role") == "Async" and a.get("mirrorName") == mirror
      and any(t["Name"] == mirror for t in a.get("trackedMirrors", [])), a)
seen = wait(lambda: [x for x in call(PRIMARY, "GET", "/mirror/monitor")[1]["asyncMembers"] if x["Name"] == "NODE3"])
check("primary lists NODE3 as async member", seen, "")
c, r = call(ASYNC, "PUT", "/mirror/config", {"AsyncUseSystemPurgeInterval": 0})
check("edit async member settings", ok(c, r), (c, r))
def role(base):
    return call(base, "GET", "/mirror/monitor")[1].get("role")


# promote node3 (async -> backup; IRIS demotes the old backup NODE2 to DR async), then undo it:
# demote node3, promote NODE2 back. Leaves the lab as found (NODE1 primary, NODE2 backup).
c, r = call(ASYNC, "POST", "/mirror/promote", {"confirm": True})
check("promote async node3 to failover", ok(c, r), (c, r))
check("node3 Backup, node2 demoted to Async", wait(lambda: role(ASYNC) == "Backup" and role(BACKUP) == "Async"), (role(ASYNC), role(BACKUP)))
c, r = call(ASYNC, "POST", "/mirror/demote", {"confirm": True})
check("demote node3 back to async", ok(c, r), (c, r))
check("node3 Async again", wait(lambda: role(ASYNC) == "Async"), role(ASYNC))
time.sleep(10)
c, r = call(BACKUP, "POST", "/mirror/promote", {"confirm": True})
check("promote node2 back to failover", ok(c, r), (c, r))
check("node2 Backup again", wait(lambda: role(BACKUP) == "Backup"), role(BACKUP))

c, r = call(ASYNC, "POST", "/mirror/remove", {"confirm": True})
check("remove mirror configuration on node3", ok(c, r), (c, r))
gone = wait(lambda: call(ASYNC, "GET", "/mirror/monitor")[1].get("isMember") is False)
check("node3 is no longer a member", gone, "")

# rejoin so the lab keeps a working async member (a later run removes it again first)
c, r = join_async()
check("rejoin node3 as async (leave lab populated)", ok(c, r), (c, r))

bad = [l for l, p in results if not p]
print("\n%d/%d passed" % (len(results) - len(bad), len(results)))
sys.exit(1 if bad else 0)
