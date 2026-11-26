"""Automatic HCMP install: (1) added instance (POST /nodes + test + POST /nodes/:id/install, what the Add instance dialog does) and
(2) mirror members that join without HCMP (Nodes.AutoRegister, started by POST /instances/discover): registered, never installed
without the user's confirmation (POST /nodes/:id/install). Usage: python3 -I tests/api/autoinstall_test.py
Needs: HCMP primary (HCMP_BASE, default http://localhost:52773/api/hcmp, _SYSTEM/sys, container HCMP_AI_PRIMARY) that is the PRIMARY of a
mirror with one failover member (container HCMP_AI_MEMBER) whose address (mirror address) answers on :80 with the web gateway; and one BARE
instance behind a gateway reachable from the primary as HCMP_AI_BARE_HOST:80. Env defaults: zi-a, zi-b, zi-cgw. HCMP on the member is
uninstalled (Uninstall) at the start; the bare instance must have no HCMP. Creates/deletes user zt_ai_mir and the node registrations."""
import os, subprocess, sys, time, base64
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import api
from api import call

PRIMARY = os.environ.get("HCMP_AI_PRIMARY", "zi-a")
MEMBER = os.environ.get("HCMP_AI_MEMBER", "zi-b")
BARE = os.environ.get("HCMP_AI_BARE_HOST", "zi-cgw")
PW = "Zt-Ai-123"
results = []


def check(label, cond, detail=""):
    results.append(bool(cond))
    print(("PASS " if cond else "FAIL ") + label + ("" if cond else "  -> " + str(detail)[:400]))


def iris(container, code):
    return subprocess.run(["docker", "exec", "-i", container, "iris", "session", "iris", "-U", "%SYS"], input=code + "\nhalt\n",
                          text=True, capture_output=True, check=True).stdout


def basic(u, p):
    return "Basic " + base64.b64encode(("%s:%s" % (u, p)).encode()).decode()


def nodes():
    return call("GET", "/nodes")[1]


def drop_all():
    for n in nodes():
        call("DELETE", "/nodes/" + n["id"])


def wait(cond, secs=240):
    for _ in range(secs // 3):
        r = cond()
        if r:
            return r
        time.sleep(3)
    return None


def audit(like):
    out = iris(PRIMARY, 'set rs=##class(%%SQL.Statement).%%ExecDirect(,"SELECT COUNT(*) C FROM %%ZHCMP_Data.AuditLog WHERE Message LIKE ?","%s") do rs.%%Next() write ">>N=",rs.C,!' % like)
    return int(out.split(">>N=")[1].split()[0])


# ---- 1. add instance flow on a bare instance ----
drop_all()
c, n = call("POST", "/nodes", {"hostname": BARE, "webServerPort": 80, "useHttps": False})
check("POST /nodes registers the bare instance", c == 201, n)
nid = n["id"]
c, t = call("POST", "/nodes/%s/test" % nid)
check("test: gateway answers but no HCMP -> state NeedsInstall", c == 200 and not t["ok"] and t["state"] == "NeedsInstall", t)
c, r = call("POST", "/nodes/%s/install" % nid, {"username": "nobody", "password": "wrong-pw"})
check("install with a wrong administrator login -> ok false, needsAdmin, nothing stored", c == 200 and not r["ok"] and r.get("needsAdmin") and not nodes()[0]["hasPassword"], r)
c, r = call("POST", "/nodes/%s/install" % nid, headers={"X-HCMP-Remote-Authorization": basic("nobody", "wrong-pw")})
check("install with a rejected per-instance login (header) -> needsAdmin", c == 200 and not r["ok"] and r.get("needsAdmin"), r)
c, r = call("POST", "/nodes/%s/install" % nid)
check("install with the user's own login (no body): ok, instance Ready", c == 200 and r["ok"] and r["node"]["ok"] and r["node"]["state"] == "Ready", r)
check("no credentials stored for that instance", nodes()[0]["username"] == "" and not nodes()[0]["hasPassword"], nodes())
drop_all()

# ---- 2. mirror member without HCMP ----
# a user with HCMP rights here but no account on the member: its login is rejected there
call("DELETE", "/users/zt_ai_mir")
c, r = call("POST", "/users", {"Name": "zt_ai_mir", "Password": PW, "Roles": "HCMP_Administrator", "PasswordNeverExpires": 1, "ChangePasswordOnNextLogin": 0})
check("test user created", c in (200, 201), r)
bare_member = lambda: iris(MEMBER, 'do ##class(%ZHCMP.Install).Uninstall() write ">>N=done",!')
iris(PRIMARY, 'kill ^%ZHCMP.AutoReg')
bare_member()
check("member has no HCMP now", subprocess.run(["curl", "-s", "-o", "/dev/null", "-w", "%{http_code}", "http://localhost:" + os.environ.get("HCMP_AI_MEMBER_PORT", "52801") + "/api/hcmp/health"], capture_output=True, text=True).stdout == "404")
base = audit("HCMP not installed on mirror member%")  # earlier runs on the same primary leave their rows
c, _ = call("GET", "/instances", user=("zt_ai_mir", PW))
call("GET", "/mirror/monitor", user=("zt_ai_mir", PW))
time.sleep(10)
check("GET /instances and GET /mirror/monitor have no side effects: nothing registered", c == 200 and not nodes(), nodes())
c, _ = call("POST", "/instances/discover", {}, user=("zt_ai_mir", PW))
check("POST /instances/discover answers at once (202)", c == 202)
reg = wait(lambda: [x for x in nodes() if x["mirrorMemberName"]], 60)
check("member registered although HCMP is missing: state NeedsInstall", reg and reg[0]["state"] == "NeedsInstall" and not reg[0]["installed"], reg)
time.sleep(10)
check("audited: install waiting for a confirmation", audit("HCMP not installed on mirror member%") == base + 1)
iris(PRIMARY, 'kill ^%ZHCMP.AutoReg')
call("POST", "/instances/discover", {}, user=("zt_ai_mir", PW))
time.sleep(15)
check("no retry loop: registered member is left alone", audit("HCMP not installed on mirror member%") == base + 1 and len(nodes()) == 1)
c, r = call("POST", "/nodes/%s/install" % reg[0]["id"], {"username": "_SYSTEM", "password": "sys"})
check("'Install HCMP...' with an administrator login installs it", c == 200 and r["ok"] and r["node"]["state"] == "Ready", r)
drop_all()
bare_member()
iris(PRIMARY, 'kill ^%ZHCMP.AutoReg')
c, _ = call("POST", "/instances/discover", {})  # _SYSTEM: %All, its login would be accepted there
reg = wait(lambda: [x for x in nodes() if x["mirrorMemberName"]], 60)
time.sleep(20)
reg = [x for x in nodes() if x["mirrorMemberName"]]
check("accepted login, but no confirmation: member registered and NOT installed (NeedsInstall)", reg and reg[0]["state"] == "NeedsInstall", reg)
c, r = call("POST", "/nodes/%s/install" % reg[0]["id"])
check("confirmed install with the user's own login: Ready", c == 200 and r["ok"] and r["node"]["ok"], r)
reg = wait(lambda: [x for x in nodes() if x["state"] == "Ready" and x["username"] == "HCMP_Service"], 60)
check("confirmed install on a mirror member stores its HCMP_Service account", reg, nodes())
check("audit has the service account", audit("service account HCMP_Service set up%") >= 1)
c, h = call("GET", "/remote/%s/health" % reg[0]["id"])
check("member answers /health through the proxy", c == 200 and h.get("app") == "HCMP", h)
call("DELETE", "/users/zt_ai_mir")
print("%d/%d passed" % (sum(results), len(results)))
sys.exit(0 if all(results) else 1)
