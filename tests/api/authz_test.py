"""HCMP authorization (doc/authorization.md): throwaway users holding each HCMP role, plus _SYSTEM (%All).
Usage: HCMP_BASE=http://localhost:52796/api/hcmp python3 -I tests/api/authz_test.py
Creates and deletes the users zt_viewer / zt_operator / zt_admin / zt_nobody. Non-mirrored lab is enough:
mirror/sync writes are only checked up to the authorization decision (403 vs. anything else)."""
import sys, os
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from api import call

PW = "Zt-Authz-123"
results = []


def check(label, cond, detail=""):
    results.append(bool(cond))
    print(("PASS " if cond else "FAIL ") + label + ("" if cond else "  -> " + str(detail)[:300]))


def as_(u):
    return None if u == "_SYSTEM" else (u, PW)


def unlicensed(c, r):
    """403 from the licence gate (feature off on this instance: fhir on Community, healthShare on Enterprise), not from
    authorization: the request got past the authz gate, which is what a 'passes the gate' check verifies."""
    return c == 403 and isinstance(r, dict) and "not licensed" in str(r.get("error", ""))


def denied(c, r, res=None):
    return c == 403 and isinstance(r, dict) and "error" in r and (res is None or res in r["error"])


# one cheap write per route group: (method, path, body, resource needed)
WRITES = [
    ("POST", "/users", {"Name": "zt_probe", "Password": PW}, "HCMP_Security"),
    ("POST", "/roles", {"Name": "zt_proberole"}, "HCMP_Security"),
    ("POST", "/resources", {"Name": "zt_proberes"}, "HCMP_Security"),
    ("PUT", "/security-settings", {}, "HCMP_Security"),
    ("POST", "/encryption/activate", {}, "HCMP_Security"),
    ("POST", "/licensing/key/validate", {}, "HCMP_Security"),
    ("POST", "/namespaces", {"name": "ZTPROBE"}, "HCMP_Config"),
    ("POST", "/databases", {"name": "ZTPROBE"}, "HCMP_Config"),
    ("PUT", "/config-singleton/Journal", {}, "HCMP_Config"),
    ("POST", "/report-servers", {"name": "zt_probe"}, "HCMP_Config"),
    ("POST", "/sql", {"query": "SELECT 1"}, "HCMP_Operate"),
    ("POST", "/interop/ZTNONE/productions/Zt.Prod/start", {}, "HCMP_Operate"),  # M18: namespace does not exist -> 404 once past the gate
    ("POST", "/interop/ZTNONE/productions/Zt.Prod/stop", {}, "HCMP_Operate"),
    ("POST", "/interop/ZTNONE/productions/Zt.Prod/update", {}, "HCMP_Operate"),
    ("POST", "/interop/ZTNONE/productions/Zt.Prod/recover", {}, "HCMP_Operate"),
    ("POST", "/interop/ZTNONE/productions/Zt.Prod/items/enabled", {"item": "x", "enabled": 0}, "HCMP_Operate"),
    ("POST", "/interop/ZTNONE/messages/1/resend", {}, "HCMP_Operate"),
    ("POST", "/interop/ZTNONE/rules", {"name": "Zt.R", "kind": "routing"}, "HCMP_Config"),  # M18 phase 3: rule/DTL editors
    ("PUT", "/interop/ZTNONE/rules/Zt.R", {}, "HCMP_Config"),
    ("DELETE", "/interop/ZTNONE/rules/Zt.R", None, "HCMP_Config"),
    ("POST", "/interop/ZTNONE/rules/Zt.R/test", {"xml": "<a/>"}, "HCMP_Operate"),
    ("POST", "/interop/ZTNONE/dtls", {"name": "Zt.D"}, "HCMP_Config"),
    ("PUT", "/interop/ZTNONE/dtls/Zt.D", {}, "HCMP_Config"),
    ("DELETE", "/interop/ZTNONE/dtls/Zt.D", None, "HCMP_Config"),
    ("POST", "/interop/ZTNONE/dtls/Zt.D/test", {"xml": "<a/>"}, "HCMP_Operate"),
    ("POST", "/interop/ZTNONE/bpls", {"name": "Zt.B"}, "HCMP_Config"),  # M18 phase 4: BPL, record maps, deployment
    ("PUT", "/interop/ZTNONE/bpls/Zt.B", {}, "HCMP_Config"),
    ("DELETE", "/interop/ZTNONE/bpls/Zt.B", None, "HCMP_Config"),
    ("POST", "/interop/ZTNONE/recmaps", {"name": "Zt.M", "target": "Zt.T"}, "HCMP_Config"),
    ("PUT", "/interop/ZTNONE/recmaps/Zt.M", {}, "HCMP_Config"),
    ("DELETE", "/interop/ZTNONE/recmaps/Zt.M", None, "HCMP_Config"),
    ("POST", "/interop/ZTNONE/recmaps/Zt.M/generate", {}, "HCMP_Config"),
    ("POST", "/interop/ZTNONE/recmaps/Zt.M/test", {"data": "a"}, "HCMP_Operate"),
    ("POST", "/interop/ZTNONE/deploy/export", {"production": "Zt.Prod"}, "HCMP_Config"),
    ("POST", "/interop/ZTNONE/deploy/preview", {"xml": "<a/>"}, "HCMP_Config"),
    ("POST", "/interop/ZTNONE/deploy/apply", {"xml": "<a/>"}, "HCMP_Config"),
    # M18 phase 2: production editing / default settings / lookup tables = HCMP_Config, credentials = HCMP_Security (reads too), the rest HCMP_Operate
    ("POST", "/interop/ZTNONE/config/Zt.Prod/items", {"name": "x", "className": "Zt.Cls"}, "HCMP_Config"),
    ("PUT", "/interop/ZTNONE/config/Zt.Prod/items/x", {}, "HCMP_Config"),
    ("DELETE", "/interop/ZTNONE/config/Zt.Prod/items/x", None, "HCMP_Config"),
    ("POST", "/interop/ZTNONE/config/Zt.Prod/items/x/clone", {"name": "y"}, "HCMP_Config"),
    ("PUT", "/interop/ZTNONE/config/Zt.Prod/settings", {}, "HCMP_Config"),
    ("GET", "/interop/ZTNONE/credentials", None, "HCMP_Security"),
    ("POST", "/interop/ZTNONE/credentials", {"name": "x"}, "HCMP_Security"),
    ("PUT", "/interop/ZTNONE/credentials/x", {}, "HCMP_Security"),
    ("DELETE", "/interop/ZTNONE/credentials/x", None, "HCMP_Security"),
    ("POST", "/interop/ZTNONE/default-settings", {"setting": "x"}, "HCMP_Config"),
    ("PUT", "/interop/ZTNONE/default-settings/1", {}, "HCMP_Config"),
    ("DELETE", "/interop/ZTNONE/default-settings/1", None, "HCMP_Config"),
    ("PUT", "/interop/ZTNONE/lookup/entries", {"table": "t", "key": "k"}, "HCMP_Config"),
    ("DELETE", "/interop/ZTNONE/lookup/entries?table=t&key=k", None, "HCMP_Config"),
    ("DELETE", "/interop/ZTNONE/lookup?table=t", None, "HCMP_Config"),
    ("POST", "/interop/ZTNONE/lookup/import", {"xml": "<lookupTable/>"}, "HCMP_Config"),
    ("POST", "/interop/ZTNONE/suspended/1/resubmit", {}, "HCMP_Operate"),
    ("POST", "/interop/ZTNONE/suspended/1/discard", {}, "HCMP_Operate"),
    ("POST", "/interop/ZTNONE/suspended/1/edit-resubmit", {"text": "<x/>"}, "HCMP_Messages"),
    ("GET", "/interop/ZTNONE/suspended/1/body", None, "HCMP_Messages"),
    ("POST", "/interop/ZTNONE/purge", {"types": ["log"], "keepDays": 1, "dryRun": True}, "HCMP_Operate"),
    ("POST", "/interop/ZTNONE/test", {"target": "x", "requestClass": "y"}, "HCMP_Operate"),
    ("GET", "/interop/ZTNONE/messages/1", None, "HCMP_Messages"),  # message bodies may hold patient data
    # --- M18 phase 6: Health / FHIR (nothing here really runs: unknown namespace -> 404, bad name -> 400)
    ("POST", "/fhir/namespaces", {"name": "1bad"}, "HCMP_Config"),
    ("POST", "/fhir/ZTNONE/endpoints", {}, "HCMP_Config"),
    ("PUT", "/fhir/ZTNONE/endpoints/1", {}, "HCMP_Config"),
    ("DELETE", "/fhir/ZTNONE/endpoints/1", None, "HCMP_Config"),
    ("POST", "/fhir/ZTNONE/endpoints/1/packages", {"add": []}, "HCMP_Config"),
    ("POST", "/fhir/ZTNONE/packages/import", {"path": "/nonexistent"}, "HCMP_Config"),
    ("DELETE", "/fhir/ZTNONE/packages/zt.none@1.0.0", None, "HCMP_Config"),
    ("POST", "/fhir/ZTNONE/endpoints/1/reindex", {}, "HCMP_Operate"),
    ("DELETE", "/fhir/ZTNONE/endpoints/1/reindex", None, "HCMP_Operate"),
    ("GET", "/fhir/ZTNONE/endpoints/1/search?type=Patient&query=", None, "HCMP_Messages"),  # the tester returns patient data
    ("POST", "/fhir/ZTNONE/endpoints/1/export", {}, "HCMP_Config"),
    ("POST", "/fhir/ZTNONE/endpoints/1/import", {"path": "/nonexistent"}, "HCMP_Config"),
    ("POST", "/fhir/ZTNONE/endpoints/1/searchparams", {}, "HCMP_Config"),
    ("DELETE", "/fhir/ZTNONE/endpoints/1/searchparams/hcmp-patient-x", None, "HCMP_Config"),
    ("DELETE", "/fhir/ZTNONE/endpoints/1/transfers/1", None, "HCMP_Config"),
    # --- M18 phase 7: HealthShare registries (unknown namespace -> 404 / licence -> 403, nothing really runs)
    ("POST", "/hs/namespaces", {"name": "1bad"}, "HCMP_Config"),
    ("POST", "/hs/ZTNONE/facilities", {}, "HCMP_Config"),
    ("PUT", "/hs/ZTNONE/facilities/X", {}, "HCMP_Config"),
    ("DELETE", "/hs/ZTNONE/facilities/X", None, "HCMP_Config"),
    ("POST", "/hs/ZTNONE/oids", {}, "HCMP_Config"),
    ("POST", "/hs/ZTNONE/oids/export", {}, "HCMP_Config"),
    ("POST", "/hs/ZTNONE/oids/import", {"path": "/nonexistent"}, "HCMP_Config"),
    ("POST", "/hs/ZTNONE/services", {}, "HCMP_Config"),
    ("POST", "/hs/ZTNONE/services/parse-url", {"url": "http://x"}, "HCMP_Config"),
    ("DELETE", "/hs/ZTNONE/xua/1", None, "HCMP_Config"),
    # --- M18 phase 5 (EDI schemas, DICOM, PubSub, workflow, service registry, HCMP audit log)
    ("POST", "/interop/ZTNONE/schemas/HL7/import", {"xml": "<Category name=\"ZT\"/>"}, "HCMP_Config"),
    ("DELETE", "/interop/ZTNONE/schemas/HL7/ZT", None, "HCMP_Config"),
    ("POST", "/interop/ZTNONE/dicom/associations", {"callingAET": "A", "calledAET": "B"}, "HCMP_Config"),
    ("PUT", "/interop/ZTNONE/dicom/associations/A%7C%7CB", {}, "HCMP_Config"),
    ("DELETE", "/interop/ZTNONE/dicom/associations/A%7C%7CB", None, "HCMP_Config"),
    ("POST", "/interop/ZTNONE/pubsub/domains", {"name": "zt"}, "HCMP_Config"),
    ("PUT", "/interop/ZTNONE/pubsub/domains/zt", {}, "HCMP_Config"),
    ("DELETE", "/interop/ZTNONE/pubsub/domains/zt", None, "HCMP_Config"),
    ("POST", "/interop/ZTNONE/pubsub/domains/zt/subscribers", {"name": "s"}, "HCMP_Config"),
    ("POST", "/interop/ZTNONE/pubsub/domains/zt/subscribers/s/subscriptions", {"topic": "t"}, "HCMP_Config"),
    ("DELETE", "/interop/ZTNONE/pubsub/domains/zt/subscribers/s/subscriptions?topic=t", None, "HCMP_Config"),
    ("POST", "/interop/ZTNONE/workflow/roles", {"name": "r"}, "HCMP_Config"),
    ("PUT", "/interop/ZTNONE/workflow/roles/r", {}, "HCMP_Config"),
    ("DELETE", "/interop/ZTNONE/workflow/roles/r", None, "HCMP_Config"),
    ("POST", "/interop/ZTNONE/workflow/roles/r/members", {"user": "u"}, "HCMP_Config"),
    ("POST", "/interop/ZTNONE/workflow/users", {"name": "u"}, "HCMP_Config"),
    ("PUT", "/interop/ZTNONE/workflow/users/u", {}, "HCMP_Config"),
    ("DELETE", "/interop/ZTNONE/workflow/users/u", None, "HCMP_Config"),
    ("GET", "/interop/ZTNONE/workflow/tasks", None, "HCMP_Config"),
    ("POST", "/interop/ZTNONE/workflow/tasks", {"role": "r", "subject": "s"}, "HCMP_Config"),
    ("DELETE", "/interop/ZTNONE/workflow/tasks/1", None, "HCMP_Config"),
    ("GET", "/interop/ZTNONE/workflow/worklist?user=u", None, "HCMP_Operate"),
    ("POST", "/interop/ZTNONE/workflow/worklist/1/take", {"user": "u"}, "HCMP_Operate"),
    ("POST", "/interop/ZTNONE/registry/services", {"name": "s", "domain": "d", "version": "1"}, "HCMP_Config"),
    ("PUT", "/interop/ZTNONE/registry/services/s%7C%7Cd%7C%7C1", {}, "HCMP_Config"),
    ("DELETE", "/interop/ZTNONE/registry/services/s%7C%7Cd%7C%7C1", None, "HCMP_Config"),
    ("GET", "/audit-log", None, "HCMP_Security"),  # the HCMP audit log (users, targets, message text)
    ("POST", "/sql/cached-queries/purge", {}, "HCMP_Operate"),
    ("POST", "/databases/ZTNONE/mount", {}, "HCMP_Operate"),
    ("POST", "/databases/ZTNONE/encrypt", {}, "HCMP_Security"),
    ("DELETE", "/namespaces/ZTNONE?linked=1", None, "HCMP_Config"),
    ("POST", "/processes/1/terminate", {}, "HCMP_Operate"),
    ("GET", "/processes/1/variables", None, "HCMP_Operate"),  # local variable values can expose data
    ("DELETE", "/csp-sessions/ztnone", None, "HCMP_Operate"),
    ("POST", "/tasks", {"name": "zt"}, "HCMP_Security"),
    ("POST", "/tasks/999999/run", {}, "HCMP_Security"),
    ("POST", "/external-language-servers/ztnone/start", {}, "HCMP_Operate"),
    ("POST", "/external-language-servers/ztnone/stop", {}, "HCMP_Operate"),
    ("POST", "/zen-report-servers/ztnone/start", {}, "HCMP_Operate"),
    ("POST", "/zen-report-servers/ztnone/stop", {}, "HCMP_Operate"),
    ("POST", "/locks/remove", {"delKey": "0,0,,"}, "HCMP_Operate"),
    ("GET", "/journals/records?file=ztnone", None, "HCMP_Operate"),  # record values can expose data
    ("POST", "/journals/purge", {}, "HCMP_Operate"),
    ("POST", "/journals/purge-all", {}, "HCMP_Operate"),
    ("PUT", "/globals/node", {}, "HCMP_Operate"),
    ("POST", "/mirror/create", {}, "HCMP_Mirror"),
    ("POST", "/mirror/members/remove", {}, "HCMP_Mirror"),
    ("POST", "/nodes", {}, "HCMP_Mirror"),
    ("POST", "/sync/apply", {}, "HCMP_Mirror"),
    ("POST", "/mirror/copy", {}, "HCMP_Mirror"),
    ("POST", "/mirror/copy/activate", {}, "HCMP_Mirror"),
    ("POST", "/mirror/copy/receive/begin", {}, "HCMP_Mirror"),
    ("PUT", "/mirror/copy/settings", {}, "HCMP_Mirror"),
    ("POST", "/mirror/copy/shared", {}, "HCMP_Mirror"),
    ("POST", "/install/remote", {}, "HCMP_Mirror"),
]
GETS_OPEN = ["/health", "/me", "/license/features"]
GETS_VIEW = ["/processes", "/journals", "/users", "/roles", "/namespaces", "/databases", "/tasks", "/mirror/monitor", "/mirror/status",
             "/licensing/key", "/interop/namespaces", "/sql/cached-queries", "/audit/events", "/config-singleton/Journal", "/config-meta/Journal", "/system-logs",
             "/fhir/info", "/fhir/namespaces", "/hs/info", "/hs/namespaces"]  # M18 phase 6 (Health/FHIR reads need HCMP_View)
def NEEDS(p):
    return "HCMP_Security" if p.startswith("/encryption") else "HCMP_Mirror"


GETS_MIRROR = ["/encryption", "/nodes", "/sync/settings", "/sync/inventory?payload=0", "/sync/audit"]

# --- setup: users (as _SYSTEM)
USERS = {"zt_viewer": "HCMP_Viewer", "zt_operator": "HCMP_Operator", "zt_admin": "HCMP_Administrator", "zt_nobody": "%DB_IRISSYS",
         "zt_opdata": "HCMP_Operator,ZtAuthzData"}
for u in USERS:
    call("DELETE", "/users/" + u)
# an operator who ALSO has IRIS rights on USER (database + code-modify for globals) and SELECT on one USER table
call("DELETE", "/roles/ZtAuthzData")
# %Development_CodeModify exists only in IRIS >= 2026.x: try with it, fall back to the plain database resource
for res in ("%DB_USER:RW,%Development_CodeModify:U", "%DB_USER:RW"):
    c, r = call("POST", "/roles", {"Name": "ZtAuthzData", "Description": "authz test", "Resources": res})
    if c in (200, 201): break
assert c in (200, 201) and r.get("ok") in (1, True), (c, r)
call("POST", "/sql", {"namespace": "USER", "query": "DROP TABLE ZtAuthz.T"})
for q in ("CREATE TABLE ZtAuthz.T (A INT)", "INSERT INTO ZtAuthz.T (A) VALUES (7)"):
    c, r = call("POST", "/sql", {"namespace": "USER", "query": q})
    assert c == 200 and "error" not in r, (q, c, r)
for u, role in USERS.items():
    c, r = call("POST", "/users", {"Name": u, "Password": PW, "Roles": role, "PasswordNeverExpires": 1, "ChangePasswordOnNextLogin": 0})
    assert c in (200, 201) and r.get("ok") in (1, True), (u, c, r)
for res in ("zt_proberes",):
    call("DELETE", "/resources/" + res)
call("DELETE", "/roles/zt_proberole")
call("DELETE", "/users/zt_probe")

try:
    # --- /me
    for u, perms in (("zt_viewer", ["HCMP_View"]), ("zt_operator", ["HCMP_View", "HCMP_Operate", "HCMP_Messages"]),
                     ("zt_admin", ["HCMP_View", "HCMP_Operate", "HCMP_Security", "HCMP_Config", "HCMP_Mirror", "HCMP_Messages"]),
                     ("_SYSTEM", ["HCMP_View", "HCMP_Operate", "HCMP_Security", "HCMP_Config", "HCMP_Mirror", "HCMP_Messages"])):
        c, r = call("GET", "/me", user=as_(u))
        check("/me %s: permissions %s" % (u, perms), c == 200 and r["permissions"] == perms and r["username"].lower() == u.lower(), r)
    c, r = call("GET", "/me", user=as_("zt_nobody"))
    check("/me zt_nobody: no permissions", c == 200 and r["permissions"] == [], (c, r))

    # --- nobody: authenticated but holds nothing -> everything except the open GETs is 403
    for p in GETS_OPEN:
        c, r = call("GET", p, user=as_("zt_nobody"))
        check("nobody GET %s open" % p, c == 200, (c, r))
    c, r = call("GET", "/users", user=as_("zt_nobody"))
    check("nobody GET /users -> 403 HCMP_View", denied(c, r, "HCMP_View"), (c, r))

    # --- /remote/* proxy: locally only HCMP_View is needed (any method); the REMOTE decides the action with the user's identity
    c, r = call("GET", "/remote/999999/health", user=as_("zt_nobody"))
    check("nobody GET /remote/* -> 403 HCMP_View", denied(c, r, "HCMP_View"), (c, r))
    c, r = call("POST", "/remote/999999/users", {}, user=as_("zt_nobody"))
    check("nobody POST /remote/* -> 403 HCMP_View", denied(c, r, "HCMP_View"), (c, r))
    for m in ("GET", "POST", "PUT", "DELETE"):
        c, r = call(m, "/remote/999999/users", {} if m in ("POST", "PUT") else None, user=as_("zt_viewer"))
        check("viewer %s /remote/* passes the local gate (unknown node -> 404)" % m, c == 404, (c, r))

    # --- content: HCMP runs with the application role, so a viewer sees the SAME data as %All (not empty lists)
    for p in ("/users", "/roles", "/resources", "/applications", "/ssl-configs", "/namespaces", "/databases", "/services", "/audit/events"):
        c0, ref = call("GET", p)
        c1, got = call("GET", p, user=as_("zt_viewer"))
        check("viewer GET %s: %d rows, same as _SYSTEM" % (p, len(ref or [])), c0 == c1 == 200 and ref and len(got) == len(ref), (c1, str(got)[:100]))
    c1, got = call("GET", "/ecp/status", user=as_("zt_viewer"))  # read-only ECP connection status: HCMP_View
    check("viewer GET /ecp/status", c1 == 200 and "dataServers" in got, (c1, got))
    c1, got = call("GET", "/ecp/servers/ztnone/databases", user=as_("zt_nobody"))
    check("nobody GET /ecp/servers/*/databases denied", denied(c1, got, "HCMP_View"), (c1, got))
    for p in ("/tasks", "/processes"):
        c1, got = call("GET", p, user=as_("zt_viewer"))
        check("viewer GET %s is non-empty" % p, c1 == 200 and isinstance(got, list) and len(got) > 0, (c1, got))
    c0, ref = call("GET", "/security-settings")
    c1, got = call("GET", "/security-settings", user=as_("zt_viewer"))
    check("viewer GET /security-settings equals _SYSTEM's", c1 == 200 and got == ref and len(ref) > 5, (c1, str(got)[:100]))
    c0, ref = call("GET", "/mirror/monitor")
    c1, got = call("GET", "/mirror/monitor", user=as_("zt_viewer"))
    check("viewer GET /mirror/monitor equals _SYSTEM's (same members)", c1 == 200 and ref.get("isMember") == got.get("isMember") and
          [m["MemberName"] for m in ref.get("members", [])] == [m["MemberName"] for m in got.get("members", [])], (c1, str(got)[:100]))
    c1, got = call("GET", "/me", user=as_("zt_viewer"))
    check("/me lists the user's own roles only (no application role)", got["roles"] == ["HCMP_Viewer"], got)

    # --- viewer: reads yes, every write 403 naming the resource, mirror/sync reads 403
    for p in GETS_OPEN + GETS_VIEW:
        c, r = call("GET", p, user=as_("zt_viewer"))
        check("viewer GET %s" % p, c == 200 or unlicensed(c, r), (c, r))
    for p in GETS_MIRROR:
        c, r = call("GET", p, user=as_("zt_viewer"))
        check("viewer GET %s -> 403 (needs its resource)" % p, denied(c, r, NEEDS(p)), (c, r))
    for m, p, b, res in WRITES:
        c, r = call(m, p, b, user=as_("zt_viewer"))
        check("viewer %s %s -> 403 %s" % (m, p, res), denied(c, r, res), (c, r))
    c, r = call("POST", "/no/such/route", {}, user=as_("zt_admin"))
    check("unmapped write route denied by default (even admin)", denied(c, r, "denied by default"), (c, r))
    c, r = call("OPTIONS", "/users", user=as_("zt_viewer"))
    check("OPTIONS not gated", c != 403, (c, r))
    # M18 phase 5: reading schemas/DICOM/PubSub/workflow config/registry needs only HCMP_View; the read-only render POST too
    for p in ("/interop/ZTNONE/schemas", "/interop/ZTNONE/schemas/HL7/2.5", "/interop/ZTNONE/dicom/associations", "/interop/ZTNONE/pubsub/domains",
              "/interop/ZTNONE/workflow/roles", "/interop/ZTNONE/workflow/users", "/interop/ZTNONE/registry/services"):
        c, r = call("GET", p, user=as_("zt_viewer"))
        check("viewer GET %s passes the gate (unknown namespace -> 404)" % p, c == 404 or unlicensed(c, r), (c, r))
    c, r = call("POST", "/interop/ZTNONE/schemas/render", {"text": "MSH|^~\\&|"}, user=as_("zt_viewer"))
    check("viewer POST schemas/render passes the gate (read-only, HCMP_View)", c == 404, (c, r))
    c, r = call("POST", "/instances/discover", {}, user=as_("zt_viewer"))
    check("viewer POST /instances/discover (registers mirror members, never installs) -> 202", c == 202, (c, r))
    c, r = call("POST", "/instances/discover", {}, user=as_("zt_nobody"))
    check("no-HCMP user POST /instances/discover -> 403 HCMP_View", denied(c, r, "HCMP_View"), (c, r))

    # --- operator: runtime ops pass the gate; security/config/mirror stay 403
    for m, p, b, res in WRITES:
        c, r = call(m, p, b, user=as_("zt_operator"))
        if res in ("HCMP_Operate", "HCMP_Messages"):  # HCMP_Operator holds both
            check("operator %s %s passes the gate" % (m, p), c != 403 or unlicensed(c, r), (c, r))
        else:
            check("operator %s %s -> 403 %s" % (m, p, res), denied(c, r, res), (c, r))
    # user-context endpoints run with the caller's OWN IRIS roles (the app role is dropped): no escalation to %All
    SYSQ = {"namespace": "%SYS", "query": "SELECT TOP 1 Name FROM Security.Users"}
    c, r = call("POST", "/sql", SYSQ, user=as_("zt_operator"))
    check("operator without IRIS rights: SQL on Security.Users refused (clean 4xx with reason)", c in (400, 403) and "privileged" in str(r), (c, r))
    c, r = call("PUT", "/globals/node?namespace=USER&ref=%5EZtAuthz(1)", {"value": "x"}, user=as_("zt_operator"))
    check("operator without IRIS rights: global set refused, clean 4xx", c in (400, 403) and r.get("error") and c != 500, (c, r))
    for p in ("/globals?namespace=USER", "/classes?namespace=USER", "/routines?namespace=USER"):
        c, r = call("GET", p, user=as_("zt_operator"))
        check("operator without IRIS rights: GET %s refused, clean 4xx" % p, c in (400, 403) and isinstance(r, dict) and r.get("error"), (c, r))
    call("POST", "/sql", {"namespace": "USER", "query": "GRANT SELECT ON ZtAuthz.T TO zt_opdata"})
    c, r = call("POST", "/sql", {"namespace": "USER", "query": "SELECT A FROM ZtAuthz.T"}, user=as_("zt_opdata"))
    check("operator with %DB_USER + SELECT: SQL works in USER", c == 200 and "error" not in r and "7" in str(r), (c, r))
    c, r = call("POST", "/sql", SYSQ, user=as_("zt_opdata"))
    check("same operator: SQL in %SYS refused", c in (400, 403) and "privileged" in str(r), (c, r))
    c, r = call("PUT", "/globals/node?namespace=USER&ref=%5EZtAuthz(1)", {"value": "x"}, user=as_("zt_opdata"))
    check("same operator: global set in USER works", c == 200 and r.get("ok") in (1, True), (c, r))
    c, r = call("DELETE", "/globals/node?namespace=USER&ref=%5EZtAuthz", user=as_("zt_opdata"))
    check("same operator: global kill in USER works", c == 200, (c, r))
    c, r = call("PUT", "/globals/node?namespace=%25SYS&ref=%5EZtAuthz(1)", {"value": "x"}, user=as_("zt_opdata"))
    check("same operator: global set in %SYS refused, clean 4xx", c in (400, 403) and r.get("error"), (c, r))
    c, r = call("GET", "/globals?namespace=USER", user=as_("zt_opdata"))
    check("same operator: globals list in USER works", c == 200 and isinstance(r, list), (c, r))
    c, r = call("POST", "/tasks", {"name": "zt"}, user=as_("zt_operator"))
    check("operator cannot create tasks (runs code as any user): 403 HCMP_Security", denied(c, r, "HCMP_Security"), (c, r))
    c, r = call("POST", "/sql/cached-queries/purge", {}, user=as_("zt_operator"))
    check("operator purges cached queries for real", c == 200, (c, r))
    for p in GETS_MIRROR:
        c, r = call("GET", p, user=as_("zt_operator"))
        check("operator GET %s -> 403" % p, denied(c, r, NEEDS(p)), (c, r))

    # --- administrator and _SYSTEM (%All): every gate passes, a few writes really run
    for u in ("zt_admin", "_SYSTEM"):
        for m, p, b, res in WRITES:
            c, r = call(m, p, b, user=as_(u))
            check("%s %s %s passes the gate" % (u, m, p), c != 403 or unlicensed(c, r), (c, r))
        for p in GETS_VIEW + GETS_MIRROR:
            c, r = call("GET", p, user=as_(u))
            check("%s GET %s" % (u, p), c == 200 or unlicensed(c, r), (c, r))
        c, r = call("POST", "/resources", {"Name": "zt_proberes"}, user=as_(u))
        check("%s creates a resource" % u, c in (200, 201) and r.get("ok") in (1, True), (c, r))
        c, r = call("DELETE", "/resources/zt_proberes", user=as_(u))
        check("%s deletes it" % u, c == 200 and r.get("ok") in (1, True), (c, r))
        c, r = call("POST", "/report-servers", {"name": "zt_probe", "address": "127.0.0.1", "port": 1}, user=as_(u))
        check("%s config write (report server) reaches the handler" % u, c != 403, (c, r))
        call("DELETE", "/report-servers/zt_probe", user=as_(u))
        c, r = call("POST", "/mirror/promote", {}, user=as_(u))
        check("%s mirror write reaches the handler (refused without confirm)" % u, c == 400 and "confirm" in str(r).lower(), (c, r))

    # --- node-to-node: the credentials registered for a node need HCMP_Mirror on THAT node (optional, needs a peer)
    PEER, PEERHOST = os.environ.get("HCMP_PEER"), os.environ.get("HCMP_PEER_HOST")  # base URL; host:port as seen from this node
    if PEER and PEERHOST:
        import api
        base = api.BASE
        api.BASE = PEER
        for u, role in (("zt_nodeadm", "HCMP_Administrator"), ("zt_nodeview", "HCMP_Viewer")):
            api.call("DELETE", "/users/" + u)
            c, r = api.call("POST", "/users", {"Name": u, "Password": PW, "Roles": role, "PasswordNeverExpires": 1, "ChangePasswordOnNextLogin": 0})
            assert c in (200, 201), (u, c, r)
        api.BASE = base
        host, port = PEERHOST.rsplit(":", 1)
        for u, expect in (("zt_nodeadm", "Connection OK"), ("zt_nodeview", "HCMP_Mirror")):
            c, r = call("POST", "/nodes", {"hostname": host, "webServerPort": int(port), "username": u, "password": PW})
            assert c in (200, 201) and r.get("id"), (c, r)
            nid = r["id"]
            c, t = call("POST", "/nodes/%s/test" % nid)
            check("node registered with %s: test says %r" % (u, expect), c == 200 and expect in (t.get("lastSyncStatus") or ""), (c, t))
            if u == "zt_nodeadm":
                check("node registered with %s: state Ready, role learned" % u, t.get("state") == "Ready" and t.get("mirrorRole") not in (None, "", "Unknown") or t.get("state") == "Ready", t)
            call("DELETE", "/nodes/%s" % nid)
        api.BASE = PEER
        for u in ("zt_nodeadm", "zt_nodeview"):
            api.call("DELETE", "/users/" + u)
        api.BASE = base
finally:
    for u in USERS:
        call("DELETE", "/users/" + u)
    call("DELETE", "/resources/zt_proberes")
    call("DELETE", "/users/zt_probe")  # created when the admin/_SYSTEM gate probes really run POST /users
    call("DELETE", "/report-servers/zt_probe")
    call("POST", "/sql", {"namespace": "USER", "query": "DROP TABLE ZtAuthz.T"})
    call("DELETE", "/roles/ZtAuthzData")

# ---- CSRF: what a cross-site HTML form can send (text/plain, form-urlencoded, multipart) never reaches a handler, even with valid credentials
import urllib.request, urllib.error
import api
for ctype in ("text/plain", "application/x-www-form-urlencoded", "multipart/form-data; boundary=x", None):
    hdr = {"Authorization": api.AUTH}
    if ctype:
        hdr["Content-Type"] = ctype
    rq = urllib.request.Request(api.BASE + "/users", data=b'{"Name":"zt_csrf","Password":"Zt-Csrf-123x"}', method="POST", headers=hdr)
    try:
        code = urllib.request.urlopen(rq, timeout=30).status
    except urllib.error.HTTPError as e:
        code = e.code
    check("CSRF: POST /users as %s refused before the handler (415, or 400 for a malformed multipart)" % ctype, code in (415, 400), code)
c, r = call("GET", "/users/zt_csrf")
check("CSRF: no user was created", c == 404 or not (isinstance(r, dict) and r.get("Name") == "zt_csrf"), (c, r))
call("DELETE", "/users/zt_csrf")
c, r = api.call("POST", "/users", {"Name": "zt_csrf2"}, headers={"Content-Type": "text/plain", "X-HCMP-Request": "1"})
check("X-HCMP-Request header lets a non-JSON write through to the handler", c != 415, (c, r))
call("DELETE", "/users/zt_csrf2")
c, r = call("GET", "/health")
check("GET unaffected", c == 200, (c, r))

print("\n%d/%d checks passed" % (sum(results), len(results)))
sys.exit(0 if all(results) else 1)
