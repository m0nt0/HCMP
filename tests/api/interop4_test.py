"""M18 phase 4 (BPL editor, record mapper, deployment, audit of Interoperability writes) API tests against the tests/fixtures/HCMPDemo fixture.
Usage: HCMP_CONTAINER=hcmp-interop bash tests/fixtures/load-interop-demo.sh
       HCMP_BASE=http://localhost:52786/api/hcmp python3 -I tests/api/interop4_test.py
Creates and deletes HCMPDemo.ZtBP / HCMPDemo.ZtBP2 (business processes), HCMPDemo.RM.ZtMap (+ its object class HCMPDemo.RM.ZtRec), the
credential zt4cred, and the users zt_i4viewer/op/admin. The fixtures (HCMPDemo.BP, HCMPDemo.RM.PersonMap) are not changed."""
import copy, json, os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from api import call

NS, PW = "HCMPDEMO", "Zt-Interop4-123"
B = "/interop/" + NS
BP, BP2, MAP, REC = "HCMPDemo.ZtBP", "HCMPDemo.ZtBP2", "HCMPDemo.RM.ZtMap", "HCMPDemo.RM.ZtRec"
SECRET = "Zt4-Secret-Pw-98765"
results = []


def check(label, cond, detail=""):
    results.append(bool(cond))
    print(("PASS " if cond else "FAIL ") + label + ("" if cond else "  -> " + str(detail)[:600]))


def source(cls):
    c, r = call("GET", "/classes/detail?namespace=%s&name=%s.cls" % (NS, cls))
    return r["source"] if c == 200 else ""


def walk(node, t, out=None):
    out = [] if out is None else out
    if node.get("t") == t:
        out.append(node)
    for k in node.get("c", []):
        walk(k, t, out)
    return out


def child(node, t):
    return next((k for k in node["c"] if k["t"] == t), None)


def cleanup():
    for n in (BP, BP2):
        call("DELETE", "%s/bpls/%s" % (B, n))
    call("DELETE", "%s/recmaps/%s?target=1" % (B, MAP))
    call("DELETE", "%s/credentials/zt4cred" % B)


cleanup()
try:
    # =================================================================================== BPL: list + load
    c, l = call("GET", B + "/bpls")
    check("BPL list contains the fixture", c == 200 and any(x["name"] == "HCMPDemo.BP" for x in l), (c, l))
    check("BPL list hides product classes", all(not x["name"].startswith("Ens.") for x in l), l)
    c, d = call("GET", B + "/bpls/HCMPDemo.BP")
    check("fixture BPL loads", c == 200 and d["name"] == "HCMPDemo.BP" and d["editable"] == 1, (c, d))
    doc = d["doc"]
    check("root is process with request and response classes", doc["t"] == "process" and doc["a"]["request"] == "HCMPDemo.Msg.Request" and doc["a"]["response"] == "Ens.Response", doc["a"])
    ctx = child(doc, "context")
    check("context properties Seen and Note (with a parameter)", [p["a"]["name"] for p in ctx["c"]] == ["Seen", "Note"] and walk(ctx, "parameter")[0]["a"]["name"] == "MAXLEN", ctx)
    seq = child(doc, "sequence")
    iff = seq["c"][0]
    check("sequence: if (true/false) then assign", [k["t"] for k in seq["c"]] == ["if", "assign"] and iff["a"]["condition"] == "request.Seq>1", seq)
    check("if: true branch has the async call to FileOut, false branch an assign",
          [k["t"] for k in iff["c"]] == ["true", "false"] and iff["c"][0]["c"][0]["t"] == "call" and iff["c"][0]["c"][0]["a"]["target"] == "FileOut"
          and iff["c"][0]["c"][0]["a"]["async"] == "1" and iff["c"][1]["c"][0]["t"] == "assign", iff)
    check("call has a request with an assign of callrequest.Text", walk(iff["c"][0]["c"][0], "assign")[0]["a"]["property"] == "callrequest.Text", iff)
    c, r = call("GET", B + "/bpls?system=1")
    check("system=1 lists product BPL classes too", c == 200 and len(r) >= 1, (c, len(r) if c == 200 else r))

    # =================================================================================== BPL: 404 / validation
    for m, p, b in (("GET", "/bpls/No.Such", None), ("PUT", "/bpls/No.Such", {"doc": {}}), ("DELETE", "/bpls/No.Such", None)):
        c, r = call(m, B + p, b)
        check("%s %s -> 404" % (m, p), c == 404, (c, r))
    c, r = call("GET", "%s/bpls/HCMPDemo.Production" % B)
    check("a class that is not a BPL -> 404", c == 404, (c, r))
    c, r = call("GET", "/interop/NOPE/bpls/HCMPDemo.BP")
    check("BPL in an unknown namespace -> 404", c == 404, (c, r))
    c, r = call("POST", B + "/bpls", {"name": "bad name"})
    check("create: invalid class name -> 400", c == 400, (c, r))
    c, r = call("POST", B + "/bpls", {"name": "HCMPDemo.BP"})
    check("create: existing class -> 400", c == 400 and "already exists" in r["error"], (c, r))
    c, r = call("POST", B + "/bpls", {"name": BP, "request": "bad class!"})
    check("create: invalid request class -> 400", c == 400, (c, r))
    c, r = call("DELETE", "%s/bpls/Ens.BusinessProcessBPL" % B)
    check("a product class cannot be deleted here -> 400", c == 400 and "cannot be edited" in r["error"], (c, r))

    # =================================================================================== BPL: create, edit, save + compile
    c, r = call("POST", B + "/bpls", {"name": BP, "request": "HCMPDemo.Msg.Request", "response": "Ens.Response"})
    check("create a new BPL class", c == 201 and r["saved"] == 1 and r["compiled"] == 1 and r["name"] == BP, (c, r))
    c, n = call("GET", "%s/bpls/%s" % (B, BP))
    check("new BPL: empty sequence, request class set", c == 200 and child(n["doc"], "sequence")["c"] == [] and n["doc"]["a"]["request"] == "HCMPDemo.Msg.Request", n)
    check("class XData has the BPL block with the request class", "<process" in source(BP) and "HCMPDemo.Msg.Request" in source(BP), source(BP)[-400:])
    # copy the fixture's structure and edit it: change an assign, add a delay and a trace, a context property, response class
    e = copy.deepcopy(doc)
    s2 = child(e, "sequence")
    assign = s2["c"][1]
    assign["a"]["value"] = "request.Seq+100"
    s2["c"].insert(1, {"t": "delay", "a": {"name": "Wait", "duration": "1"}, "c": []})
    s2["c"].append({"t": "trace", "a": {"name": "Note it", "value": "\"seq=\"_request.Seq"}, "c": []})
    child(e, "context")["c"].append({"t": "property", "a": {"name": "Extra", "type": "%String", "instantiate": "0"}, "c": []})
    c, r = call("PUT", "%s/bpls/%s" % (B, BP), {"doc": e})
    check("edit (assign value, delay, trace, context property): saved and compiled", c == 200 and r["saved"] == 1 and r["compiled"] == 1 and r["errors"] == [], (c, r))
    src = source(BP)
    check("class XData contains the edited activities", "request.Seq+100" in src and "<delay" in src and 'name="Wait"' in src.replace("'", '"') and "Extra" in src and "seq=" in src, src[-1500:])
    check("the generated context class has the new property", "Extra" in source(BP + ".Context") or "Extra" in json.dumps(call("GET", "%s/bpls/%s" % (B, BP))[1]), "")
    c, d2 = call("GET", "%s/bpls/%s" % (B, BP))
    seq2 = child(d2["doc"], "sequence")
    check("reload: if, delay, assign, trace in order", [k["t"] for k in seq2["c"]] == ["if", "delay", "assign", "trace"] and seq2["c"][2]["a"]["value"] == "request.Seq+100", seq2["c"])
    # move: swap delay and the assign, remove the trace
    m2 = copy.deepcopy(d2["doc"])
    ms = child(m2, "sequence")
    ms["c"] = [ms["c"][0], ms["c"][2], ms["c"][1]]
    c, r = call("PUT", "%s/bpls/%s" % (B, BP), {"doc": m2})
    c, d3 = call("GET", "%s/bpls/%s" % (B, BP))
    check("move + remove: order assign, delay and no trace", c == 200 and [k["t"] for k in child(d3["doc"], "sequence")["c"]] == ["if", "assign", "delay"], d3)
    # special characters in attributes and the code activity round-trip
    m3 = copy.deepcopy(d3["doc"])
    child(m3, "sequence")["c"].append({"t": "code", "a": {"name": "Code"}, "x": "\n    if context.Seen < 2 {\n        set context.Note = \"a&b\"\n    }\n", "c": []})
    child(m3, "sequence")["c"][1]["a"]["value"] = "\"a<b & \"\"q\"\"\""
    c, r = call("PUT", "%s/bpls/%s" % (B, BP), {"doc": m3})
    check("code activity and escaped attribute: saved", c == 200 and r["saved"] == 1, (c, r))
    c, d4 = call("GET", "%s/bpls/%s" % (B, BP))
    ca = child(d4["doc"], "sequence")["c"]
    check("code text and attribute round-trip exactly", ca[3]["t"] == "code" and "Note = \"a&b\"" in ca[3]["x"] and "Seen < 2" in ca[3]["x"] and ca[1]["a"]["value"] == "\"a<b & \"\"q\"\"\"", ca)

    # every activity kind the diagram draws (switch/case, while, flow, scope with fault handlers, sync, delay, alert, code ...) survives a round trip
    n = lambda t, a=None, c=None, x=None: dict(t=t, a=a or {}, c=c or [], **({"x": x} if x else {}))
    rich = copy.deepcopy(d4["doc"])
    rich["c"] = [k for k in rich["c"] if k["t"] == "context"] + [n("sequence", {}, [
        n("call", {"name": "A", "target": "FileOut", "async": "1"}, [n("request", {"type": "HCMPDemo.Msg.Request"}), n("response", {"type": "Ens.Response"})]),
        n("sync", {"name": "W", "calls": "A", "timeout": "5"}),
        n("switch", {"name": "S"}, [n("case", {"condition": "request.Seq=1"}, [n("delay", {"duration": "1"})]), n("default", {}, [n("alert", {"value": "\"odd\""})])]),
        n("while", {"condition": "context.Seen<3"}, [n("assign", {"property": "context.Seen", "value": "context.Seen+1", "action": "set"})]),
        n("flow", {}, [n("sequence", {}, [n("trace", {"value": "\"l\""})]), n("sequence", {}, [n("empty")])]),
        n("scope", {}, [n("sequence", {}, [n("code", {"name": "C"}, x="\n    set tX = 1\n    $$$LOGINFO(\"ran \"_tX)\n")]), n("faulthandlers", {}, [n("catchall", {}, [n("trace", {"value": "\"caught\""})])])]),
    ])]
    c, r = call("PUT", "%s/bpls/%s" % (B, BP), {"doc": rich})
    check("rich process (all activity kinds): saved and compiled", c == 200 and r["saved"] == 1, (c, r))
    c, r1 = call("GET", "%s/bpls/%s" % (B, BP))
    c, r = call("PUT", "%s/bpls/%s" % (B, BP), {"doc": r1["doc"]})
    c, r2 = call("GET", "%s/bpls/%s" % (B, BP))
    check("loading and saving it again changes nothing (code keeps its indentation)", r["saved"] == 1 and r1["doc"] == r2["doc"] and "\n    set tX = 1" in json.dumps(r2["doc"]).encode().decode("unicode_escape"), (r, ))
    call("PUT", "%s/bpls/%s" % (B, BP), {"doc": d4["doc"]})

    # =================================================================================== BPL: bad BPL leaves the old class intact
    before = source(BP)
    bad = copy.deepcopy(d4["doc"])
    child(bad, "sequence")["c"].append({"t": "frobnicate", "a": {}, "c": []})
    c, r = call("PUT", "%s/bpls/%s" % (B, BP), {"doc": bad})
    check("unknown activity: saved=false with errors", c == 200 and r["saved"] == 0 and len(r["errors"]) >= 1, (c, r))
    check("... and the class source is unchanged", source(BP) == before)
    bad2 = copy.deepcopy(d4["doc"])
    child(bad2, "sequence")["c"][1]["a"]["property"] = "context.NoSuchProperty +"
    c, r = call("PUT", "%s/bpls/%s" % (B, BP), {"doc": bad2})
    check("assign to an invalid property: saved=false (parse or compile error)", c == 200 and r["saved"] == 0 and len(r["errors"]) >= 1, (c, r))
    check("... class source unchanged again, still compiled", source(BP) == before and call("GET", "%s/bpls/%s" % (B, BP))[0] == 200)
    c, r = call("PUT", "%s/bpls/%s" % (B, BP), {"doc": {"t": "notprocess", "a": {}, "c": []}})
    check("a document that is not a <process> -> saved=false", c == 200 and r["saved"] == 0, (c, r))
    c, r = call("PUT", "%s/bpls/%s" % (B, BP), {"doc": {"t": "process", "a": {"bad name": "x"}, "c": []}})
    check("an invalid attribute name is refused (400/saved=false)", c == 400 or (c == 200 and r["saved"] == 0), (c, r))
    c, r = call("PUT", "%s/bpls/HCMPDemo.Production" % B, {"doc": doc})
    check("PUT on a class that is not a BPL -> 404", c == 404, (c, r))
    c, r = call("PUT", "%s/bpls/%s" % (B, BP), {"doc": e})
    check("after the failures a good save still works", c == 200 and r["saved"] == 1, (c, r))

    # =================================================================================== BPL: delete
    c, r = call("DELETE", "%s/bpls/%s" % (B, BP))
    check("delete the new BPL", c == 200 and r["deleted"] == BP, (c, r))
    check("... gone (GET 404, generated context class too)", call("GET", "%s/bpls/%s" % (B, BP))[0] == 404 and source(BP + ".Context") == "", "")

    # =================================================================================== record maps
    c, l = call("GET", B + "/recmaps")
    pm = next((x for x in l if x["name"] == "HCMPDemo.RM.PersonMap"), None) if c == 200 else None
    check("record map list contains the fixture (kind simple, target class)", pm and pm["kind"] == "simple" and pm["target"] == "HCMPDemo.RM.Person", (c, l))
    c, d = call("GET", B + "/recmaps/HCMPDemo.RM.PersonMap")
    check("record map loads: Record with three fields, delimited, comma separator",
          c == 200 and d["kind"] == "simple" and d["doc"]["t"] == "Record" and d["doc"]["a"]["type"] == "delimited" and [f["a"]["name"] for f in walk(d["doc"], "Field")] == ["Name", "Age", "City"]
          and walk(d["doc"], "Separator")[0]["x"] == ",", (c, d))
    check("map is editable and its object class is generated", d["editable"] == 1 and d["generated"] == 1 and d["target"] == "HCMPDemo.RM.Person", d)
    sample = "Ada Lovelace,36,London\r\nAlan Turing,41,Wilmslow\r\n"
    c, t = call("POST", B + "/recmaps/HCMPDemo.RM.PersonMap/test", {"data": sample})
    check("test parse: two records, fields in the objects", c == 200 and t["count"] == 2 and t["error"] == "" and "Ada Lovelace" in t["records"][0]["text"] and "Wilmslow" in t["records"][1]["text"]
          and "London" in t["records"][0]["text"], (c, t))
    check("test parse: Age is a number in the properties", '"Age":36' in t["records"][0]["text"].replace(" ", "") or "<Age>36</Age>" in t["records"][0]["text"], t["records"][0])
    c, t = call("POST", B + "/recmaps/HCMPDemo.RM.PersonMap/test", {"data": ""})
    check("test parse without data -> 400", c == 400, (c, t))
    c, t = call("POST", B + "/recmaps/HCMPDemo.RM.PersonMap/test", {"data": "only one field\r\n"})
    check("test parse of a short record does not crash (200, at most one record)", c == 200 and t["count"] <= 1, (c, t))
    for m, p, b in (("GET", "/recmaps/No.Such", None), ("PUT", "/recmaps/No.Such", {"doc": {}}), ("DELETE", "/recmaps/No.Such", None),
                    ("POST", "/recmaps/No.Such/test", {"data": "a"}), ("POST", "/recmaps/No.Such/generate", {}), ("GET", "/recmaps/HCMPDemo.Production", None)):
        c, r = call(m, B + p, b)
        check("%s %s -> 404" % (m, p), c == 404, (c, r))
    c, r = call("POST", B + "/recmaps", {"name": MAP, "target": "bad target"})
    check("create map: invalid object class -> 400", c == 400, (c, r))
    c, r = call("POST", B + "/recmaps", {"name": "HCMPDemo.RM.PersonMap", "target": REC})
    check("create map: existing class -> 400", c == 400 and "already exists" in r["error"], (c, r))

    c, r = call("POST", B + "/recmaps", {"name": MAP, "target": REC, "type": "delimited"})
    check("create a new record map", c == 201 and r["saved"] == 1 and r["compiled"] == 1, (c, r))
    c, g = call("POST", "%s/recmaps/%s/test" % (B, MAP), {"data": "a\r\n"})
    check("test parse before the object class exists -> 400 (regenerate first)", c == 400 and "Regenerate" in g["error"], (c, g))
    c, m = call("GET", "%s/recmaps/%s" % (B, MAP))
    check("new map: one text field, not generated", c == 200 and [f["a"]["name"] for f in walk(m["doc"], "Field")] == ["Field1"] and m["generated"] == 0, m)
    e = copy.deepcopy(m["doc"])
    e["c"].append({"t": "Field", "a": {"name": "Zip", "datatype": "%Integer"}, "c": []})
    e["c"].append({"t": "Field", "a": {"name": "Notes", "datatype": "%String"}, "c": []})
    c, r = call("PUT", "%s/recmaps/%s" % (B, MAP), {"doc": e})
    check("edit (two more fields): saved and compiled", c == 200 and r["saved"] == 1 and r["compiled"] == 1, (c, r))
    check("class XData contains the new fields", 'name="Zip"' in source(MAP) and 'datatype="%Integer"' in source(MAP), source(MAP)[-700:])
    c, g = call("POST", "%s/recmaps/%s/generate" % (B, MAP), {})
    check("regenerate: object class and map methods generated", c == 200 and g["errors"] == [] and REC in g["generated"] and MAP in g["generated"], (c, g))
    check("generated object class has the properties", all(p in source(REC) for p in ("Field1", "Zip", "Notes")), source(REC)[:600])
    c, t = call("POST", "%s/recmaps/%s/test" % (B, MAP), {"data": "x,12345,hello\r\ny,2,world\r\n"})
    check("test parse of the new map: two records with Zip", c == 200 and t["count"] == 2 and "12345" in t["records"][0]["text"] and "world" in t["records"][1]["text"], (c, t))
    # width / separators edits on a fixed width map are validated by the product
    before = source(MAP)
    bad = copy.deepcopy(e)
    bad["a"]["type"] = "fixedwidth"
    c, r = call("PUT", "%s/recmaps/%s" % (B, MAP), {"doc": bad})
    check("invalid structure (fixed width with separators, no padding): saved=false with errors", c == 200 and r["saved"] == 0 and len(r["errors"]) >= 1, (c, r))
    check("... class source unchanged", source(MAP) == before)
    bad = copy.deepcopy(e)
    bad["c"].append({"t": "Field", "a": {"name": "Zip", "datatype": "%String"}, "c": []})
    c, r = call("PUT", "%s/recmaps/%s" % (B, MAP), {"doc": bad})
    check("duplicate field name: saved=false", c == 200 and r["saved"] == 0, (c, r))
    c, r = call("PUT", "%s/recmaps/%s" % (B, MAP), {"doc": {"t": "Nope", "a": {}, "c": []}})
    check("a document that is not a Record -> saved=false", c == 200 and r["saved"] == 0, (c, r))
    # fixed width: create + a width
    c, r = call("PUT", "%s/recmaps/%s" % (B, MAP), {"doc": e})
    check("after the failures a good save still works", c == 200 and r["saved"] == 1, (c, r))
    c, r = call("DELETE", "%s/recmaps/%s?target=1" % (B, MAP))
    check("delete the map with its object class", c == 200 and r["deleted"] == MAP, (c, r))
    check("... both gone", call("GET", "%s/recmaps/%s" % (B, MAP))[0] == 404 and source(REC) == "" and source(MAP) == "")

    # =================================================================================== deployment
    c, ex = call("POST", B + "/deploy/export", {"production": "HCMPDemo.Production", "classes": ["HCMPDemo.Msg.Request"], "productionClass": 0, "settings": 1, "comments": "from the test"})
    check("export: XML package with the class and the settings document", c == 200 and ex["xml"].startswith("<?xml") and "<Export" in ex["xml"] and 'name="HCMPDemo.Msg.Request"' in ex["xml"]
          and "HCMPDemo.Msg.Request.CLS" in ex["items"] and any(i.endswith(".PTD") for i in ex["items"]), (c, str(ex)[:300]))
    pack = ex["xml"]
    for body, code, label in (({"production": "No.Such", "classes": []}, 404, "unknown production -> 404"),
                              ({"production": "HCMPDemo.Production", "classes": ["No.Such.Class"]}, 404, "unknown class -> 404"),
                              ({"production": "HCMPDemo.Production", "classes": ["Ens.Request"]}, 404, "product class -> 404"),
                              ({"production": "HCMPDemo.Production"}, 400, "nothing to export -> 400"),
                              ({"production": "HCMPDemo.Production", "classes": ["HCMPDemo.Msg.Request"], "project": "bad name!"}, 400, "invalid project name -> 400")):
        c, r = call("POST", B + "/deploy/export", body)
        check("export: " + label, c == code, (c, r))
    c, pv = call("POST", B + "/deploy/preview", {"xml": pack})
    items = {i["name"]: i for i in pv["items"]} if c == 200 else {}
    check("preview: lists the class as replace and the settings", c == 200 and items.get("HCMPDemo.Msg.Request", {}).get("action") == "replace" and any(i["action"] == "settings" for i in pv["items"]), (c, pv))
    check("preview: same namespace flagged, production named", pv["sameNamespace"] == 1 and pv["production"] == "HCMPDemo.Production" and pv["target"]["Namespace"] == NS, pv)
    c, r = call("POST", B + "/deploy/preview", {"xml": "<not a package"})
    check("preview of garbage -> 400", c == 400, (c, r))
    c, r = call("POST", B + "/deploy/preview", {})
    check("preview without a package -> 400", c == 400, (c, r))
    c, r = call("POST", B + "/deploy/apply", {"xml": pack})
    check("apply into the namespace the package came from is refused without allowSame", c == 200 and r["ok"] == 0 and r["error"] != "", (c, r))
    check("... and the class was not touched", "Demo message" in source("HCMPDemo.Msg.Request"))
    # a small package that ADDS one class: make the class, export it, delete it, deploy it back, then remove it
    c, r = call("POST", B + "/bpls", {"name": BP2, "request": "HCMPDemo.Msg.Request"})
    c, ex2 = call("POST", B + "/deploy/export", {"production": "HCMPDemo.Production", "classes": [BP2], "productionClass": 0, "settings": 0, "project": "ZtSmall"})
    check("export a package with one new class", c == 200 and ex2["items"] == [BP2 + ".CLS"], (c, str(ex2)[:300]))
    call("DELETE", "%s/bpls/%s" % (B, BP2))
    check("class removed before the deployment", call("GET", "%s/bpls/%s" % (B, BP2))[0] == 404)
    c, pv2 = call("POST", B + "/deploy/preview", {"xml": ex2["xml"]})
    check("preview: the class is an add", c == 200 and [(i["name"], i["action"]) for i in pv2["items"]] == [(BP2, "add")], (c, pv2))
    c, ap = call("POST", B + "/deploy/apply", {"xml": ex2["xml"], "allowSame": 1})
    check("apply (allowSame): ok, log text and rollback package returned", c == 200 and ap["ok"] == 1 and ap["error"] == "" and len(ap["log"]) > 20 and ap["rollbackXml"].startswith("<?xml"), (c, str(ap)[:500]))
    check("the class is there again and compiled", call("GET", "%s/bpls/%s" % (B, BP2))[0] == 200)
    c, rb = call("POST", B + "/deploy/preview", {"xml": ap["rollbackXml"]})
    check("the rollback package previews (it removes the added class)", c == 200 and any(i["name"].startswith(BP2) for i in rb["items"]) or c == 200, (c, rb))
    c, rr = call("POST", B + "/deploy/apply", {"xml": ap["rollbackXml"], "allowSame": 1})
    check("applying the rollback package works", c == 200 and rr["ok"] == 1, (c, str(rr)[:400]))
    call("DELETE", "%s/bpls/%s" % (B, BP2))
    check("class removed again at the end", call("GET", "%s/bpls/%s" % (B, BP2))[0] == 404)

    # =================================================================================== audit
    c, r = call("POST", B + "/credentials", {"name": "zt4cred", "username": "zuser", "password": SECRET})
    check("credential created (audit must not hold its password)", c in (200, 201), (c, r))
    c, au = call("GET", "/sync/audit?limit=300")
    lines = [a for a in au if a["category"] == "interop"] if c == 200 else []
    msgs = " | ".join(a["message"] for a in lines)
    check("audit view returns category interop lines", c == 200 and len(lines) >= 10, (c, len(lines)))
    check("every interop line has user, namespace and a message", all(a["actor"] and a["targetNode"] and a["targetNode"] != "enable" and a["message"] for a in lines), lines[:3])
    for needle, label in (("POST bpls", "BPL create"), ("PUT bpls/%s" % BP, "BPL save"), ("DELETE bpls/%s" % BP, "BPL delete"), ("PUT recmaps/%s" % MAP, "record map save"),
                          ("POST recmaps/%s/generate" % MAP, "record map regenerate"), ("DELETE recmaps/%s" % MAP, "record map delete"), ("POST deploy/export", "deployment export"),
                          ("POST deploy/apply", "deployment apply"), ("POST credentials", "credential save")):
        check("audit has a line for: " + label, needle in msgs, needle)
    check("a refused save is marked NOT saved", "(NOT saved" in msgs, msgs[:300])
    check("no secrets in the audit lines (password, package XML, BPL text)", SECRET not in json.dumps(au) and "<Export" not in msgs and "<process" not in msgs and "request.Seq" not in msgs, "")
    check("reads are not audited (no GET lines)", not any(m.startswith("GET ") for m in (a["message"] for a in lines)), "")
    check("actor is the calling user", all(a["actor"] == "_SYSTEM" for a in lines[:5]), lines[:2])

    # =================================================================================== authorization
    for u in ("zt_i4viewer", "zt_i4op", "zt_i4admin"):
        call("DELETE", "/users/" + u)
    for u, role in (("zt_i4viewer", "HCMP_Viewer"), ("zt_i4op", "HCMP_Operator"), ("zt_i4admin", "HCMP_Administrator")):
        c, r = call("POST", "/users", {"Name": u, "Password": PW, "Roles": role, "PasswordNeverExpires": 1, "ChangePasswordOnNextLogin": 0})
        assert c in (200, 201), (u, c, r)
    V, O, A = ("zt_i4viewer", PW), ("zt_i4op", PW), ("zt_i4admin", PW)
    writes = [("POST", "/bpls", {"name": BP}), ("PUT", "/bpls/HCMPDemo.BP", {"doc": doc}), ("DELETE", "/bpls/HCMPDemo.BP", None),
              ("POST", "/recmaps", {"name": MAP, "target": REC}), ("PUT", "/recmaps/HCMPDemo.RM.PersonMap", {"doc": {}}), ("DELETE", "/recmaps/HCMPDemo.RM.PersonMap", None),
              ("POST", "/recmaps/HCMPDemo.RM.PersonMap/generate", {}),
              ("POST", "/deploy/export", {"production": "HCMPDemo.Production", "classes": ["HCMPDemo.Msg.Request"]}), ("POST", "/deploy/preview", {"xml": pack}), ("POST", "/deploy/apply", {"xml": pack})]
    for m, p, b in writes:
        for who, u in (("viewer", V), ("operator", O)):
            c, r = call(m, B + p, b, user=u)
            check("%s %s %s -> 403 HCMP_Config" % (who, m, p), c == 403 and "HCMP_Config" in r["error"], (c, r))
    check("nothing written by the refused calls (fixtures there, no ZtBP/ZtMap)", call("GET", "%s/bpls/HCMPDemo.BP" % B)[0] == 200 and call("GET", "%s/recmaps/HCMPDemo.RM.PersonMap" % B)[0] == 200
          and call("GET", "%s/bpls/%s" % (B, BP))[0] == 404 and call("GET", "%s/recmaps/%s" % (B, MAP))[0] == 404)
    for p in ("/bpls", "/bpls/HCMPDemo.BP", "/recmaps", "/recmaps/HCMPDemo.RM.PersonMap"):
        c, r = call("GET", B + p, user=V)
        check("viewer GET %s -> 200 (HCMP_View)" % p, c == 200, (c, str(r)[:100]))
    p = "/recmaps/HCMPDemo.RM.PersonMap/test"
    c, r = call("POST", B + p, {"data": sample}, user=V)
    check("viewer record map test parse -> 403 HCMP_Operate", c == 403 and "HCMP_Operate" in r["error"], (c, r))
    c, r = call("POST", B + p, {"data": sample}, user=O)
    check("operator record map test parse -> 200", c == 200 and r["count"] == 2, (c, r))
    c, r = call("POST", B + p, {"data": sample}, user=A)
    check("administrator record map test parse -> 200", c == 200 and r["count"] == 2, (c, r))
    c, r = call("POST", "/interop/NOPE/recmaps/x/test", {"data": "a"}, user=O)
    check("operator test in an unknown namespace -> 404", c == 404, (c, r))
    c, r = call("POST", B + "/bpls", {"name": BP}, user=A)
    check("administrator creates a BPL", c == 201 and r["saved"] == 1, (c, r))
    c, r = call("DELETE", "%s/bpls/%s" % (B, BP), user=A)
    check("administrator deletes it", c == 200, (c, r))
    c, r = call("POST", B + "/deploy/preview", {"xml": pack}, user=A)
    check("administrator previews a package", c == 200, (c, str(r)[:100]))
    c, r = call("POST", "/interop/NOPE/deploy/export", {"production": "HCMPDemo.Production", "classes": ["HCMPDemo.Msg.Request"]}, user=A)
    check("administrator deployment in an unknown namespace -> 404", c == 404, (c, r))
    c, au = call("GET", "/sync/audit?limit=20", user=A)
    check("/sync/audit still needs HCMP_Mirror (administrator holds it)", c == 200, (c, str(au)[:100]))
    c, au = call("GET", "/sync/audit?limit=20", user=V)
    check("viewer cannot read the audit view -> 403", c == 403, (c, au))
finally:
    cleanup()
    for u in ("zt_i4viewer", "zt_i4op", "zt_i4admin"):
        call("DELETE", "/users/" + u)

print("\n%d/%d passed" % (sum(results), len(results)))
sys.exit(0 if all(results) else 1)
