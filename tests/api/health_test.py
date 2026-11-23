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
    rq = urllib.request.Request(api.BASE + path, data=body, method="POST", headers={"Authorization": api.AUTH, "Content-Type": "multipart/form-data; boundary=" + b})
    try:
        with urllib.request.urlopen(rq, timeout=120) as x:
            return x.status, json.loads(x.read())
    except urllib.error.HTTPError as e:
        return e.code, json.loads(e.read() or "null")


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
        p = subprocess.run(["docker", "exec", "-i", ct, "iris", "session", "iris", "-U", "HSLIB"], text=True, capture_output=True,
                           input='if ##class(%%SYS.Namespace).Exists("%s") set sc=##class(HS.Util.Installer.ConfigItem).UnInstall("%s",1) write "uninstall ",##class(%%SYS.Namespace).Exists("%s"),!\nhalt\n' % (NS, NS, NS))
        # (HS.Util.Installer.Foundation:UnInstall is an empty override: the ConfigItem one does the work)
        print("cleanup foundation namespace:", "ok" if "uninstall 0" in p.stdout or "uninstall" not in p.stdout else p.stdout[-300:])


try:
    # =================================================================================== licensing / gating
    c, lic = call("GET", "/license/features")
    check("license: feature fhir and hslib reported", c == 200 and lic["features"]["fhir"] is True and lic["hslib"] is True, (c, lic))
    c, info = call("GET", "/fhir/info")
    check("info: licensed = fhir and HSLIB (never healthShare)", c == 200 and info["licensed"] == 1 and info["fhir"] == 1 and info["hslib"] == 1, (c, info))
    check("healthShare bit is not what gates (Enterprise key: false, still licensed)", "healthShare" in info and (info["healthShare"] == 0 or lic["community"]), info)

    # =================================================================================== foundation namespace
    cleanup()
    c, r = call("GET", "/fhir/namespaces")
    check("namespaces list", c == 200 and isinstance(r, list) and all({"name", "endpoints", "job"} <= set(x) for x in r), (c, r))
    c, r = call("POST", "/fhir/namespaces", {"name": "1bad name"})
    check("create namespace: invalid name -> 400", c == 400 and "Invalid" in r["error"], (c, r))
    c, r = call("POST", "/fhir/namespaces", {"name": "USER"})
    check("create namespace: existing one -> 400", c == 400 and "already exists" in r["error"], (c, r))
    if any(x["name"] == NS for x in call("GET", "/fhir/namespaces")[1]):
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
    check("edit round trip: values read back", sc["default_search_page_size"] == 25 and sc["max_search_results"] == 500 and sc["debug_mode"] == 1 and sc["search_filtering"] is False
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
                          ("DELETE ZTFHIR/endpoints/%s action=reset" % ID, "reset"), ("DELETE ZTFHIR/endpoints/%s" % ID, "delete")):
        check("audit has a line for: " + label, needle in msgs, needle)
    check("reads and refused writes are not audited", not any(m.startswith("GET ") for m in (a["message"] for a in lines)) and "bogus" not in msgs.lower(), "")
    check("audit holds no patient data or secrets", "Zthealth" not in json.dumps(au) and PW not in json.dumps(au), "")
finally:
    cleanup()

print("\n%d/%d passed" % (sum(results), len(results)))
sys.exit(0 if all(results) else 1)
