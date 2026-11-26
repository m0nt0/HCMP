"""M18 phase 3 (rule editor and DTL editor) API tests against the tests/fixtures/HCMPDemo production.
Usage: HCMP_CONTAINER=hcmp-interop bash tests/fixtures/load-interop-demo.sh
       HCMP_CONTAINER=hcmp-interop HCMP_BASE=http://localhost:52786/api/hcmp python3 -I tests/api/interop3_test.py
Needs `docker exec` on HCMP_CONTAINER (default hcmp-interop) to make one message with a body (HCMPDemo.Util:MakeSuspended; it is
discarded at the end). The production is not started. Creates and deletes the classes HCMPDemo.ZtRule / HCMPDemo.ZtXform (and
HCMPDemo.ZtRuleG, a general rule), the role ZtI3OpOnly and the users zt_i3viewer/op/oponly/admin. The fixture classes are not changed."""
import json, os, subprocess, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from api import call

NS, PW = "HCMPDEMO", "Zt-Interop3-123"
B = "/interop/" + NS
CONTAINER = os.environ.get("HCMP_CONTAINER", "hcmp-interop")
R, X = "HCMPDemo.ZtRule", "HCMPDemo.ZtXform"
results = []


def check(label, cond, detail=""):
    results.append(bool(cond))
    print(("PASS " if cond else "FAIL ") + label + ("" if cond else "  -> " + str(detail)[:500]))


def fixture(expr):
    out = subprocess.run(["docker", "exec", "-i", CONTAINER, "iris", "session", "iris", "-U", NS], input='write "ID:"_%s,!\nhalt\n' % expr,
                         capture_output=True, text=True, timeout=60).stdout
    return next((l.split("ID:", 1)[1].strip() for l in out.splitlines() if l.startswith("ID:")), "")


def source(cls):
    c, r = call("GET", "/classes/detail?namespace=%s&name=%s.cls" % (NS, cls))
    return r["source"] if c == 200 else ""


def msg_total():
    c, r = call("GET", B + "/messages?pageSize=1")
    return r["total"]


def xml(seq, text="a"):
    return "<Request><Text>%s</Text><Seq>%s</Seq></Request>" % (text, seq)


def rule_test(name, body, user=None):
    return call("POST", "%s/rules/%s/test" % (B, name), body, user=user)


def dtl_test(name, body, user=None):
    return call("POST", "%s/dtls/%s/test" % (B, name), body, user=user)


def send(target, transform=""):
    return {"type": "send", "target": target, "transform": transform}


def cleanup():
    for n in (R, "HCMPDemo.ZtRuleG"):
        call("DELETE", "%s/rules/%s" % (B, n))
    call("DELETE", "%s/dtls/%s" % (B, X))


cleanup()
mid = fixture('##class(HCMPDemo.Util).MakeSuspended("rule test")')  # request message, body HCMPDemo.Msg.Request Seq=1
check("test message made", mid.isdigit(), mid)

try:
    # =================================================================================== lists
    c, rules = call("GET", B + "/rules")
    check("rules list contains the fixture rule", c == 200 and any(r["name"] == "HCMPDemo.Rule" for r in rules), (c, rules))
    c, dtls = call("GET", B + "/dtls")
    check("DTL list contains the fixture transformation", c == 200 and any(r["name"] == "HCMPDemo.Xform" for r in dtls), (c, dtls))

    # =================================================================================== rule: load the fixture
    c, d = call("GET", "%s/rules/HCMPDemo.Rule" % B)
    check("fixture rule loads", c == 200 and d["name"] == "HCMPDemo.Rule", (c, d))
    check("context, production, assist class, routing flag", d["context"] == "EnsLib.MsgRouter.RoutingEngine" and d["production"] == "HCMPDemo.Production"
          and d["assistClass"] == "EnsLib.MsgRouter.RuleAssist" and d["routing"] == 1, d)
    check("valid actions of the assist class include send/assign/return/delete/trace/debug", all(a in d["validActions"] for a in ("send", "assign", "return", "delete", "trace", "debug", "rule")), d["validActions"])
    check("editable (own class)", d["editable"] == 1, d)
    rs = d["ruleSets"]
    check("one rule set with the rule 'all'", len(rs) == 1 and len(rs[0]["rules"]) == 1 and rs[0]["rules"][0]["name"] == "all" and rs[0]["rules"][0]["type"] == "rule", rs)
    w = rs[0]["rules"][0]["whens"]
    check("rule 'all': when 1 -> send FileOut, return", len(w) == 1 and w[0]["condition"] == "1" and [a["type"] for a in w[0]["actions"]] == ["send", "return"]
          and w[0]["actions"][0]["target"] == "FileOut" and w[0]["actions"][0]["transform"] == "", w)
    c, t = rule_test("HCMPDemo.Rule", {"xml": xml(2), "docClass": "HCMPDemo.Msg.Request"})
    check("fixture rule test: rule 'all' fires, action send FileOut", c == 200 and t["error"] == "" and t["fired"] == [{"rule": 1, "name": "all", "branch": "when#1"}] and t["actions"] == ["send:FileOut:"], (c, t))

    # =================================================================================== rule: 404 / validation
    for m, p, b in (("GET", "/rules/No.Such", None), ("PUT", "/rules/No.Such", {}), ("DELETE", "/rules/No.Such", None), ("POST", "/rules/No.Such/test", {"xml": "<a/>"})):
        c, r = call(m, B + p, b)
        check("%s %s -> 404" % (m, p), c == 404, (c, r))
    c, r = call("GET", "/interop/NOPE/rules/HCMPDemo.Rule")
    check("rule in an unknown namespace -> 404", c == 404, (c, r))
    c, r = call("GET", "%s/rules/HCMPDemo.Production" % B)
    check("a class that is not a rule -> 404", c == 404, (c, r))
    c, r = call("GET", "%s/rules/bad%%20name" % B)
    check("invalid class name -> 404", c == 404, (c, r))
    c, r = call("POST", B + "/rules", {"name": "bad name", "kind": "routing"})
    check("create: invalid class name -> 400", c == 400, (c, r))
    c, r = call("POST", B + "/rules", {"name": "HCMPDemo.Rule", "kind": "routing"})
    check("create: existing class -> 400", c == 400 and "already exists" in r["error"], (c, r))
    c, r = call("POST", B + "/rules", {"name": R, "kind": "banana"})
    check("create: unknown kind -> 400", c == 400, (c, r))
    c, r = call("POST", B + "/rules", {"name": R, "kind": "general", "context": "No.Such.Ctx"})
    check("create: unknown context class -> 400", c == 400, (c, r))
    c, r = call("DELETE", "%s/rules/Ens.Rule.Definition" % B)
    check("a product class cannot be deleted here -> 400", c == 400 and "cannot be edited" in r["error"], (c, r))

    # =================================================================================== rule: create, add a rule, save + compile
    c, r = call("POST", B + "/rules", {"name": R, "kind": "routing", "production": "HCMPDemo.Production", "description": "made by the test"})
    check("create a routing rule class", c == 201 and r["saved"] == 1 and r["compiled"] == 1, (c, r))
    c, d = call("GET", "%s/rules/%s" % (B, R))
    check("new rule: empty rule set, description kept", c == 200 and d["ruleSets"][0]["rules"] == [] and d["description"] == "made by the test", d)
    check("new rule class XData has the context and production", 'context="EnsLib.MsgRouter.RoutingEngine"' in source(R) and 'production="HCMPDemo.Production"' in source(R), source(R)[-500:])
    three = {"type": "rule", "name": "three", "disabled": False, "whens": [{"condition": "Document.Seq = 3", "comment": "", "actions": [send("BadOut"), send("FileOut"), {"type": "return", "value": ""}]}],
             "otherwise": {"actions": [send("FileOut")]}}
    d["ruleSets"][0]["rules"].append(three)
    c, r = call("PUT", "%s/rules/%s" % (B, R), d)
    check("add a rule, save: saved and compiled", c == 200 and r["saved"] == 1 and r["compiled"] == 1 and r["errors"] == [], (c, r))
    check("class XData contains the new rule", 'rule name="three"' in source(R) and 'condition="Document.Seq = 3"' in source(R) and 'target="BadOut"' in source(R), source(R)[-900:])
    c, d2 = call("GET", "%s/rules/%s" % (B, R))
    w = d2["ruleSets"][0]["rules"][0]
    check("reload: the rule, two sends and the otherwise branch", w["name"] == "three" and len(w["whens"][0]["actions"]) == 3 and w["otherwise"]["actions"][0]["target"] == "FileOut", w)

    # reorder + add an action + a second rule, save, order is kept
    d2["ruleSets"][0]["rules"].insert(0, {"type": "rule", "name": "first", "disabled": False, "whens": [{"condition": 'Document.Text = "skip"', "comment": "",
                                                                                                  "actions": [{"type": "trace", "value": '"skipping"'}, {"type": "return", "value": ""}]}], "otherwise": ""})
    c, r = call("PUT", "%s/rules/%s" % (B, R), d2)
    check("two rules, reordered: saved and compiled", c == 200 and r["saved"] == 1, (c, r))
    c, d3 = call("GET", "%s/rules/%s" % (B, R))
    check("rule order is kept (first, three)", [x["name"] for x in d3["ruleSets"][0]["rules"]] == ["first", "three"], d3["ruleSets"][0]["rules"])
    check("trace action round-trips", d3["ruleSets"][0]["rules"][0]["whens"][0]["actions"][0] == {"type": "trace", "value": '"skipping"'}, d3["ruleSets"][0]["rules"][0])

    # =================================================================================== rule: test picks the target
    before = msg_total()
    c, t = rule_test(R, {"xml": xml(3), "docClass": "HCMPDemo.Msg.Request", "source": "Svc"})
    check("rule test, Seq=3: rule 'three' when#1 -> BadOut and FileOut", c == 200 and t["error"] == "" and t["fired"] == [{"rule": 2, "name": "three", "branch": "when#1"}]
          and t["actions"] == ["send:BadOut:", "send:FileOut:"], (c, t))
    c, t = rule_test(R, {"xml": xml(4), "docClass": "HCMPDemo.Msg.Request"})
    check("rule test, Seq=4: otherwise -> FileOut only", c == 200 and t["fired"] == [{"rule": 2, "name": "three", "branch": "otherwise"}] and t["actions"] == ["send:FileOut:"], (c, t))
    c, t = rule_test(R, {"xml": xml(5, "skip"), "docClass": "HCMPDemo.Msg.Request"})
    check("rule test, Text=skip: rule 'first' fires and returns, no action", c == 200 and t["fired"][0]["name"] == "first" and t["actions"] == [], (c, t))
    c, t = rule_test(R, {"messageId": mid})
    check("rule test from an existing message id (Seq=1): otherwise -> FileOut", c == 200 and t["error"] == "" and t["actions"] == ["send:FileOut:"], (c, t))
    check("rule tests sent nothing (message count unchanged)", msg_total() == before, (before, msg_total()))
    c, t = rule_test(R, {"messageId": "99999999"})
    check("test with an unknown message id -> 404", c == 404, (c, t))
    c, t = rule_test(R, {})
    check("test without input -> 400", c == 400, (c, t))
    c, t = rule_test(R, {"xml": "<Request><Text>", "docClass": "HCMPDemo.Msg.Request"})
    check("test with broken XML -> 400 (error text)", c == 400 and r != {}, (c, t))
    c, t = rule_test(R, {"xml": xml(1), "docClass": "Ens.Rule.Definition"})
    check("test with a class that is not XML-enabled -> 400", c == 400, (c, t))

    # =================================================================================== rule: bad condition = compile error, old class intact
    good = source(R)
    c, d = call("GET", "%s/rules/%s" % (B, R))
    d["ruleSets"][0]["rules"][1]["whens"][0]["condition"] = "Document.Seq = "
    c, r = call("PUT", "%s/rules/%s" % (B, R), d)
    check("bad condition: 200 with saved=false, compile errors listed", c == 200 and r["saved"] == 0 and r["compiled"] == 0 and any("Missing binary operator" in e for e in r["errors"]), (c, r))
    check("bad condition: the class on the server is unchanged", source(R) == good and "Document.Seq = 3" in source(R) and "Document.Seq = \"" not in source(R), source(R)[-600:])
    c, d4 = call("GET", "%s/rules/%s" % (B, R))
    check("bad condition: reload shows the old condition", d4["ruleSets"][0]["rules"][1]["whens"][0]["condition"] == "Document.Seq = 3", d4["ruleSets"][0]["rules"][1])
    c, t = rule_test(R, {"xml": xml(3), "docClass": "HCMPDemo.Msg.Request"})
    check("bad condition: the old rule still evaluates", c == 200 and t["actions"] == ["send:BadOut:", "send:FileOut:"], (c, t))
    d["ruleSets"][0]["rules"][1]["whens"][0]["actions"] = [{"type": "banana"}]
    c, r = call("PUT", "%s/rules/%s" % (B, R), d)
    check("unknown action type -> 400", c == 400 and "Unknown rule element" in r["error"], (c, r))
    c, r = call("PUT", "%s/rules/%s" % (B, R), {"ruleSets": []})
    check("no rule set -> 400", c == 400, (c, r))
    c, r = call("PUT", "%s/rules/HCMPDemo.Production" % B, {})
    check("PUT on a class that is not a rule -> 404", c == 404, (c, r))
    c, r = call("PUT", "%s/rules/Ens.Rule.Definition" % B, d)
    check("PUT on a product class -> 400 (not editable)", c == 400 and "cannot be edited" in r["error"], (c, r))

    # =================================================================================== rule: general rule with a context class
    c, r = call("POST", B + "/rules", {"name": "HCMPDemo.ZtRuleG", "kind": "general", "context": "HCMPDemo.Msg.Request"})
    check("create a general rule (context HCMPDemo.Msg.Request)", c == 201 and r["saved"] == 1, (c, r))
    c, g = call("GET", "%s/rules/HCMPDemo.ZtRuleG" % B)
    check("general rule: not routing, return/assign valid", g["routing"] == 0 and "return" in g["validActions"] and g["context"] == "HCMPDemo.Msg.Request", g)
    g["ruleSets"][0]["rules"].append({"type": "rule", "name": "big", "disabled": False, "whens": [{"condition": "Seq > 10", "comment": "", "actions": [{"type": "return", "value": '"big"'}]}],
                                      "otherwise": {"actions": [{"type": "return", "value": '"small"'}]}})
    c, r = call("PUT", "%s/rules/HCMPDemo.ZtRuleG" % B, g)
    check("general rule saved and compiled", c == 200 and r["saved"] == 1 and r["compiled"] == 1, (c, r))
    c, t = rule_test("HCMPDemo.ZtRuleG", {"context": {"Seq": 50}})
    check("general rule test: Seq=50 -> returns big", c == 200 and t["returnValue"] == "big" and t["fired"][0]["branch"] == "when#1" and t["routing"] == 0, (c, t))
    c, t = rule_test("HCMPDemo.ZtRuleG", {"context": {"Seq": 2}})
    check("general rule test: Seq=2 -> otherwise returns small", c == 200 and t["returnValue"] == "small" and t["fired"][0]["branch"] == "otherwise", (c, t))
    c, t = rule_test("HCMPDemo.ZtRuleG", {"context": {"Nope": 2}})
    check("general rule test: unknown context property -> 400", c == 400, (c, t))

    # =================================================================================== rule: delete
    c, r = call("DELETE", "%s/rules/%s" % (B, R))
    check("delete the rule class", c == 200 and r["deleted"] == R, (c, r))
    c, r = call("GET", "%s/rules/%s" % (B, R))
    check("deleted rule -> 404", c == 404, (c, r))
    c, r = call("DELETE", "%s/rules/HCMPDemo.ZtRuleG" % B)
    check("delete the general rule", c == 200, (c, r))

    # =================================================================================== property picker + class search
    c, p = call("GET", "%s/props?class=HCMPDemo.Msg.Request" % B)
    check("props of the message class", c == 200 and [x["path"] for x in p] == ["Text", "Seq"] and p[1]["type"] == "%Library.Integer", (c, p))
    c, p = call("GET", "%s/props?class=Ens.Config.Item&depth=2" % B)  # Ens.Config.Item: an object property on every version (MessageHeader has one only from 2025.3)
    check("props walk object properties (Production.Name), %-properties left out", c == 200 and any(x["path"] == "Production.Name" for x in p) and not any(x["path"].startswith("%") for x in p), (c, str(p)[:200]))
    c, p = call("GET", "%s/props?class=No.Such" % B)
    check("props of an unknown class -> 404", c == 404, (c, p))
    c, p = call("GET", "%s/props?class=a;b" % B)
    check("props with a bad class name -> 404", c == 404, (c, p))
    c, p = call("GET", "/interop/NOPE/props?class=HCMPDemo.Msg.Request")
    check("props in an unknown namespace -> 404", c == 404, (c, p))
    c, p = call("GET", "%s/classes?q=HCMPDemo.Msg" % B)
    check("class search finds the demo message classes", c == 200 and p == ["HCMPDemo.Msg.Plain", "HCMPDemo.Msg.Request"], (c, p))
    c, p = call("GET", "%s/classes?q=a'b" % B)
    check("class search refuses odd characters", c == 400, (c, p))

    # =================================================================================== DTL: load the fixture
    c, t = call("GET", "%s/dtls/HCMPDemo.Xform" % B)
    check("fixture DTL loads: classes, create, language", c == 200 and t["sourceClass"] == "HCMPDemo.Msg.Request" and t["targetClass"] == "HCMPDemo.Msg.Request" and t["create"] == "new" and t["language"] == "objectscript", (c, t))
    check("fixture DTL: two assigns Text and Seq", [(a["type"], a["property"], a["value"], a["action"]) for a in t["actions"]] == [("assign", "target.Text", "source.Text", "set"), ("assign", "target.Seq", "source.Seq", "set")], t["actions"])
    c, o = dtl_test("HCMPDemo.Xform", {"xml": xml(4)})
    check("fixture DTL test from XML: the target is a copy", c == 200 and o["error"] == "" and o["format"] == "xml" and "<Text>a</Text>" in o["text"] and "<Seq>4</Seq>" in o["text"], (c, o))
    c, o = dtl_test("HCMPDemo.Xform", {"messageId": mid})
    check("fixture DTL test from an existing message id", c == 200 and "<Text>rule test</Text>" in o["text"], (c, o))
    for m, p, b in (("GET", "/dtls/No.Such", None), ("PUT", "/dtls/No.Such", {}), ("DELETE", "/dtls/No.Such", None), ("POST", "/dtls/No.Such/test", {"xml": "<a/>"})):
        c, r = call(m, B + p, b)
        check("%s %s -> 404" % (m, p), c == 404, (c, r))
    c, r = call("GET", "/interop/NOPE/dtls/HCMPDemo.Xform")
    check("DTL in an unknown namespace -> 404", c == 404, (c, r))
    c, r = call("GET", "%s/dtls/HCMPDemo.Rule" % B)
    check("a class that is not a DTL -> 404", c == 404, (c, r))
    c, r = call("DELETE", "%s/dtls/Ens.DataTransformDTL" % B)
    check("a product DTL class cannot be deleted here -> 400", c == 400, (c, r))

    # =================================================================================== DTL: create, edit an assign, save + compile, test, delete
    c, r = call("POST", B + "/dtls", {"name": "bad name", "sourceClass": "HCMPDemo.Msg.Request", "targetClass": "HCMPDemo.Msg.Request"})
    check("create DTL: invalid class name -> 400", c == 400, (c, r))
    c, r = call("POST", B + "/dtls", {"name": X, "sourceClass": "No.Such", "targetClass": "HCMPDemo.Msg.Request"})
    check("create DTL: unknown source class -> 400", c == 400 and "Source class does not exist" in r["error"], (c, r))
    c, r = call("POST", B + "/dtls", {"name": "HCMPDemo.Xform", "sourceClass": "HCMPDemo.Msg.Request", "targetClass": "HCMPDemo.Msg.Request"})
    check("create DTL: existing class -> 400", c == 400 and "already exists" in r["error"], (c, r))
    c, r = call("POST", B + "/dtls", {"name": X, "sourceClass": "HCMPDemo.Msg.Request", "targetClass": "HCMPDemo.Msg.Request"})
    check("create a DTL class", c == 201 and r["saved"] == 1 and r["compiled"] == 1, (c, r))
    c, t = call("GET", "%s/dtls/%s" % (B, X))
    check("new DTL: no actions", c == 200 and t["actions"] == [] and t["sourceClass"] == "HCMPDemo.Msg.Request", t)
    assign = lambda p, v: {"type": "assign", "annotation": "", "languageOverride": "", "disabled": False, "property": p, "value": v, "action": "set"}
    t["actions"] = [assign("target.Text", 'source.Text_"!"'),
                    {"type": "if", "annotation": "", "languageOverride": "", "disabled": False, "condition": "source.Seq > 3",
                     "true": [assign("target.Seq", "source.Seq*10")], "false": [assign("target.Seq", "source.Seq")]},
                    {"type": "code", "annotation": "", "languageOverride": "", "disabled": False, "code": "set target.Seq = target.Seq + 1"},
                    {"type": "comment", "annotation": "made by the test", "languageOverride": "", "disabled": False}]
    c, r = call("PUT", "%s/dtls/%s" % (B, X), t)
    check("DTL: actions saved and compiled", c == 200 and r["saved"] == 1 and r["compiled"] == 1, (c, r))
    check("DTL class XData has the assign, if/true/false and the code", 'value=\'source.Text_"!"\'' in source(X) and "<if condition='source.Seq &gt; 3'" in source(X) and "target.Seq = target.Seq + 1" in source(X), source(X)[-900:])
    c, t2 = call("GET", "%s/dtls/%s" % (B, X))
    check("DTL reload: if with true/false, code kept as text, comment", [a["type"] for a in t2["actions"]] == ["assign", "if", "code", "comment"]
          and len(t2["actions"][1]["true"]) == 1 and len(t2["actions"][1]["false"]) == 1 and "target.Seq + 1" in t2["actions"][2]["code"] and t2["actions"][3]["annotation"] == "made by the test", t2["actions"])
    c, o = dtl_test(X, {"xml": xml(4)})
    check("DTL test: Seq 4 -> Text 'a!' and Seq 40 + 1 (code action)", c == 200 and o["error"] == "" and "<Text>a!</Text>" in o["text"] and "<Seq>41</Seq>" in o["text"], (c, o))
    c, o = dtl_test(X, {"xml": xml(2)})
    check("DTL test: Seq 2 -> false branch, 2 + 1", c == 200 and "<Seq>3</Seq>" in o["text"], (c, o))
    # edit one assign
    t2["actions"][0]["value"] = "$ZCONVERT(source.Text,\"U\")"
    c, r = call("PUT", "%s/dtls/%s" % (B, X), t2)
    check("DTL: edited assign saved and compiled", c == 200 and r["saved"] == 1, (c, r))
    c, o = dtl_test(X, {"xml": xml(4)})
    check("DTL test after the edit: Text is upper case", c == 200 and "<Text>A</Text>" in o["text"], (c, o))
    check("DTL class XData carries the edit", "$ZCONVERT(source.Text" in source(X) and 'Text_"!"' not in source(X), source(X)[-700:])
    # disabled action
    t2["actions"][0]["disabled"] = True
    c, r = call("PUT", "%s/dtls/%s" % (B, X), t2)
    c, o = dtl_test(X, {"xml": xml(4)})
    check("DTL: a disabled assign is skipped", c == 200 and "<Text>a</Text>" not in o["text"] and "<Text>A</Text>" not in o["text"], (c, o))
    t2["actions"][0]["disabled"] = False
    c, r = call("PUT", "%s/dtls/%s" % (B, X), t2)
    # bad expression
    t2["actions"][0]["value"] = "source.Text _ "
    good = source(X)
    c, r = call("PUT", "%s/dtls/%s" % (B, X), t2)
    check("DTL bad expression: saved=false, compile errors listed", c == 200 and r["saved"] == 0 and r["compiled"] == 0 and len(r["errors"]) >= 1, (c, r))
    check("DTL bad expression: class on the server unchanged and still transforms", source(X) == good and dtl_test(X, {"xml": xml(4)})[1]["text"].count("<Text>A</Text>") == 1, source(X)[-400:])
    c, r = call("PUT", "%s/dtls/%s" % (B, X), {"actions": [{"type": "banana"}]})
    check("DTL unknown action type -> 400", c == 400 and "Unknown DTL element" in r["error"], (c, r))
    c, r = call("PUT", "%s/dtls/%s" % (B, X), {"create": "weird", "actions": []})
    check("DTL invalid create mode -> 400", c == 400, (c, r))
    c, o = dtl_test(X, {"xml": "<Request><Text>"})
    check("DTL test with broken XML -> 400", c == 400, (c, o))
    c, o = dtl_test(X, {"xml": xml(1), "docClass": "Ens.Rule.Definition"})
    check("DTL test with a class that is not XML-enabled -> 400", c == 400, (c, o))
    c, r = call("DELETE", "%s/dtls/%s" % (B, X))
    check("delete the DTL class", c == 200 and r["deleted"] == X, (c, r))
    c, r = call("GET", "%s/dtls/%s" % (B, X))
    check("deleted DTL -> 404", c == 404, (c, r))
    c, l = call("GET", B + "/dtls")
    check("DTL list no longer has it", all(x["name"] != X for x in l), l)

    # =================================================================================== authorization
    for u in ("zt_i3viewer", "zt_i3op", "zt_i3oponly", "zt_i3admin"):
        call("DELETE", "/users/" + u)
    call("DELETE", "/roles/ZtI3OpOnly")
    c, r = call("POST", "/roles", {"Name": "ZtI3OpOnly", "Description": "view + operate, no messages", "Resources": "HCMP_View:U,HCMP_Operate:U"})
    check("test role with Operate but without Messages created", c in (200, 201), (c, r))
    for u, role in (("zt_i3viewer", "HCMP_Viewer"), ("zt_i3op", "HCMP_Operator"), ("zt_i3oponly", "ZtI3OpOnly"), ("zt_i3admin", "HCMP_Administrator")):
        c, r = call("POST", "/users", {"Name": u, "Password": PW, "Roles": role, "PasswordNeverExpires": 1, "ChangePasswordOnNextLogin": 0})
        assert c in (200, 201), (u, c, r)
    V, O, OO, A = ("zt_i3viewer", PW), ("zt_i3op", PW), ("zt_i3oponly", PW), ("zt_i3admin", PW)
    gen = {"name": R, "kind": "routing"}
    writes = [("POST", "/rules", gen), ("PUT", "/rules/HCMPDemo.Rule", {}), ("DELETE", "/rules/HCMPDemo.Rule", None),
              ("POST", "/dtls", {"name": X, "sourceClass": "HCMPDemo.Msg.Request", "targetClass": "HCMPDemo.Msg.Request"}), ("PUT", "/dtls/HCMPDemo.Xform", {}), ("DELETE", "/dtls/HCMPDemo.Xform", None)]
    for m, p, b in writes:
        for who, u in (("viewer", V), ("operator", O)):
            c, r = call(m, B + p, b, user=u)
            check("%s %s %s -> 403 HCMP_Config" % (who, m, p), c == 403 and "HCMP_Config" in r["error"], (c, r))
    check("nothing was written by the refused calls (fixture rule and DTL still there)", call("GET", "%s/rules/HCMPDemo.Rule" % B)[0] == 200 and call("GET", "%s/dtls/HCMPDemo.Xform" % B)[0] == 200 and call("GET", "%s/rules/%s" % (B, R))[0] == 404)
    for p in ("/rules/HCMPDemo.Rule", "/dtls/HCMPDemo.Xform", "/rules", "/dtls", "/props?class=HCMPDemo.Msg.Request", "/classes?q=HCMPDemo"):
        c, r = call("GET", B + p, user=V)
        check("viewer GET %s -> 200 (HCMP_View)" % p, c == 200, (c, str(r)[:100]))
    for p, b in (("/rules/HCMPDemo.Rule/test", {"xml": xml(2), "docClass": "HCMPDemo.Msg.Request"}), ("/dtls/HCMPDemo.Xform/test", {"xml": xml(2)})):
        c, r = call("POST", B + p, b, user=V)
        check("viewer POST %s -> 403 HCMP_Operate" % p, c == 403 and "HCMP_Operate" in r["error"], (c, r))
        c, r = call("POST", B + p, b, user=O)
        check("operator POST %s -> 200" % p, c == 200 and r["error"] == "", (c, r))
        c, r = call("POST", B + p, b, user=OO)
        check("operator without Messages POST %s with pasted text -> 200" % p, c == 200, (c, r))
    for p in ("/rules/HCMPDemo.Rule/test", "/dtls/HCMPDemo.Xform/test"):
        c, r = call("POST", B + p, {"messageId": mid}, user=O)
        check("operator (holds HCMP_Messages) POST %s with a message id -> 200" % p, c == 200 and r["error"] == "", (c, r))
        c, r = call("POST", B + p, {"messageId": mid}, user=OO)
        check("operator WITHOUT HCMP_Messages POST %s with a message id -> 403 HCMP_Messages" % p, c == 403 and "HCMP_Messages" in r["error"], (c, r))
        c, r = call("POST", B + p, {"messageId": mid}, user=V)
        check("viewer POST %s with a message id -> 403" % p, c == 403, (c, r))
    c, r = call("POST", "/interop/NOPE/rules/HCMPDemo.Rule/test", {"xml": "<a/>"}, user=O)
    check("operator test in an unknown namespace -> 404", c == 404, (c, r))
    c, r = call("POST", B + "/rules", {"name": R, "kind": "routing"}, user=A)
    check("administrator creates a rule", c == 201 and r["saved"] == 1, (c, r))
    c, r = call("DELETE", "%s/rules/%s" % (B, R), user=A)
    check("administrator deletes it", c == 200, (c, r))
    c, r = call("POST", "/interop/NOPE/rules", gen, user=A)
    check("administrator create in an unknown namespace -> 404", c == 404, (c, r))
finally:
    cleanup()
    call("POST", "%s/suspended/%s/discard" % (B, mid), {})
    for u in ("zt_i3viewer", "zt_i3op", "zt_i3oponly", "zt_i3admin"):
        call("DELETE", "/users/" + u)
    call("DELETE", "/roles/ZtI3OpOnly")

print("\n%d/%d passed" % (sum(results), len(results)))
sys.exit(0 if all(results) else 1)
