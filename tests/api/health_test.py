"""M18 phase 6 (Health / FHIR server administration, %ZHCMP.Portal.Health) API tests. Needs an IRIS for Health instance with the `fhir` license
feature and the HSLIB namespace (the Enterprise key does; Community does too).
Usage: HCMP_BASE=http://localhost:52785/api/hcmp python3 -I tests/api/health_test.py
Creates a foundation namespace ZTFHIR (about 20 s) with a FHIR R4 endpoint /csp/healthshare/ztfhir/fhir/r4 and the users zt_hv/zt_ho (viewer/operator).
Cleanup removes the endpoint, the users, and (when HCMP_CONTAINER names the docker container) the foundation namespace again.
FHIR data are POSTed through the endpoint URL on the web gateway (the server's normal HTTP API) with _SYSTEM:sys."""
import base64, io, json, os, subprocess, sys, tarfile, time, urllib.error, urllib.request
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import api
from api import call

NS, URL, PW = "ZTFHIR", "/csp/healthshare/ztfhir/fhir/r4", "Zt-Health-123"
B = "/fhir/" + NS
ROOT = api.BASE.rsplit("/api/hcmp", 1)[0]
results = []


def check(label, cond, detail=""):
    results.append(bool(cond))
    print(("PASS " if cond else "FAIL ") + label + ("" if cond else "  -> " + str(detail)[:600]))


def fhir(method, path, body=None):
    """The FHIR endpoint over HTTP (web gateway), as _SYSTEM."""
    data = None if body is None else json.dumps(body).encode()
    rq = urllib.request.Request(ROOT + URL + path, data=data, method=method,
                                headers={"Authorization": api.AUTH, "Content-Type": "application/fhir+json", "Accept": "application/fhir+json"})
    try:
        with urllib.request.urlopen(rq, timeout=60) as r:
            return r.status, r.read().decode()
    except urllib.error.HTTPError as e:
        return e.code, e.read().decode()


def wait(label, fn, timeout=600, every=3):
    t = time.time()
    while time.time() - t < timeout:
        v = fn()
        if v:
            return v
        time.sleep(every)
    check(label + " (timeout)", False)
    return None


def job_done(key):
    def f():
        c, j = call("GET", "%s/jobs/%s" % (B, key))
        return j if c == 200 and j["status"] in ("complete", "error", "internal_error") else None
    return wait("job " + key, f)


def endpoint():
    c, r = call("GET", B + "/endpoints")
    return next((e for e in r["endpoints"] if e["url"] == URL), None) if c == 200 else None


def make_package(name="hcmp.test.pkg", version="0.1.0"):
    pj = {"name": name, "version": version, "type": "fhir.ig", "canonical": "http://example.org/hcmp-test", "title": "HCMP test package",
          "description": "tiny", "fhirVersions": ["4.0.1"], "dependencies": {"hl7.fhir.r4.core": "4.0.1"}}
    sd = {"resourceType": "StructureDefinition", "id": "hcmp-test-patient", "url": "http://example.org/hcmp-test/StructureDefinition/hcmp-test-patient",
          "version": version, "name": "HcmpTestPatient", "status": "active", "fhirVersion": "4.0.1", "kind": "resource", "abstract": False,
          "type": "Patient", "baseDefinition": "http://hl7.org/fhir/StructureDefinition/Patient", "derivation": "constraint",
          "differential": {"element": [{"id": "Patient", "path": "Patient"}]}}
    idx = {"index-version": 1, "files": [{"filename": "StructureDefinition-hcmp-test-patient.json", "resourceType": "StructureDefinition", "id": "hcmp-test-patient",
           "url": sd["url"], "version": version, "kind": "resource", "type": "Patient"}]}
    buf = io.BytesIO()
    with tarfile.open(fileobj=buf, mode="w:gz") as t:
        for n, d in (("package/package.json", pj), ("package/StructureDefinition-hcmp-test-patient.json", sd), ("package/.index.json", idx)):
            b = json.dumps(d).encode()
            ti = tarfile.TarInfo(n)
            ti.size = len(b)
            t.addfile(ti, io.BytesIO(b))
    return buf.getvalue()


def upload(path, name, data):
    b = "----healthboundary"
    body = ('--%s\r\nContent-Disposition: form-data; name="file"; filename="%s"\r\nContent-Type: application/octet-stream\r\n\r\n' % (b, name)).encode() + data + ("\r\n--%s--\r\n" % b).encode()
    rq = urllib.request.Request(api.BASE + path, data=body, method="POST", headers={"Authorization": api.AUTH, "X-HCMP-Request": "1", "Content-Type": "multipart/form-data; boundary=" + b})
    try:
        with urllib.request.urlopen(rq, timeout=120) as x:
            return x.status, json.loads(x.read())
    except urllib.error.HTTPError as e:
        return e.code, json.loads(e.read() or "null")


CT = os.environ.get("HCMP_CONTAINER")
EXPORT_DIR, DB_DIR = "/tmp/hcmp-ztfhir-export", "/tmp/hcmp-ztfhir-own"


def sh(cmd):
    """A shell command inside the lab container (server side files)."""
    return subprocess.run(["docker", "exec", CT, "bash", "-c", cmd], text=True, capture_output=True).stdout


def iris(ns, script):
    p = subprocess.run(["docker", "exec", "-i", CT, "iris", "session", "iris", "-U", ns], text=True, capture_output=True, input=script + "halt\n")
    return p.stdout


def safe_rm(*paths):
    """Delete folders only when no database under them is still mounted. Removing the files of a MOUNTED database makes the
    write daemon die on its next flush (it froze NODE1 once): dismount first, re-check, and leave anything still mounted.
    Returns the directories that are still mounted (so nothing under them was removed)."""
    # On a mirror primary the product's databases are MIRRORED: after a dismount the mirror mounts them again read-only and
    # still owns them, so deleting their files froze NODE1 a second time (AUXWD died 17 min later). Sequence, IRIS APIs
    # only: remove from the mirror, dismount, SYS.Database:DeleteDatabase; rm -rf only a folder with no IRIS.DAT left.
    still = []
    for p in paths:
        p = p.rstrip("/") + "/"
        out = iris("%SYS", 'set rs=##class(%ResultSet).%New("SYS.Database:List")\ndo rs.Execute("*")\nkill dirs\n'
                   'while rs.Next() { set d=rs.Get("Directory") set:$e(d,1,' + str(len(p)) + ')="' + p + '" dirs(d)="" }\n'
                   'set d="" for { set d=$o(dirs(d)) quit:d=""  set o=##class(SYS.Database).%OpenId(d) continue:\'$isobject(o)  '
                   'if o.Mirrored { set sc=##class(SYS.Mirror).RemoveMirroredDatabase(d) write:\'sc "KEEP ",d," mirror: ",$system.Status.GetErrorText(sc),! continue:\'sc } '
                   'set o=##class(SYS.Database).%OpenId(d) if o.Mounted { do o.Dismount() set o=##class(SYS.Database).%OpenId(d) } '
                   'if o.Mounted||o.Mirrored { write "KEEP ",d," still mounted or mirrored",! continue } '
                   'set sc=##class(SYS.Database).DeleteDatabase(d) write:\'sc "KEEP ",d," delete: ",$system.Status.GetErrorText(sc),! }\n')
        keep = [x[5:] for x in out.splitlines() if x.startswith("KEEP ")]
        dat = sh("find '%s' -name IRIS.DAT 2>/dev/null" % p.rstrip("/")).strip()
        if keep or dat:
            still += keep or [dat]
        else:
            sh("rm -rf '%s'" % p.rstrip("/"))  # no database file left under it: logs and empty folders only
    return still


def xfer_done(eid, key):
    """Poll one export/import transfer until it is not running."""
    def f():
        c, t = call("GET", "%s/endpoints/%s/transfers/%s" % (B, eid, key))
        return t if c == 200 and t["state"] != "running" else None
    return wait("transfer %s" % key, f, 300, 1)


def cleanup():
    for u in ("zt_hv", "zt_ho"):
        call("DELETE", "/users/" + u)
    e = endpoint()
    if e:
        c, r = call("DELETE", "%s/endpoints/%s?action=delete" % (B, e["serviceId"]))
        if c == 202:
            job_done(r["job"]["job_key"])
    ct = os.environ.get("HCMP_CONTAINER")
    if ct:
        sh("rm -rf %s %s-obs" % (EXPORT_DIR, EXPORT_DIR))  # export files only, never a database folder
        left_mounted = safe_rm(DB_DIR)
        if left_mounted: print("WARNING: databases still mounted under %s, folder kept: %s" % (DB_DIR, left_mounted))
        for _ in range(3):  # the product's UnInstall needs a second pass before the namespace is gone (and %SYS.Namespace:Exists is unreliable in HSLIB)
            subprocess.run(["docker", "exec", "-i", ct, "iris", "session", "iris", "-U", "HSLIB"], text=True, capture_output=True,
                           input='set sc=##class(HS.Util.Installer.ConfigItem).UnInstall("%s",1)\nhalt\n' % NS)
            # (HS.Util.Installer.Foundation:UnInstall is an empty override: the ConfigItem one does the work)
            if not any(x["name"] == NS for x in call("GET", "/namespaces")[1]):
                break
        print("cleanup foundation namespace:", "ok" if not any(x["name"] == NS for x in call("GET", "/namespaces")[1]) else "NAMESPACE %s STILL THERE" % NS)
        # the product renames the namespace database's IRIS.DAT (650 MB and more) instead of deleting it: remove the folder
        if not any(x["name"] == NS for x in call("GET", "/namespaces")[1]):
            left_mounted = safe_rm("/usr/irissys/mgr/%s" % NS)
            if left_mounted: print("WARNING: databases still mounted under /usr/irissys/mgr/%s, folder kept: %s" % (NS, left_mounted))
            sh("rm -f /usr/irissys/mgr/HS.Util.Installer.%s-*.log" % NS)
        # the product keeps its async job records (HSMOD.REST.Async.JobRecord) of the deleted namespace: on 2025.3 a leftover
        # DeleteEndpoint record makes HS.FHIRServer.Management.REST.v1.Utils:GetDefaultEndpoint (used by /setup) loop forever on the next run
        iris("HSLIB", 'do ##class(%SQL.Statement).%ExecDirect(,"DELETE FROM HSMOD_REST_Async.JobRecord WHERE Namespace = ?","' + NS + '")\n')

try:
    # =================================================================================== licensing / gating
    c, lic = call("GET", "/license/features")
    check("license: feature fhir and hslib reported", c == 200 and lic["features"]["fhir"] is True and lic["hslib"] is True, (c, lic))
    c, info = call("GET", "/fhir/info")
    check("info: licensed = fhir and HSLIB (never healthShare)", c == 200 and info["licensed"] == 1 and info["fhir"] == 1 and info["hslib"] == 1, (c, info))
    check("healthShare bit is not what gates (Enterprise key: false, still licensed)", "healthShare" in info and (info["healthShare"] == 0 or lic["community"]), info)

    # =================================================================================== foundation namespace
    cleanup()
    if CT:
        time.sleep(20)  # a namespace created right after the uninstall of the same name can fail ("Resource %DB_ZTFHIR does not exist")
    c, r = call("GET", "/fhir/namespaces")
    check("namespaces list", c == 200 and isinstance(r, list) and all({"name", "endpoints", "job"} <= set(x) for x in r), (c, r))
    c, r = call("POST", "/fhir/namespaces", {"name": "1bad name"})
    check("create namespace: invalid name -> 400", c == 400 and "Invalid" in r["error"], (c, r))
    c, r = call("POST", "/fhir/namespaces", {"name": "USER"})
    check("create namespace: existing one -> 400", c == 400 and "already exists" in r["error"], (c, r))
    if any(x["name"] == NS and x["job"].get("state") != "error" for x in call("GET", "/fhir/namespaces")[1]):
        check("foundation namespace %s already there (reused)" % NS, True)
    else:
        c, r = call("POST", "/fhir/namespaces", {"name": NS})
        check("create foundation namespace -> 202 (long job)", c == 202 and r["accepted"] == 1, (c, r))
        c2, r2 = call("POST", "/fhir/namespaces", {"name": NS})
        check("second create while running -> 400", c2 == 400, (c2, r2))

        def ns_done():
            c, l = call("GET", "/fhir/namespaces")
            n = next((x for x in l if x["name"] == NS), None)
            return n if n and n["job"].get("state") in ("done", "error") else None
        n = wait("namespace job", ns_done)
        check("foundation namespace created (poll)", n and n["job"]["state"] == "done", n)
    c, l = call("GET", "/fhir/namespaces")
    check("namespace listed, 0 endpoints", any(x["name"] == NS and x["endpoints"] == 0 for x in l), l)

    # =================================================================================== setup + create endpoint
    c, s = call("GET", B + "/setup")
    if c == 400 and "needs IRIS for Health 2025.1" in str(s):  # 2024.1: no FHIR management API, a clear refusal is the expected answer
        check("FHIR administration refused with a clear message on this version", True, s)
        cleanup()
        print("\n%d/%d passed" % (sum(results), len(results)))
        sys.exit(0 if all(results) else 1)
    if c != 200:
        time.sleep(15)  # right after the namespace job the product may still be settling
        c, s = call("GET", B + "/setup")
    assert c == 200, (c, s)
    vs = s["settings"]["service_config_data"]
    check("setup offers packages, strategies and defaults", c == 200 and "hl7.fhir.r4.core@4.0.1" in vs["fhir_metadata_set"]["valueset"]
          and any("JsonAdvSQL" in x for x in vs["interactions_strategy_class"]["valueset"]) and s["defaults"]["urls"]["hl7.fhir.r4.core@4.0.1"].startswith("/csp/healthshare/ztfhir/fhir/r4"), (c, str(s)[:300]))  # r4a/r4b... when job records of an earlier run remain
    STRAT = "HS.FHIRServer.Storage.JsonAdvSQL.InteractionsStrategy"
    good = {"name": "HCMP test R4", "url": URL, "strategy": STRAT, "metadataSet": ["hl7.fhir.r4.core@4.0.1"]}
    for label, patch in (("no url", {"url": ""}), ("bad strategy", {"strategy": "No.Such.Strategy"}), ("bad package", {"metadataSet": ["no.such@1.0.0"]}), ("bad url chars", {"url": "/a b;c"})):
        c, r = call("POST", B + "/endpoints", dict(good, **patch))
        check("create endpoint: %s -> 400" % label, c == 400 and r.get("error"), (c, r))
    c, r = call("POST", B + "/endpoints", good)
    check("create endpoint -> 202 + job", c == 202 and r["job"]["job_key"] and r["url"] == URL, (c, r))
    j = job_done(r["job"]["job_key"])
    check("endpoint job completes without error", j and j["status"] == "complete" and not j.get("error"), j)
    c, r = call("POST", B + "/endpoints", good)
    check("create the same url again -> 400", c == 400 and "exist" in r["error"].lower() or c == 400, (c, r))

    # =================================================================================== list + detail
    e = endpoint()
    check("endpoint listed with url, strategy, metadata set, enabled", e and e["enabled"] is True and e["service_config_data"]["interactions_strategy_class"] == STRAT
          and e["service_config_data"]["fhir_metadata_set"] == "hl7.fhir.r4.core@4.0.1" and e["service_config_data"]["fhir_version"] == "4.0.1", e)
    ID = e["serviceId"]
    c, d = call("GET", "%s/endpoints/%s" % (B, ID))
    check("detail: endpoint, metrics, jobs, reindex state", c == 200 and d["endpoint"]["url"] == URL and d["metrics"]["rsrc_count"] == 0 and any(x["method"] == "AddEndpoint" for x in d["jobs"])
          and d["reindexTables"] == [], (c, str(d)[:300]))
    c, r = fhir("GET", "/metadata")
    check("FHIR endpoint answers on the web gateway (CapabilityStatement)", c == 200 and "CapabilityStatement" in r, (c, r[:200]))

    # =================================================================================== config edit round trip
    c, r = call("PUT", "%s/endpoints/%s" % (B, ID), {"serviceConfig": {"default_search_page_size": 25, "max_search_results": 500, "debug_mode": 1, "search_filtering": False},
                                                     "strategyConfig": {"silence_index_errors": True}, "name": "HCMP test R4 renamed"})
    check("edit configuration -> 200", c == 200 and r["accepted"] == 0 and not r.get("warning"), (c, r))
    c, d = call("GET", "%s/endpoints/%s" % (B, ID))
    sc = d["endpoint"]["service_config_data"]
    check("edit round trip: values read back", sc["default_search_page_size"] == 25 and sc["max_search_results"] == 500 and sc["debug_mode"] == 1 and sc.get("search_filtering") in (False, None)  # 2025.3 has no search_filtering setting

          and d["endpoint"]["strategy_config_data"]["silence_index_errors"] is True and d["endpoint"]["name"] == "HCMP test R4 renamed", d["endpoint"])
    c, r = call("PUT", "%s/endpoints/%s" % (B, ID), {"serviceConfig": {"fhir_version": "9.9"}})
    check("edit of a setting the product does not allow -> 400, unchanged", c == 400 and "fhir_version" in r["error"], (c, r))
    c, r = call("PUT", "%s/endpoints/%s" % (B, ID), {"serviceConfig": {"default_search_page_size": 100, "max_search_results": 1000, "debug_mode": 0, "search_filtering": True},
                                                     "strategyConfig": {"silence_index_errors": False}, "name": "HCMP test R4"})
    check("restore configuration", c == 200, (c, r))

    # =================================================================================== disable / enable
    c, r = call("PUT", "%s/endpoints/%s" % (B, ID), {"enabled": False})
    check("disable -> 200 enabled=false", c == 200 and r["endpoint"]["enabled"] is False, (c, r))
    c, r = fhir("GET", "/Patient")
    check("disabled endpoint answers 503", c == 503, (c, r[:200]))
    c, r = call("PUT", "%s/endpoints/%s" % (B, ID), {"enabled": True})
    check("enable -> 200 enabled=true", c == 200 and r["endpoint"]["enabled"] is True, (c, r))
    c, r = fhir("GET", "/metadata")
    check("enabled endpoint answers again", c == 200, (c, r[:100]))

    # =================================================================================== repository data: counts + search tester
    c1, r1 = fhir("POST", "/Patient", {"resourceType": "Patient", "name": [{"family": "Zthealth", "given": ["Ann"]}], "birthDate": "1980-01-02"})
    c2, r2 = fhir("POST", "/Observation", {"resourceType": "Observation", "status": "final", "code": {"text": "heart rate"}, "valueQuantity": {"value": 61, "unit": "bpm"}})
    c3, r3 = fhir("POST", "/Patient", {"resourceType": "Patient", "name": [{"family": "Other"}]})
    check("POST Patient, Observation, Patient through the endpoint -> 201", (c1, c2, c3) == (201, 201, 201), (c1, c2, c3, r1[:100]))
    c, k = call("GET", "%s/endpoints/%s/counts" % (B, ID))
    cnt = {x["resourceType"]: x["count"] for x in k["table_stats"]}
    check("counts per resource type", c == 200 and k["rsrc_count"] == 3 and cnt == {"Patient": 2, "Observation": 1}, (c, k))
    c, r = call("GET", "%s/endpoints/%s/search?type=Patient&query=family%%3DZthealth" % (B, ID))
    b = r.get("resource", {})
    check("search tester: Patient by family -> Bundle with the one patient", c == 200 and r["status"].startswith("200") and b.get("resourceType") == "Bundle" and b.get("total") == 1
          and b["entry"][0]["resource"]["name"][0]["family"] == "Zthealth", (c, str(r)[:300]))
    c, r = call("GET", "%s/endpoints/%s/search?type=Observation&query=%%3F_count%%3D5" % (B, ID))
    check("search tester: leading ? tolerated, Observation found", c == 200 and r["resource"]["total"] == 1, (c, str(r)[:200]))
    c, r = call("GET", "%s/endpoints/%s/search?type=metadata&query=" % (B, ID))
    check("search tester: metadata (CapabilityStatement)", c == 200 and r["resource"]["resourceType"] == "CapabilityStatement", (c, str(r)[:200]))
    c, r = call("GET", "%s/endpoints/%s/search?type=Patient/1&query=" % (B, ID))
    check("search tester: Type/id read", c == 200 and r["resource"]["resourceType"] == "Patient", (c, str(r)[:200]))
    c, r = call("GET", "%s/endpoints/%s/search?type=Bogus&query=" % (B, ID))
    check("search tester: unknown resource type reports the server's own error status", c == 200 and r["status"] != "200 OK", (c, str(r)[:200]))
    for bad in ("Patient;drop", "../x", ""):
        c, r = call("GET", "%s/endpoints/%s/search?type=%s&query=" % (B, ID, bad.replace(";", "%3B")))
        check("search tester: invalid type %r -> 400" % bad, c == 400, (c, r))
    c, r = call("GET", "%s/endpoints/99/search?type=Patient&query=" % B)
    check("search tester: unknown endpoint -> 404", c == 404, (c, r))
    c, r = call("GET", "/fhir/ZTNONE/endpoints/1/search?type=Patient&query=")
    check("search tester: unknown namespace -> 404", c == 404, (c, r))

    # =================================================================================== authorization (the full matrix is in authz_test.py)
    for u, role in (("zt_hv", "HCMP_Viewer"), ("zt_ho", "HCMP_Operator")):
        c, r = call("POST", "/users", {"Name": u, "Password": PW, "Roles": role, "PasswordNeverExpires": 1, "ChangePasswordOnNextLogin": 0})
        assert c in (200, 201), (u, c, r)
    V, O = ("zt_hv", PW), ("zt_ho", PW)
    c, r = call("GET", "%s/endpoints/%s/search?type=Patient&query=" % (B, ID), user=V)
    check("viewer: search tester -> 403 HCMP_Messages (patient data)", c == 403 and "HCMP_Messages" in r["error"], (c, r))
    c, r = call("GET", "%s/endpoints/%s/search?type=Patient&query=" % (B, ID), user=O)
    check("operator (holds HCMP_Messages): search tester -> 200", c == 200 and r["resource"]["total"] == 2, (c, str(r)[:200]))
    for p in ("/endpoints", "/endpoints/%s" % ID, "/endpoints/%s/counts" % ID, "/packages", "/jobs", "/setup"):
        c, r = call("GET", B + p, user=V)
        check("viewer GET %s -> 200 (HCMP_View)" % p, c == 200, (c, str(r)[:100]))
    for m, p, bd, res in (("POST", "/endpoints", good, "HCMP_Config"), ("PUT", "/endpoints/%s" % ID, {"enabled": False}, "HCMP_Config"), ("DELETE", "/endpoints/%s" % ID, None, "HCMP_Config"),
                          ("POST", "/endpoints/%s/packages" % ID, {"add": ["hl7.fhir.us.core@3.1.0"]}, "HCMP_Config"), ("POST", "/packages/import", {"path": "/x"}, "HCMP_Config"),
                          ("DELETE", "/packages/hcmp.test.pkg@0.1.0", None, "HCMP_Config"), ("POST", "/endpoints/%s/reindex" % ID, {}, "HCMP_Operate")):
        c, r = call(m, B + p, bd, user=V)
        check("viewer %s %s -> 403 %s" % (m, p, res), c == 403 and res in r["error"], (c, r))
        if res == "HCMP_Config":
            c, r = call(m, B + p, bd, user=O)
            check("operator %s %s -> 403 %s" % (m, p, res), c == 403 and res in r["error"], (c, r))
    c, r = call("POST", "/fhir/namespaces", {"name": "ZTX"}, user=O)
    check("operator: create namespace -> 403 HCMP_Config", c == 403, (c, r))
    check("refused calls changed nothing", endpoint()["enabled"] is True and endpoint()["service_config_data"]["default_search_page_size"] == 100)

    # =================================================================================== packages
    c, p = call("GET", B + "/packages")
    ids = [x["id"] for x in p]
    r4 = next((x for x in p if x["id"] == "hl7.fhir.r4.core@4.0.1"), {})
    check("packages: base specs + IG listed, r4 core in use", c == 200 and {"hl7.fhir.r4.core@4.0.1", "hl7.fhir.us.core@3.1.0", "hl7.fhir.r5.core@5.0.0"} <= set(ids) and r4.get("inUse") is True, (c, ids))
    c, r = call("GET", B + "/packages/hl7.fhir.us.core@3.1.0")
    check("package detail", c == 200 and r["name"] == "hl7.fhir.us.core" and r["type"] == "fhir.ig", (c, r))
    c, r = call("GET", B + "/packages/no.such@1.0.0")
    check("package detail: unknown -> 404", c == 404, (c, r))
    c, r = call("DELETE", B + "/packages/hl7.fhir.r4.core@4.0.1")
    check("delete a package in use -> refused (400)", c == 400 and r.get("error"), (c, r))
    c, r = upload(B + "/packages/upload", "hcmp.test.pkg-0.1.0.tgz", make_package())
    check("upload + import an NPM .tgz -> 201", c == 201 and r.get("id") == "hcmp.test.pkg@0.1.0", (c, r))
    c, r = upload(B + "/packages/upload", "hcmp.test.pkg-0.1.0.tgz", make_package())
    check("import the same package again -> 400 already installed", c == 400 and "already installed" in r["error"], (c, r))
    c, r = upload(B + "/packages/upload", "junk.tgz", b"not a tarball")
    check("upload junk -> 400", c == 400, (c, r))
    c, p = call("GET", B + "/packages")
    check("imported package listed", any(x["id"] == "hcmp.test.pkg@0.1.0" for x in p), [x["id"] for x in p])
    c, r = call("POST", B + "/packages/import", {"path": "/nonexistent/pkg"})
    check("import by server path: missing -> 404", c == 404, (c, r))
    c, r = call("DELETE", B + "/packages/hcmp.test.pkg@0.1.0")
    check("delete the imported package", c == 200, (c, r))
    c, p = call("GET", B + "/packages")
    check("package gone", not any(x["id"] == "hcmp.test.pkg@0.1.0" for x in p), (c,))
    c, r = call("POST", "%s/endpoints/%s/packages" % (B, ID), {"add": ["no.such@1.0.0"]})
    check("add an unknown package to the endpoint -> 400", c == 400, (c, r))
    c, r = call("POST", "%s/endpoints/%s/packages" % (B, ID), {"add": ["hl7.fhir.us.core@3.1.0"]})
    check("add US Core to the endpoint -> 202 + job", c == 202 and r["job"]["job_key"], (c, r))
    j = job_done(r["job"]["job_key"])
    check("package job completes", j and j["status"] == "complete" and not j.get("error"), j)
    c, d = call("GET", "%s/endpoints/%s" % (B, ID))
    check("endpoint metadata set now has US Core", "hl7.fhir.us.core@3.1.0" in d["endpoint"]["service_config_data"]["fhir_metadata_set"].split(","), d["endpoint"]["service_config_data"])

    # =================================================================================== maintenance: reindex
    # 2025.3 starts its own reindex after a metadata-set change: let it finish before the reindex checks
    wait("reindex after the package change settles", lambda: (lambda x: x if not x["reindexTables"] and not x["endpoint"]["reindexing"] else None)(call("GET", "%s/endpoints/%s" % (B, ID))[1]), 120, 2)
    c, r = call("POST", "%s/endpoints/%s/reindex" % (B, ID), {"types": ["Pat ient"]})
    check("reindex: invalid type -> 400, nothing flagged", c == 400 and call("GET", "%s/endpoints/%s" % (B, ID))[1]["reindexTables"] == [], (c, r))
    c, r = call("POST", "%s/endpoints/%s/reindex" % (B, ID), {"types": ["Patient", "Observation"]})
    check("reindex job started -> 202", c == 202 and r["accepted"] == 1, (c, r))
    d = wait("reindex finishes", lambda: (lambda x: x if not x["reindexTables"] and not x["endpoint"]["reindexing"] else None)(call("GET", "%s/endpoints/%s" % (B, ID))[1]), 120, 2)
    check("reindex finished (no tables flagged any more), data intact", d and d["metrics"]["rsrc_count"] == 3, d and d["metrics"])
    c, r = call("POST", "%s/endpoints/%s/reindex" % (B, ID), {})
    check("reindex of changed search tables (no types) -> 202", c == 202, (c, r))
    wait("second reindex finishes", lambda: not call("GET", "%s/endpoints/%s" % (B, ID))[1]["reindexTables"], 120, 2)
    c, r = call("DELETE", "%s/endpoints/%s/reindex" % (B, ID))
    check("stop reindex (nothing running) -> 200", c == 200 and r["stopped"] == 1, (c, r))
    c, r = call("POST", "/fhir/ZTNONE/endpoints/1/reindex", {})
    check("reindex: unknown namespace -> 404", c == 404, (c, r))

    # =================================================================================== bulk import (upload + server path), bulk export
    base_count = call("GET", "%s/endpoints/%s/counts" % (B, ID))[1]["rsrc_count"]
    bundle = {"resourceType": "Bundle", "type": "transaction", "entry": [
        {"resource": {"resourceType": "Patient", "id": "ztimp1", "name": [{"family": "Zimport", "text": "Nicky Zt"}]}, "request": {"method": "PUT", "url": "Patient/ztimp1"}},
        {"resource": {"resourceType": "Patient", "id": "ztimp2", "name": [{"family": "Zimport", "given": ["Bea"]}]}, "request": {"method": "PUT", "url": "Patient/ztimp2"}},
        {"resource": {"resourceType": "Observation", "id": "ztimpo", "status": "final", "code": {"text": "imported obs"}}, "request": {"method": "PUT", "url": "Observation/ztimpo"}}]}
    c, r = upload(B + "/endpoints/%s/import/upload" % ID, "bundle.json", json.dumps(bundle).encode())
    check("import: upload a Bundle -> 202 + key (background job)", c == 202 and r.get("key"), (c, r))
    t = xfer_done(ID, r.get("key"))
    check("import: finishes complete, 3 resources, no errors", t and t["state"] == "complete" and t["resources"] == 3 and t["errorCount"] == 0, t)
    c, r = fhir("GET", "/Patient?family=Zimport")
    check("import: the imported patients are readable through the endpoint", c == 200 and json.loads(r)["total"] == 2, (c, r[:200]))
    c, r = fhir("GET", "/Observation/ztimpo")
    check("import: the imported Observation is readable", c == 200 and "imported obs" in r, (c, r[:200]))
    c, k = call("GET", "%s/endpoints/%s/counts" % (B, ID))
    check("import: counts grew by 3", k["rsrc_count"] == base_count + 3, (k["rsrc_count"], base_count))
    nd = b'{"resourceType":"Patient","id":"ztimp3","name":[{"family":"Zimport"}]}\n{"resourceType":"Patient","name":[{"family":"Noid"}]}\n'
    c, r = upload(B + "/endpoints/%s/import/upload" % ID, "two.ndjson", nd)
    t = xfer_done(ID, r.get("key"))
    check("import: an NDJSON file with one bad resource reports the error readably", t and t["state"] == "complete" and t["errorCount"] == 1 and t["resources"] == 1
          and "<HSFHIRErr>" not in json.dumps(t["errors"]) and "id" in t["errors"][0]["message"], t)
    c, r = fhir("GET", "/Patient/ztimp3")
    check("import: the good line of the NDJSON file was imported", c == 200, (c, r[:100]))
    c, r = call("POST", "%s/endpoints/%s/import" % (B, ID), {"path": "/nonexistent/fhir-files"})
    check("import by server path: missing -> 404", c == 404, (c, r))
    c, r = call("POST", "%s/endpoints/%s/import" % (B, ID), {"path": "relative/dir"})
    check("import by server path: relative path -> 400", c == 400 and "absolute" in r["error"], (c, r))
    c, r = call("POST", "%s/endpoints/%s/import" % (B, ID), {"path": "/tmp/../etc"})
    check("import by server path: .. refused -> 400", c == 400, (c, r))
    c, r = upload(B + "/endpoints/%s/import/upload" % ID, "x.json", b"")
    check("import: an empty file is refused or harmless (no crash)", c in (202, 400, 404), (c, r))
    if c == 202:
        xfer_done(ID, r.get("key"))
    c, l = call("GET", "%s/endpoints/%s/transfers" % (B, ID))
    check("transfers listed newest first", c == 200 and len(l) >= 2 and l[0]["key"] > l[1]["key"] and all(x["kind"] == "import" for x in l[:2]), (c, str(l)[:200]))
    c, r = call("GET", "%s/endpoints/%s/transfers/999" % (B, ID))
    check("transfer: unknown key -> 404", c == 404, (c, r))

    total_now = call("GET", "%s/endpoints/%s/counts" % (B, ID))[1]["rsrc_count"]
    c, r = call("POST", "%s/endpoints/%s/export" % (B, ID), {"types": ["Pat ient"]})
    check("export: invalid resource type -> 400", c == 400, (c, r))
    c, r = call("POST", "%s/endpoints/%s/export" % (B, ID), {"path": "tmp/relative"})
    check("export: relative path -> 400", c == 400, (c, r))
    c, r = call("POST", "%s/endpoints/%s/export" % (B, ID), {"path": EXPORT_DIR})
    check("export -> 202 + key + path", c == 202 and r["accepted"] == 1 and r["path"].rstrip("/") == EXPORT_DIR, (c, r))
    c2, r2 = call("POST", "%s/endpoints/%s/export" % (B, ID), {"path": EXPORT_DIR})
    check("a second transfer while one is running -> 400 (or the first one was already done)", c2 in (400, 202), (c2, r2))
    t = xfer_done(ID, r["key"])
    if c2 == 202:
        xfer_done(ID, r2["key"])
    names = {f["name"]: f["size"] for f in (t or {}).get("files", [])}
    check("export: job complete, one NDJSON file per type with data", t and t["state"] == "complete" and set(names) == {"Patient.ndjson", "Observation.ndjson"} and all(names.values()), t)
    check("export: every resource written", t and t["resources"] == total_now, (t and t["resources"], total_now))
    pat = next(x["count"] for x in call("GET", "%s/endpoints/%s/counts" % (B, ID))[1]["table_stats"] if x["resourceType"] == "Patient")
    lines = sh("cat %s/Patient.ndjson | wc -l" % EXPORT_DIR) if CT else None
    if lines is not None:
        check("export: Patient.ndjson holds one resource per line (server file)", int(lines.strip()) == pat, (lines, pat))
    c, r = call("POST", "%s/endpoints/%s/export" % (B, ID), {"types": ["Observation"], "path": EXPORT_DIR + "-obs"})
    t2 = xfer_done(ID, r["key"])
    check("export of one resource type only", t2 and t2["state"] == "complete" and [f["name"] for f in t2["files"]] == ["Observation.ndjson"], t2)
    # round trip: delete the data, load the export again from its server folder
    c, r = call("DELETE", "%s/endpoints/%s?action=reset" % (B, ID))
    job_done(r["job"]["job_key"])
    check("round trip: data reset to 0", call("GET", "%s/endpoints/%s/counts" % (B, ID))[1]["rsrc_count"] == 0)
    c, r = call("POST", "%s/endpoints/%s/import" % (B, ID), {"path": EXPORT_DIR})
    check("import from the exported server folder -> 202", c == 202, (c, r))
    t = xfer_done(ID, r.get("key"))
    c, k = call("GET", "%s/endpoints/%s/counts" % (B, ID))
    check("round trip: all resources are back", t and t["state"] == "complete" and t["errorCount"] == 0 and k["rsrc_count"] == total_now, (t, k["rsrc_count"], total_now))
    c, r = fhir("GET", "/Patient?family=Zimport")
    check("round trip: search works on the re-imported data", c == 200 and json.loads(r)["total"] == 3, (c, r[:200]))

    # =================================================================================== search parameters
    c, r = call("GET", "%s/endpoints/%s/searchparams?type=Patient" % (B, ID))
    codes = [p["code"] for p in r["params"]]
    check("search parameters: types and the parameters of Patient (family, name ...), no custom one yet", c == 200 and "Patient" in r["types"] and len(r["types"]) > 100
          and {"family", "name", "birthdate"} <= set(codes) and r["custom"] == [] and all(p["custom"] is False for p in r["params"]), (c, str(r)[:200]))
    for label, patch in (("bad code", {"code": "Bad Code"}), ("existing code", {"code": "family"}), ("bad type", {"type": "nope"}), ("bad resource type", {"resourceType": "Nope"}),
                         ("expression not on the resource type", {"expression": "Observation.code"}), ("empty expression", {"expression": ""})):
        sp = dict({"code": "zt-nick", "resourceType": "Patient", "type": "string", "expression": "Patient.name.text"}, **patch)
        c, r = call("POST", "%s/endpoints/%s/searchparams" % (B, ID), sp)
        check("add search parameter: %s -> 400" % label, c == 400 and r.get("error"), (c, r))
    c, r = fhir("GET", "/Patient?zt-nick=Nicky")
    check("before: the custom parameter does not filter (lenient handling ignores it)", c == 200 and json.loads(r)["total"] != 1, (c, r[:150]))
    c, r = call("POST", "%s/endpoints/%s/searchparams" % (B, ID), {"code": "zt-nick", "resourceType": "Patient", "type": "string", "expression": "Patient.name.text", "description": "test"})
    check("add custom search parameter -> 202 + job + package", c == 202 and r["job"]["job_key"] and r["package"] == "hcmp.sp.hcmp-patient-zt-nick@1.0.0", (c, r))
    j = job_done(r["job"]["job_key"])
    check("search parameter job completes", j and j["status"] == "complete" and not j.get("error"), j)
    c, r = call("GET", "%s/endpoints/%s/searchparams?type=Patient" % (B, ID))
    mine = [p for p in r["custom"] if p["code"] == "zt-nick"]
    check("custom search parameter listed (custom=true, expression, package)", len(mine) == 1 and mine[0]["custom"] is True and mine[0]["expression"] == "Patient.name.text"
          and mine[0]["type"] == "string" and mine[0]["resourceType"] == "Patient" and mine[0]["package"].startswith("hcmp.sp.") and any(p["code"] == "zt-nick" for p in r["params"]), (c, str(r["custom"])[:300]))
    c, r = call("POST", "%s/endpoints/%s/searchparams" % (B, ID), {"code": "zt-nick", "resourceType": "Patient", "type": "string", "expression": "Patient.name.text"})
    check("add the same search parameter again -> 400", c == 400 and "already exists" in r["error"], (c, r))
    c, r = call("POST", "%s/endpoints/%s/reindex" % (B, ID), {"types": ["Patient"]})
    check("reindex of Patient after the change -> 202", c == 202, (c, r))
    d = wait("reindex for the custom parameter", lambda: (lambda x: x if not x["reindexTables"] and not x["endpoint"]["reindexing"] else None)(call("GET", "%s/endpoints/%s" % (B, ID))[1]), 120, 2)
    c, r = fhir("GET", "/Patient?zt-nick=Nicky")
    b = json.loads(r)
    check("search with the custom parameter finds the patient (after reindex)", c == 200 and b["total"] == 1 and b["entry"][0]["resource"]["id"] == "ztimp1", (c, r[:300]))
    c, r = call("DELETE", "%s/endpoints/%s/searchparams/hcmp-patient-nope" % (B, ID))
    check("remove an unknown custom parameter -> 404", c == 404, (c, r))
    c, r = call("DELETE", "%s/endpoints/%s/searchparams/hcmp-patient-zt-nick" % (B, ID))
    if c == 400 and "cannot remove a package" in r.get("error", ""):
        # 2025.3: the product can only ADD packages to an endpoint; HCMP refuses the removal (config and schema stay in step)
        check("remove the custom parameter: refused on a version that cannot remove packages (2025.3)", True)
        SP_REMOVED = False
    else:
        SP_REMOVED = True
        check("remove the custom parameter -> 202 + job", c == 202 and r["job"]["job_key"], (c, r))
        j = job_done(r["job"]["job_key"])
        check("removal job completes", j and j["status"] == "complete" and not j.get("error"), j)
        c, r = call("DELETE", B + "/packages/" + r["package"])
        check("its package can be deleted afterwards", c == 200, (c, r))
        c, r = call("GET", "%s/endpoints/%s/searchparams?type=Patient" % (B, ID))
        check("custom parameter gone from the list", c == 200 and r["custom"] == [] and not any(p["code"] == "zt-nick" for p in r["params"]), (c, str(r["custom"])))
        c, r = fhir("GET", "/Patient?zt-nick=Nicky")
        check("and no longer filters", c == 200 and json.loads(r)["total"] != 1, (c, r[:150]))

    # =================================================================================== readable product errors (message domain HSFHIRErr)
    c, r = call("POST", B + "/endpoints", good)
    check("product error: duplicate URL is readable (no 'Unknown status code', no raw <HSFHIRErr>)", c == 400 and "already exists" in r["error"] and "Unknown status code" not in r["error"] and "<HSFHIRErr>" not in r["error"], (c, r))
    c, r = call("POST", B + "/endpoints", dict(good, url="/csp/healthshare/ztfhir/fhir/zt-bad", metadataSet=["no.such@1.0.0"]))
    check("product error: invalid property is readable", c == 400 and "no.such@1.0.0" in r["error"] and "Unknown status code" not in r["error"], (c, r))
    c, r = call("PUT", "%s/endpoints/%s" % (B, ID), {"serviceConfig": {"fhir_version": "9.9"}})
    check("product error: setting that may not change is readable", c == 400 and "fhir_version" in r["error"] and "Unknown status code" not in r["error"] and "not" in r["error"].lower(), (c, r))

    # =================================================================================== own databases for an endpoint
    URL2 = "/csp/healthshare/ztfhir/fhir/own"
    c, r = call("POST", B + "/endpoints", dict(good, url=URL2, rsrcDb="NOSUCHDB"))
    check("own databases: unknown database name -> 400", c == 400 and "does not exist" in r["error"], (c, r))
    c, r = call("POST", B + "/endpoints", dict(good, url=URL2, rsrcDb="../x"))
    check("own databases: invalid location -> 400", c == 400, (c, r))
    c, r = call("POST", B + "/endpoints", dict(good, url=URL2, rsrcDb=DB_DIR, verDb=DB_DIR))
    check("own databases: the same location for both -> 400", c == 400 and "different" in r["error"], (c, r))
    c, r = call("POST", B + "/endpoints", dict(good, url=URL2, rsrcDb=DB_DIR, verDb="USER"))
    check("create an endpoint with its own resource (directory) and version (next to database USER) databases -> 202", c == 202, (c, r))
    j = job_done(r["job"]["job_key"]) if c == 202 else None
    check("own databases: job completes", j and j["status"] == "complete" and not j.get("error"), j)
    e2 = next((e for e in call("GET", B + "/endpoints")[1]["endpoints"] if e["url"] == URL2), None)
    c, d2 = call("GET", "%s/endpoints/%s" % (B, e2["serviceId"])) if e2 else (0, {})
    db = d2.get("databases", {})
    check("own databases: the detail names them", c == 200 and db.get("resource", "").startswith("ZTFHIR") and db["resource"].endswith("R") and db["version"].endswith("V")
          and db["resourcePath"].rstrip("/") == DB_DIR and db["versionPath"].rstrip("/").endswith("/mgr"), d2.get("databases"))
    names = [x["name"] for x in call("GET", "/databases")[1]]
    check("own databases: both exist as databases", db.get("resource") in names and db.get("version") in names, (db, names[:20]))
    check("the default endpoint has none", call("GET", "%s/endpoints/%s" % (B, ID))[1]["databases"]["resource"] == "")
    if e2:
        sent = []
        for u in (URL2,):
            rq = urllib.request.Request(ROOT + u + "/Patient", data=json.dumps({"resourceType": "Patient", "name": [{"family": "Ztown"}]}).encode(), method="POST",
                                        headers={"Authorization": api.AUTH, "Content-Type": "application/fhir+json", "Accept": "application/fhir+json"})  # 2025.3 answers 406 without Accept
            try:
                with urllib.request.urlopen(rq, timeout=60) as x:
                    sent.append(x.status)
            except urllib.error.HTTPError as ex:
                sent.append(ex.code)
        check("own databases: POST Patient through the new endpoint -> 201", sent == [201], sent)
        if CT:
            out = iris("%SYS", 'set rs=##class(%%ResultSet).%%New("%%SYS.GlobalQuery:NameSpaceList")\ndo rs.Execute("%s","HSF*",1)\nwhile rs.Next() { write "G ",rs.Get("Name")," ",rs.Get("Location"),! }\n' % NS)
            locs = [l.split(" ", 2) for l in out.splitlines() if l.startswith("G ")]
            own = [x for x in locs if x[1].startswith("HSF") and DB_DIR + "/" + db["resource"] in x[2]]
            check("own databases: the endpoint's resource globals are stored in the chosen directory's new database, the default endpoint's are not",
                  any(".RsrcD" in x[1] for x in own) and all(DB_DIR not in x[2] for x in locs if x not in own), (own[:3], locs[:5]))
        c, r = call("DELETE", "%s/endpoints/%s?action=delete" % (B, e2["serviceId"]))
        job_done(r["job"]["job_key"])
        names = [x["name"] for x in call("GET", "/databases")[1]]
        # 2025.3: the Installer's UninstallInstance (what HCMP runs there) deletes the endpoint and its data but leaves the own databases configured
        V25 = bool(CT) and "2025." in iris("%SYS", "write $ZV,!\n")
        check("own databases: deleting the endpoint removes its databases from the configuration" + (" (2025.3: left configured)" if V25 else ""),
              V25 or (db["resource"] not in names and db["version"] not in names), names[:30])
        if CT:
            # the product removes the databases from the configuration but leaves them mounted with their files: dismount, then delete the folders
            # (deleting files of a mounted database leaves a stale mount behind until the next restart)
            dirs = [DB_DIR + "/" + db["resource"] + "/", db["versionPath"].rstrip("/") + "/" + db["version"] + "/"]
            mounted = safe_rm(DB_DIR, *dirs)
            check("own databases: dismounted before their folders were removed", mounted == [], mounted)
            if V25 and not mounted:
                iris("%SYS", 'for n="' + db["resource"] + '","' + db["version"] + '" { do ##class(Config.Databases).Delete(n) }\n')
            left = iris("%SYS", 'set rs=##class(%ResultSet).%New("SYS.Database:List")\ndo rs.Execute("*")\nwhile rs.Next() { set d=rs.Get("Directory") if d["' + DB_DIR + '" { set o=##class(SYS.Database).%OpenId(d) write:($isobject(o)&&o.Mounted) "LEFT mounted ",d,! write:##class(%File).DirectoryExists(d) "LEFT folder ",d,! } }\n')
            # a dismounted database stays in IRIS's in-memory list until the next restart: only mounted ones or folders count
            check("own databases: dismounted and removed from the server", "LEFT" not in left, [x for x in left.splitlines() if x.startswith("LEFT")][:5])

    # =================================================================================== authorization of the new routes
    for m, p, bd in (("POST", "/endpoints/%s/export" % ID, {}), ("POST", "/endpoints/%s/import" % ID, {"path": "/x"}), ("POST", "/endpoints/%s/searchparams" % ID, {}),
                     ("DELETE", "/endpoints/%s/searchparams/hcmp-patient-x" % ID, None), ("DELETE", "/endpoints/%s/transfers/1" % ID, None)):
        for who, label in ((V, "viewer"), (O, "operator")):
            c, r = call(m, B + p, bd, user=who)
            check("%s %s %s -> 403 HCMP_Config" % (label, m, p), c == 403 and "HCMP_Config" in r["error"], (c, r))
    for p in ("/endpoints/%s/searchparams?type=Patient" % ID, "/endpoints/%s/transfers" % ID):
        c, r = call("GET", B + p, user=V)
        check("viewer GET %s -> 200 (HCMP_View)" % p, c == 200, (c, str(r)[:100]))
    # =================================================================================== delete: reset (data), then the endpoint
    c, r = call("DELETE", "%s/endpoints/%s?action=bogus" % (B, ID))
    check("delete with an unknown action -> 400", c == 400, (c, r))
    c, r = call("DELETE", "%s/endpoints/%s?action=reset" % (B, ID))
    check("reset (delete the data, keep the endpoint) -> 202", c == 202 and r["action"] == "reset", (c, r))
    j = job_done(r["job"]["job_key"])
    c, k = call("GET", "%s/endpoints/%s/counts" % (B, ID))
    check("reset: job complete, endpoint still there, 0 resources", j and j["status"] == "complete" and endpoint() and k["rsrc_count"] == 0, (j, k))
    fhir("POST", "/Patient", {"resourceType": "Patient", "name": [{"family": "Last"}]})
    c, r = call("DELETE", "%s/endpoints/%s" % (B, ID))
    check("delete endpoint (default action: endpoint + ALL its data) -> 202", c == 202 and r["action"] == "delete", (c, r))
    j = job_done(r["job"]["job_key"])
    check("delete job completes", j and j["status"] == "complete" and not j.get("error"), j)
    check("endpoint gone from the list", endpoint() is None)
    c, r = call("GET", "%s/endpoints/%s" % (B, ID))
    check("detail of the deleted endpoint -> 404", c == 404, (c, r))
    c, r = fhir("GET", "/metadata")
    check("deleted endpoint URL no longer served", c in (404, 403, 500) and "CapabilityStatement" not in r, (c, r[:100]))

    # =================================================================================== 404s, audit
    for p in ("/fhir/ZTNONE/endpoints", "/fhir/ZTNONE/packages", "/fhir/ZTNONE/setup", "/fhir/ZTNONE/jobs", "/fhir/USER/endpoints", B + "/jobs/nope", B + "/endpoints/9999", B + "/endpoints/9999/counts"):
        c, r = call("GET", p)
        check("GET %s -> 404" % p, c == 404 and r.get("error"), (c, r))
    c, au = call("GET", "/sync/audit?limit=300")
    lines = [a for a in au if a["category"] == "health"] if c == 200 else []
    msgs = " | ".join(a["message"] for a in lines)
    check("audit: category health lines with user and namespace", len(lines) >= 8 and all(a["actor"] and a["message"] for a in lines), (c, len(lines)))
    for needle, label in (("POST namespaces", "create namespace"), ("POST ZTFHIR/endpoints url=" + URL, "create endpoint"), ("PUT ZTFHIR/endpoints/%s" % ID, "edit/enable/disable"),
                          ("POST ZTFHIR/packages/upload", "package upload"), ("DELETE ZTFHIR/packages/hcmp.test.pkg@0.1.0", "package delete"), ("POST ZTFHIR/endpoints/%s/reindex" % ID, "reindex"),
                          ("DELETE ZTFHIR/endpoints/%s action=reset" % ID, "reset"), ("DELETE ZTFHIR/endpoints/%s" % ID, "delete"),
                          ("POST ZTFHIR/endpoints/%s/export path=%s" % (ID, EXPORT_DIR), "export"), ("POST ZTFHIR/endpoints/%s/import/upload" % ID, "import upload"),
                          ("POST ZTFHIR/endpoints/%s/import path=%s" % (ID, EXPORT_DIR), "import by path"), ("POST ZTFHIR/endpoints/%s/searchparams" % ID, "add search parameter"),
                          ("DELETE ZTFHIR/endpoints/%s/searchparams/hcmp-patient-zt-nick" % ID, "remove search parameter")):
        if label == "remove search parameter" and not SP_REMOVED: continue  # refused on 2025.3: nothing was done, nothing audited
        check("audit has a line for: " + label, needle in msgs, needle)
    check("reads and refused writes are not audited", not any(m.startswith("GET ") for m in (a["message"] for a in lines)) and "bogus" not in msgs.lower(), "")
    check("audit holds no patient data or secrets", "Zthealth" not in json.dumps(au) and PW not in json.dumps(au), "")
finally:
    cleanup()

print("\n%d/%d passed" % (sum(results), len(results)))
sys.exit(0 if all(results) else 1)
