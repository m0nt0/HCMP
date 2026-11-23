"""Single-XML installer test (doc/plan.md 15.17, doc/install.md): bare instance -> load dist/HCMP.xml (one command) ->
smoke + crud/authz/license -> register node -> reload same XML + a modified one (upgrade) -> data/key kept ->
Uninstall -> reinstall.
Usage: python3 -I tests/api/installer_test.py        (needs a BARE 2026.3 instance, _SYSTEM/sys, behind a gateway)
Env: HCMP_INST_CONTAINER (hcmp-inst), HCMP_INST_GW (hcmp-inst-gw, the gateway as seen from the instance, port 80),
HCMP_INST_HOST (http://localhost:52798), HCMP_XML (dist/HCMP.xml)."""
import base64, os, re, subprocess, sys, tempfile, time, urllib.error, urllib.request
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import api

C = os.environ.get("HCMP_INST_CONTAINER", "hcmp-inst")
GW = os.environ.get("HCMP_INST_GW", "hcmp-inst-gw")
HOST = os.environ.get("HCMP_INST_HOST", "http://localhost:52798")
XML = os.environ.get("HCMP_XML", os.path.join(HERE, "..", "..", "dist", "HCMP.xml"))
api.BASE = HOST + "/api/hcmp"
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
    return val('write ">>V=",##class(Security.Applications).Exists("/hcmp"),##class(Security.Applications).Exists("/api/hcmp"),'
               '##class(Security.Roles).Exists("HCMP_Administrator"),##class(Security.Roles).Exists("HCMPStatic"),'
               '##class(Security.Resources).Exists("HCMP_Mirror"),!')


MGR = "/usr/irissys/mgr/"
KEY = MGR + "hcmp-node.key"

SYS = '^^' + MGR  # the IRISSYS database by extended reference: what lives there regardless of mappings
LEFT = ('set m="%s" set n=0 for g="oddDEF","oddCOM","rINDEX","rOBJ" { set c="" for { set c=$order(@("^|m|"_g_"(c)")) quit:c=""  set:((c?1"HCMP".E)||(c?1"%%ZHCMP".E)) n=n+1,x=c } } '
        'write ">>V=",n," ",$get(x),!') % SYS
MAPS = ('set n=0 do ##class(%SYS.Namespace).ListAll(.all) set ns="" for { set ns=$order(all(ns)) quit:ns=""  for cls="Config.MapGlobals","Config.MapPackages","Config.MapRoutines" '
        '{ set rs=##class(%ResultSet).%New(cls_":List") do rs.Execute(ns) while rs.Next() { set:(rs.Get("Name")["HCMP") n=n+1 } } } '
        'set k="" for cls="Config.MapGlobals","Config.MapPackages","Config.MapRoutines" { set rs=##class(%ResultSet).%New(cls_":List") do rs.Execute("%ALL") while rs.Next() { set k=k_rs.Get("Name")_"->"_rs.Get("Database")_";" } } '
        'write ">>V=",n,"|",k,!')


def infra():
    return val('write ">>V=",##class(Config.Databases).Exists("HCMP"),##class(Config.Namespaces).Exists("HCMP"),##class(Config.Namespaces).Exists("%ALL"),##class(Security.Resources).Exists("%DB_HCMP"),!')


def runs():
    return val('write ">>V=",##class(%ZHCMP.Install).Runs(),!')


def clean_sys():
    for _ in range(20):  # the bootstrap class deletes itself from IRISSYS in a job a few seconds after the load returns
        if val(LEFT) in ("0", "0 "):
            break
        time.sleep(2)
    check("IRISSYS holds no HCMP/%ZHCMP/HCMPBoot class or routine", val(LEFT) in ("0", "0 "), val(LEFT))
    m = val(MAPS) or "|"
    check("no HCMP mapping in any namespace, exactly the 3 in %ALL -> HCMP", m.startswith("0|") and sorted(m.split("|")[1].split(";")[:-1]) == sorted(["%ZHCMP*->HCMP", "%ZHCMP->HCMP", "%ZHCMP*->HCMP"]), m)


# ---- bare ----
check("instance is bare (no %ZHCMP.Install class, no HCMP database/namespace)", val('write ">>V=",##class(%Dictionary.ClassDefinition).%ExistsId("%ZHCMP.Install"),!') == "0" and infra() == "0000", infra())
check("no node key / certs yet", sh("ls", KEY) == "" and sh("ls", MGR + "certs") == "")

# ---- 1. one command ----
out = load(XML)
check("load compiled with no errors", "ERROR #" not in out and "Load finished successfully" in out, out[-600:])
check("database HCMP, namespace HCMP, %ALL, resource %DB_HCMP created", infra() == "1111", infra())
dbres = val('do ##class(Security.Resources).Get("%%DB_HCMP",.rp) set d=##class(SYS.Database).%%OpenId("%shcmp/") write ">>V=",d.ResourceName,"|",$get(rp("PublicPermission")),"|",$data(^|"^^%shcmp/"|%%ZHCMP.Install),!' % (MGR, MGR))
check("database HCMP is in <mgr>/hcmp, resource %DB_HCMP, public permission none, holds the HCMP data", dbres and dbres.startswith("%DB_HCMP|") and dbres.split("|")[1] in ("", "None") and dbres.endswith("|10"), dbres)
clean_sys()
check("runs counter = 1", runs() == "1")
check("web apps, roles, resources exist", state() == "1111" + "1", state())
st, body = api.call("GET", "/health")
check("/api/hcmp/health up", st == 200 and body.get("app") == "HCMP", (st, body))
st, page = http("/hcmp/")
check("/hcmp/ serves the SPA", st == 200 and "<div id=\"root\"" in page, (st, page[:200]))
check("<mgr>/certs exists", sh("stat", "-c", "%U", MGR + "certs") == "irisowner")
check("node key exists, mode 600, owner irisowner", sh("stat", "-c", "%a %U", KEY) == "600 irisowner", sh("stat", "-c", "%a %U", KEY))
key_hash = sh("sha256sum", KEY)

# unrelated compile must not fire Setup
out = iris('do $SYSTEM.OBJ.Compile("%ZHCMP.Util.Json","ck")')
check("unrelated compile does not run Setup", "setup" not in out and runs() == "1", out[-300:])
check("recompiling a %ZHCMP class leaves nothing in IRISSYS", val(LEFT) in ("0", "0 "), val(LEFT))

# ---- regression suites on the installed instance ----
env = dict(os.environ, HCMP_BASE=api.BASE)
env.pop("HCMP_PEER", None)
for name, pat in (("crud_test.py", r"(\d+)/\1 passed"), ("authz_test.py", r"(\d+)/\1 checks passed"), ("license_test.py", r"PASS license")):
    r = subprocess.run([sys.executable, "-I", os.path.join(HERE, name)], env=env, text=True, capture_output=True)
    check(name + " passes", r.returncode == 0 and re.search(pat, r.stdout), r.stdout[-400:] + r.stderr[-300:])

# ---- data that must survive ----
st, node = api.call("POST", "/nodes", {"hostname": GW, "webServerPort": 80, "username": "_SYSTEM", "password": "sys"})
check("node registered", st in (200, 201) and node.get("id"), (st, node))
nid = node["id"]
st, t = api.call("POST", "/nodes/%s/test" % nid)
check("node test connection authenticates before upgrade", st == 200 and t.get("ok") is True, (st, t))
iris('set s=##class(%ZHCMP.Data.Settings).Get() set s.MirrorSyncIntervalSeconds=777 do s.%Save()')
audit0 = val('set r=##class(%SQL.Statement).%ExecDirect(,"SELECT COUNT(*) FROM %ZHCMP_Data.AuditLog") do r.%Next() write ">>V=",r.%GetData(1),!')
secret0 = val('set n=##class(%ZHCMP.Data.Node).%OpenId(NIDX) write ">>V=",n.IRISPasswordEncrypted,!'.replace("NIDX", nid))
check("password stored encrypted", secret0 and secret0 != "sys")


def kept(label):
    check(label + ": node secret unchanged and decrypts", val('set n=##class(%ZHCMP.Data.Node).%OpenId(NIDX) write ">>V=",n.IRISPasswordEncrypted,"|",##class(%ZHCMP.Util.Secrets).Decrypt(n.IRISPasswordEncrypted),!'.replace("NIDX", nid)) == secret0 + "|sys")
    st, t = api.call("POST", "/nodes/%s/test" % nid)
    check(label + ": test connection still authenticates", st == 200 and t.get("ok") is True, (st, t))
    check(label + ": settings kept", val('write ">>V=",##class(%ZHCMP.Data.Settings).Get().MirrorSyncIntervalSeconds,!') == "777")
    n = val('set r=##class(%SQL.Statement).%ExecDirect(,"SELECT COUNT(*) FROM %ZHCMP_Data.AuditLog") do r.%Next() write ">>V=",r.%GetData(1),!')
    check(label + ": audit log kept (not fewer entries)", int(n) >= int(audit0), (n, audit0))
    check(label + ": key file unchanged", sh("sha256sum", KEY) == key_hash)


# ---- 2. upgrade: same XML, then a modified one ----
out = load(XML)
check("reload same XML: loads clean, Setup ran once more", "ERROR #" not in out and "Load finished successfully" in out and runs() == "2", (runs(), out[-500:]))
clean_sys()
kept("reload")
# the HCMP classes travel as a base64 XML payload inside the one bootstrap class: patch the Version parameter in there
newxml = os.path.join(tempfile.mkdtemp(), "HCMP-up.xml")
txt = open(XML, encoding="utf-8").read()
pm = re.search(r'(<XData name="Payload">.*?<Data><!\[CDATA\[\n)(.*?)(\n\]\]></Data>)', txt, re.S)
check("found the payload in the XML", pm)
inner = base64.b64decode("".join(pm.group(2).split())).decode("utf-8")
cur = re.search(r'(<Parameter name="Version">.*?<Default>)([^<]+)(</Default>)', inner, re.S)
check("found Version parameter in the payload", cur)
inner = inner.replace(cur.group(0), cur.group(1) + cur.group(2) + "-up" + cur.group(3))
b64 = base64.b64encode(inner.encode("utf-8")).decode()
open(newxml, "w", encoding="utf-8").write(txt.replace(pm.group(2), "\n".join(b64[i:i + 76] for i in range(0, len(b64), 76))))
out = load(newxml)
check("upgrade XML loaded", "ERROR #" not in out and "Load finished successfully" in out and runs() == "3", (runs(), out[-500:]))
clean_sys()
st, body = api.call("GET", "/health")
check("upgrade visible in /health version", body.get("hcmpVersion", "").endswith("-up"), body)
kept("upgrade")

# ---- 3. uninstall ----
out = iris("do ##class(%ZHCMP.Install).Uninstall()")
check("Uninstall prints removals and 'kept'", "web app /api/hcmp removed" in out and "data globals and node key kept" in out and "database HCMP removed" in out, out[-700:])
check("web apps, roles, resources gone", state() == "00000", state())
check("database HCMP, namespace HCMP, %ALL, %DB_HCMP gone from the configuration", infra() == "0000", infra())
check("no HCMP mapping left anywhere (%ALL is gone too: HCMP created it)", (val(MAPS) or "").startswith("0|") and val(MAPS) == "0|", val(MAPS))
st, _ = http("/hcmp/")
check("/hcmp/ no longer served", st in (404, 403, 401), st)
DBX = '^|"^^%shcmp/"|' % MGR
check("data kept in the database files (node, settings, audit)", val('write ">>V=",$data(%sNodeD)>0,$data(%sSettingsD)>0,$data(%sAuditLogD)>0,!' % ((DBX + "%ZHCMP.Data.",) * 3)) == "111", val('write ">>V=",$data(%sNodeD)>0,!' % (DBX + "%ZHCMP.Data.")))
check("key file kept", sh("sha256sum", KEY) == key_hash)

# ---- 4. reinstall ----
out = load(XML)
check("reinstall works", "ERROR #" not in out and "Load finished successfully" in out and infra() == "1111", out[-500:])
clean_sys()
st, body = api.call("GET", "/health")
check("health up after reinstall", st == 200)
kept("reinstall")

print("%d/%d passed" % (sum(results), len(results)))
sys.exit(0 if all(results) else 1)
