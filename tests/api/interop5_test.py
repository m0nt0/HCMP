"""M18 phase 5 (EDI schemas, DICOM, Publish/Subscribe, workflow, service registry, HCMP audit log) API tests against tests/fixtures/HCMPDemo.
Usage: HCMP_CONTAINER=hcmp-interop bash tests/fixtures/load-interop-demo.sh
       HCMP_BASE=http://localhost:52786/api/hcmp python3 -I tests/api/interop5_test.py
Creates and deletes: the HL7 category ZT25 (tests/fixtures/zt-schema.xml), the DICOM association ZT5SCU->ZT5SCP, the PubSub domain zt5dom,
the workflow roles/users zt5role/zt5u1/zt5u2 (+ their tasks), the registry service zt5svc, and the users zt_i5viewer/op/admin.
Message fixtures (an HL7 and a DICOM message) are made with HCMPDemo.Util.MakeHL7/MakeDicom through docker exec."""
import json, os, subprocess, sys
from urllib.parse import quote
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from api import call

NS, PW = "HCMPDEMO", "Zt-Interop5-123"
B = "/interop/" + NS
CONTAINER = os.environ.get("HCMP_CONTAINER", "hcmp-interop")
HERE = os.path.dirname(os.path.abspath(__file__))
XML = open(os.path.join(HERE, "..", "fixtures", "zt-schema.xml")).read()
AID = quote("ZT5SCU||ZT5SCP", safe="")
SID = quote("zt5svc||zt5dom||1.0", safe="")
results = []


def check(label, cond, detail=""):
    results.append(bool(cond))
    print(("PASS " if cond else "FAIL ") + label + ("" if cond else "  -> " + str(detail)[:600]))


def fixture(expr):
    out = subprocess.run(["docker", "exec", "-i", CONTAINER, "iris", "session", "iris", "-U", NS], input='write "ID:"_%s,!\nhalt\n' % expr,
                         capture_output=True, text=True, timeout=60).stdout
    return next((l.split("ID:", 1)[1].strip() for l in out.splitlines() if l.startswith("ID:")), "")


def cleanup():
    call("DELETE", B + "/schemas/HL7/ZT25")
    call("DELETE", B + "/dicom/associations/" + AID)
    call("DELETE", B + "/pubsub/domains/zt5dom")
    c, tasks = call("GET", B + "/workflow/tasks")
    for t in (tasks if c == 200 else []):
        if t["role"] == "zt5role":
            call("DELETE", "%s/workflow/tasks/%s" % (B, t["id"]))
    call("DELETE", B + "/workflow/roles/zt5role")
    for u in ("zt5u1", "zt5u2"):
        call("DELETE", B + "/workflow/users/" + u)
    call("DELETE", B + "/registry/services/" + SID)


def field(doc, n):
    return next((f for f in doc["fields"] if f["n"] == n), {})


cleanup()
_c, _a = call("GET", "/audit-log?pageSize=1")
BASE_ID = int(_a["rows"][0]["id"]) if _c == 200 and _a["rows"] else 0  # audit lines of this run have a higher id
try:
    # =================================================================================== EDI schemas: browse
    c, s = call("GET", B + "/schemas")
    by = {x["standard"]: {k["name"]: k for k in x["categories"]} for x in s} if c == 200 else {}
    check("schemas: HL7, X12 and ASTM with their categories", c == 200 and "2.5" in by.get("HL7", {}) and "HIPAA_5010" in by.get("X12", {}) and "E1394" in by.get("ASTM", {}), (c, str(s)[:200]))
    check("standard categories are flagged standard", by["HL7"]["2.5"]["standard"] == 1 and by["X12"]["HIPAA_5010"]["standard"] == 1, by["HL7"]["2.5"])
    c, cat = call("GET", B + "/schemas/HL7/2.5")
    check("HL7 2.5: message types, structures, segments, data structures",
          c == 200 and any(x["name"] == "ADT_A01" for x in cat["messageTypes"]) and any(x["name"] == "ADT_A01" for x in cat["structures"])
          and any(x["name"] == "PID" for x in cat["segments"]) and any(x["name"] == "CX" for x in cat["dataStructures"]), (c, str(cat)[:200]))
    check("HL7 2.5 sizes are plausible", len(cat["messageTypes"]) > 300 and len(cat["segments"]) > 100, (len(cat["messageTypes"]), len(cat["segments"])))
    c, st = call("GET", B + "/schemas/HL7/2.5/structures/ADT_A01")
    names = [i["name"] for i in st["items"]] if c == 200 else []
    check("ADT_A01 structure tree starts MSH, EVN, PID", names[:4] == ["MSH", "SFT", "EVN", "PID"] and st["items"][1]["optional"] == 1 and st["items"][1]["repeating"] == 1, (c, names[:5]))
    check("ADT_A01 has groups with children (PR1 group, IN1 group)", any(i.get("children") for i in st["items"]), names)
    c, st4 = call("GET", B + "/schemas/HL7/2.5/structures/ADT_A04")
    check("a message type (ADT_A04) resolves to its structure", c == 200 and [i["name"] for i in st4["items"]][:1] == ["MSH"], (c, str(st4)[:150]))
    c, pid = call("GET", B + "/schemas/HL7/2.5/segments/PID")
    check("PID segment fields: PID-5 PatientName XPN required",
          c == 200 and field(pid, 5)["name"] == "PatientName" and field(pid, 5)["type"] == "XPN" and field(pid, 5)["required"] == "R" and field(pid, 5)["repeating"] == 1, (c, field(pid, 5)))
    check("PID-8 carries its allowed values", "M" in field(pid, 8)["values"].split(","), field(pid, 8))
    check("PID-3 type CX is a structure", field(pid, 3)["typeIsStructure"] == 1, field(pid, 3))
    c, cx = call("GET", B + "/schemas/HL7/2.5/datastructures/CX")
    check("data structure CX has components (ID Number first)", c == 200 and cx["fields"][0]["description"] == "ID Number" and len(cx["fields"]) >= 5, (c, str(cx)[:150]))
    c, x = call("GET", B + "/schemas/X12/HIPAA_5010")
    check("X12 HIPAA_5010 lists document structures (270)", c == 200 and any(i["name"] == "270" for i in x["structures"]) and x["messageTypes"] == [], (c, str(x)[:150]))
    c, x = call("GET", B + "/schemas/X12/HIPAA_5010/structures/270")
    check("X12 270 tree has loops", c == 200 and any(i.get("children") for i in x["items"]), (c, str(x)[:150]))
    c, x = call("GET", B + "/schemas/X12/HIPAA_5010/segments/NM1")
    check("X12 NM1 segment fields", c == 200 and field(x, 1)["description"] == "Entity Identifier Code", (c, str(x)[:150]))
    c, x = call("GET", B + "/schemas/X12/HIPAA_5010/datastructures/C040")
    check("X12 composite C040 components", c == 200 and len(x["fields"]) >= 2, (c, str(x)[:150]))
    c, x = call("GET", B + "/schemas/ASTM/E1394/structures/P")
    check("ASTM E1394 structure P", c == 200 and x["items"][0]["name"] == "H", (c, str(x)[:150]))
    c, x = call("GET", B + "/schemas/ASTM/E1394/segments/P")
    check("ASTM segment P fields", c == 200 and len(x["fields"]) > 5, (c, str(x)[:150]))
    for label, p in (("unknown standard", "/schemas/FOO/2.5"), ("unknown category", "/schemas/HL7/nope"), ("unknown structure", "/schemas/HL7/2.5/structures/NOPE_X1"),
                     ("unknown segment", "/schemas/HL7/2.5/segments/ZQZ"), ("unknown data structure", "/schemas/HL7/2.5/datastructures/ZQZ"),
                     ("junk in a name", "/schemas/HL7/2.5/segments/P%22D")):
        c, r = call("GET", B + p)
        check("%s -> 404" % label, c == 404, (c, r))
    c, r = call("GET", "/interop/NOPE/schemas")
    check("unknown namespace -> 404", c == 404, (c, r))

    # =================================================================================== EDI schemas: import / delete custom
    c, r = call("POST", B + "/schemas/HL7/import", {"xml": XML})
    check("import the custom schema ZT25 -> 201", c == 201 and r["imported"] == "ZT25", (c, r))
    c, cat = call("GET", B + "/schemas/HL7/ZT25")
    check("ZT25: custom, based on 2.5, with its message type, structure and segment",
          c == 200 and cat["isStandard"] == 0 and cat["base"] == "2.5" and any(x["name"] == "ZTX_A01" for x in cat["messageTypes"]) and any(x["name"] == "ZTADT" for x in cat["structures"])
          and any(x["name"] == "ZZZ" for x in cat["segments"]), (c, str(cat)[:300]))
    c, st = call("GET", B + "/schemas/HL7/ZT25/structures/ZTADT")
    check("ZTADT: MSH EVN PID ZZZ(optional) PV1", c == 200 and [i["name"] for i in st["items"]] == ["MSH", "EVN", "PID", "ZZZ", "PV1"] and st["items"][3]["optional"] == 1, (c, str(st)[:200]))
    c, z = call("GET", B + "/schemas/HL7/ZT25/segments/ZZZ")
    check("ZZZ segment fields NoteText, NoteAuthor", c == 200 and [f["name"] for f in z["fields"]] == ["NoteText", "NoteAuthor"], (c, z))
    c, r = call("POST", B + "/schemas/HL7/import", {"xml": XML})
    check("importing again replaces the category", c == 201, (c, r))
    c, l = call("GET", B + "/schemas")
    check("ZT25 listed as custom", c == 200 and any(k["name"] == "ZT25" and not k["standard"] for x in l if x["standard"] == "HL7" for k in x["categories"]), (c, ""))
    c, r = call("POST", B + "/schemas/HL7/import", {"xml": "<not a schema"})
    check("import of broken XML -> 400", c == 400, (c, r))
    c, r = call("POST", B + "/schemas/HL7/import", {"xml": "  "})
    check("import of empty text -> 400", c == 400, (c, r))
    c, r = call("POST", B + "/schemas/FOO/import", {"xml": XML})
    check("import into an unknown standard -> 404", c == 404, (c, r))
    c, r = call("DELETE", B + "/schemas/HL7/2.5")
    check("deleting a standard category is refused (400)", c == 400 and "standard" in str(r), (c, r))
    c, r = call("DELETE", B + "/schemas/HL7/NOPE")
    check("deleting an unknown category -> 404", c == 404, (c, r))
    c, r = call("DELETE", B + "/schemas/HL7/ZT25")
    check("delete the custom category -> 200", c == 200 and r["deleted"] == "ZT25", (c, r))
    c, r = call("GET", B + "/schemas/HL7/ZT25")
    check("the category is gone -> 404", c == 404, (c, r))
    c, r = call("GET", B + "/schemas/HL7/2.5")
    check("the standard 2.5 is untouched", c == 200, (c, r))

    # =================================================================================== HL7 rendering
    TEXT = "MSH|^~\\&|APP|FAC|EHR|HOSP|20261123101500||ADT^A01|C1|P|2.5\rEVN|A01|20261123101500\rPID|1||777^^^HOSP^MR||ROE^JANE||19700203|F\rPV1|1|I\rZZZ|extra"
    c, r = call("POST", B + "/schemas/render", {"text": TEXT})
    segs = {s_["name"]: s_ for s_ in r["segments"]} if c == 200 else {}
    check("render: DocType guessed from MSH-9 and MSH-12 (2.5:ADT_A01), 5 segments", c == 200 and r["docType"] == "2.5:ADT_A01" and r["segmentCount"] == 5 and list(segs) == ["MSH", "EVN", "PID", "PV1", "ZZZ"], (c, str(r)[:200]))
    pid5 = next((f for f in segs["PID"]["fields"] if f["n"] == 5), {})
    check("render: PID-5 has name, description, type, usage and value", pid5.get("name") == "PatientName" and pid5.get("description") == "Patient Name" and pid5.get("type") == "XPN" and pid5.get("required") == "R" and pid5.get("value") == "ROE^JANE", pid5)
    check("render: MSH-9 MessageType", next((f for f in segs["MSH"]["fields"] if f["n"] == 9), {}).get("name") == "MessageType", segs["MSH"]["fields"][:3])
    check("render: a segment outside the structure is flagged (ZZZ), others are not", segs["ZZZ"]["inStructure"] == 0 and segs["PID"]["inStructure"] == 1, (segs["ZZZ"]["inStructure"], segs["PID"]["inStructure"]))
    c, r = call("POST", B + "/schemas/render", {"text": TEXT, "docType": "2.5:ADT_A04"})
    check("render with an explicit DocType uses it", c == 200 and r["docType"] == "2.5:ADT_A04", (c, str(r)[:100]))
    c, r = call("POST", B + "/schemas/render", {"text": "not hl7 at all"})
    check("render of non-HL7 text -> 400", c == 400, (c, r))
    c, r = call("POST", B + "/schemas/render", {"text": ""})
    check("render of empty text -> 400", c == 400, (c, r))
    hid = fixture("##class(HCMPDemo.Util).MakeHL7()")
    check("fixture: HL7 message made", hid.isdigit(), hid)
    c, m = call("GET", "%s/messages/%s" % (B, hid))
    h7 = (m or {}).get("body", {}).get("hl7") if c == 200 else None
    check("Message Viewer: an HL7 body carries the segment view", c == 200 and h7 and h7["docType"] == "2.5:ADT_A01" and [s_["name"] for s_ in h7["segments"]] == ["MSH", "EVN", "PID", "PV1", "ZZZ"], (c, str(h7)[:200]))
    if h7:
        p5 = next((f for f in h7["segments"][2]["fields"] if f["n"] == 5), {})
        check("Message Viewer HL7: PID-5 DOE^JOHN^Q with its tooltip data", p5.get("value") == "DOE^JOHN^Q" and p5.get("description") == "Patient Name" and p5.get("name") == "PatientName", p5)
        check("Message Viewer HL7: ZZZ flagged not in structure", h7["segments"][4]["inStructure"] == 0, h7["segments"][4])
    sus = fixture('##class(HCMPDemo.Util).MakeSuspended("zt5 plain")')
    c, m = call("GET", "%s/messages/%s" % (B, sus))
    check("a non-HL7 body has no hl7/dicom view", c == 200 and "hl7" not in m["body"] and "dicom" not in m["body"], (c, list(m["body"])))
    call("POST", "%s/suspended/%s/discard" % (B, sus), {})

    # =================================================================================== DICOM
    c, l = call("GET", B + "/dicom/associations")
    check("DICOM association list -> 200 (array)", c == 200 and isinstance(l, list), (c, l))
    c, r = call("POST", B + "/dicom/associations", {"callingAET": "ZT5SCU", "calledAET": "ZT5SCP", "name": "zt5", "description": "test",
                                                   "contexts": [{"abstractSyntax": "1.2.840.10008.5.1.4.1.1.2", "transferSyntaxes": ["1.2.840.10008.1.2", "1.2.840.10008.1.2.1"]}]})
    check("create an association context -> 201 with its contexts", c == 201 and r["id"] == "ZT5SCU||ZT5SCP" and r["contexts"][0]["transferSyntaxes"] == ["1.2.840.10008.1.2", "1.2.840.10008.1.2.1"], (c, r))
    c, r = call("POST", B + "/dicom/associations", {"callingAET": "ZT5SCU", "calledAET": "ZT5SCP"})
    check("the same AE pair again -> 400 already exists", c == 400 and "already exists" in str(r), (c, r))
    c, r = call("POST", B + "/dicom/associations", {"callingAET": "", "calledAET": "X"})
    check("an empty AE title -> 400", c == 400, (c, r))
    c, r = call("POST", B + "/dicom/associations", {"callingAET": "A" * 17, "calledAET": "X"})
    check("an AE title over 16 characters -> 400", c == 400, (c, r))
    c, r = call("PUT", B + "/dicom/associations/" + AID, {"description": "changed", "contexts": [{"abstractSyntax": "1.2.840.10008.5.1.4.1.1.4", "transferSyntaxes": "1.2.840.10008.1.2"}]})
    check("edit: description and contexts (transfer syntax as a string)", c == 200 and r["description"] == "changed" and r["contexts"][0]["abstractSyntax"] == "1.2.840.10008.5.1.4.1.1.4" and r["contexts"][0]["transferSyntaxes"] == ["1.2.840.10008.1.2"], (c, r))
    c, r = call("PUT", B + "/dicom/associations/" + AID, {"callingAET": "OTHER"})
    check("the AE titles are the key: an edit does not change them", c == 200 and r["callingAET"] == "ZT5SCU", (c, r))
    c, l = call("GET", B + "/dicom/associations")
    check("the list shows it", any(a["id"] == "ZT5SCU||ZT5SCP" for a in l), l)
    c, r = call("PUT", B + "/dicom/associations/" + quote("NO||SUCH", safe=""), {})
    check("edit of an unknown context -> 404", c == 404, (c, r))
    did = fixture("##class(HCMPDemo.Util).MakeDicom()")
    check("fixture: DICOM message made", did.isdigit(), did)
    c, m = call("GET", "%s/messages/%s" % (B, did))
    dc = (m or {}).get("body", {}).get("dicom") if c == 200 else None
    els = {e["name"]: e for e in dc["dataSet"]} if dc else {}
    check("Message Viewer: a DICOM body carries its dataset (PatientName, PatientID)", c == 200 and dc and els.get("PatientName", {}).get("value") == "DOE^JOHN" and els.get("PatientID", {}).get("value") == "12345", (c, str(dc)[:250]))
    check("DICOM elements have tag and VR", els.get("PatientName", {}).get("tag") == "(0010,0010)" and els.get("PatientName", {}).get("vr") == "PN", els)
    check("a DICOM body has no hl7 view", c == 200 and "hl7" not in m["body"], list(m["body"]))
    c, r = call("DELETE", B + "/dicom/associations/" + AID)
    check("delete the association context", c == 200, (c, r))
    c, r = call("DELETE", B + "/dicom/associations/" + AID)
    check("delete it again -> 404", c == 404, (c, r))

    # =================================================================================== Publish / Subscribe
    DB = B + "/pubsub/domains"
    c, r = call("POST", DB, {"name": "zt5dom", "description": "zt domain"})
    check("create a PubSub domain -> 201", c == 201 and r["name"] == "zt5dom", (c, r))
    c, r = call("POST", DB, {"name": "zt5dom"})
    check("same domain again -> 400", c == 400 and "already exists" in str(r), (c, r))
    c, r = call("POST", DB, {"name": " "})
    check("empty domain name -> 400", c == 400, (c, r))
    c, r = call("POST", DB + "/zt5dom/subscribers", {"name": "zt5sub", "target": "FileOut", "address": "addr1"})
    check("add a subscriber -> 201", c == 201, (c, r))
    c, r = call("POST", DB + "/zt5dom/subscribers", {"name": "zt5sub"})
    check("same subscriber again -> 400", c == 400, (c, r))
    c, r = call("POST", DB + "/zt5dom/subscribers/zt5sub/subscriptions", {"topic": "lab/*"})
    check("add a subscription (topic) -> 201", c == 201 and r["topic"] == "lab/*", (c, r))
    c, r = call("POST", DB + "/zt5dom/subscribers/zt5sub/subscriptions", {"topic": "rad"})
    check("add a second topic -> 201", c == 201, (c, r))
    c, r = call("POST", DB + "/zt5dom/subscribers/zt5sub/subscriptions", {"topic": " "})
    check("empty topic -> 400", c == 400, (c, r))
    c, r = call("POST", DB + "/zt5dom/subscribers/nobody/subscriptions", {"topic": "x"})
    check("topic for an unknown subscriber -> 404", c == 404, (c, r))
    c, l = call("GET", DB)
    d = next((x for x in l if x["name"] == "zt5dom"), {})
    check("domain list counts 1 subscriber, 2 subscriptions", d.get("subscribers") == 1 and d.get("subscriptions") == 2 and d.get("description") == "zt domain", d)
    c, r = call("GET", DB + "/zt5dom")
    check("domain detail: subscriber with its topics, and the topic list",
          c == 200 and r["subscribers"][0]["name"] == "zt5sub" and r["subscribers"][0]["target"] == "FileOut" and sorted(t.lower() for t in r["subscribers"][0]["topics"]) == ["lab/*", "rad"]
          and len(r["topics"]) == 2, (c, str(r)[:300]))
    c, r = call("PUT", DB + "/zt5dom", {"description": "new text"})
    check("edit the domain description", c == 200 and call("GET", DB + "/zt5dom")[1]["description"] == "new text", (c, r))
    c, r = call("PUT", DB + "/zt5dom/subscribers/zt5sub", {"target": "Other"})
    check("edit the subscriber target", c == 200 and call("GET", DB + "/zt5dom")[1]["subscribers"][0]["target"] == "Other", (c, r))
    c, r = call("DELETE", DB + "/zt5dom/subscribers/zt5sub/subscriptions?topic=rad")
    check("delete a subscription (case-insensitive topic)", c == 200 and len(call("GET", DB + "/zt5dom")[1]["subscribers"][0]["topics"]) == 1, (c, r))
    c, r = call("DELETE", DB + "/zt5dom/subscribers/zt5sub/subscriptions?topic=nope")
    check("delete an unknown subscription -> 404", c == 404, (c, r))
    c, r = call("GET", DB + "/nodom")
    check("unknown domain -> 404", c == 404, (c, r))
    c, r = call("PUT", DB + "/nodom", {})
    check("edit of an unknown domain -> 404", c == 404, (c, r))
    c, r = call("DELETE", DB + "/zt5dom/subscribers/zt5sub")
    check("delete the subscriber", c == 200, (c, r))
    c, r = call("DELETE", DB + "/zt5dom/subscribers/zt5sub")
    check("delete it again -> 404", c == 404, (c, r))
    c, r = call("DELETE", DB + "/zt5dom")
    check("delete the domain", c == 200 and call("GET", DB + "/zt5dom")[0] == 404, (c, r))

    # =================================================================================== workflow
    W = B + "/workflow"
    c, r = call("POST", W + "/users", {"name": "zt5u1", "fullName": "Zt One"})
    check("create workflow user -> 201", c == 201, (c, r))
    c, r = call("POST", W + "/users", {"name": "zt5u2", "fullName": "Zt Two"})
    c, r = call("POST", W + "/users", {"name": "zt5u1"})
    check("duplicate workflow user -> 400", c == 400 and "already exists" in str(r), (c, r))
    c, r = call("PUT", W + "/users/zt5u2", {"fullName": "Zt Deux", "isActive": 0})
    c, us = call("GET", W + "/users")
    u2 = next((u for u in us if u["name"] == "zt5u2"), {})
    check("edit user: full name and inactive", u2.get("fullName") == "Zt Deux" and u2.get("isActive") == 0, u2)
    c, r = call("PUT", W + "/users/zt5u2", {"isActive": 1})
    c, r = call("POST", W + "/roles", {"name": "zt5role", "description": "r", "capacity": 3})
    check("create role -> 201", c == 201, (c, r))
    c, r = call("POST", W + "/roles", {"name": "zt5role"})
    check("duplicate role -> 400", c == 400, (c, r))
    c, r = call("POST", W + "/roles/zt5role/members", {"user": "zt5u1", "ranking": 1, "title": "lead"})
    check("add member -> 201", c == 201, (c, r))
    c, r = call("POST", W + "/roles/zt5role/members", {"user": "zt5u2"})
    c, r = call("POST", W + "/roles/zt5role/members", {"user": "nobody"})
    check("member that is not a workflow user -> 404", c == 404, (c, r))
    c, r = call("POST", W + "/roles/norole/members", {"user": "zt5u1"})
    check("member of an unknown role -> 404", c == 404, (c, r))
    c, rl = call("GET", W + "/roles")
    ro = next((x for x in rl if x["name"] == "zt5role"), {})
    check("role list: capacity, members with ranking and title", ro.get("capacity") == 3 and [(m["user"], m["ranking"], m["title"]) for m in ro.get("members", [])] == [("zt5u1", 1, "lead"), ("zt5u2", 3, "")], ro)
    c, us = call("GET", W + "/users")
    check("user list shows the role", next((u for u in us if u["name"] == "zt5u1"), {}).get("roles") == ["zt5role"], us)
    c, r = call("PUT", W + "/roles/zt5role", {"description": "r2", "capacity": 5})
    c, rl = call("GET", W + "/roles")
    check("edit role", next((x for x in rl if x["name"] == "zt5role"), {}).get("description") == "r2", rl)
    c, r = call("PUT", W + "/roles/norole", {})
    check("edit of an unknown role -> 404", c == 404, (c, r))
    c, r = call("POST", W + "/tasks", {"role": "zt5role", "subject": "Review", "message": "please look", "actions": "Approve,Reject", "priority": 2})
    check("create a task for the role -> 201", c == 201 and r["id"], (c, r))
    tid = r.get("id")
    c, r = call("POST", W + "/tasks", {"role": "nope", "subject": "x"})
    check("task for an unknown role -> 404", c == 404, (c, r))
    c, tl = call("GET", W + "/tasks?role=zt5role&complete=0")
    t = next((x for x in tl if str(x["id"]) == str(tid)), {})
    check("task list: subject, role, actions, open and unassigned", t.get("subject") == "Review" and t.get("role") == "zt5role" and t.get("actions") == "Approve,Reject" and t.get("complete") == 0 and t.get("assignedTo") == "", t)
    c, wl = call("GET", W + "/worklist?user=zt5u1")
    check("worklist: the open role task is available to a member, nothing assigned", c == 200 and any(str(x["id"]) == str(tid) for x in wl["available"]) and wl["assigned"] == [], (c, str(wl)[:200]))
    c, r = call("GET", W + "/worklist?user=nobody")
    check("worklist of an unknown user -> 404", c == 404, (c, r))
    c, r = call("POST", "%s/worklist/%s/take" % (W, tid), {"user": "zt5u1"})
    check("take the task -> 200", c == 200, (c, r))
    c, wl = call("GET", W + "/worklist?user=zt5u1")
    check("it moved to 'assigned'", any(str(x["id"]) == str(tid) for x in wl["assigned"]) and not any(str(x["id"]) == str(tid) for x in wl["available"]), str(wl)[:200])
    c, wl2 = call("GET", W + "/worklist?user=zt5u2")
    check("and is gone from the other member's open list", not any(str(x["id"]) == str(tid) for x in wl2["available"]), str(wl2)[:200])
    c, r = call("POST", "%s/worklist/%s/take" % (W, tid), {"user": "zt5u2"})
    check("another user cannot take an assigned task -> 400", c == 400 and "assigned to zt5u1" in str(r), (c, r))
    c, r = call("POST", "%s/worklist/%s/release" % (W, tid), {"user": "zt5u2"})
    check("release by a user who does not hold it -> 400", c == 400, (c, r))
    c, r = call("POST", "%s/worklist/%s/release" % (W, tid), {"user": "zt5u1"})
    check("release -> 200, open again", c == 200 and any(str(x["id"]) == str(tid) for x in call("GET", W + "/worklist?user=zt5u2")[1]["available"]), (c, r))
    c, r = call("POST", "%s/worklist/%s/take" % (W, tid), {"user": "zt5u2"})
    c, r = call("POST", "%s/worklist/%s/complete" % (W, tid), {"user": "zt5u2", "action": "Bogus"})
    check("complete with an action the task does not offer -> 400", c == 400 and "Approve" in str(r), (c, r))
    c, r = call("POST", "%s/worklist/%s/complete" % (W, tid), {"user": "zt5u1", "action": "Approve"})
    check("complete by a user who does not hold it -> 400", c == 400, (c, r))
    c, r = call("POST", "%s/worklist/%s/complete" % (W, tid), {"user": "zt5u2", "action": "Approve"})
    check("complete with Approve -> 200", c == 200, (c, r))
    c, tl = call("GET", W + "/tasks?role=zt5role")
    t = next((x for x in tl if str(x["id"]) == str(tid)), {})
    check("the task is complete with its action", t.get("complete") == 1 and t.get("action") == "Approve" and t.get("completed"), t)
    c, r = call("POST", "%s/worklist/%s/take" % (W, tid), {"user": "zt5u1"})
    check("a completed task cannot be taken -> 400", c == 400 and "complete" in str(r), (c, r))
    c, r = call("POST", "%s/worklist/99999/take" % W, {"user": "zt5u1"})
    check("unknown task -> 404", c == 404, (c, r))
    c, r = call("POST", "%s/worklist/%s/zap" % (W, tid), {"user": "zt5u1"})
    check("unknown task operation -> 400/404", c in (400, 404), (c, r))
    c, r = call("POST", W + "/tasks", {"role": "zt5role", "subject": "Direct", "user": "zt5u1", "actions": "OK"})
    tid2 = r.get("id")
    check("task created with a direct assignment", c == 201 and call("GET", W + "/worklist?user=zt5u1")[1]["assigned"][0]["subject"] == "Direct", (c, r))
    c, r = call("DELETE", W + "/roles/zt5role")
    check("a role with an open task cannot be deleted -> 400", c == 400 and "open task" in str(r), (c, r))
    c, r = call("DELETE", "%s/tasks/%s" % (W, tid2))
    check("delete a task", c == 200, (c, r))
    c, r = call("DELETE", "%s/tasks/%s" % (W, tid2))
    check("delete it again -> 404", c == 404, (c, r))
    call("DELETE", "%s/tasks/%s" % (W, tid))
    c, r = call("DELETE", W + "/roles/zt5role/members/zt5u2")
    check("remove a member", c == 200, (c, r))
    c, r = call("DELETE", W + "/roles/zt5role/members/zt5u2")
    check("remove it again -> 404", c == 404, (c, r))
    c, r = call("DELETE", W + "/roles/zt5role")
    check("delete the role", c == 200, (c, r))
    c, r = call("DELETE", W + "/roles/zt5role")
    check("delete it again -> 404", c == 404, (c, r))
    c, r = call("DELETE", W + "/users/zt5u1")
    check("delete a workflow user", c == 200, (c, r))
    c, r = call("DELETE", W + "/users/zt5u2")
    c, r = call("DELETE", W + "/users/zt5u1")
    check("delete it again -> 404", c == 404, (c, r))

    # =================================================================================== service registry
    R = B + "/registry/services"
    c, r = call("POST", R, {"name": "zt5svc", "domain": "zt5dom", "version": "1.0", "endpoint": "http://example.invalid/api", "protocol": "REST", "stage": "Development",
                            "description": "d", "responseStyle": "Sync", "topics": ["a", "b"], "attributes": [{"name": "owner", "value": "me"}]})
    check("create a registry service -> 201 with its detail", c == 201 and r["id"] == "zt5svc||zt5dom||1.0" and r["stage"] == "Development" and r["topics"] == ["a", "b"] and r["attributes"] == [{"name": "owner", "value": "me"}], (c, r))
    c, r = call("POST", R, {"name": "zt5svc", "domain": "zt5dom", "version": "1.0"})
    check("same key again -> 400", c == 400 and "already exists" in str(r), (c, r))
    c, r = call("POST", R, {"name": "x", "domain": "", "version": "1"})
    check("missing domain -> 400", c == 400, (c, r))
    c, r = call("POST", R, {"name": "zt5bad", "domain": "d", "version": "1", "stage": "Bogus"})
    check("invalid stage -> 400", c == 400 and "Stage" in str(r) and call("GET", R + "/" + quote("zt5bad||d||1", safe=""))[0] == 404, (c, r))
    c, l = call("GET", R)
    row = next((x for x in l["rows"] if x["id"] == "zt5svc||zt5dom||1.0"), {})
    check("list: the service with stage/protocol/endpoint, and the allowed stages", row.get("protocol") == "REST" and row.get("endpoint") == "http://example.invalid/api" and "Live" in l["stages"].split(","), (row, l.get("stages")))
    c, r = call("GET", R + "/" + SID)
    check("view: attributes, contacts, actions, files", c == 200 and r["responseStyle"] == "Sync" and r["contacts"] == [] and r["actions"] == [] and r["files"] == [], (c, r))
    c, r = call("PUT", R + "/" + SID, {"description": "d2", "stage": "Live", "topics": "x, y", "attributes": [{"name": "k", "value": "v"}, {"name": "", "value": "dropped"}]})
    check("edit: description, stage, topics (csv), attributes replaced (empty names dropped)", c == 200 and r["description"] == "d2" and r["stage"] == "Live" and r["topics"] == ["x", "y"] and r["attributes"] == [{"name": "k", "value": "v"}], (c, r))
    c, r = call("PUT", R + "/" + SID, {"stage": "Bogus"})
    check("edit with an invalid stage -> 400", c == 400, (c, r))
    c, r = call("PUT", R + "/" + SID, {"responseStyle": "Bogus"})
    check("edit with an invalid response style -> 400", c == 400, (c, r))
    c, r = call("GET", R + "/" + quote("no||such||1", safe=""))
    check("view of an unknown service -> 404", c == 404, (c, r))
    c, r = call("PUT", R + "/" + quote("no||such||1", safe=""), {})
    check("edit of an unknown service -> 404", c == 404, (c, r))
    c, r = call("DELETE", R + "/" + SID)
    check("delete the service", c == 200 and call("GET", R + "/" + SID)[0] == 404, (c, r))
    c, r = call("DELETE", R + "/" + SID)
    check("delete it again -> 404", c == 404, (c, r))

    # =================================================================================== HCMP audit log
    c, au = call("GET", "/audit-log?pageSize=200")
    check("audit log: paged envelope with rows and categories", c == 200 and {"total", "page", "pageSize", "rows", "categories"} <= set(au), (c, str(au)[:200]))
    mine = [a for a in au["rows"] if int(a["id"]) > BASE_ID]
    msgs = "\n".join(a["message"] for a in mine)
    for needle in ("POST schemas/HL7/import", "DELETE schemas/HL7/ZT25", "POST dicom/associations", "PUT dicom/associations/ZT5SCU||ZT5SCP", "POST pubsub/domains", "POST pubsub/domains/zt5dom/subscribers",
                   "DELETE pubsub/domains/zt5dom", "POST workflow/roles", "POST workflow/users", "POST workflow/tasks", "/take", "/complete", "DELETE workflow/roles/zt5role",
                   "POST registry/services", "PUT registry/services/zt5svc||zt5dom||1.0", "DELETE registry/services/zt5svc||zt5dom||1.0"):
        check("audit log has a line for: " + needle, needle in msgs, needle)
    check("audit lines: category interop, target = namespace, actor = the caller", all(a["category"].lower() == "interop" and a["target"] == NS and a["actor"] == "_SYSTEM" for a in mine if "zt5" in a["message"] or "ZT25" in a["message"]) and len(mine) > 30, (len(mine), mine[:2]))
    check("the read-only render POST is not audited", "schemas/render" not in msgs and not any(m.startswith("GET ") for m in msgs.split("\n")), "")
    check("no schema XML, task text or attribute values in the audit lines", "<Category" not in msgs and "please look" not in msgs and "dropped" not in msgs and "example.invalid" not in msgs, "")
    check("categories list includes interop", "interop" in [x.lower() for x in au["categories"]], au["categories"])
    c, f1 = call("GET", "/audit-log?category=interop&text=zt5role&pageSize=100")
    check("filter by category + text", c == 200 and f1["total"] > 0 and all("zt5role" in a["message"] for a in f1["rows"]), (c, f1["total"]))
    c, f2 = call("GET", "/audit-log?text=zt5svc&user=_SYSTEM&target=" + NS)
    check("filter by text + user + target", c == 200 and f2["total"] >= 2 and all(a["actor"] == "_SYSTEM" for a in f2["rows"]), (c, f2["total"]))
    c, f3 = call("GET", "/audit-log?user=no_such_user")
    check("filter by an unknown user -> empty", c == 200 and f3["total"] == 0 and f3["rows"] == [], (c, f3["total"]))
    c, f4 = call("GET", "/audit-log?category=settings&text=zt5svc")
    check("a category that does not match -> empty", c == 200 and f4["total"] == 0, (c, f4["total"]))
    first, last = au["rows"][0]["when"], au["rows"][-1]["when"]
    c, f5 = call("GET", "/audit-log?from=%s&to=%s&pageSize=200" % (last, first))
    check("filter by time range (from/to as ISO)", c == 200 and f5["total"] >= len(au["rows"]) - 1, (c, f5["total"], len(au["rows"])))
    c, f6 = call("GET", "/audit-log?from=2999-01-01T00:00:00Z")
    check("a range in the future -> empty", c == 200 and f6["total"] == 0, (c, f6["total"]))
    c, f7 = call("GET", "/audit-log?from=garbage")
    check("a bad time is ignored, not an error", c == 200, (c, str(f7)[:100]))
    c, p1 = call("GET", "/audit-log?pageSize=2&page=1")
    c, p2 = call("GET", "/audit-log?pageSize=2&page=2")
    check("paging: 2 rows per page, pages differ, newest first", len(p1["rows"]) == 2 and len(p2["rows"]) == 2 and p1["rows"][0]["id"] != p2["rows"][0]["id"] and int(p1["rows"][0]["id"]) > int(p2["rows"][0]["id"]) and p1["total"] == p2["total"], (p1["rows"], p2["rows"]))
    c, p3 = call("GET", "/audit-log?pageSize=9999")
    check("page size is clamped to 200", c == 200 and p3["pageSize"] == 200, (c, p3["pageSize"]))
    c, sa = call("GET", "/sync/audit?limit=5")
    check("/sync/audit (mirror page) still works", c == 200 and isinstance(sa, list), (c, str(sa)[:100]))

    # =================================================================================== authorization
    for u in ("zt_i5viewer", "zt_i5op", "zt_i5admin"):
        call("DELETE", "/users/" + u)
    for u, role in (("zt_i5viewer", "HCMP_Viewer"), ("zt_i5op", "HCMP_Operator"), ("zt_i5admin", "HCMP_Administrator")):
        c, r = call("POST", "/users", {"Name": u, "Password": PW, "Roles": role, "PasswordNeverExpires": 1, "ChangePasswordOnNextLogin": 0})
        assert c in (200, 201), (u, c, r)
    V, O, A = ("zt_i5viewer", PW), ("zt_i5op", PW), ("zt_i5admin", PW)
    call("POST", W + "/users", {"name": "zt5u1"})
    call("POST", W + "/roles", {"name": "zt5role"})
    call("POST", W + "/roles/zt5role/members", {"user": "zt5u1"})
    c, r = call("POST", W + "/tasks", {"role": "zt5role", "subject": "perm", "actions": "OK"})
    ptid = r.get("id")
    READS = [("/schemas", None), ("/schemas/HL7/2.5", None), ("/schemas/HL7/2.5/structures/ADT_A01", None), ("/dicom/associations", None), ("/pubsub/domains", None),
             ("/workflow/roles", None), ("/workflow/users", None), ("/registry/services", None)]
    for p, _ in READS:
        for who, nm in ((V, "viewer"), (O, "operator"), (A, "administrator")):
            c, r = call("GET", B + p, user=who)
            check("%s GET %s -> 200" % (nm, p), c == 200, (c, str(r)[:100]))
    for who, nm in ((V, "viewer"), (O, "operator"), (A, "administrator")):
        c, r = call("POST", B + "/schemas/render", {"text": TEXT}, user=who)
        check("%s POST schemas/render -> 200 (read-only, HCMP_View)" % nm, c == 200, (c, str(r)[:100]))
    # config writes: viewer and operator 403 naming HCMP_Config, administrator passes
    CFG = [("POST", "/schemas/HL7/import", {"xml": XML}), ("DELETE", "/schemas/HL7/ZT25", None),
           ("POST", "/dicom/associations", {"callingAET": "ZT5SCU", "calledAET": "ZT5SCP"}), ("PUT", "/dicom/associations/" + AID, {}), ("DELETE", "/dicom/associations/" + AID, None),
           ("POST", "/pubsub/domains", {"name": "zt5dom"}), ("PUT", "/pubsub/domains/zt5dom", {}), ("POST", "/pubsub/domains/zt5dom/subscribers", {"name": "s"}),
           ("POST", "/pubsub/domains/zt5dom/subscribers/s/subscriptions", {"topic": "t"}), ("DELETE", "/pubsub/domains/zt5dom", None),
           ("POST", "/workflow/roles", {"name": "zt5x"}), ("PUT", "/workflow/roles/zt5x", {}), ("DELETE", "/workflow/roles/zt5x", None),
           ("POST", "/workflow/roles/zt5role/members", {"user": "zt5u1"}), ("POST", "/workflow/users", {"name": "zt5x"}), ("DELETE", "/workflow/users/zt5x", None),
           ("POST", "/workflow/tasks", {"role": "zt5role", "subject": "x"}), ("DELETE", "/workflow/tasks/99999", None), ("GET", "/workflow/tasks", None),
           ("POST", "/registry/services", {"name": "zt5p", "domain": "d", "version": "1"}), ("PUT", "/registry/services/" + SID, {}), ("DELETE", "/registry/services/" + SID, None)]
    for m, p, b in CFG:
        for who, nm in ((V, "viewer"), (O, "operator")):
            c, r = call(m, B + p, b, user=who)
            check("%s %s %s -> 403 HCMP_Config" % (nm, m, p), c == 403 and "HCMP_Config" in str(r), (c, r))
        c, r = call(m, B + p, b, user=A)
        check("administrator %s %s passes the gate" % (m, p), c != 403, (c, r))
    call("DELETE", B + "/dicom/associations/" + AID, user=A)
    call("DELETE", B + "/pubsub/domains/zt5dom", user=A)
    call("DELETE", B + "/schemas/HL7/ZT25", user=A)
    call("DELETE", B + "/registry/services/" + quote("zt5p||d||1", safe=""), user=A)
    call("DELETE", B + "/workflow/roles/zt5x", user=A)
    call("DELETE", B + "/workflow/users/zt5x", user=A)
    # worklist: HCMP_Operate
    for p in ("/workflow/worklist?user=zt5u1",):
        c, r = call("GET", B + p, user=V)
        check("viewer GET worklist -> 403 HCMP_Operate", c == 403 and "HCMP_Operate" in str(r), (c, r))
        c, r = call("GET", B + p, user=O)
        check("operator GET worklist -> 200", c == 200, (c, r))
    c, r = call("POST", "%s/worklist/%s/take" % (W, ptid), {"user": "zt5u1"}, user=V)
    check("viewer take -> 403 HCMP_Operate", c == 403 and "HCMP_Operate" in str(r), (c, r))
    c, r = call("POST", "%s/worklist/%s/take" % (W, ptid), {"user": "zt5u1"}, user=O)
    check("operator take -> 200", c == 200, (c, r))
    c, r = call("POST", "%s/worklist/%s/release" % (W, ptid), {"user": "zt5u1"}, user=O)
    check("operator release -> 200", c == 200, (c, r))
    c, r = call("POST", "%s/worklist/%s/take" % (W, ptid), {"user": "zt5u1"}, user=A)
    c, r = call("POST", "%s/worklist/%s/complete" % (W, ptid), {"user": "zt5u1", "action": "OK"}, user=A)
    check("administrator complete -> 200", c == 200, (c, r))
    c, r = call("GET", W + "/tasks", user=A)
    check("administrator lists tasks -> 200", c == 200 and isinstance(r, list), (c, str(r)[:100]))
    # message bodies: HL7/DICOM views need HCMP_Messages like any body
    c, r = call("GET", "%s/messages/%s" % (B, hid), user=V)
    check("viewer cannot read the HL7 message (HCMP_Messages) -> 403", c == 403 and "HCMP_Messages" in str(r), (c, r))
    c, r = call("GET", "%s/messages/%s" % (B, hid), user=O)
    check("operator reads it with the HL7 view -> 200", c == 200 and "hl7" in r["body"], (c, str(r)[:100]))
    c, r = call("GET", "%s/messages/%s" % (B, did), user=O)
    check("operator reads the DICOM message with the dataset view -> 200", c == 200 and "dicom" in r["body"], (c, str(r)[:100]))
    # audit log: HCMP_Security
    c, r = call("GET", "/audit-log", user=V)
    check("viewer GET /audit-log -> 403 HCMP_Security", c == 403 and "HCMP_Security" in str(r), (c, r))
    c, r = call("GET", "/audit-log", user=O)
    check("operator GET /audit-log -> 403 HCMP_Security", c == 403 and "HCMP_Security" in str(r), (c, r))
    c, r = call("GET", "/audit-log?pageSize=5", user=A)
    check("administrator GET /audit-log -> 200", c == 200 and len(r["rows"]) == 5, (c, str(r)[:100]))
    c, r = call("GET", "/audit-log?text=zt5", user=A)
    check("the permission probes by the administrator are audited with that actor", c == 200 and any(a["actor"].lower() == "zt_i5admin" for a in r["rows"]), (c, str(r)[:200]))
    c, r = call("GET", "/me", user=A)
    check("/me unchanged: the administrator holds the same six resources", c == 200 and r["permissions"] == ["HCMP_View", "HCMP_Operate", "HCMP_Security", "HCMP_Config", "HCMP_Mirror", "HCMP_Messages"], (c, r))
    # unknown namespace stays 404 behind the gate, unlicensed would be 403
    c, r = call("GET", "/interop/NOPE/workflow/worklist?user=x", user=O)
    check("operator worklist in an unknown namespace -> 404", c == 404, (c, r))
    call("DELETE", "%s/tasks/%s" % (W, ptid), user=A)
    call("DELETE", W + "/roles/zt5role", user=A)
    call("DELETE", W + "/users/zt5u1", user=A)
finally:
    cleanup()
    for u in ("zt_i5viewer", "zt_i5op", "zt_i5admin"):
        call("DELETE", "/users/" + u)

print("\n%d/%d passed" % (sum(results), len(results)))
sys.exit(0 if all(results) else 1)
