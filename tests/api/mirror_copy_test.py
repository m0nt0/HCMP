"""Initial copy of a newly mirrored database to the other members (doc/plan.md 15.18).
Usage: python3 -I tests/api/mirror_copy_test.py   (lab: scripts/mirror-lab-up.sh -> c1 :52805, c2 :52806, c3 :52807)
Env: IMPHC_C1/C2/C3 = API base URLs, PREFIX = container prefix (default imphc), SCALE_MB = "small,big" DB sizes of the scaling
check (default "50,600"). Which of c1/c2 is the primary is detected; c3 is the async member. Uses `docker exec` for data
(writes, global counts) and for the manual-mode backup copy. The copy never freezes: a write-daemon watchdog (IsWDSuspended polled
every 10 ms + write latency, in its own IRIS session) runs during every automatic copy."""
import base64, hashlib, os, re, subprocess, sys, tempfile, time
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import api

PFX = os.environ.get("PREFIX", "imphc")
BASES = {1: os.environ.get("IMPHC_C1", "http://localhost:52805/api/imphc"),
         2: os.environ.get("IMPHC_C2", "http://localhost:52806/api/imphc"),
         3: os.environ.get("IMPHC_C3", "http://localhost:52807/api/imphc")}
CONT = {i: "%s-c%d" % (PFX, i) for i in BASES}
GW = {i: "%s-c%d-gw" % (PFX, i) for i in BASES}  # registry address of each node: its gateway on the docker network, port 80
SUF = str(int(time.time()))[-7:]
PW = "Zt-Copy-123"
results = []


def check(label, cond, detail=""):
    results.append((label, bool(cond)))
    print(("PASS " if cond else "FAIL ") + label + ("" if cond else "  -> " + str(detail)[:400]), flush=True)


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


def iris(i, code, stdin_extra=""):
    """Run ObjectScript in %SYS of container i; returns stdout."""
    p = subprocess.run(["docker", "exec", "-i", CONT[i], "iris", "session", "iris", "-U", "%SYS"],
                       input=code + "\nhalt\n", capture_output=True, text=True, timeout=300)
    return p.stdout


def count(i, d, glob):
    out = iris(i, 'set n=0,k="" for { set k=$order(^["^^%s"]%s(k)) quit:k=""  set n=n+1 } write "CNT=",n,!' % (d, glob))
    for line in out.splitlines():
        if line.startswith("CNT="):
            return int(line[4:])
    return -1


def sh(*a):
    return subprocess.run(a, capture_output=True, text=True, timeout=300)


def job(i, cid, tries=150):
    def f():
        c, r = call(i, "GET", "/mirror/copy/%s" % cid)
        return r if c == 200 and r.get("state") in ("Done", "Partial", "Failed") else None
    return wait(f, tries, 2)


def row(i, d):
    c, r = call(i, "GET", "/mirror/monitor")
    return next((x for x in r.get("databases", []) if x["Directory"] == d), None)


def caught_up(i, d):
    r = row(i, d)
    return r if r and r["Latency"] == "Caught up" and r["MirrorStatus"] == "Dejournaling" else None


def role(i):
    return call(i, "GET", "/mirror/monitor")[1].get("role")


def make_db(P, name, n, width=60):
    d = "/usr/irissys/mgr/%s/" % name.lower()
    c, r = call(P, "POST", "/databases", {"name": name, "directory": d, "size": 1})
    assert ok(c, r), (c, r)
    iris(P, 'for i=1:1:%d set ^["^^%s"]G(i)=$j(i,%d)' % (n, d, width))
    return d


def watch_start(P, d, key):
    """Write-daemon watchdog in its own IRIS session on the primary: polls Backup.General.IsWDSuspended() every 10 ms and times one
    write into DB d per loop; runs until ^ZTWDSTOP(key) is set. Prints one WDRES line (seconds)."""
    code = ('set a=0,n=0,cur=0,susp=0,maxp=0,maxl=0 for { quit:$data(^ZTWDSTOP(%s))  set t=$zh set ^["^^%s"]WD($increment(n))=n set l=$zh-t set:l>maxl maxl=l '
            'set s=##class(Backup.General).IsWDSuspended(),now=$zh if s { if \'cur set cur=1,a=now } else { if cur { set p=now-a,susp=susp+p,cur=0 set:p>maxp maxp=p } } hang 0.01 } '
            'write "WDRES ",susp," ",maxp," ",maxl," ",n,!\nhalt\n') % (key, d)
    p = subprocess.Popen(["docker", "exec", "-i", CONT[P], "iris", "session", "iris", "-U", "%SYS"], stdin=subprocess.PIPE,
                         stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True)
    p.stdin.write(code)
    p.stdin.close()
    time.sleep(2)
    return p


def watch_stop(P, p, key):
    iris(P, 'set ^ZTWDSTOP(%s)=1' % key)
    out = p.communicate(timeout=120)[0]
    iris(P, 'kill ^ZTWDSTOP(%s)' % key)
    line = next((l for l in out.splitlines() if l.startswith("WDRES")), None)
    if not line:
        return None
    susp, maxp, maxl, n = line.split()[1:5]
    return {"susp": float(susp), "maxpause": float(maxp), "maxlat": float(maxl), "writes": int(n)}


def check_wd(label, w):
    check("%s: watchdog ran (%s writes)" % (label, w and w["writes"]), w and w["writes"] > 20, w)
    if w:
        print("   WD %s: suspended total %.3f s, longest pause %.3f s, max write latency %.3f s, %d writes" % (label, w["susp"], w["maxpause"], w["maxlat"], w["writes"]), flush=True)
        check("%s: write daemon suspended < 10 s in total" % label, w["susp"] < 10, w)
        check("%s: longest single WD pause < 5 s" % label, w["maxpause"] < 5, w)
        check("%s: max write latency < 1 s" % label, w["maxlat"] < 1, w)


def db_list(P):
    out = iris(P, 'set rs=##class(%ResultSet).%New("Backup.General:DatabaseList") do rs.Execute() set l="" while rs.Next() { set l=l_rs.GetData(1)_"," } write "LIST=",l,!')
    return next((x[5:] for x in out.splitlines() if x.startswith("LIST=")), None)


def online_backup(P, name, bdir):
    """What the manual mode tells the user to do on the primary: a full online backup of just this database."""
    out = iris(P, 'set rs=##class(%%ResultSet).%%New("Backup.General:DatabaseList") do rs.Execute() set l="" while rs.Next() { set l=l_$lb(rs.GetData(1)) } '
               'do ##class(Backup.General).ClearDatabaseList() do ##class(Backup.General).AddDatabaseToList("%s") set sc=##class(Backup.Online).Run("F","%s","manual copy") '
               'do ##class(Backup.General).ClearDatabaseList() for i=1:1:$ll(l) do ##class(Backup.General).AddDatabaseToList($li(l,i)) write "BK=",sc,!' % (name, bdir))
    return "BK=1" in out


def start_writer(P, d, secs):
    """Keeps writing to ^W on the primary for ~secs seconds (a docker exec session); returns the Popen."""
    code = 'set t=$zh+%d,i=0 for { quit:$zh>t  set i=i+1,^["^^%s"]W(i)=i hang 0.02 } set ^["^^%s"]W=i\nhalt\n' % (secs, d, d)
    p = subprocess.Popen(["docker", "exec", "-i", CONT[P], "iris", "session", "iris", "-U", "%SYS"], stdin=subprocess.PIPE,
                         stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, text=True)
    p.stdin.write(code)
    p.stdin.close()
    return p


def writable(P, d):
    out = iris(P, 'set ^["^^%s"]Probe=$h write "WROTE",!' % d)
    return "WROTE" in out


# ---- roles
roles = {i: role(i) for i in (1, 2, 3)}
P = next((i for i in (1, 2) if roles[i] == "Primary"), None)
B = next((i for i in (1, 2) if roles[i] == "Backup"), None)
A = 3
check("lab: one primary, one backup, c3 async", P and B and roles[3] == "Async", roles)
if not (P and B):
    sys.exit(1)
names = {i: call(i, "GET", "/sync/settings")[1]["memberName"] for i in (1, 2, 3)}

# ---- registry on the primary: ONLY the backup first (the async member is "not in the registry")
for n in call(P, "GET", "/nodes")[1]:
    call(P, "DELETE", "/nodes/%s" % n["id"])
reg = {}


def register(i):
    c, r = call(P, "POST", "/nodes", {"hostname": GW[i], "webServerPort": 80, "username": "_SYSTEM", "password": "sys"})
    assert c in (200, 201), (c, r)
    c, t = call(P, "POST", "/nodes/%s/test" % r["id"])
    reg[i] = r["id"]
    return t


t = register(B)
check("registry: backup node tested, member name learned", t.get("ok") and t.get("mirrorMemberName") == names[B], t)

# ---- authz: a viewer cannot start a copy or use the receive endpoints
call(P, "DELETE", "/users/zt_cpview")
call(P, "POST", "/users", {"Name": "zt_cpview", "Password": PW, "Roles": "IMPHC_Viewer", "PasswordNeverExpires": 1, "ChangePasswordOnNextLogin": 0})
V = ("zt_cpview", PW)
for path in ("/mirror/copy", "/mirror/copy/activate", "/mirror/copy/receive/begin", "/mirror/copy/receive/chunk"):
    c, r = call(P, "POST", path, {}, user=V)
    check("viewer POST %s -> 403 IMPHC_Mirror" % path, c == 403 and "IMPHC_Mirror" in str(r), (c, r))
c, r = call(P, "GET", "/mirror/copy", user=V)
check("viewer may read the copy jobs", c == 200 and isinstance(r, list), (c, r))
call(P, "DELETE", "/users/zt_cpview")

# ---- automatic copy, data + writes during the copy
NA = "ZTCA" + SUF
dA = make_db(P, NA, 5000)
writer = start_writer(P, dA, 25)
time.sleep(2)
list0 = db_list(P)
wd = watch_start(P, dA, 1)
c, r = call(P, "GET", "/mirror/databases")
check("databases list carries the size", any(x.get("size") is not None and x["directory"] == dA for x in r), r[:2])
c, r = call(P, "POST", "/mirror/databases", {"directory": dA, "mirrorDBName": NA, "copy": "auto"})
check("add to mirror with copy=auto starts a job", ok(c, r) and r.get("copyId"), (c, r))
cid = r.get("copyId")
j = job(P, cid)
check_wd("auto copy", watch_stop(P, wd, 1))
check("job finished Partial (async member not in the registry)", j and j["state"] == "Partial", j)
mm = {m["member"]: m for m in (j or {}).get("members", [])}
check("backup member copied", mm.get(names[B], {}).get("state") == "Done", mm)
check("async member reported manual-needed", mm.get(names[A], {}).get("state") == "manual-needed", mm)
check("backup: mirrored DB active, dejournaling, caught up", wait(lambda: caught_up(B, dA)), row(B, dA))
writer.wait(timeout=120)
total = count(P, dA, "W")
check("primary has the writer's data (%d nodes in ^W)" % total, total > 100, total)
check("backup has the 5000 initial nodes", count(B, dA, "G") == 5000, count(B, dA, "G"))
check("backup has every write made during/after the copy", wait(lambda: count(B, dA, "W") == total), (count(B, dA, "W"), total))
check("staging backup dir removed on the primary", "copy%s" % cid not in sh("docker", "exec", CONT[P], "ls", "/usr/irissys/mgr/imphc-copy/").stdout)
check("Backup.General database list restored", list0 and db_list(P) == list0, (list0, db_list(P)))
check("job recorded the manifest's firstJournalForRecovery", "journal" in str(j.get("firstJournalForRecovery", "")), j)
c, aud = call(P, "GET", "/sync/audit")
check("audit log has the copy", c == 200 and "initial copy" in str(aud), str(aud)[:200])

# ---- register the async member, run the copy again: backup is skipped (already active), async gets the file
t = register(A)
check("registry: async node tested", t.get("ok") and t.get("mirrorMemberName") == names[A], t)
wd = watch_start(P, dA, 2)
c, r = call(P, "POST", "/mirror/copy", {"directory": dA})
check("POST /mirror/copy starts a job for an existing mirrored DB", ok(c, r), (c, r))
j2 = job(P, r.get("copyId"))
check_wd("second copy", watch_stop(P, wd, 2))
mm = {m["member"]: m for m in (j2 or {}).get("members", [])}
check("second job Done: async copied, backup already active", j2 and j2["state"] == "Done" and mm.get(names[A], {}).get("state") == "Done"
      and "Already" in mm.get(names[B], {}).get("message", ""), j2)
check("async: active, dejournaling, caught up", wait(lambda: caught_up(A, dA)), row(A, dA))
check("async can read the initial 5000 nodes", count(A, dA, "G") == 5000, count(A, dA, "G"))
check("async has every write", wait(lambda: count(A, dA, "W") == total), (count(A, dA, "W"), total))
c, r = call(P, "POST", "/mirror/copy", {"directory": "/usr/irissys/mgr/nosuchdb/"})
check("copy of a non-mirrored directory refused", c == 400 and "not a mirrored" in str(r), (c, r))
c, r = call(B, "POST", "/mirror/copy", {"directory": dA})
check("copy can only start on the primary", c == 400 and "primary" in str(r), (c, r))

# ---- manual mode: add without copy, file copied by hand, Activate + Catch up from IMPHC
NM = "ZTCM" + SUF
dM = make_db(P, NM, 3000)
c, r = call(P, "POST", "/mirror/databases", {"directory": dM, "mirrorDBName": NM, "copy": "manual"})
check("add to mirror with copy=manual: no job", ok(c, r) and "copyId" not in r, (c, r))
check("backup lists it as missing", wait(lambda: [x for x in call(B, "GET", "/mirror/copy/needs")[1]["missing"] if NM in x["Name"]]), call(B, "GET", "/mirror/copy/needs"))
tmp = tempfile.mkdtemp()
lb = db_list(P)
check("manual: online backup of just this DB on the primary", online_backup(P, NM, "/tmp/mbk%s/" % NM))
check("manual: backup list restored", db_list(P) == lb, (lb, db_list(P)))
sh("docker", "cp", "%s:/tmp/mbk%s" % (CONT[P], NM), tmp + "/bk")
for m in (B, A):
    sh("docker", "exec", "-u", "root", CONT[m], "rm", "-rf", "/tmp/mbk")
    sh("docker", "cp", tmp + "/bk", "%s:/tmp/mbk" % CONT[m])
    sh("docker", "exec", "-u", "root", CONT[m], "mkdir", "-p", dM)
    sh("docker", "exec", "-u", "root", CONT[m], "chown", "-R", "irisowner:irisowner", dM, "/tmp/mbk")
    out = iris(m, 'set sc=##class(Backup.Online).Restore("/tmp/mbk/",.dj,"",$lb("%s")) set f=##class(Backup.Online).FinishRestore() write "REST=",sc," FIN=",f,!' % dM)
    check("manual: member c%d restores the backup by hand" % m, "REST=1" in out and "FIN=1" in out, out)
    sh("docker", "exec", "-u", "root", CONT[m], "rm", "-rf", "/tmp/mbk")
c, r = call(B, "POST", "/mirror/copy/activate", {"directory": dM})
check("activate without a name for an unconfigured directory is refused", c == 400 and "name" in str(r), (c, r))
for m in (B, A):
    c, r = call(m, "POST", "/mirror/copy/activate", {"directory": dM, "name": NM})
    check("member c%d: Activate + Catch up via IMPHC" % m, ok(c, r), (c, r))
    check("member c%d: caught up" % m, wait(lambda: caught_up(m, dM)), row(m, dM))
    check("member c%d: data present" % m, count(m, dM, "G") == 3000, count(m, dM, "G"))
iris(P, 'set ^["^^%s"]After(1)=1' % dM)
check("write after activation reaches the async member", wait(lambda: count(A, dM, "After") == 1), count(A, dM, "After"))

# ---- the needs list: a mirrored DB dismounted on the async member shows up and can be caught up
c, r = call(A, "POST", "/databases/%s/dismount" % NM)
needs = wait(lambda: [x for x in call(A, "GET", "/mirror/copy/needs")[1]["local"] if x["directory"] == dM])
check("dismounted mirrored DB listed as needing catch-up", needs, call(A, "GET", "/mirror/copy/needs"))
c, r = call(A, "POST", "/mirror/copy/activate", {"directory": dM})
check("Activate + Catch up remounts and catches up", ok(c, r) and wait(lambda: caught_up(A, dM)), (c, r, row(A, dM)))
check("needs list empty again", wait(lambda: not [x for x in call(A, "GET", "/mirror/copy/needs")[1]["local"] if x["directory"] == dM]))

# ---- error paths on the primary: the freeze must never outlive the job
NE = "ZTCE" + SUF
dE = make_db(P, NE, 2000)
c, r = call(P, "POST", "/mirror/databases", {"directory": dE, "mirrorDBName": NE, "copy": "manual"})
check("error-path DB added to the mirror (manual)", ok(c, r), (c, r))
lb = db_list(P)
c, r = call(P, "POST", "/mirror/copy", {"directory": dE, "stagingDir": "/proc/"})
je = job(P, r.get("copyId"), 60)
check("backup failure -> Failed", je and je["state"] == "Failed" and "backup" in je.get("message", "").lower(), je)
check("Backup.General list restored after the failure", db_list(P) == lb, (lb, db_list(P)))
check("primary writable and WD not suspended after the failure", writable(P, dE) and "IsWD=0" in iris(P, 'write "IsWD=",##class(Backup.General).IsWDSuspended(),!'))
c, r = call(P, "POST", "/mirror/copy", {"directory": dE})
je = job(P, r.get("copyId"), 90)
check("copy after a failed one works (run lock released)", je and je["state"] in ("Done", "Partial"), je)
check("no ExternalFreeze / SuspendWD in src/", not [f for dp, _, fs in os.walk(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "src")) for f in fs
      if re.search(r"(ExternalFreeze|SuspendWD)\s*\(", open(os.path.join(dp, f), errors="ignore").read())])

# ---- error paths on a member: a bad transfer leaves nothing behind
dX = "/usr/irissys/mgr/ztcx%s/" % SUF
NX = "ZTCX" + SUF
c, r = call(B, "POST", "/mirror/copy/receive/begin", {"directory": dX, "name": NX, "size": 10, "sha256": "AAAA"})
check("receive/begin on the backup", ok(c, r) and r.get("token"), (c, r))
tok = r.get("token")
c, r = call(B, "POST", "/mirror/copy/receive/chunk", {"token": tok, "offset": 5, "data": base64.b64encode(b"0123456789").decode()})
check("chunk with a wrong offset refused", c == 400 and "Offset" in str(r), (c, r))
c, r = call(B, "POST", "/mirror/copy/receive/chunk", {"token": tok, "offset": 0, "data": base64.b64encode(b"0123456789").decode()})
check("chunk accepted", ok(c, r), (c, r))
c, r = call(B, "POST", "/mirror/copy/receive/finish", {"token": tok})
check("finish with a wrong sha256 refused", c == 400 and "sha256" in str(r), (c, r))
check("no database config left (sha mismatch)", call(B, "GET", "/databases/%s" % NX)[0] != 200)
# valid hash but not a database file: placing, mounting and activating fail -> rolled back
garbage = os.urandom(8192)
h = base64.b64encode(hashlib.sha256(garbage).digest()).decode()
c, r = call(B, "POST", "/mirror/copy/receive/begin", {"directory": dX, "name": NX, "size": len(garbage), "sha256": h})
tok = r.get("token")
call(B, "POST", "/mirror/copy/receive/chunk", {"token": tok, "offset": 0, "data": base64.b64encode(garbage).decode()})
c, r = call(B, "POST", "/mirror/copy/receive/finish", {"token": tok})
check("finish with a garbage file fails", c == 400 and r.get("error"), (c, r))
check("no database config left (garbage file)", call(B, "GET", "/databases/%s" % NX)[0] != 200, call(B, "GET", "/databases/%s" % NX))
check("no stray IRIS.DAT left", "IRIS.DAT" not in sh("docker", "exec", CONT[B], "ls", dX).stdout)
check("no stray staging file", "rx" not in sh("docker", "exec", CONT[B], "ls", "/usr/irissys/mgr/imphc-copy/").stdout)
# valid hash, named manifest.json but not a manifest: the restore fails after the config was created -> rolled back
c, r = call(B, "POST", "/mirror/copy/receive/begin", {"directory": dX, "name": NX, "size": len(garbage), "sha256": h, "group": "ztbad", "file": "manifest.json"})
tok = r.get("token")
call(B, "POST", "/mirror/copy/receive/chunk", {"token": tok, "offset": 0, "data": base64.b64encode(garbage).decode()})
c, r = call(B, "POST", "/mirror/copy/receive/finish", {"token": tok})
check("finish with a fake manifest fails", c == 400 and r.get("error"), (c, r))
check("no database config left (fake manifest)", call(B, "GET", "/databases/%s" % NX)[0] != 200, call(B, "GET", "/databases/%s" % NX))
check("no stray IRIS.DAT / staging (fake manifest)", "IRIS.DAT" not in sh("docker", "exec", CONT[B], "ls", dX).stdout
      and "rx" not in sh("docker", "exec", CONT[B], "ls", "/usr/irissys/mgr/imphc-copy/").stdout)
c, r = call(B, "POST", "/mirror/copy/receive/begin", {"directory": dX, "name": NX, "size": 10, "sha256": "AAAA", "group": "x", "file": "../../etc/passwd"})
check("receive/begin refuses a path outside the staging dir", c == 400, (c, r))
c, r = call(P, "POST", "/mirror/copy/receive/begin", {"directory": dX, "name": NX, "size": 10, "sha256": "AAAA"})
check("receive/begin refused on the primary", c == 400, (c, r))

# ---- scaling: the write-daemon suspension must not grow with the DB size (only the backup member is copied to)
call(P, "DELETE", "/nodes/%s" % reg.pop(A))
SMALL, BIG = [int(x) for x in os.environ.get("SCALE_MB", "50,600").split(",")]
scale = {}
extra = []
for label, mb in (("small", SMALL), ("big", BIG)):
    nm = "ZTCS%s%s" % (label[0].upper(), SUF)
    dS = make_db(P, nm, mb * 1024 * 1024 // 30000, 30000)
    extra.append((nm, dS))
    size_mb = round(sum(int(x) for x in sh("docker", "exec", CONT[P], "stat", "-c", "%s", dS + "IRIS.DAT").stdout.split()) / 1048576)
    c, r = call(P, "POST", "/mirror/databases", {"directory": dS, "mirrorDBName": nm, "copy": "manual"})
    check("scaling %s DB (%d MB file) added to the mirror" % (label, size_mb), ok(c, r), (c, r))
    lb = db_list(P)
    wd = watch_start(P, dS, 3 + len(scale))
    t0 = time.time()
    c, r = call(P, "POST", "/mirror/copy", {"directory": dS})
    jS = job(P, r.get("copyId"), 1800)
    secs = time.time() - t0
    scale[label] = watch_stop(P, wd, 3 + len(scale))
    check("scaling %s: backup member copied in %d s" % (label, secs), jS and any(m["state"] == "Done" for m in jS["members"]), jS)
    check_wd("scaling %s (%d MB)" % (label, size_mb), scale[label])
    check("scaling %s: backup member caught up" % label, wait(lambda: caught_up(B, dS), 90), row(B, dS))
    check("scaling %s: backup has all %d nodes" % (label, mb * 1024 * 1024 // 30000), count(B, dS, "G") == mb * 1024 * 1024 // 30000, count(B, dS, "G"))
    check("scaling %s: backup list restored" % label, db_list(P) == lb, (lb, db_list(P)))
if scale.get("small") and scale.get("big"):
    s, b = scale["small"]["susp"], scale["big"]["susp"]
    print("   WD scaling: small %d MB %.3f s, big %d MB %.3f s" % (SMALL, s, BIG, b), flush=True)
    check("WD suspension of the %d MB DB (%.2f s) <= 1.5 x %d MB DB (%.2f s) + 1 s" % (BIG, b, SMALL, s), b <= 1.5 * s + 1, scale)
check("staging dir empty of copy dirs on the primary", "copy" not in sh("docker", "exec", CONT[P], "ls", "/usr/irissys/mgr/imphc-copy/").stdout)

# ---- cleanup (best effort; the lab is thrown away anyway)
for nm, dS in extra:
    call(B, "POST", "/mirror/databases/remove", {"directory": dS, "confirm": True})
    call(P, "POST", "/mirror/databases/remove", {"directory": dS, "confirm": True})
for m, d, n in ((A, dA, NA), (B, dA, NA), (A, dM, NM), (B, dM, NM), (A, dE, NE), (B, dE, NE)):
    call(m, "POST", "/mirror/databases/remove", {"directory": d, "confirm": True})
for d in (dA, dM, dE):
    call(P, "POST", "/mirror/databases/remove", {"directory": d, "confirm": True})
for i in reg.values():
    call(P, "DELETE", "/nodes/%s" % i)

bad = [l for l, p in results if not p]
print("\n%d/%d passed" % (len(results) - len(bad), len(results)))
sys.exit(1 if bad else 0)
