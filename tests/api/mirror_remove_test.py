"""DESTRUCTIVE, opt-in: remove-member flows (doc/plan.md 15.16 item 2) on a THROWAWAY 2-node mirror. Not part of mirror_test.py.
Start: PRIMARY is Primary, OTHER is its failover Backup. The test tears the topology down and rebuilds it:
  A. primary removes the failover backup (portal: Dialog.FailoverRemoveOthers = Config.MapMirrors.Delete), the removed
     node is cleaned with /mirror/remove,
  B. OTHER re-joins as ASYNC, primary removes the async member, cleanup again,
  C. OTHER re-joins as failover (end state = start state).
Usage: IMPHC_BASE=http://localhost:52796/api/imphc IMPHC_BACKUP=http://localhost:52797/api/imphc \\
       IMPHC_PRIMARY_HOST=imphc-fx1 IMPHC_OTHER_HOST=imphc-fx2 python3 -I tests/api/mirror_remove_test.py"""
import sys, os, time
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import api

PRIMARY = os.environ.get("IMPHC_BASE", "http://localhost:52796/api/imphc")
OTHER = os.environ.get("IMPHC_BACKUP", "http://localhost:52797/api/imphc")
PHOST = os.environ.get("IMPHC_PRIMARY_HOST", "imphc-fx1")
OHOST = os.environ.get("IMPHC_OTHER_HOST", "imphc-fx2")
results = []


def call(base, method, path, body=None):
    api.BASE = base
    return api.call(method, path, body)


def check(label, cond, detail=""):
    results.append(bool(cond))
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


def monitor(base):
    return call(base, "GET", "/mirror/monitor")[1]


def names(m):
    return [x["MemberName"] for x in m.get("members", [])]


m = monitor(PRIMARY)
b = monitor(OTHER)
assert m.get("role") == "Primary" and b.get("role") == "Backup", "start state must be Primary + Backup: %s / %s" % (m.get("role"), b.get("role"))
mirror = m["mirrorName"]
pname = next(x["MemberName"] for x in m["members"] if x["CurrentRole"] == "Primary")
oname = next(x["MemberName"] for x in m["members"] if x["CurrentRole"] == "Backup")
local = {"ECPAddress": OHOST, "MirrorAddress": OHOST, "AgentAddress": OHOST}
join = dict(mirrorName=mirror, systemName=oname, instanceName="IRIS", remoteAgentAddress=PHOST, remoteAgentPort=2188, **local)

# --- guards (nothing is removed)
c, r = call(PRIMARY, "POST", "/mirror/members/remove", {"name": oname})
check("remove without confirm refused (400)", c == 400 and "confirm" in str(r), (c, r))
c, r = call(PRIMARY, "POST", "/mirror/members/remove", {"name": "NOSUCH", "confirm": True})
check("unknown member refused (400)", c == 400 and "no member" in r.get("error", ""), (c, r))
c, r = call(PRIMARY, "POST", "/mirror/members/remove", {"name": pname, "confirm": True})
check("removing itself refused (400)", c == 400 and "itself" in r.get("error", ""), (c, r))
c, r = call(OTHER, "POST", "/mirror/members/remove", {"name": pname, "confirm": True})
check("backup cannot remove the (possibly primary) failover member", c == 400 and "backup" in r.get("error", "").lower(), (c, r))
check("guards removed nothing", names(monitor(PRIMARY)) == names(m), monitor(PRIMARY))

# --- A: remove the failover backup from the primary
c, r = call(PRIMARY, "POST", "/mirror/members/remove", {"name": oname, "confirm": True})
check("A: primary removes the failover backup", ok(c, r) and r.get("removedMemberNeedsCleanup") in (1, True), (c, r))
p = wait(lambda: (lambda x: x if names(x) == [pname] else None)(monitor(PRIMARY)), 10)
check("A: primary lists only itself and is still Primary/Active", p and p["role"] == "Primary" and "PRIMARY" in p["info"] and p["members"][0]["CurrentStatus"] == "Active", p)
o = wait(lambda: (lambda x: x if x.get("isMember") and x.get("role") != "Backup" else None)(monitor(OTHER)), 15)
check("A: removed node stops being Backup (orphaned, monitor does not 500)", o, monitor(OTHER))
c, r = call(OTHER, "POST", "/mirror/remove", {"confirm": True})
check("A: removed node leaves with /mirror/remove", ok(c, r), (c, r))
check("A: removed node is not a mirror member any more", monitor(OTHER).get("isMember") is False, monitor(OTHER))

# --- B: async member, removed from the primary side
c, r = call(OTHER, "POST", "/mirror/join/async", dict(join, asyncType=0))
check("B: OTHER joins as async", ok(c, r), (c, r))
a = wait(lambda: monitor(PRIMARY).get("asyncMembers"))
check("B: primary lists the async member", a and a[0]["Name"] == oname, a)
c, r = call(OTHER, "POST", "/mirror/members/remove", {"name": pname, "confirm": True})
check("B: an async member cannot remove anyone", c == 400 and "failover" in r.get("error", ""), (c, r))
c, r = call(PRIMARY, "POST", "/mirror/members/remove", {"name": oname, "confirm": True})
check("B: primary removes the async member", ok(c, r), (c, r))
p = wait(lambda: (lambda x: x if names(x) == [pname] and not x["asyncMembers"] else None)(monitor(PRIMARY)), 10)
check("B: primary no longer lists it; still Primary/Active", p and p["role"] == "Primary" and p["members"][0]["CurrentStatus"] == "Active", p)
t = wait(lambda: [x for x in monitor(OTHER).get("trackedMirrors", []) if x["Status"] != "Connected"], 15)
check("B: the async still tracks the mirror but is no longer Connected", t, monitor(OTHER).get("trackedMirrors"))
c, r = call(OTHER, "POST", "/mirror/remove", {"confirm": True})
check("B: async leaves with /mirror/remove", ok(c, r) and monitor(OTHER).get("isMember") is False, (c, r))

# --- C: restore Primary + Backup (also proves the earlier cleanups left nothing behind)
c, r = call(OTHER, "POST", "/mirror/join/failover", join)
check("C: OTHER re-joins as failover", ok(c, r), (c, r))
b = wait(lambda: (lambda x: x if x.get("role") == "Backup" and all(y["CurrentStatus"] == "Active" for y in x["members"]) else None)(monitor(OTHER)), 30)
check("C: backup is Active again", b, monitor(OTHER))

print("\n%d/%d checks passed" % (sum(results), len(results)))
sys.exit(0 if all(results) else 1)
