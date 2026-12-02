"""Initial copy storage settings: backup / restore path, free-space check before the backup, shared storage (NFS) where the
primary sends nothing and each member restores from its own restore path after checking the backup is visible there.
Usage: PREFIX=sh BASE_PORT=52815 SHARED=1 bash scripts/mirror-lab-up.sh   (docker volume sh-share at /share on all three)
       HCMP_C1=http://localhost:52815/api/hcmp HCMP_C2=...:52816/api/hcmp HCMP_C3=...:52817/api/hcmp PREFIX=sh python3 -I tests/api/mirror_share_test.py"""
import os, subprocess, sys, time
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import api

PFX = os.environ.get("PREFIX", "sh")
BASES = {1: os.environ.get("HCMP_C1", "http://localhost:52815/api/hcmp"),
         2: os.environ.get("HCMP_C2", "http://localhost:52816/api/hcmp"),
         3: os.environ.get("HCMP_C3", "http://localhost:52817/api/hcmp")}
CONT = {i: "%s-c%d" % (PFX, i) for i in BASES}
GW = {i: "%s-c%d-gw" % (PFX, i) for i in BASES}
SUF = str(int(time.time()))[-6:]
SHARE = "/share/hcmp-copy/"
results = []


def check(label, cond, detail=""):
    results.append((label, bool(cond)))
    print(("PASS " if cond else "FAIL ") + label + ("" if cond else "  -> " + str(detail)[:500]), flush=True)


def call(i, method, path, body=None, user=None):
    api.BASE = BASES[i]
    return api.call(method, path, body, user=user)


def ok(c, r):
    return c in (200, 201, 202) and isinstance(r, dict) and not r.get("error") and r.get("ok") in (1, True)


def wait(fn, tries=60, delay=2):
    for _ in range(tries):
        v = fn()
        if v:
            return v
        time.sleep(delay)
    return None


def iris(i, code):
    p = subprocess.run(["docker", "exec", "-i", CONT[i], "iris", "session", "iris", "-U", "%SYS"],
                       input=code + "\nhalt\n", capture_output=True, text=True, timeout=300)
    return p.stdout


def ls(i, d):
    return subprocess.run(["docker", "exec", CONT[i], "ls", "-a", d], capture_output=True, text=True).stdout


def count(i, d):
    out = iris(i, 'set n=0,k="" for { set k=$order(^["^^%s"]G(k)) quit:k=""  set n=n+1 } write "CNT=",n,!' % d)
    return next((int(x[4:]) for x in out.splitlines() if x.startswith("CNT=")), -1)


def make_db(P, name, n, width=60):
    d = "/usr/irissys/mgr/%s/" % name.lower()
    c, r = call(P, "POST", "/databases", {"name": name, "directory": d, "size": 1})
    assert ok(c, r), (c, r)
    iris(P, 'for i=1:1:%d set ^["^^%s"]G(i)=$j(i,%d)' % (n, d, width))
    return d


def job(i, cid, tries=150):
    def f():
        c, r = call(i, "GET", "/mirror/copy/%s" % cid)
        return r if c == 200 and r.get("state") in ("Done", "Partial", "Failed") else None
    return wait(f, tries, 2)


def caught_up(i, d):
    r = next((x for x in call(i, "GET", "/mirror/monitor")[1].get("databases", []) if x["Directory"] == d), None)
    return r if r and r["Latency"] == "Caught up" and r["MirrorStatus"] == "Dejournaling" else None


def mirrored(P, d):
    return any(x["Directory"] == d for x in call(P, "GET", "/mirror/monitor")[1].get("databases", []))


def settings(i, **kw):
    c, r = call(i, "PUT", "/mirror/copy/settings", kw)
    assert c == 200, (i, kw, c, r)
    return r


def member(j, i):
    return next((m for m in j["members"] if m["member"] == names[i]), {}) if j else {}


roles = {i: call(i, "GET", "/mirror/monitor")[1].get("role") for i in (1, 2, 3)}
P = next((i for i in (1, 2) if roles[i] == "Primary"), None)
B = next((i for i in (1, 2) if roles[i] == "Backup"), None)
A = 3
check("lab: one primary, one backup, c3 async", P and B and roles[3] == "Async", roles)
if not (P and B):
    sys.exit(1)
names = {i: call(i, "GET", "/sync/settings")[1]["memberName"] for i in (1, 2, 3)}
iris(P, 'do ##class(%%File).CreateDirectoryChain("/share/probe%s")' % SUF)
check("lab: /share is the same volume on all three", wait(lambda: all(("probe" + SUF) in ls(i, "/share") for i in (1, 2, 3)), 5, 1), [ls(i, "/share") for i in (1, 2, 3)])

# ---- settings API
c, s = call(P, "GET", "/mirror/copy/settings")
check("default: backup path <mgr>/hcmp-copy/ with free space", c == 200 and s["backupDir"] == "" and s["backup"]["path"].endswith("/hcmp-copy/")
      and s["backup"]["freeBytes"] > 0 and s["sharedStorage"] is False and s["restore"]["path"] == s["backup"]["path"], s)
c, r = call(P, "PUT", "/mirror/copy/settings", {"backupDir": "relative/dir"})
check("relative path refused", c == 400 and "absolute" in str(r), (c, r))
c, r = call(P, "PUT", "/mirror/copy/settings", {"backupDir": "/proc/hcmp"})
check("unwritable path refused", c == 400 and "writ" in str(r).lower(), (c, r))
call(P, "DELETE", "/users/zt_shview")
call(P, "POST", "/users", {"Name": "zt_shview", "Password": "Zt-Share-123", "Roles": "HCMP_Viewer", "PasswordNeverExpires": 1, "ChangePasswordOnNextLogin": 0})
c, r = call(P, "PUT", "/mirror/copy/settings", {"sharedStorage": True}, user=("zt_shview", "Zt-Share-123"))
check("viewer cannot change the copy settings (403 HCMP_Mirror)", c == 403 and "HCMP_Mirror" in str(r), (c, r))
c, r = call(P, "GET", "/mirror/copy/settings", user=("zt_shview", "Zt-Share-123"))
check("viewer can read them", c == 200 and "backup" in r, (c, r))
call(P, "DELETE", "/users/zt_shview")

for n in call(P, "GET", "/nodes")[1]:
    call(P, "DELETE", "/nodes/%s" % n["id"])
reg = []
for i in (B, A):
    c, r = call(P, "POST", "/nodes", {"hostname": GW[i], "webServerPort": 80, "username": "_SYSTEM", "password": "sys"})
    reg.append(r["id"])
    c, t = call(P, "POST", "/nodes/%s/test" % r["id"])
    check("registry: %s tested" % names[i], t.get("ok") and t.get("mirrorMemberName") == names[i], t)

# ---- free space is checked before the backup: /dev/shm is a 64 MB tmpfs in docker
dbs = []
NQ = "ZTSQ" + SUF
dQ = make_db(P, NQ, 3500, 30000)  # ~100 MB
dbs.append(dQ)
r = settings(P, backupDir="/dev/shm/hcmp-copy/")
check("backup path set to /dev/shm (free space reported)", r["backupDir"] == "/dev/shm/hcmp-copy/" and 0 < r["backup"]["freeBytes"] < 100 * 1048576, r)
c, r = call(P, "POST", "/mirror/databases", {"directory": dQ, "mirrorDBName": NQ, "copy": "auto"})
check("add with automatic copy refused: not enough space in the backup path", c == 400 and "Not enough free space in the backup path /dev/shm/hcmp-copy/" in str(r), (c, r))
check("refused before anything changed: database not mirrored", not mirrored(P, dQ))
c, r = call(P, "POST", "/mirror/databases", {"directory": dQ, "mirrorDBName": NQ, "copy": "manual"})
c, r = call(P, "POST", "/mirror/copy", {"directory": dQ})
check("retry copy refused too (400, space)", c == 400 and "Not enough free space" in str(r), (c, r))
check("no backup written to /dev/shm", "copy" not in ls(P, "/dev/shm/hcmp-copy/"), ls(P, "/dev/shm/hcmp-copy/"))

# ---- shared storage: nothing is sent, members restore from /share
for i in (1, 2, 3):
    settings(i, backupDir=SHARE, restoreDir="")
r = settings(P, sharedStorage=True)
check("primary: shared storage on, backup path /share", r["sharedStorage"] is True and r["backup"]["path"] == SHARE, r)
NS = "ZTSS" + SUF
dS = make_db(P, NS, 5000)
dbs.append(dS)
c, r = call(P, "POST", "/mirror/databases", {"directory": dS, "mirrorDBName": NS, "copy": "auto"})
check("shared: add with automatic copy started", ok(c, r) and r.get("copyId"), (c, r))
j = job(P, r.get("copyId"))
check("shared: job Done, flagged sharedStorage", j and j["state"] == "Done" and j.get("sharedStorage") is True, j)
for i in (B, A):
    check("shared: %s restored from the share" % names[i], member(j, i).get("state") == "Done", member(j, i))
    check("shared: %s caught up with all data" % names[i], wait(lambda: caught_up(i, dS), 60) and count(i, dS) == 5000, count(i, dS))
    check("shared: %s received nothing over HCMP (no rx dir)" % names[i], "rx" not in ls(i, SHARE), ls(i, SHARE))
check("shared: backup removed from the share after the job", "copy" not in ls(P, SHARE), ls(P, SHARE))
c, au = call(B, "GET", "/sync/audit?limit=20")
check("shared: member audit names the shared path", any("from shared storage " + SHARE in x.get("Message", x.get("message", "")) for x in au), au[:3])

# ---- a member whose restore path is not the share: refused before the restore, the others go on
settings(A, restoreDir="/usr/irissys/mgr/notshared%s/" % SUF)
NV = "ZTSV" + SUF
dV = make_db(P, NV, 2000)
dbs.append(dV)
c, r = call(P, "POST", "/mirror/databases", {"directory": dV, "mirrorDBName": NV, "copy": "auto"})
j = job(P, r.get("copyId"))
mA = member(j, A)
check("not visible: job Partial, backup member Done", j and j["state"] == "Partial" and member(j, B).get("state") == "Done", j)
check("not visible: async member Failed with the reason before any restore", mA.get("state") == "Failed" and "not visible on this member at /usr/irissys/mgr/notshared" in mA.get("message", "")
      and "manifest.json missing" in mA.get("message", ""), mA)
check("not visible: nothing created on the async member", not os.path.basename(dV.rstrip("/")) in ls(A, "/usr/irissys/mgr/"), ls(A, "/usr/irissys/mgr/"))
settings(A, restoreDir="")
c, r = call(P, "POST", "/mirror/copy", {"directory": dV})
j = job(P, r.get("copyId"))
check("retry after fixing the restore path: Done on both", j and j["state"] == "Done", j)
check("retry: async member caught up with all data", wait(lambda: caught_up(A, dV), 60) and count(A, dV) == 2000, count(A, dV))

# ---- not shared again, member with its own restore path: files streamed there
settings(P, sharedStorage=False)
settings(B, restoreDir="/usr/irissys/mgr/rx-alt%s/" % SUF)
NN = "ZTSN" + SUF
dN = make_db(P, NN, 2000)
dbs.append(dN)
c, r = call(P, "POST", "/mirror/databases", {"directory": dN, "mirrorDBName": NN, "copy": "auto"})
j = job(P, r.get("copyId"))
check("streamed copy with a custom restore path: Done", j and j["state"] == "Done" and j.get("sharedStorage") is False, j)
check("streamed: backup member caught up with all data", wait(lambda: caught_up(B, dN), 60) and count(B, dN) == 2000, count(B, dN))
check("streamed: restore path used and cleaned on the member", ls(B, "/usr/irissys/mgr/rx-alt%s/" % SUF).split() == [".", ".."], ls(B, "/usr/irissys/mgr/rx-alt%s/" % SUF))

# ---- cleanup
for d in dbs:
    for i in (A, B, P):
        call(i, "POST", "/mirror/databases/remove", {"directory": d, "confirm": True})
for i in (1, 2, 3):
    settings(i, backupDir="", restoreDir="", sharedStorage=False)
for n in reg:
    call(P, "DELETE", "/nodes/%s" % n)
iris(P, 'do ##class(%%File).RemoveDirectory("/share/probe%s")' % SUF)

bad = [l for l, p in results if not p]
print("\n%d/%d passed" % (len(results) - len(bad), len(results)))
sys.exit(1 if bad else 0)
