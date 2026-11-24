"""M18 phase 7 (HealthShare registries, %ZHCMP.Portal.HS) API tests. Needs license feature healthShare (IRIS for Health Community) and HSLIB.
Usage: HCMP_BASE=http://localhost:52801/api/hcmp python3 -I tests/api/hs_test.py   (HS_NS=<foundation namespace> to reuse one; default ZTHS,
created through POST /hs/namespaces when missing, about a minute, and left in place: removing a namespace's database is not done by tests).
On a key without healthShare (the Enterprise key) the only checks are that every route answers 403 "not licensed" (GETs only) and that /hs/info
says licensed=0."""
import os, sys, time
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import api
from api import call

NS = os.environ.get("HS_NS", "ZTHS")
B = "/hs/" + NS
results = []


def check(label, cond, detail=""):
    results.append(bool(cond))
    print(("PASS " if cond else "FAIL ") + label + ("" if cond else "  -> " + str(detail)[:600]))


c, info = call("GET", "/hs/info")
check("GET /hs/info answers", c == 200 and "licensed" in info, (c, info))
if not info.get("licensed"):
    for p in ["/hs/namespaces", "/hs/%s/facilities" % NS, "/hs/%s/oids" % NS, "/hs/%s/services" % NS, "/hs/%s/options/oid-types" % NS,
              "/hs/%s/oids/import" % NS, "/hs/%s/xua/1" % NS]:
        c, r = call("GET", p)
        check("unlicensed: GET %s -> 403 not licensed" % p, c == 403 and "not licensed" in r.get("error", ""), (c, r))
    c, lf = call("GET", "/license/features")
    check("license/features: healthShare false", lf["features"]["healthShare"] is False, lf)
    print("\n%d/%d passed" % (sum(results), len(results)))
    sys.exit(0 if all(results) else 1)

c, lf = call("GET", "/license/features")
check("license/features: healthShare true, hslib true", lf["features"]["healthShare"] is True and lf["hslib"] is True, lf)

# --- foundation namespace (the product installer, in the background)
c, nss = call("GET", "/hs/namespaces")
check("GET /hs/namespaces", c == 200 and isinstance(nss, list), (c, nss))
if not any(n["name"] == NS for n in nss):
    c, r = call("POST", "/hs/namespaces", {"name": "1bad name"})
    check("namespace: invalid name -> 400", c == 400, (c, r))
    c, r = call("POST", "/hs/namespaces", {"name": NS})
    check("POST /hs/namespaces -> 202", c == 202, (c, r))
    t = time.time()
    while time.time() - t < 900:
        c, nss = call("GET", "/hs/namespaces")
        n = next((x for x in nss if x["name"] == NS), None)
        if n and n["job"].get("state") in ("done", "error") or (n and not n["job"]):
            break
        time.sleep(5)
    check("foundation namespace %s created" % NS, n and n["job"].get("state") in ("done", None), n)
    c, r = call("POST", "/hs/namespaces", {"name": NS})
    check("namespace: already exists -> 400", c == 400, (c, r))

c, r = call("GET", "/hs/NOSUCH/oids")
check("unknown namespace -> 404", c == 404, (c, r))
c, r = call("GET", B + "/nosuchregistry")
check("unknown registry -> 404", c == 404, (c, r))


def crud(kind, create, edit, field, expect_new, expect_edit, id_of=lambda r: r["id"], bad=None):
    """create -> get -> list -> edit -> delete -> gone."""
    c, r = call("POST", B + "/" + kind, create)
    check("%s: create -> 201" % kind, c == 201 and r.get(field) == expect_new, (c, r))
    if c != 201:
        return None
    rid = id_of(r)
    c, g = call("GET", "%s/%s/%s" % (B, kind, rid))
    check("%s: get" % kind, c == 200 and g.get(field) == expect_new, (c, g))
    c, lst = call("GET", "%s/%s" % (B, kind) + ("?type=" + bad if bad else ""))
    check("%s: list holds it" % kind, c == 200 and len(lst["items"]) >= 1, (c, lst))
    if edit is not None:
        c, e = call("PUT", "%s/%s/%s" % (B, kind, rid), edit)
        check("%s: edit" % kind, c == 200 and e.get(field) == expect_edit, (c, e))
    return rid


def delete(kind, rid):
    c, r = call("DELETE", "%s/%s/%s" % (B, kind, rid))
    check("%s: delete" % kind, c == 200 and r.get("deleted") == 1, (c, r))
    c, r = call("GET", "%s/%s/%s" % (B, kind, rid))
    check("%s: gone -> 404" % kind, c == 404, (c, r))


# --- facilities
fid = crud("facilities", {"facilityCode": "ZTFAC1", "name": "ZT facility", "contact": {"firstName": "A", "lastName": "B"}, "oid": "1.2.3.99",
                          "tier": 1, "home": True, "timezone": "Europe/Rome", "ipAddresses": ["10.9.9.1", "10.9.9.2"]},
           {"name": "ZT facility 2", "ipAddresses": ["10.9.9.3"]}, "name", "ZT facility", "ZT facility 2", id_of=lambda r: r["facilityCode"])
c, g = call("GET", B + "/facilities/ZTFAC1")
check("facility: IPs replaced, OID kept, contact kept", g["ipAddresses"] == ["10.9.9.3"] and g["oid"] == "1.2.3.99" and g["contact"]["firstName"] == "A" and g["home"] is True, g)
c, r = call("POST", B + "/facilities", {"facilityCode": "ZTFAC1"})
check("facility: same code again -> 400 (needs overwrite)", c == 400 and "already exists" in r["error"], (c, r))
c, r = call("POST", B + "/facilities", {"facilityCode": "ztfac1"})
check("facility: same code in other case -> 400", c == 400 and "similar" in r["error"], (c, r))
c, r = call("POST", B + "/facilities", {"facilityCode": "ZTFAC1", "name": "replaced", "overwrite": True})
check("facility: overwrite -> 201", c == 201 and r["name"] == "replaced", (c, r))
c, r = call("POST", B + "/facilities", {"facilityCode": "a'b"})
check("facility: apostrophe -> 400", c == 400, (c, r))
c, r = call("POST", B + "/facilities", {})
check("facility: no code -> 400", c == 400, (c, r))
c, lst = call("GET", B + "/facilities")
check("facility: list columns", any(i["facilityCode"] == "ZTFAC1" for i in lst["items"]), lst)
if fid:
    delete("facilities", fid)
# the facility's assigning authority entry (a product side effect) is removed again below
c, aal = call("GET", B + "/assigning-authorities?type=XX")

# --- OID registry
oid = crud("oids", {"identityCode": "ZTOID1", "oid": "1.9.9.9", "description": "zt", "types": ["Device", "Facility"], "aliases": ["ZTA", "ZTB"]},
           {"description": "zt2", "types": ["Device"], "aliases": []}, "identityCode", "ZTOID1", "ZTOID1", bad="Device")
c, g = call("GET", "%s/oids/%s" % (B, oid))
check("oid: edit applied (types, aliases, description)", g["types"] == ["Device"] and g["aliases"] == [] and g["description"] == "zt2", g)
c, lst = call("GET", B + "/oids?q=ZTOID")
check("oid: search", c == 200 and [i["identityCode"] for i in lst["items"]] == ["ZTOID1"], (c, lst))
c, lst = call("GET", B + "/oids?type=Repository&q=ZTOID")
check("oid: type filter excludes", c == 200 and lst["items"] == [], (c, lst))
c, r = call("POST", B + "/oids", {"identityCode": "ZTOID2"})
check("oid: needs OID or URL -> 400", c == 400, (c, r))
c, r = call("POST", B + "/oids", {"oid": "1.2"})
check("oid: needs code -> 400", c == 400, (c, r))
# export / import
path = "/tmp/zt-hs-oids-%d.xml" % os.getpid()
c, r = call("POST", B + "/oids/export", {"path": path, "ids": [oid]})
check("oid export selected -> 1 item", c == 200 and r["count"] == 1 and r["path"] == path, (c, r))
c, r = call("POST", B + "/oids/export", {"path": path})
check("oid export never overwrites -> 400", c == 400 and "overwrite" in r["error"], (c, r))
c, r = call("POST", B + "/oids/export", {"path": "relative.xml"})
check("oid export: relative path -> 400", c == 400, (c, r))
c, r = call("POST", B + "/oids/export", {"ids": ["1;drop"]})
check("oid export: bad id -> 400", c == 400, (c, r))
c, r = call("POST", B + "/oids/export", {})
check("oid export all (default file)", c == 200 and r["count"] > 10 and r["path"].endswith(".xml"), (c, r))
delete("oids", oid)
c, r = call("POST", B + "/oids/import", {"path": path})
check("oid import -> 202", c == 202, (c, r))
for _ in range(30):
    c, st = call("GET", B + "/oids/import")
    if st["state"] != "running":
        break
    time.sleep(1)
check("oid import done, 1 item, 0 errors", st["state"] == "done" and st["total"] == 1 and st["errors"] == 0, st)
c, lst = call("GET", B + "/oids?q=ZTOID")
check("oid import re-created the item", [i["identityCode"] for i in lst["items"]] == ["ZTOID1"], lst)
c, r = call("POST", B + "/oids/import", {"path": "/tmp/zt-no-such-file.xml"})
check("oid import: missing file -> 404", c == 404, (c, r))
for i in lst["items"]:
    call("DELETE", "%s/oids/%s" % (B, i["id"]))

# --- coded entries
ce = crud("coded-entries", {"codeType": "classCode", "code": "ztc", "scheme": "zts", "description": "x"}, {"description": "y", "toHTML": "h"}, "code", "ztc", "ztc")
c, r = call("POST", B + "/coded-entries", {"codeType": "classCode", "code": "ztc", "scheme": "zts"})
check("coded entry: duplicate -> 400", c == 400, (c, r))
c, r = call("POST", B + "/coded-entries", {"code": "x"})
check("coded entry: missing fields -> 400", c == 400, (c, r))
c, lst = call("GET", B + "/coded-entries?type=classCode&q=ztc")
check("coded entry: filtered list", c == 200 and len(lst["items"]) == 1, (c, lst))
if ce:
    delete("coded-entries", ce)

# --- configuration registry
cf = crud("configuration", {"regKey": "  zt.key ", "regValue": "v1"}, {"regValue": "v2"}, "regKey", "zt.key", "zt.key")
c, g = call("GET", "%s/configuration/%s" % (B, cf))
check("configuration: value edited", g["regValue"] == "v2", g)
c, r = call("POST", B + "/configuration", {"regValue": "x"})
check("configuration: key required -> 400", c == 400, (c, r))
if cf:
    delete("configuration", cf)

# --- RSA keys
rk = crud("rsa-keys", {"alias": "ztk", "modulus": "AQAB", "exponent": "AQAB"}, {"alias": "ztk2"}, "alias", "ztk", "ztk2")
c, g = call("GET", "%s/rsa-keys/%s" % (B, rk))
check("rsa: modulus round-trips as Base64", g["modulus"] == "AQAB" and g["exponent"] == "AQAB", g)
c, r = call("POST", B + "/rsa-keys", {"alias": "x"})
check("rsa: modulus required -> 400", c == 400, (c, r))
if rk:
    delete("rsa-keys", rk)

# --- XUA + SOAP service using it
c, orgs = call("GET", B + "/options/organization-oids")
check("options organization-oids", c == 200 and len(orgs["items"]) > 0, (c, orgs))
org = orgs["items"][0]["id"]
xid = crud("xua", {"name": "ztxua", "organizationOID": org, "creatorClass": "a.B", "signCreatedAssertion": True}, {"name": "ztxua2", "requireSignature": True}, "name", "ztxua", "ztxua2")
c, g = call("GET", "%s/xua/%s" % (B, xid))
check("xua: edit keeps the rest", g["organizationOID"] == org and g["signCreatedAssertion"] is True and g["requireSignature"] is True, g)
c, r = call("POST", B + "/xua", {})
check("xua: name required -> 400", c == 400, (c, r))
c, r = call("POST", B + "/services", {"type": "SOAP", "name": "ztsoap", "settings": {"Host": "h", "URL": "/x", "XUAConfiguration": xid, "SendSAMLAssertion": "1", "MTOM": True}})
check("service SOAP with XUA -> 201", c == 201 and r["settings"]["XUAConfiguration"] == xid and r["settings"]["MTOM"] is True, (c, r))
sid = r.get("id")
c, r = call("DELETE", "%s/xua/%s" % (B, xid))
check("xua: in use by a service -> 400", c == 400 and "SOAP service" in r["error"], (c, r))
c, r = call("GET", B + "/options/xua-configs")
check("options xua-configs lists it", any(i["id"] == xid for i in r["items"]), r)
if sid:
    delete("services", sid)
delete("xua", xid)

# --- services
tcp = crud("services", {"type": "TCP", "name": "zttcp", "aliases": ["zal"], "timeout": "30", "settings": {"Host": "h", "Port": "1234", "StayConnected": True}},
           {"name": "zttcp2", "settings": {"Port": "99"}}, "name", "zttcp", "zttcp2", bad="TCP")
c, g = call("GET", "%s/services/%s" % (B, tcp))
check("service: partial settings edit keeps host", g["settings"]["Host"] == "h" and g["settings"]["Port"] == "99" and g["aliases"] == ["zal"] and g["timeout"] == 30, g)
c, r = call("PUT", "%s/services/%s" % (B, tcp), {"settings": {"Port": "99999"}})
check("service: port out of range -> 400", c == 400 and "Port" in r["error"], (c, r))
c, r = call("PUT", "%s/services/%s" % (B, tcp), {"type": "UDP"})
check("service: type cannot change -> 400", c == 400, (c, r))
c, r = call("POST", B + "/services", {"type": "TCP", "name": "zttcp2", "settings": {"Host": "h", "Port": "5"}})
check("service: name+type unique -> 400", c == 400 and "already exists" in r["error"], (c, r))
c, r = call("POST", B + "/services", {"type": "TCP", "name": "zttcp3", "settings": {"Host": "h"}})
check("service: TCP needs a port -> 400", c == 400, (c, r))
c, r = call("POST", B + "/services", {"type": "BOGUS", "name": "x"})
check("service: bad type -> 400", c == 400, (c, r))
c, r = call("POST", B + "/services", {"type": "UDP", "name": "ztudp", "settings": {"Host": "h", "Port": "9", "UDPSenderCommand": "cmd"}})
check("service UDP", c == 201 and r["settings"]["UDPSenderCommand"] == "cmd", (c, r))
udp = r.get("id")
c, r = call("POST", B + "/services", {"type": "HTTP", "name": "zthttp", "settings": {"Host": "h", "URL": "/u", "ProxyHTTPS": True}})
check("service HTTP (port may be empty)", c == 201 and r["settings"]["ProxyHTTPS"] is True, (c, r))
http = r.get("id")
c, r = call("POST", B + "/services", {"type": "HTTP", "name": "zthttp2", "settings": {"Host": "h"}})
check("service HTTP: URL required -> 400", c == 400, (c, r))
c, r = call("POST", B + "/services", {"type": "FTP", "name": "ztftp", "settings": {"Host": "h", "Port": "21", "UsePassive": True, "Filename": "f"}})
check("service FTP", c == 201 and r["settings"]["UsePassive"] is True and r["settings"]["Filename"] == "f", (c, r))
ftp = r.get("id")
c, r = call("POST", B + "/services", {"type": "FileType", "name": "ztfile", "settings": {"Filename": "a", "FilePath": "/tmp/", "Overwrite": True}})
check("service FileType", c == 201 and r["settings"]["Overwrite"] is True, (c, r))
fil = r.get("id")
# copy (the page's Copy button = a create from an existing service's settings)
c, r = call("POST", B + "/services", {"type": "TCP", "name": "Copy.zttcp2", "settings": g["settings"]})
check("service: copy -> 201", c == 201 and r["settings"]["Host"] == "h", (c, r))
cp = r.get("id")
c, lst = call("GET", B + "/services?q=zt")
check("service: search + all types", c == 200 and len(lst["items"]) >= 5, (c, lst))
c, r = call("POST", B + "/services/parse-url", {"url": "https://example.org:8443/a/b"})
check("service: parse-url", c == 200 and r["Host"] == "example.org" and r["Port"] == "8443" and r["URL"] == "/a/b", (c, r))
c, r = call("POST", B + "/services/parse-url", {})
check("service: parse-url needs url -> 400", c == 400, (c, r))
for i in (cp, fil, ftp, http, udp):
    if i:
        call("DELETE", "%s/services/%s" % (B, i))
if tcp:
    delete("services", tcp)

# --- FHIR CSP (deprecated page)
cs = crud("fhir-csp", {"url": "ztcsp/", "serviceConfigName": "a", "serviceClassName": "b", "conformanceId": "c", "fhirVersion": "STU3"},
          {"disableCORS": True}, "url", "/ztcsp", "/ztcsp")
c, g = call("GET", "%s/fhir-csp/%s" % (B, cs))
check("fhir-csp: URL normalized, edit applied", g["url"] == "/ztcsp" and g["disableCORS"] is True, g)
c, r = call("POST", B + "/fhir-csp", {"url": "/x", "serviceConfigName": "a", "serviceClassName": "b", "conformanceId": "c", "fhirVersion": "STU3", "useOAuth": True})
check("fhir-csp: OAuth needs a client -> 400", c == 400, (c, r))
c, r = call("POST", B + "/fhir-csp", {"url": "/x"})
check("fhir-csp: required fields -> 400", c == 400, (c, r))
if cs:
    delete("fhir-csp", cs)

# --- assigning authorities
c, its = call("GET", B + "/options/identifier-types")
check("options identifier-types", c == 200 and any(i["id"] == "MR" for i in its["items"]), (c, its))
aa = crud("assigning-authorities", {"name": "ZT AA", "code": "ZTAA", "identifierType": "MR", "otherId": "o"}, {"name": "ZT AA 2"}, "code", "ZTAA", "ZTAA", bad="MR")
c, g = call("GET", "%s/assigning-authorities/%s" % (B, aa))
check("assigning authority: edit applied, type kept", g["name"] == "ZT AA 2" and g["identifierType"] == "MR" and g["otherId"] == "o", g)
c, lst = call("GET", B + "/assigning-authorities?type=MR")
check("assigning authority: listed under its type", any(i["code"] == "ZTAA" for i in lst["items"]), lst)
c, lst = call("GET", B + "/assigning-authorities?type=XX")
check("assigning authority: not under another type", not any(i["code"] == "ZTAA" for i in lst["items"]), lst)
c, r = call("POST", B + "/assigning-authorities", {"name": "x", "code": "a'b", "identifierType": "MR"})
check("assigning authority: bad code -> 400", c == 400, (c, r))
c, r = call("POST", B + "/assigning-authorities", {"name": "x"})
check("assigning authority: required fields -> 400", c == 400, (c, r))
if aa:
    delete("assigning-authorities", aa)
# facility side effect: remove the authority created for ZTFAC1
for t in ("XX", "MR", "DN", "LN", "SN", "MB", "pat", "PT", "um", "DL", "PPN"):
    c, lst = call("GET", B + "/assigning-authorities?type=" + t)
    for i in lst["items"] if c == 200 else []:
        if i["code"].startswith("ZTFAC"):
            call("DELETE", "%s/assigning-authorities/%s" % (B, i["id"]))
for oidrow in call("GET", B + "/oids?q=ZTFAC")[1]["items"]:
    call("DELETE", "%s/oids/%s" % (B, oidrow["id"]))

# --- audit exclusions
c, r = call("POST", B + "/audit-exclusions", {"eventType": "ZTEVENT"})
check("audit exclusion: add -> 201", c == 201 and r["eventType"] == "ZTEVENT", (c, r))
c, lst = call("GET", B + "/audit-exclusions")
check("audit exclusion: listed", any(i["eventType"] == "ZTEVENT" for i in lst["items"]), lst)
c, r = call("PUT", B + "/audit-exclusions/ZTEVENT", {"eventType": "X"})
check("audit exclusion: cannot be edited -> 400", c == 400, (c, r))
c, r = call("POST", B + "/audit-exclusions", {})
check("audit exclusion: event type required -> 400", c == 400, (c, r))
delete("audit-exclusions", "ZTEVENT")
c, r = call("GET", B + "/options/audit-event-types")
check("options audit-event-types (empty without an audit service)", c == 200 and "items" in r, (c, r))

# --- option lists
for what in ("oid-types", "number-types", "code-types", "gateways", "timezone-regions", "roles", "device-functions", "ssl-configs", "credentials", "x509"):
    c, r = call("GET", "%s/options/%s" % (B, what))
    check("options %s" % what, c == 200 and isinstance(r["items"], list), (c, r))
c, r = call("GET", B + "/options/timezones?q=Europe")
check("options timezones of a region", c == 200 and any(i["id"] == "Europe/Rome" for i in r["items"]), (c, r))
c, r = call("GET", B + "/options/bogus")
check("options: unknown list -> 404", c == 404, (c, r))

# --- audit trail of the writes
c, au = call("GET", "/audit-log?limit=200")
rows = au["rows"]
check("HCMP audit log has the healthshare writes", any("healthshare" in str(x).lower() and NS in str(x) for x in rows), str(au)[:300])

print("\n%d/%d passed" % (sum(results), len(results)))
sys.exit(0 if all(results) else 1)
