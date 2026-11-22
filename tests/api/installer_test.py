"""Single-XML installer test (doc/plan.md 15.17, doc/install.md): bare instance -> load dist/IMPHC.xml (one command) ->
smoke + crud/authz/license -> register node -> reload same XML + a modified one (upgrade) -> data/key kept ->
Uninstall -> reinstall.
Usage: python3 -I tests/api/installer_test.py        (needs a BARE 2026.3 instance, _SYSTEM/sys, behind a gateway)
Env: IMPHC_INST_CONTAINER (imphc-inst), IMPHC_INST_GW (imphc-inst-gw, the gateway as seen from the instance, port 80),
IMPHC_INST_HOST (http://localhost:52798), IMPHC_XML (dist/IMPHC.xml)."""
import os, re, subprocess, sys, tempfile, urllib.error, urllib.request
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import api

C = os.environ.get("IMPHC_INST_CONTAINER", "imphc-inst")
GW = os.environ.get("IMPHC_INST_GW", "imphc-inst-gw")
HOST = os.environ.get("IMPHC_INST_HOST", "http://localhost:52798")
XML = os.environ.get("IMPHC_XML", os.path.join(HERE, "..", "..", "dist", "IMPHC.xml"))
api.BASE = HOST + "/api/imphc"
results = []


def check(label, cond, detail=""):
    results.append(bool(cond))
    print(("PASS " if cond else "FAIL ") + label + ("" if cond else "  -> " + str(detail)[:500]))


def iris(code):
    return subprocess.run(["docker", "exec", "-i", C, "iris", "session", "iris", "-U", "%SYS"], input=code + "\nhalt\n",
                          text=True, capture_output=True, check=True).stdout


def val(code, key="V"):  # run code that writes ">>V=<value>"
    m = re.search(r">>" + key + r"=(.*)", iris(code))
    return m.group(1).strip() if m else None


def sh(*a):
    return subprocess.run(["docker", "exec", C] + list(a), text=True, capture_output=True).stdout.strip()


def load(path):
    docker_path = "/tmp/" + os.path.basename(path)
    subprocess.run(["docker", "cp", path, C + ":" + docker_path], check=True)
    return iris('do $SYSTEM.OBJ.Load("%s","ck")' % docker_path)


def http(path):
    try:
        with urllib.request.urlopen(HOST + path, timeout=30) as r:
            return r.status, r.read().decode("utf-8", "replace")
    except urllib.error.HTTPError as e:
        return e.code, e.read().decode("utf-8", "replace")


def state():
    return val('write ">>V=",##class(Security.Applications).Exists("/imphc"),##class(Security.Applications).Exists("/api/imphc"),'
               '##class(Security.Roles).Exists("IMPHC_Administrator"),##class(Security.Roles).Exists("IMPHCStatic"),'
               '##class(Security.Resources).Exists("IMPHC_Mirror"),!')


MGR = "/usr/irissys/mgr/"
KEY = MGR + "imphc-node.key"

# ---- bare ----
check("instance is bare (no IMPHC.Install class)", val('write ">>V=",##class(%Dictionary.ClassDefinition).%ExistsId("IMPHC.Install"),!') == "0")
check("no node key / certs yet", sh("ls", KEY) == "" and sh("ls", MGR + "certs") == "")

# ---- 1. one command ----
out = load(XML)
check("load compiled with no errors", "ERROR #" not in out and "Load finished successfully" in out, out[-600:])
check("Setup fired exactly once during the load", out.count("IMPHC ") >= 1 and len(re.findall(r"setup OK", out)) == 1, out)
check("summary printed (created web apps, certs, key)", "web app /api/imphc created" in out and "created node key" in out and "created directory" in out)
check("runs counter = 1", val('write ">>V=",##class(IMPHC.Install).Runs(),!') == "1")
check("web apps, roles, resources exist", state() == "1111" + "1", state())
st, body = api.call("GET", "/health")
check("/api/imphc/health up", st == 200 and body.get("app") == "IMPHC", (st, body))
st, page = http("/imphc/")
check("/imphc/ serves the SPA", st == 200 and "<div id=\"root\"" in page, (st, page[:200]))
check("<mgr>/certs exists", sh("stat", "-c", "%U", MGR + "certs") == "irisowner")
check("node key exists, mode 600, owner irisowner", sh("stat", "-c", "%a %U", KEY) == "600 irisowner", sh("stat", "-c", "%a %U", KEY))
key_hash = sh("sha256sum", KEY)

# unrelated compile must not fire Setup
out = iris('do $SYSTEM.OBJ.Compile("IMPHC.Util.Json","ck")')
check("unrelated compile does not run Setup", "setup" not in out and val('write ">>V=",##class(IMPHC.Install).Runs(),!') == "1", out[-300:])

# ---- regression suites on the installed instance ----
env = dict(os.environ, IMPHC_BASE=api.BASE)
env.pop("IMPHC_PEER", None)
for name, pat in (("crud_test.py", r"(\d+)/\1 passed"), ("authz_test.py", r"(\d+)/\1 checks passed"), ("license_test.py", r"PASS license")):
    r = subprocess.run([sys.executable, "-I", os.path.join(HERE, name)], env=env, text=True, capture_output=True)
    check(name + " passes", r.returncode == 0 and re.search(pat, r.stdout), r.stdout[-400:] + r.stderr[-300:])

# ---- data that must survive ----
st, node = api.call("POST", "/nodes", {"hostname": GW, "webServerPort": 80, "username": "_SYSTEM", "password": "sys"})
check("node registered", st in (200, 201) and node.get("id"), (st, node))
nid = node["id"]
st, t = api.call("POST", "/nodes/%s/test" % nid)
check("node test connection authenticates before upgrade", st == 200 and t.get("ok") is True, (st, t))
iris('set s=##class(IMPHC.Data.Settings).Get() set s.MirrorSyncIntervalSeconds=777 do s.%Save()')
audit0 = val('set r=##class(%SQL.Statement).%ExecDirect(,"SELECT COUNT(*) FROM IMPHC_Data.AuditLog") do r.%Next() write ">>V=",r.%GetData(1),!')
secret0 = val('set n=##class(IMPHC.Data.Node).%OpenId(NIDX) write ">>V=",n.IRISPasswordEncrypted,!'.replace("NIDX", nid))
check("password stored encrypted", secret0 and secret0 != "sys")


def kept(label):
    check(label + ": node secret unchanged and decrypts", val('set n=##class(IMPHC.Data.Node).%OpenId(NIDX) write ">>V=",n.IRISPasswordEncrypted,"|",##class(IMPHC.Util.Secrets).Decrypt(n.IRISPasswordEncrypted),!'.replace("NIDX", nid)) == secret0 + "|sys")
    st, t = api.call("POST", "/nodes/%s/test" % nid)
    check(label + ": test connection still authenticates", st == 200 and t.get("ok") is True, (st, t))
    check(label + ": settings kept", val('write ">>V=",##class(IMPHC.Data.Settings).Get().MirrorSyncIntervalSeconds,!') == "777")
    n = val('set r=##class(%SQL.Statement).%ExecDirect(,"SELECT COUNT(*) FROM IMPHC_Data.AuditLog") do r.%Next() write ">>V=",r.%GetData(1),!')
    check(label + ": audit log kept (not fewer entries)", int(n) >= int(audit0), (n, audit0))
    check(label + ": key file unchanged", sh("sha256sum", KEY) == key_hash)


# ---- 2. upgrade: same XML, then a modified one ----
out = load(XML)
check("reload same XML: Setup ran once more, summary says key kept", len(re.findall(r"setup OK", out)) == 1 and "node key kept" in out and "web app /api/imphc updated" in out, out[-500:])
kept("reload")
newxml = os.path.join(tempfile.mkdtemp(), "IMPHC-up.xml")
txt = open(XML, encoding="utf-8").read()
cur = re.search(r'(<Parameter name="Version">.*?<Default>)([^<]+)(</Default>)', txt, re.S)
check("found Version parameter in XML", cur)
open(newxml, "w", encoding="utf-8").write(txt.replace(cur.group(0), cur.group(1) + cur.group(2) + "-up" + cur.group(3)))
out = load(newxml)
check("upgrade XML loaded", "ERROR #" not in out and len(re.findall(r"setup OK", out)) == 1, out[-500:])
st, body = api.call("GET", "/health")
check("upgrade visible in /health version", body.get("imphcVersion", "").endswith("-up"), body)
kept("upgrade")

# ---- 3. uninstall ----
out = iris("do ##class(IMPHC.Install).Uninstall()")
check("Uninstall prints removals and 'kept'", "web app /api/imphc removed" in out and "data globals and node key kept" in out, out[-500:])
check("web apps, roles, resources gone", state() == "00000", state())
st, _ = http("/imphc/")
check("/imphc/ no longer served", st in (404, 403, 401), st)
check("data globals kept (node, settings, audit)", val('write ">>V=",$data(^IMPHC.Data.NodeD)>0,$data(^IMPHC.Data.SettingsD)>0,$data(^IMPHC.Data.AuditLogD)>0,!') == "111")
check("key file kept", sh("sha256sum", KEY) == key_hash)

# ---- 4. reinstall ----
out = load(XML)
check("reinstall works", "ERROR #" not in out and len(re.findall(r"setup OK", out)) == 1 and "web app /api/imphc created" in out, out[-500:])
st, body = api.call("GET", "/health")
check("health up after reinstall", st == 200)
kept("reinstall")

print("%d/%d passed" % (sum(results), len(results)))
sys.exit(0 if all(results) else 1)
