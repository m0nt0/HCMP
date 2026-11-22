"""TLS lab tests (doc/plan.md 15.18): SSL mirror via the IMPHC API, nodes over https with a verifying client SSL config,
reinstall over https, auto-sync over https, SSL config + X.509 credential sync. NOT YET RUN (see 15.18: the Docker VM ran out of disk).
Usage: bash scripts/tls/lab-up.sh && python3 -I tests/api/tls_test.py      (fresh lab: no mirror yet; ~15 min incl. failover)
Env: IMPHC_T1/T2/T3 (http API bases, default :52801/2/3), TLS_NO_FAILOVER=1 to skip the failover/failback phase,
IMPHC_CA (default <repo>/.tls/ca.pem). Containers imphc-t1/2/3, gateways imphc-tN-gw (https :443 inside the docker network)."""
import sys, os, json, time, subprocess
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import api

T = {i: os.environ.get("IMPHC_T%d" % i, "http://localhost:5280%d/api/imphc" % i) for i in (1, 2, 3)}
C = {i: "imphc-t%d" % i for i in (1, 2, 3)}
CERTS = "/usr/irissys/mgr/certs/"
CA_FILE = os.environ.get("IMPHC_CA", os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", ".tls", "ca.pem"))
SSL = {"CertificateFile": CERTS + "node.pem", "PrivateKeyFile": CERTS + "node.key", "CAFile": CERTS + "ca.pem"}
results = []


def call(i, method, path, body=None):
    api.BASE = T[i]
    return api.call(method, path, body)


def check(label, cond, detail=""):
    results.append((label, bool(cond)))
    print(("PASS " if cond else "FAIL ") + label + ("" if cond else "  -> " + str(detail)[:600]), flush=True)


def ok(c, r):
    return c in (200, 201) and not (isinstance(r, dict) and (r.get("ok") in (False, 0) or r.get("error")))


def wait(fn, tries=60, delay=3):
    for _ in range(tries):
        v = fn()
        if v:
            return v
        time.sleep(delay)
    return None


def dx(i, cmd):
    return subprocess.run(["docker", "exec", C[i], "sh", "-c", cmd], capture_output=True, text=True).stdout.strip()


def mon(i):
    return call(i, "GET", "/mirror/monitor")[1]


def members_active(expect):
    m = mon(1)
    st = {x["MemberName"]: (x["CurrentRole"], x["CurrentStatus"]) for x in m.get("members", [])}
    # an async member's CurrentStatus is "Async", not "Active"
    return all(n in st and st[n][1] in ("Active", "Async") for n in expect) and st


def role(i):
    m = mon(i)
    return m.get("role") if isinstance(m, dict) else None


# ---------------------------------------------------------------- a. SSL mirror through the IMPHC API
if len(mon(1).get("members", [])) == 3:  # re-run on a populated lab: skip the setup
    print("mirror already set up, skipping create/join")
else:
    c, r = call(1, "POST", "/mirror/create", {"mirrorName": "TLSMIR", "systemName": "NODE1", "UseSSL": 1, "ssl": SSL,
                                              "ECPAddress": C[1], "MirrorAddress": C[1], "AgentAddress": C[1]})
    check("create SSL mirror on t1 (UseSSL + %MirrorServer/%MirrorClient from files)", ok(c, r), (c, r))
    m = mon(1)
    check("t1 Primary and monitor reports useSSL", wait(lambda: mon(1).get("role") == "Primary", 20, 3) and m.get("useSSL") in (1, True) and m.get("useSSL") in (1, True), m)
    c, s = call(1, "GET", "/ssl-configs")
    check("%MirrorServer and %MirrorClient SSL configs exist", {"%MirrorServer", "%MirrorClient"} <= {x["name"] for x in s}, s)
    time.sleep(10)
    for i, (name, kind, body) in {2: ("NODE2", "failover", {}), 3: ("NODE3", "async", {"asyncType": 0})}.items():
        c, r = call(i, "POST", "/mirror/join/" + kind, dict({"mirrorName": "TLSMIR", "systemName": name, "instanceName": "IRIS", "remoteAgentAddress": C[1],
                                                             "ECPAddress": C[i], "MirrorAddress": C[i], "AgentAddress": C[i], "ssl": SSL}, **body))
        check("t%d joins as %s with SSL" % (i, kind), ok(c, r), (c, r))
    # SSL mirror: every joiner (failover or async) waits in the primary's pending list until its DN is authorized
    # (AddFailoverMember on the primary is NOT the way: it recorded the wrong DN and the member's agent may not be ready).
    pend = wait(lambda: (lambda p: p if {x["Name"] for x in p} >= {"NODE2", "NODE3"} else None)(mon(1).get("pendingMembers") or []), 30, 3)
    check("t2 and t3 show up in the pending members list (SSLComputerName column = DN)", pend and all(p.get("SSLComputerName", "").startswith("CN=imphc-t") for p in pend), mon(1).get("pendingMembers"))
    c, r = call(1, "POST", "/mirror/members/authorize", {"dns": sorted({p["SSLComputerName"] for p in pend or []})})
    check("primary authorizes the pending members", ok(c, r), (c, r))
check("all three members Active", wait(lambda: members_active(("NODE1", "NODE2", "NODE3")), 120, 5), mon(1).get("members"))
check("t2 Backup, t3 Async, both report useSSL", role(2) == "Backup" and role(3) == "Async" and mon(2).get("useSSL") and mon(3).get("useSSL"), (role(2), role(3)))

# ---------------------------------------------------------------- c. nodes over https with a verifying client config
# the client SSL config trusts only the lab CA (VerifyPeer on); a second one has no CA and must fail the test connection
c, r = call(1, "POST", "/ssl-configs", {"Name": "ZTlsClient", "Enabled": 1, "Type": 0, "VerifyPeer": 1, "CAFile": CERTS + "ca.pem",
                                        "Protocols": 24})
check("create verifying client SSL config", ok(c, r), (c, r))
dx(1, "openssl req -x509 -newkey rsa:2048 -nodes -keyout /tmp/zotherca.key -out %szotherca.pem -subj /CN=other-ca -days 2 2>/dev/null; rm -f /tmp/zotherca.key" % CERTS)
c, r = call(1, "POST", "/ssl-configs", {"Name": "ZTlsNoCA", "Enabled": 1, "Type": 0, "VerifyPeer": 1, "CAFile": CERTS + "zotherca.pem"})  # trusts a CA that did not sign the gateways
check("create client SSL config whose CA does not match the gateways", ok(c, r), (c, r))
nodes = {}
for i in (2, 3):
    c, r = call(1, "POST", "/nodes", {"hostname": "imphc-t%d-gw" % i, "webServerPort": 443, "useHttps": 1, "sslConfig": "ZTlsClient",
                                      "username": "_SYSTEM", "password": "sys"})
    nodes[i] = r
    c, t = call(1, "POST", "/nodes/%s/test" % r["id"])
    check("node t%d over https, server verified against the CA: test OK" % i, c == 200 and t.get("ok") and t.get("state") == "Ready", t)
c, r = call(1, "PUT", "/nodes/%s" % nodes[2]["id"], {"sslConfig": "ZTlsNoCA"})
c, t = call(1, "POST", "/nodes/%s/test" % nodes[2]["id"])
check("client config without the CA: test connection fails", c == 200 and not t.get("ok"), t)
call(1, "PUT", "/nodes/%s" % nodes[2]["id"], {"sslConfig": "ZTlsClient"})
check("... and works again with the CA", call(1, "POST", "/nodes/%s/test" % nodes[2]["id"])[1].get("ok"), "")

# uninstall IMPHC from t3, reinstall it over https (needs the Atelier API reachable there)
dx(3, "echo 'do ##class(IMPHC.Install).Uninstall() halt' | iris session iris -U %SYS")
c, t = call(1, "POST", "/nodes/%s/test" % nodes[3]["id"])
check("t3 without IMPHC: state NeedsInstall", t.get("state") == "NeedsInstall", t)
c, r = call(1, "POST", "/nodes/%s/install" % nodes[3]["id"])
check("install over https via POST /nodes/:id/install", ok(c, r) and (r.get("node") or {}).get("state") == "Ready", r)
check("health over https on t3 (curl --cacert)", subprocess.run(["curl", "-s", "-u", "_SYSTEM:sys", "--cacert", CA_FILE, "--resolve", "localhost:52813:127.0.0.1",
                                                                  "https://localhost:52813/api/imphc/health"], capture_output=True, text=True).stdout.find("ok") >= 0, "")

# ---------------------------------------------------------------- d. auto-sync over https, SSL config files and X.509 credential sync
c, r = call(1, "PUT", "/sync/auto/interval", {"seconds": 15})
c, r = call(1, "PUT", "/sync/settings", {"keepMirrorConfigInSync": True, "confirm": True})
check("enable keepMirrorConfigInSync", c == 200 and r.get("keepMirrorConfigInSync"), (c, r))
call(1, "POST", "/resources", {"Name": "ZTlsRes", "Description": "over https", "PublicPermission": ""})
check("auto-sync pushed a new resource to t2 and t3 over https", wait(lambda: all(call(i, "GET", "/resources/ZTlsRes")[0] == 200 for i in (2, 3)), 40, 3), "")
time.sleep(20)  # let the push run finish: it must NOT replace the members' own mirror cert/key (%MirrorServer/%MirrorClient are node identity)
own = lambda i: dx(i, "cat %snode.pem" % CERTS) == open(os.path.join(os.path.dirname(os.path.abspath(CA_FILE)), "imphc-t%d.pem" % i)).read().strip()
check("auto-sync left t2/t3's own node.pem untouched", own(2) and own(3) and not dx(2, "ls %snode.pem.replaced* 2>/dev/null" % CERTS), dx(2, "ls %s" % CERTS))
dx(1, "cp %snode.pem %sztlssync.pem; cp %snode.key %sztlssync.key" % (CERTS, CERTS, CERTS, CERTS))
c, r = call(1, "POST", "/ssl-configs", {"Name": "ZTlsSync", "Enabled": 1, "Type": 1, "CertificateFile": CERTS + "ztlssync.pem",
                                        "PrivateKeyFile": CERTS + "ztlssync.key", "CAFile": CERTS + "ca.pem"})
check("create SSL config with cert/key/CA files on t1", ok(c, r), (c, r))
sha = lambda i: dx(i, "sha256sum %sztlssync.pem %sztlssync.key | cut -d' ' -f1" % (CERTS, CERTS))
check("SSL config + its files reached t2 and t3 (same sha256)", wait(lambda: all(call(i, "GET", "/ssl-configs/ZTlsSync")[0] == 200 and sha(i) == sha(1) for i in (2, 3)), 40, 3),
      [sha(i) for i in (1, 2, 3)])
c, r = call(1, "POST", "/x509-credentials", {"Alias": "ZTlsCred", "CertificatePath": CERTS + "node.pem", "PrivateKeyPath": CERTS + "node.key"})
check("create X.509 credential on t1 from the self-signed cert", ok(c, r), (c, r))
thumb = call(1, "GET", "/x509-credentials/ZTlsCred")[1].get("Thumbprint")
check("X.509 credential reached t2/t3 with the same alias and thumbprint (cert matches)",
      wait(lambda: all(call(i, "GET", "/x509-credentials/ZTlsCred")[1].get("Thumbprint") == thumb for i in (2, 3)), 40, 3) and thumb, thumb)

# ---------------------------------------------------------------- a. failover + failback on the SSL mirror (auto-sync follows)
if not os.environ.get("TLS_NO_FAILOVER"):
    subprocess.run(["docker", "stop", "-t", "60", C[1]], capture_output=True)
    check("failover: t2 Primary", wait(lambda: role(2) == "Primary", 60, 3), role(2))
    check("t3 (async) still connected to the new primary over SSL", wait(lambda: any(x["MemberName"] == "NODE3" and x["CurrentStatus"] == "Active"
                                                                                for x in mon(2).get("members", [])) or mon(3).get("role") == "Async", 30, 3), mon(2).get("members"))
    subprocess.run(["docker", "restart", C[1]], capture_output=True)  # plain start raced the stop once: IRIS stayed down
    check("t1 back as Backup over SSL", wait(lambda: role(1) == "Backup", 120, 5), role(1))
    subprocess.run(["docker", "stop", "-t", "60", C[2]], capture_output=True)
    check("failback: t1 Primary", wait(lambda: role(1) == "Primary", 60, 3), role(1))
    subprocess.run(["docker", "restart", C[2]], capture_output=True)  # plain start raced the stop once: IRIS stayed down
    check("t2 Backup again", wait(lambda: role(2) == "Backup", 120, 5), role(2))

# ---------------------------------------------------------------- cleanup
call(1, "PUT", "/sync/settings", {"keepMirrorConfigInSync": False})
for i in (1, 2, 3):
    call(i, "DELETE", "/resources/ZTlsRes")
    call(i, "DELETE", "/ssl-configs/ZTlsSync")
    call(i, "DELETE", "/x509-credentials/ZTlsCred")
    dx(i, "rm -f %sztlssync* %szotherca.pem" % (CERTS, CERTS))
for i in (1,):
    call(i, "DELETE", "/ssl-configs/ZTlsClient")
    call(i, "DELETE", "/ssl-configs/ZTlsNoCA")
    for n in nodes.values():
        call(i, "DELETE", "/nodes/%s" % n["id"])

bad = [l for l, p in results if not p]
print("\n%d/%d passed" % (len(results) - len(bad), len(results)))
sys.exit(1 if bad else 0)
