"""ECP (remote databases) end to end through the HCMP API, on the 2-node lab of scripts/ecp-lab-up.sh:
hcmp-ecp1 = data server, hcmp-ecp2 = application server (the one driven through HCMP).
Usage: [HCMP_ECP_DATA=http://localhost:52811/api/hcmp] [HCMP_ECP_APP=http://localhost:52812/api/hcmp]
       [HCMP_ECP_C1=hcmp-ecp1] [HCMP_ECP_C2=hcmp-ecp2] python3 -I tests/api/ecp_test.py
Creates and removes only ZECP* objects (the data server's %Service_ECP is left enabled)."""
import sys, os, subprocess, urllib.parse
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import api

DATA = os.environ.get("HCMP_ECP_DATA", "http://localhost:52811/api/hcmp")
APP = os.environ.get("HCMP_ECP_APP", "http://localhost:52812/api/hcmp")
C1 = os.environ.get("HCMP_ECP_C1", "hcmp-ecp1")
C2 = os.environ.get("HCMP_ECP_C2", "hcmp-ecp2")
SRV = "ZECPSRV"
DIR = "/usr/irissys/mgr/zecpdata/"
results = []


def check(label, cond, detail=""):
    results.append(bool(cond))
    print(("PASS " if cond else "FAIL ") + label + ("" if cond else "  -> " + str(detail)[:300]))


def call(base, method, path, body=None):
    api.BASE = base
    return api.call(method, path, body)


def ok(c, r):
    return c in (200, 201) and not (isinstance(r, dict) and (r.get("ok") in (False, 0) or r.get("error")))


def iris(container, ns, script):
    """Run ObjectScript lines in `ns` of the container, return stdout."""
    return subprocess.run(["docker", "exec", "-i", container, "iris", "session", "iris", "-U", ns], input=script + "\nhalt\n",
                          capture_output=True, text=True).stdout


def dbs(base):
    c, r = call(base, "GET", "/databases")
    return {d["name"]: d for d in r} if c == 200 else {}


def cleanup():
    # app server first: mapping, namespaces (linked: a remote database loses only its definition, a local one goes completely)
    call(APP, "DELETE", "/mappings/global/ZECPLOC/ZECPMap")
    for ns in ("ZECPLOC", "ZECPNS"):
        call(APP, "DELETE", "/namespaces/" + ns + "?linked=1")
    for d in ("ZECPREM", "ZECPLOC"):
        call(APP, "DELETE", "/databases/" + d, {"deleteFile": d == "ZECPLOC"})
    call(APP, "DELETE", "/config-list/ECPServers/detail?name=" + SRV)
    call(DATA, "DELETE", "/namespaces/ZECPDS?linked=1")
    call(DATA, "DELETE", "/databases/ZECPDATA", {"deleteFile": True})
    api.drop_databases(C2, "/usr/irissys/mgr/zecp")
    api.drop_databases(C1, "/usr/irissys/mgr/zecp")


cleanup()

# 1. data server: ECP service, a database and a namespace on it
c, r = call(DATA, "PUT", "/services/%25Service_ECP", {"Enabled": 1})
check("data server: enable %Service_ECP", ok(c, r), (c, r))
c, r = call(DATA, "GET", "/services/%25Service_ECP")
check("data server: %Service_ECP is enabled", c == 200 and str(r.get("Enabled")) == "1", r)
c, r = call(DATA, "POST", "/databases", {"name": "ZECPDATA", "directory": DIR, "size": 1})
check("data server: create local database ZECPDATA", ok(c, r), (c, r))
c, r = call(DATA, "POST", "/namespaces", {"name": "ZECPDS", "globalsDatabase": "ZECPDATA", "routinesDatabase": "ZECPDATA"})
check("data server: namespace ZECPDS on it", ok(c, r), (c, r))
c, r = call(DATA, "GET", "/ecp/status")
check("data server: ecp status reports the service enabled", c == 200 and r.get("serviceEnabled") is True, r)

# 2. application server: register the data server, pick the remote directory, create the remote database
c, r = call(APP, "POST", "/config-list/ECPServers", {"Name": SRV, "Address": C1, "Port": 1972})
check("app server: register ECP data server", ok(c, r), (c, r))
c, r = call(APP, "GET", "/ecp/servers/%s/databases" % SRV)
check("app server: remote database list offers ZECPDATA", c == 200 and any(d["name"] == "ZECPDATA" and d["directory"].rstrip("/") == DIR.rstrip("/") for d in r), (c, r))
c, r = call(APP, "GET", "/ecp/servers/ZECPNOSRV/databases")
check("remote database list of an unknown server: clean 404", c == 404 and "error" in r, (c, r))
c, r = call(APP, "POST", "/databases", {"name": "ZECPREM", "server": SRV})
check("create remote database without directory is refused", c == 400 and "directory" in str(r.get("error", "")), (c, r))
c, r = call(APP, "POST", "/databases", {"name": "ZECPREM", "server": "ZECPNOSRV", "directory": DIR})
check("create remote database on an unknown server is refused", c == 400 and "does not exist" in str(r.get("error", "")), (c, r))
c, r = call(APP, "POST", "/databases", {"name": "ZECPREM", "server": SRV, "directory": DIR})
check("create remote database ZECPREM", ok(c, r), (c, r))
row = dbs(APP).get("ZECPREM", {})
check("list shows server and directory", row.get("server", "").upper() == SRV and row.get("directory", "").rstrip("/") == DIR.rstrip("/"), row)
c, r = call(APP, "GET", "/databases/ZECPREM")
check("get shows server and directory, no local size", c == 200 and r.get("server", "").upper() == SRV and "size" not in r, r)

# 3. namespace on the remote database, data written through the application server
c, r = call(APP, "POST", "/namespaces", {"name": "ZECPNS", "globalsDatabase": "ZECPREM", "routinesDatabase": "ZECPREM"})
check("app server: namespace ZECPNS on the remote database", ok(c, r), (c, r))
out = iris(C2, "ZECPNS", 'set ^ZECPtest(1)="via-ecp-app" write "APP=",$get(^ZECPtest(1)),!')
check("global written through the app server namespace", "APP=via-ecp-app" in out, out)
out = iris(C1, "ZECPDS", 'write "DATA=",$get(^ZECPtest(1)),!')
check("same global read on the data server", "DATA=via-ecp-app" in out, out)
c, r = call(APP, "GET", "/globals/browse?namespace=ZECPNS&ref=" + urllib.parse.quote("^ZECPtest"))
check("HCMP global browser on the app server sees it", "via-ecp-app" in str(r), (c, r))

# 4. connection status and monitoring
c, r = call(APP, "GET", "/ecp/status")
ds = [d for d in r.get("dataServers", [])] if c == 200 else []
check("app server: ecp status lists the data server as Normal", any(d["name"].upper() == SRV and d["status"] == "Normal" for d in ds), r)
c, r = call(DATA, "GET", "/ecp/status")
check("data server: ecp status lists the connected app server", c == 200 and any(a["status"] == "Normal" for a in r.get("appServers", [])), r)
c, r = call(APP, "GET", "/monitoring/dashboard")
check("monitoring dashboard answers, ECPClients/ECPServers keys present when System Monitor runs",
      c == 200 and (not r.get("systemMonitorRunning") or {"ECPClients", "ECPServers"} <= set(r["metrics"])), (c, r))
c, r = call(APP, "GET", "/monitoring/transactions")
check("monitoring transactions answers with an ecp list", c == 200 and isinstance(r.get("ecp"), list), (c, r))

# 5. local-only actions are refused cleanly for the remote database (and its listing carries no local state)
for act in ("mount", "dismount", "encrypt"):
    c, r = call(APP, "POST", "/databases/ZECPREM/" + act, {})
    check("remote database: %s refused with a clear error" % act, c == 400 and "remote" in str(r.get("error", "")), (c, r))
c, r = call(APP, "DELETE", "/databases/ZECPREM", {"deleteFile": True})
check("remote database: delete with file is refused", c == 400 and "remote" in str(r.get("error", "")), (c, r))
row = dbs(APP).get("ZECPREM", {})
check("remote database still listed, no local mounted/encrypted state", row and row.get("mounted") == "" and row.get("encrypted") == "", row)

# 6. mapping from a local namespace to the remote database
c, r = call(APP, "POST", "/databases", {"name": "ZECPLOC", "directory": "/usr/irissys/mgr/zecploc/", "size": 1})
check("app server: local database ZECPLOC", ok(c, r), (c, r))
c, r = call(APP, "POST", "/namespaces", {"name": "ZECPLOC", "globalsDatabase": "ZECPLOC", "routinesDatabase": "ZECPLOC"})
check("app server: local namespace ZECPLOC", ok(c, r), (c, r))
c, r = call(APP, "POST", "/mappings", {"type": "global", "namespace": "ZECPLOC", "name": "ZECPMap", "database": "ZECPREM"})
check("mapping of ^ZECPMap to the remote database", ok(c, r), (c, r))
c, r = call(APP, "GET", "/mappings/ZECPLOC/globals")
check("mapping listed with the remote database", "ZECPREM" in str(r), r)
out = iris(C2, "ZECPLOC", 'set ^ZECPMap(1)="mapped" write "M=",$get(^ZECPMap(1)),!')
check("global written through the mapping", "M=mapped" in out, out)
out = iris(C1, "ZECPDS", 'write "MD=",$get(^ZECPMap(1)),!')
check("mapped global lives on the data server", "MD=mapped" in out, out)
c, r = call(APP, "DELETE", "/mappings/global/ZECPLOC/ZECPMap")
check("mapping delete", ok(c, r), (c, r))

# 7. namespace delete with linked=1: only the local definition of the remote database goes
c, r = call(APP, "GET", "/namespaces/ZECPNS/delete-plan")
pl = (r.get("databases") or [{}])[0] if c == 200 else {}
check("delete plan marks the remote database (definition only)", pl.get("server", "").upper() == SRV and pl.get("action") == "delete", r)
c, r = call(APP, "DELETE", "/namespaces/ZECPNS?linked=1")
check("namespace delete linked=1", ok(c, r) and not r.get("failed"), (c, r))
check("remote database definition removed on the app server", "ZECPREM" not in dbs(APP), dbs(APP).get("ZECPREM"))
check("data server still has the database ZECPDATA", "ZECPDATA" in dbs(DATA))
dat = subprocess.run(["docker", "exec", C1, "test", "-f", DIR + "IRIS.DAT"], capture_output=True)
check("IRIS.DAT of ZECPDATA still on the data server", dat.returncode == 0)
out = iris(C1, "ZECPDS", 'write "KEPT=",$get(^ZECPtest(1)),"/",$get(^ZECPMap(1)),!')
check("data written through ECP survived", "KEPT=via-ecp-app/mapped" in out, out)

# 8. cleanup (ZECP* only); delete on the data server with linked=1 removes its own database
cleanup()
check("cleanup: no ZECP database left on the app server", not [n for n in dbs(APP) if n.startswith("ZECP")], list(dbs(APP)))
check("cleanup: no ZECP database left on the data server", not [n for n in dbs(DATA) if n.startswith("ZECP")], list(dbs(DATA)))
c, r = call(APP, "GET", "/config-list/ECPServers")
check("cleanup: ECP server definition removed", c == 200 and SRV not in [x["name"].upper() for x in r], r)

print("%d/%d passed" % (sum(results), len(results)))
sys.exit(0 if all(results) else 1)
