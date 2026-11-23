"""Write round-trip tests for HCMP REST API: create -> read -> modify -> read -> delete.
Usage: [HCMP_BASE=http://localhost:52774/api/hcmp] python3 -I tests/api/crud_test.py  (run against the mirror primary)"""
import sys, os, urllib.parse
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from api import call

results = []
q = urllib.parse.quote


def check(label, cond, detail=""):
    results.append((label, bool(cond)))
    print(("PASS " if cond else "FAIL ") + label + ("" if cond else "  -> " + str(detail)[:300]))


def ok(code, body):
    return code in (200, 201) and not (isinstance(body, dict) and (body.get("ok") in (False, 0) or body.get("error")))


def step(label, method, path, body=None):
    c, r = call(method, path, body)
    check(label, ok(c, r), (c, r))
    return c, r


# Security: resources / roles / users
step("resource create", "POST", "/resources", {"Name": "ZTstRes", "Description": "t", "PublicPermission": ""})
step("resource modify", "PUT", "/resources/ZTstRes", {"Description": "t2"})
c, r = call("GET", "/resources/ZTstRes"); check("resource modify persisted", r.get("Description") == "t2", r)
step("role create", "POST", "/roles", {"Name": "ZTstRole", "Description": "t", "Resources": "ZTstRes:RW"})
step("role modify", "PUT", "/roles/ZTstRole", {"Description": "t2"})
c, r = call("GET", "/roles/ZTstRole"); check("role modify persisted", r.get("Description") == "t2", r)
step("user create", "POST", "/users", {"Name": "ztstuser", "Password": "Pw-123456", "Roles": "ZTstRole", "FullName": "T"})
step("user modify", "PUT", "/users/ztstuser", {"FullName": "T2"})
c, r = call("GET", "/users/ztstuser"); check("user modify persisted", r.get("FullName") == "T2", r)

# Databases / namespace / mappings
step("db create", "POST", "/databases", {"name": "ZTSTDB", "directory": "/usr/irissys/mgr/ztstdb/", "size": 1})
c, r = call("GET", "/databases/ZTSTDB"); check("db get", c == 200 and r.get("directory", "").endswith("ztstdb/"), r)
step("db dismount", "POST", "/databases/ZTSTDB/dismount")
step("db mount", "POST", "/databases/ZTSTDB/mount")
step("db compact (bg task)", "POST", "/background-tasks/compact", {"directory": "/usr/irissys/mgr/ztstdb/"})
step("namespace create", "POST", "/namespaces", {"name": "ZTSTNS", "globalsDatabase": "ZTSTDB", "routinesDatabase": "ZTSTDB"})
step("mapping create", "POST", "/mappings", {"type": "global", "namespace": "ZTSTNS", "name": "ZTstG", "database": "USER"})
c, r = call("GET", "/mappings/ZTSTNS/globals"); check("mapping listed", "ZTstG" in str(r), r)
step("mapping delete", "DELETE", "/mappings/global/ZTSTNS/ZTstG")

# Globals / SQL
step("global set", "PUT", "/globals/node?namespace=ZTSTNS&ref=" + q("^ZTst(1)"), {"value": "hello"})
c, r = call("GET", "/globals/browse?namespace=ZTSTNS&ref=" + q("^ZTst")); check("global browse sees value", "hello" in str(r), r)
step("global kill", "DELETE", "/globals/node?namespace=ZTSTNS&ref=" + q("^ZTst(1)"))
call("POST", "/sql", {"namespace": "ZTSTNS", "query": "DROP TABLE ZTst.T"})  # leftover: DB delete keeps IRIS.DAT
step("sql ddl", "POST", "/sql", {"namespace": "ZTSTNS", "query": "CREATE TABLE ZTst.T (A INT)"})
step("sql insert", "POST", "/sql", {"namespace": "ZTSTNS", "query": "INSERT INTO ZTst.T (A) VALUES (42)"})
c, r = step("sql select", "POST", "/sql", {"namespace": "ZTSTNS", "query": "SELECT A FROM ZTst.T"}); check("sql select returns 42", "42" in str(r), r)
step("sql explain", "POST", "/sql/explain", {"namespace": "ZTSTNS", "query": "SELECT A FROM ZTst.T"})

# Web application
step("app create", "POST", "/applications", {"Name": "/ztstapp", "NameSpace": "ZTSTNS", "Enabled": 1})
step("app modify", "PUT", "/applications/detail?name=" + q("/ztstapp"), {"Description": "t2"})
c, r = call("GET", "/applications/detail?name=" + q("/ztstapp")); check("app modify persisted", r.get("Description") == "t2", r)
step("app delete", "DELETE", "/applications/detail?name=" + q("/ztstapp"))

# Tasks
c, r = step("task create", "POST", "/tasks", {"name": "ZTstTask", "namespace": "%SYS", "taskClass": "%SYS.Task.PurgeAudit",
                                             "timePeriod": 0, "timePeriodEvery": 1, "dailyFrequency": 0, "suspended": True})
tid = (r or {}).get("id") if isinstance(r, dict) else None
check("task id returned", tid, r)
if tid:
    step("task delete", "DELETE", "/tasks/%s" % tid)

# Generic config list (Work Queue category)
step("wqm create", "POST", "/config-list/WorkQueues", {"Name": "ZTstWQ", "DefaultWorkers": 2})
c, r = call("GET", "/config-list/WorkQueues/detail?name=ZTstWQ"); check("wqm get", c == 200, r)
step("wqm delete", "DELETE", "/config-list/WorkQueues/detail?name=ZTstWQ")

# Config metadata (typed forms) + partial PUT round trip (changed value put back)
c, r = call("GET", "/config-meta/Startup")
pr = (r or {}).get("props", {}) if isinstance(r, dict) else {}
check("config-meta Startup types", c == 200 and pr.get("ZSTU", {}).get("type") == "boolean" and pr.get("ShutdownTimeout", {}).get("type") == "integer"
      and pr["ShutdownTimeout"].get("min") == 120 and pr.get("WebServerProtocol", {}).get("values") == ["http", "https"], r)
check("config-meta help is plain text, restart is boolean", all("<" not in v["help"] and isinstance(v["restart"], bool) for v in pr.values()) and pr["MaxIRISTempSizeAtStart"]["restart"] is True, "")
c, r = call("GET", "/config-meta/SecuritySettings"); check("config-meta SecuritySettings", c == 200 and "PasswordPattern" in r["props"], r)
c, r = call("GET", "/config-meta/Bogus"); check("config-meta unknown area 404", c == 404, (c, r))
c, orig = call("GET", "/config-singleton/Startup")
step("startup partial PUT (only changed field)", "PUT", "/config-singleton/Startup", {"ErrorPurge": orig["ErrorPurge"] + 1})
c, r = call("GET", "/config-singleton/Startup"); check("startup partial PUT applied, rest untouched", r["ErrorPurge"] == orig["ErrorPurge"] + 1 and r["ShutdownTimeout"] == orig["ShutdownTimeout"], r)
step("startup restore", "PUT", "/config-singleton/Startup", {"ErrorPurge": orig["ErrorPurge"]})

# Phone provider / report server / LDAP
step("phone provider create", "POST", "/phone-providers", {"Name": "ZTstPP", "SMSGateway": "sms.example.com"})
step("phone provider delete", "DELETE", "/phone-providers/ZTstPP")
step("report server create", "POST", "/report-servers", {"Name": "ZTstRS", "Host": "localhost", "Port": 57772, "SSOEnabled": 0})
step("report server delete", "DELETE", "/report-servers/ZTstRS")
step("ldap create", "POST", "/ldap-configs", {"Name": "ztst.example.com", "LDAPHostNames": "ldap.example.com", "LDAPBaseDN": "dc=example,dc=com", "LDAPBaseDNForGroups": "dc=example,dc=com", "LDAPSearchUsername": "cn=admin"})
step("ldap delete", "DELETE", "/ldap-configs/ztst.example.com")

# Cleanup (reverse order)
step("sql drop", "POST", "/sql", {"namespace": "ZTSTNS", "query": "DROP TABLE ZTst.T"})
step("namespace delete", "DELETE", "/namespaces/ZTSTNS")
step("db delete", "DELETE", "/databases/ZTSTDB")

# namespace with a new local database created for it (named like the namespace, in <mgr>/<name>/)
call("DELETE", "/namespaces/ZTNSNEW"); call("DELETE", "/databases/ZTNSNEW?deleteFile=1")
step("namespace create + new local database", "POST", "/namespaces", {"name": "ZTNSNEW", "createDatabase": True})
c, r = call("GET", "/namespaces/ZTNSNEW")
check("new namespace uses the new database for globals and routines", c == 200 and r.get("globalsDatabase") == "ZTNSNEW" and r.get("routinesDatabase") == "ZTNSNEW", (c, r))
c, r = call("GET", "/databases/ZTNSNEW")
check("new database is local in <mgr>/ztnsnew/", c == 200 and str(r.get("directory", "")).endswith("/ztnsnew/"), (c, r))
c, r = call("POST", "/namespaces", {"name": "ZTNSNEW2", "createDatabase": True, "globalsDatabase": "ZTNSNEW"})
check("existing database name with createDatabase refused, clear message", c >= 400 and "already exists" in str(r), (c, r))
c, r = call("POST", "/namespaces", {"name": "ZTNSNEW", "createDatabase": True, "globalsDatabase": "ZTNSDUP"})
c2, r2 = call("GET", "/databases/ZTNSDUP")
check("namespace create failed (name taken): the database made for it is removed again", c >= 400 and c2 == 404, (c, r, c2))
step("namespace delete (new db)", "DELETE", "/namespaces/ZTNSNEW")
step("db delete (new db, with file)", "DELETE", "/databases/ZTNSNEW?deleteFile=1")
step("user delete", "DELETE", "/users/ztstuser")
step("role delete", "DELETE", "/roles/ZTstRole")
step("resource delete", "DELETE", "/resources/ZTstRes")

fails = [l for l, p in results if not p]
print("\n%d/%d passed" % (len(results) - len(fails), len(results)))
sys.exit(1 if fails else 0)
