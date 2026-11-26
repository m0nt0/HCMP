"""M15 (unblocked parity) round-trip tests: DB delete + file, Encryption, MFT, IntegratedML, xDBC errors,
license key activation. Needs `docker exec` access to the IRIS container (to prove the .DAT is really gone
and to make a JDBC client raise an xDBC error).
Usage: HCMP_BASE=<gateway>/api/hcmp HCMP_CONTAINER=<iris container of that gateway> python3 -I tests/api/m15_test.py
License activation only re-activates the key file already active (HCMP_KEY_FILE) so the instance never loses its license."""
import base64, json, os, subprocess, sys, urllib.request, urllib.error
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from api import AUTH, BASE, call

HERE = os.path.dirname(os.path.abspath(__file__))
CONTAINER = os.environ.get("HCMP_CONTAINER", "hcmp-m15")
KEY_FILE = os.environ.get("HCMP_KEY_FILE")  # default: the key file the instance already runs on
results = []
secrets = ["ZtPw-123456", "ZtPw-654321", "ZtSecret-9", "ZtToken-9"]  # must never appear in any response
seen = []


def check(label, cond, detail=""):
    results.append((label, bool(cond)))
    print(("PASS " if cond else "FAIL ") + label + ("" if cond else "  -> " + str(detail)[:300]))


def req(method, path, body=None):
    c, r = call(method, path, body)
    seen.append(json.dumps(r) if not isinstance(r, str) else r)
    return c, r


def ok(c, r):
    return c in (200, 201) and not (isinstance(r, dict) and (r.get("ok") in (False, 0) or r.get("error")))


def step(label, method, path, body=None):
    c, r = req(method, path, body)
    check(label, ok(c, r), (c, r))
    return c, r


def fails(label, method, path, body=None, text=""):
    c, r = req(method, path, body)
    check(label, not ok(c, r) and text in str(r), (c, r))


def sh(*cmd):
    return subprocess.run(["docker", "exec", CONTAINER, *cmd], capture_output=True, text=True).stdout


def exists(path):
    return sh("sh", "-c", "test -e '%s' && echo yes || echo no" % path).strip() == "yes"


# ---- 1. Database delete (+ file) ----
D = "/usr/irissys/mgr/zm15db/"
call("DELETE", "/namespaces/ZM15NS"); call("DELETE", "/databases/ZM15DB", {"deleteFile": True})
step("db create", "POST", "/databases", {"name": "ZM15DB", "directory": D, "size": 1})
step("db delete (default) keeps file", "DELETE", "/databases/ZM15DB")
check("default delete left IRIS.DAT", exists(D + "IRIS.DAT"))
c, r = req("GET", "/databases/ZM15DB"); check("db config entry gone", c != 200 or not r.get("directory"), (c, r))
step("db re-register same file", "POST", "/databases", {"name": "ZM15DB", "directory": D})
step("namespace on it", "POST", "/namespaces", {"name": "ZM15NS", "globalsDatabase": "ZM15DB"})
fails("deleteFile refused while namespace uses it", "DELETE", "/databases/ZM15DB", {"deleteFile": True}, "namespace")
check("file still there after refusal", exists(D + "IRIS.DAT"))
step("namespace delete", "DELETE", "/namespaces/ZM15NS")
fails("deleteFile refused for system DB", "DELETE", "/databases/IRISSYS", {"deleteFile": True}, "system database")
step("db delete with file (body)", "DELETE", "/databases/ZM15DB", {"deleteFile": True})
check("IRIS.DAT is gone", not exists(D + "IRIS.DAT"))
check("database directory is removed too (was left with stream/)", not exists(D))
# same through the query-string form, on a mounted DB
step("db create 2", "POST", "/databases", {"name": "ZM15DB", "directory": D, "size": 1})
step("db delete with file (?deleteFile=1)", "DELETE", "/databases/ZM15DB?deleteFile=1")
check("IRIS.DAT is gone (query form)", not exists(D + "IRIS.DAT"))
check("directory removed (query form)", not exists(D))
# a directory that still holds something else is never removed, and the reply says why
D2 = "/usr/irissys/mgr/zm15db2/"
step("db create (extra file)", "POST", "/databases", {"name": "ZM15DB2", "directory": D2, "size": 1})
sh("touch", D2 + "keepme.txt")
c, r = req("DELETE", "/databases/ZM15DB2", {"deleteFile": True})
check("delete ok, directory kept and reported", ok(c, r) and "keepme.txt" in str(r.get("directoryKept")), (c, r))
check("IRIS.DAT gone but directory + foreign file kept", not exists(D2 + "IRIS.DAT") and exists(D2 + "keepme.txt"))
sh("rm", "-rf", D2)
# system databases: flagged in list/get (IRIS's own IsSystemDB + the product DBs) and refused even without deleteFile
c, dbs = req("GET", "/databases")
flag = {d["name"]: d.get("system") for d in dbs}
check("list flags system DBs", flag.get("IRISSYS") in (1, True) and flag.get("IRISTEMP") in (1, True) and flag.get("USER") in (0, False), flag)
check("list flags the product DBs (HSLIB/ENSLIB/... when present)", all(flag[n] in (1, True) for n in ("HSLIB", "ENSLIB", "HSSYS", "HSCUSTOM") if n in flag), flag)
c, r = req("GET", "/databases/IRISSYS"); check("get flags system", r.get("system") in (1, True), r)
fails("delete refused for system DB even without deleteFile", "DELETE", "/databases/IRISSYS", None, "system database")
check("IRISSYS still registered", req("GET", "/databases/IRISSYS")[0] == 200)
fails("deleteFile on unknown db is an error", "DELETE", "/databases/ZM15DB", {"deleteFile": True}, "no local directory")

# ---- 2. Encryption ----
KF = "zm15.key"
sh("rm", "-f", "/usr/irissys/mgr/encryption/" + KF)
# start clean: a previous aborted run may have left keys active / startup options set
call("PUT", "/encryption/startup", {"mode": 1, "journal": 0, "auditEncrypt": 0}); call("PUT", "/encryption/startup", {"mode": 0})
for _k in call("GET", "/encryption")[1].get("activeKeys", [])[::-1]: call("POST", "/encryption/deactivate", {"keyID": _k["keyID"]})
fails("key file name must be plain", "POST", "/encryption/key-files", {"file": "../x.key", "username": "a", "password": secrets[0]}, "plain file name")
c, r = step("key file create", "POST", "/encryption/key-files", {"file": KF, "username": "zadm", "password": secrets[0], "keyLength": 32, "description": "m15 test"})
key1 = (r or {}).get("keyID", "")
check("create returned a key id (no key material)", len(key1) == 36 and set(r) == {"file", "keyID", "ok"}, r)
check("key file is under <mgr>/encryption", exists("/usr/irissys/mgr/encryption/" + KF))
fails("create refuses existing file", "POST", "/encryption/key-files", {"file": KF, "username": "zadm", "password": secrets[0]}, "already exists")
c, r = step("key file read", "GET", "/encryption/key-files/" + KF)
check("admins + key listed", r.get("administrators") == ["ZADM"] and [k["keyID"] for k in r.get("keys", [])] == [key1] and r["keys"][0]["keyLength"] in (256, "256"), r)
step("add admin", "POST", "/encryption/key-files/%s/admins" % KF, {"username": "zadm", "password": secrets[0], "newUsername": "zadm2", "newPassword": secrets[1]})
fails("add admin with wrong password", "POST", "/encryption/key-files/%s/admins" % KF, {"username": "zadm", "password": "nope-nope-1", "newUsername": "z3", "newPassword": secrets[1]}, "")
c, r = step("add key", "POST", "/encryption/key-files/%s/keys" % KF, {"username": "zadm", "password": secrets[0], "description": "second", "keyLength": 16})
c, r = req("GET", "/encryption/key-files/" + KF)
check("2 admins, 2 keys", len(r.get("administrators", [])) == 2 and len(r.get("keys", [])) == 2, r)
key2 = [k["keyID"] for k in r["keys"] if k["keyID"] != key1][0]
c, r = req("GET", "/encryption"); check("status lists key file", KF in r.get("keyFiles", []) and r.get("activeKeys") == [], r)
fails("activate with wrong password", "POST", "/encryption/activate", {"file": KF, "username": "zadm", "password": "nope-nope-1"}, "")
step("activate keys", "POST", "/encryption/activate", {"file": KF, "username": "zadm2", "password": secrets[1]})
c, r = req("GET", "/encryption")
check("both keys active", sorted(k["keyID"] for k in r["activeKeys"]) == sorted([key1, key2]) and r["defaultKeyID"] == key1, r)
step("set journal key", "PUT", "/encryption/default-key", {"keyID": key2, "journal": True})
c, r = req("GET", "/encryption"); check("journal key set", r["journalKeyID"] == key2, r)
step("startup: interactive + journal/audit", "PUT", "/encryption/startup", {"mode": 1, "journal": 1, "irisSecurity": 0, "irisTemp": 0, "auditEncrypt": 1})
c, r = req("GET", "/encryption"); check("startup persisted", r["startup"]["mode"] == 1 and r["startup"]["journal"] == 1 and r["startup"]["auditEncrypt"] == 1, r)
step("startup: journal + audit off", "PUT", "/encryption/startup", {"mode": 1, "journal": 0, "auditEncrypt": 0})
step("startup: none", "PUT", "/encryption/startup", {"mode": 0})
c, r = req("GET", "/encryption"); check("startup reset", r["startup"]["mode"] == 0 and r["startup"]["auditEncrypt"] == 0, r)
fails("default key cannot be deactivated first", "POST", "/encryption/deactivate", {"keyID": key1}, "default")
step("deactivate non-default key", "POST", "/encryption/deactivate", {"keyID": key2})
step("deactivate default key", "POST", "/encryption/deactivate", {"keyID": key1})
c, r = req("GET", "/encryption"); check("no keys active", r["activeKeys"] == [] and r["defaultKeyID"] == "", r)
step("remove key", "DELETE", "/encryption/key-files/%s/keys/%s" % (KF, key2))
step("remove admin", "DELETE", "/encryption/key-files/%s/admins/ZADM2" % KF)
c, r = req("GET", "/encryption/key-files/" + KF)
check("1 admin, 1 key left", r.get("administrators") == ["ZADM"] and len(r.get("keys", [])) == 1, r)
sh("rm", "-f", "/usr/irissys/mgr/encryption/" + KF)

# ---- 3. MFT connections ----
call("DELETE", "/mft-connections/ZM15Box"); call("DELETE", "/ssl-configs/ZM15Ssl")
step("ssl config for MFT", "POST", "/ssl-configs", {"Name": "ZM15Ssl", "Enabled": 1})
step("mft create (Box)", "POST", "/mft-connections", {"name": "ZM15Box", "service": "Box", "sslConfiguration": "ZM15Ssl", "username": "u1",
     "url": "https://api.box.com/", "clientId": "cid", "clientSecret": secrets[2], "useSSL": True, "addr": "localhost", "port": 52780, "prefix": "hcmp-m15"})
fails("mft create duplicate", "POST", "/mft-connections", {"name": "ZM15Box", "service": "Box"}, "already exists")
fails("mft create bad service", "POST", "/mft-connections", {"name": "ZM15X", "service": "Nope"}, "service")
c, r = req("GET", "/mft-connections"); check("mft listed", any(x["name"] == "ZM15Box" and x["service"] == "Box" for x in r), r)
c, r = step("mft get", "GET", "/mft-connections/ZM15Box")
check("mft fields round-trip, secret write-only", r.get("clientId") == "cid" and r.get("clientSecretSet") in (1, True) and "clientSecret" not in r and r.get("username") == "u1", r)
step("mft modify (blank secret keeps it)", "PUT", "/mft-connections/ZM15Box", {"sslConfiguration": "ZM15Ssl", "username": "u2",
     "url": "https://api.box.com/", "clientId": "cid2", "clientSecret": "", "useSSL": True, "addr": "localhost", "port": 52780, "prefix": "hcmp-m15"})
c, r = req("GET", "/mft-connections/ZM15Box"); check("mft modify persisted", r.get("username") == "u2" and r.get("clientId") == "cid2" and r.get("clientSecretSet") in (1, True), r)
step("mft delete", "DELETE", "/mft-connections/ZM15Box")
c, r = req("GET", "/mft-connections"); check("mft gone", not any(x["name"] == "ZM15Box" for x in r), r)
step("ssl config delete", "DELETE", "/ssl-configs/ZM15Ssl")

# ---- 4. IntegratedML configurations ----
for n in ("ZM15DR", "ZM15H2O", "ZM15AU", "ZM15PM"): call("DELETE", "/ml-configs/" + n)
c, r = req("GET", "/ml-configs"); orig_default = [x["name"] for x in r if x["isDefault"]]
check("system ML configs listed, one default", {"%AutoML", "%H2O", "%PMML"} <= {x["name"] for x in r} and len(orig_default) == 1, r)
step("ml create DataRobot", "POST", "/ml-configs", {"name": "ZM15DR", "type": "DataRobot", "description": "d", "owner": "o", "url": "http://dr.example/api", "apiToken": secrets[3]})
step("ml create H2O", "POST", "/ml-configs", {"name": "ZM15H2O", "type": "H2O", "description": "h"})
step("ml create AutoML", "POST", "/ml-configs", {"name": "ZM15AU", "type": "AutoML"})
step("ml create PMML", "POST", "/ml-configs", {"name": "ZM15PM", "type": "PMML"})
fails("ml create bad type", "POST", "/ml-configs", {"name": "ZM15X", "type": "Nope"}, "type must be")
fails("ml create bad using clause", "POST", "/ml-configs", {"name": "ZM15X", "type": "PMML", "using": "not json"}, "")
c, r = step("ml get DataRobot", "GET", "/ml-configs/ZM15DR")
check("ml fields, token write-only", r.get("type") == "DataRobot" and r.get("url") == "http://dr.example/api" and r.get("apiTokenSet") in (1, True) and "apiToken" not in r, r)
step("ml modify", "PUT", "/ml-configs/ZM15DR", {"description": "d2", "url": "http://dr.example/v2"})
c, r = req("GET", "/ml-configs/ZM15DR"); check("ml modify persisted, token kept", r.get("description") == "d2" and r.get("url") == "http://dr.example/v2" and r.get("apiTokenSet") in (1, True), r)
step("ml set default", "PUT", "/ml-default", {"name": "ZM15H2O"})
c, r = req("GET", "/ml-configs"); check("default switched", [x["name"] for x in r if x["isDefault"]] == ["ZM15H2O"], r)
fails("ml delete default refused", "DELETE", "/ml-configs/ZM15H2O", None, "default")
step("ml restore default", "PUT", "/ml-default", {"name": orig_default[0]})
for n in ("ZM15DR", "ZM15H2O", "ZM15AU", "ZM15PM"): step("ml delete " + n, "DELETE", "/ml-configs/" + n)
c, r = req("GET", "/ml-configs"); check("ml configs gone", not any(x["name"].startswith("ZM15") for x in r), r)

# ---- 5. xDBC error log ----
jar = sh("sh", "-c", "ls /usr/irissys/dev/java/lib/1.8/intersystems-jdbc-*.jar").strip()
subprocess.run(["docker", "cp", os.path.join(HERE, "JErr.java"), CONTAINER + ":/tmp/JErr.java"], capture_output=True)
def make_error():
    # Java 8 (2024.1 image) has no single-file launch: compile first
    sh("sh", "-c", "cd /tmp && javac -cp %s JErr.java && java -cp %s:. JErr" % (jar, jar))
fails("xdbc errors need a namespace", "GET", "/xdbc-errors", None, "namespace")
fails("xdbc purge needs a namespace", "DELETE", "/xdbc-errors", None, "namespace")
step("xdbc purge all (clean start)", "DELETE", "/xdbc-errors?namespace=USER")
make_error()
c, r = req("GET", "/xdbc-errors/namespaces"); check("namespace with errors listed", "USER" in r, r)
c, r = req("GET", "/xdbc-errors?namespace=USER")
check("error listed", c == 200 and len(r) >= 1 and "NoSuch" in r[0]["message"] and r[0]["location"] == "Prepare", (c, r))
pid = r[0]["processId"] if r else ""
step("xdbc purge one", "DELETE", "/xdbc-errors?namespace=USER&pid=" + pid)
c, r = req("GET", "/xdbc-errors?namespace=USER"); check("error purged", c == 200 and r == [], r)
make_error()
step("xdbc purge namespace", "DELETE", "/xdbc-errors?namespace=USER")
c, r = req("GET", "/xdbc-errors/namespaces"); check("namespace list empty again", "USER" not in r, r)

# ---- 6. License key activation (same key only) ----
c, before = req("GET", "/licensing/key")
key_bytes = open(KEY_FILE, "rb").read() if KEY_FILE else sh("cat", "/usr/irissys/mgr/iris.key").encode()
def upload(name, data):
    b = "----m15boundary"
    body = ('--%s\r\nContent-Disposition: form-data; name="file"; filename="%s"\r\nContent-Type: application/octet-stream\r\n\r\n' % (b, name)).encode() + data + ("\r\n--%s--\r\n" % b).encode()
    rq = urllib.request.Request(BASE + "/licensing/key/upload", data=body, method="POST", headers={"Authorization": AUTH, "X-HCMP-Request": "1", "Content-Type": "multipart/form-data; boundary=" + b})
    try:
        with urllib.request.urlopen(rq, timeout=60) as x: return x.status, json.loads(x.read())
    except urllib.error.HTTPError as e: return e.code, json.loads(e.read() or "null")
c, r = upload("zm15-same.key", key_bytes)
check("key upload + validation", c == 200 and r.get("validation", {}).get("valid") == 1 and r["validation"]["reductions"] == [], (c, r))
c, r = upload("zm15-bad.key", b"[ConfigFile]\nthis is not a key\n")
check("invalid key file is rejected", not ok(c, r), (c, r))
fails("validate unknown file", "POST", "/licensing/key/validate", {"filename": "nope.key"}, "not uploaded")
step("validate", "POST", "/licensing/key/validate", {"filename": "zm15-same.key"})
step("activate the same key", "POST", "/licensing/key/activate", {"filename": "zm15-same.key"})
c, after = req("GET", "/licensing/key")
check("license unchanged and still valid", c == 200 and all(before[k] == after[k] for k in ("customerName", "licenseUnits", "expirationDate", "orderNumber", "licenseType")), (before, after))
check("<mgr>/iris.key now holds the activated file", sh("cat", "/usr/irissys/mgr/iris.key") == key_bytes.decode("utf-8", "replace"))
sh("rm", "-f", "/usr/irissys/mgr/certs/zm15-same.key", "/usr/irissys/mgr/certs/zm15-bad.key")

# ---- no secret ever echoed ----
blob = "\n".join(seen)
check("no password/secret/token appears in any response", not any(s in blob for s in secrets), [s for s in secrets if s in blob])

bad = [l for l, p in results if not p]
print("\n%d/%d passed" % (len(results) - len(bad), len(results)))
sys.exit(1 if bad else 0)
