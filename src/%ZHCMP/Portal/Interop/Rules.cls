/// Interoperability -> Business Rule editor (M18 phase 3; EnsPortal.RuleEditor). The model is Ens.Rule.Model.ruleDefinition
/// (LoadFromClass / SaveAs, the portal's own path): the class is turned into a JSON tree (rule sets > rules > when/otherwise >
/// actions), the SPA edits the tree, Save rebuilds the model objects, writes the class (XData RuleDefinition) and COMPILES it. A
/// compile error is a RESULT ({saved:false, errors}), the old class is put back (Defs.Finish). Test evaluates the compiled rule with
/// Ens.Rule.Definition:EvaluateRules on a fresh context object and no session id/log level: nothing is sent or logged.
/// Not done: expression objects / constraint editing (kept as they are), source-control hooks, rule set versions.
Class %ZHCMP.Portal.Interop.Rules Extends %RegisteredObject
{

/// Actions the editor can build (others are refused).
Parameter Actions = ",rule,send,assign,return,delete,trace,debug,foreach,delegate,comment,";

// ---------------------------------------------------------------- model -> JSON

ClassMethod ActionList(list As %ListOfObjects) As %DynamicArray
{
    set out = []
    for i = 1:1:list.Count() { do out.%Push(..Node(list.GetAt(i))) }
    quit out
}

ClassMethod Whens(list As %ListOfObjects) As %DynamicArray
{
    set out = []
    for i = 1:1:list.Count() {
        set w = list.GetAt(i)
        do out.%Push({"condition": (w.condition), "comment": (w.comment), "actions": (..ActionList(w.actions))})
    }
    quit out
}

ClassMethod Node(n) As %DynamicObject
{
    set c = n.%ClassName()
    set o = {"type": (c)}
    if c = "rule" {
        do o.%Set("name", n.name), o.%Set("disabled", +n.disabled, "boolean")
        set cs = []
        for i = 1:1:n.constraints.Count() { do cs.%Push({"name": (n.constraints.GetAt(i).name), "value": (n.constraints.GetAt(i).value)}) }
        set cm = []
        for i = 1:1:n.comments.Count() { do cm.%Push(n.comments.GetAt(i).text) }
        do o.%Set("constraints", cs), o.%Set("comments", cm), o.%Set("whens", ..Whens(n.whens))
        do o.%Set("otherwise", $SELECT($ISOBJECT(n.otherwise): {"actions": (..ActionList(n.otherwise.actions))}, 1: ""))
    } elseif c = "foreach" {
        do o.%Set("propertypath", n.propertypath), o.%Set("whens", ..Whens(n.whens))
        do o.%Set("otherwise", $SELECT($ISOBJECT(n.otherwise): {"actions": (..ActionList(n.otherwise.actions))}, 1: ""))
    } elseif c = "send" {
        do o.%Set("target", n.target), o.%Set("transform", n.transform)
    } elseif c = "assign" {
        do o.%Set("property", n.property), o.%Set("value", n.value)
    } elseif (c = "return") || (c = "trace") || (c = "debug") {
        do o.%Set("value", n.value)
    } elseif c = "delegate" {
        do o.%Set("ruleName", n.ruleName)
    } elseif c = "comment" {
        do o.%Set("text", n.text)
    }
    quit o
}

// ---------------------------------------------------------------- JSON -> model

ClassMethod Fail(text As %String)
{
    throw ##class(%Exception.StatusException).CreateFromStatus($$$ERROR($$$GeneralError, text))
}

ClassMethod Str(j As %DynamicObject, key As %String) As %String
{
    set v = j.%Get(key)
    quit $SELECT($ISOBJECT(v): "", 1: v)
}

ClassMethod BuildActions(list As %ListOfObjects, arr As %DynamicArray, depth As %Integer)
{
    if depth > 40 do ..Fail("Rule nesting is too deep")
    if '$ISOBJECT(arr) quit
    for i = 0:1:arr.%Size() - 1 {
        set j = arr.%Get(i)
        if '$ISOBJECT(j) do ..Fail("Action expected")
        do list.Insert(..BuildNode(j, depth + 1))
    }
}

ClassMethod BuildWhens(list As %ListOfObjects, arr As %DynamicArray, depth As %Integer)
{
    if '$ISOBJECT(arr) quit
    for i = 0:1:arr.%Size() - 1 {
        set j = arr.%Get(i), w = ##class(Ens.Rule.Model.when).%New()
        set w.condition = ..Str(j, "condition"), w.comment = ..Str(j, "comment")
        do ..BuildActions(w.actions, j.actions, depth)
        do list.Insert(w)
    }
}

ClassMethod BuildOtherwise(j As %DynamicObject, depth As %Integer)
{
    set o = j.otherwise
    if '$ISOBJECT(o) quit ""
    set ow = ##class(Ens.Rule.Model.otherwise).%New()
    do ..BuildActions(ow.actions, o.actions, depth)
    quit ow
}

ClassMethod BuildNode(j As %DynamicObject, depth As %Integer)
{
    set t = ..Str(j, "type")
    if '(..#Actions [ ("," _ t _ ",")) || (t = "") do ..Fail("Unknown rule element: " _ t)
    set n = $CLASSMETHOD("Ens.Rule.Model." _ t, "%New")
    if t = "rule" {
        set n.name = ..Str(j, "name"), n.disabled = +j.%Get("disabled")
        if $ISOBJECT(j.constraints) {
            for i = 0:1:j.constraints.%Size() - 1 {
                set c = ##class(Ens.Rule.Model.constraint).%New()
                set c.name = ..Str(j.constraints.%Get(i), "name"), c.value = ..Str(j.constraints.%Get(i), "value")
                do n.constraints.Insert(c)
            }
        }
        if $ISOBJECT(j.comments) {
            for i = 0:1:j.comments.%Size() - 1 {
                set c = ##class(Ens.Rule.Model.comment).%New()
                set c.text = j.comments.%Get(i)
                do n.comments.Insert(c)
            }
        }
        do ..BuildWhens(n.whens, j.whens, depth)
        set ow = ..BuildOtherwise(j, depth)
        if $ISOBJECT(ow) set n.otherwise = ow
    } elseif t = "foreach" {
        set n.propertypath = ..Str(j, "propertypath")
        do ..BuildWhens(n.whens, j.whens, depth)
        set ow = ..BuildOtherwise(j, depth)
        if $ISOBJECT(ow) set n.otherwise = ow
    } elseif t = "send" {
        set n.target = ..Str(j, "target"), n.transform = ..Str(j, "transform")
    } elseif t = "assign" {
        set n.property = ..Str(j, "property"), n.value = ..Str(j, "value")
    } elseif (t = "return") || (t = "trace") || (t = "debug") {
        set n.value = ..Str(j, "value")
    } elseif t = "delegate" {
        set n.ruleName = ..Str(j, "ruleName")
    } elseif t = "comment" {
        set n.text = ..Str(j, "text")
    }
    quit n
}

/// The whole definition from the editor's JSON. Throws on anything the model cannot take.
ClassMethod Build(j As %DynamicObject)
{
    set def = ##class(Ens.Rule.Model.ruleDefinition).%New()
    set def.alias = ..Str(j, "alias"), def.context = ..Str(j, "context"), def.production = ..Str(j, "production")
    set def.description = ..Str(j, "description"), def.assistClass = ..Str(j, "assistClass")
    if $ISOBJECT(j.variables) {
        for i = 0:1:j.variables.%Size() - 1 {
            set v = ##class(Ens.Rule.Model.variable).%New()
            set v.name = ..Str(j.variables.%Get(i), "name")
            do def.variables.Insert(v)
        }
    }
    if '$ISOBJECT(j.ruleSets) || (j.ruleSets.%Size() = 0) do ..Fail("A rule definition needs at least one rule set")
    for i = 0:1:j.ruleSets.%Size() - 1 {
        set s = j.ruleSets.%Get(i), rs = ##class(Ens.Rule.Model.ruleSet).%New()
        set rs.name = ..Str(s, "name"), rs.effectiveBegin = ..Str(s, "effectiveBegin"), rs.effectiveEnd = ..Str(s, "effectiveEnd")
        do ..BuildActions(rs.actions, s.rules, 0)
        do def.ruleSets.Insert(rs)
    }
    quit def
}

// ---------------------------------------------------------------- API

/// One rule class: {name, alias, context, production, description, assistClass, routing, validActions, editable, ruleSets, variables}.
ClassMethod Get(ns As %String, name As %String, Output sc As %Status) As %DynamicObject
{
    new $NAMESPACE
    quit:'##class(%ZHCMP.Portal.Interop.Util).Enter(ns, .sc) {}
    quit:'##class(%ZHCMP.Portal.Interop.Defs).Check(name, "Ens.Rule.Definition", "Business rule", .sc) {}
    set sc = ##class(Ens.Rule.Model.ruleDefinition).LoadFromClass(name, .def, 0)
    quit:$$$ISERR(sc) {}
    set rsets = [], vars = [], valid = [], assist = def.assistClass
    for i = 1:1:def.ruleSets.Count() {
        set rs = def.ruleSets.GetAt(i)
        do rsets.%Push({"name": (rs.name), "effectiveBegin": (rs.effectiveBegin), "effectiveEnd": (rs.effectiveEnd), "rules": (..ActionList(rs.actions))})
    }
    for i = 1:1:def.variables.Count() { do vars.%Push({"name": (def.variables.GetAt(i).name)}) }
    if (assist '= "") && ##class(%Dictionary.CompiledClass).%ExistsId(assist) {
        try {
            set l = $CLASSMETHOD(assist, "GetValidActions")
            for i = 1:1:$LISTLENGTH(l) { do valid.%Push($LIST(l, i)) }
        } catch { }
    }
    set ok = ##class(%ZHCMP.Portal.Interop.Defs).Editable(name)
    quit {"name": (name), "alias": (def.alias), "context": (def.context), "production": (def.production), "description": (def.description),
          "assistClass": (assist), "routing": (''def.isRoutingRule), "validActions": (valid), "editable": (''ok), "ruleSets": (rsets), "variables": (vars)}
}

/// Write + compile. Result {saved, compiled, errors}; a compile error leaves the previous class in place. Anything wrong with the
/// request itself (unknown class, bad JSON tree) is an error status (400/404).
ClassMethod Save(ns As %String, name As %String, body As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    new $NAMESPACE
    quit:'##class(%ZHCMP.Portal.Interop.Util).Enter(ns, .sc) {}
    quit:'##class(%ZHCMP.Portal.Interop.Defs).Check(name, "Ens.Rule.Definition", "Business rule", .sc) {}
    quit:'##class(%ZHCMP.Portal.Interop.Defs).Editable(name, .sc) {}
    try {
        set def = ..Build(body)
    } catch e {
        set sc = e.AsStatus()
    }
    quit:$$$ISERR(sc) {}
    set backup = ##class(%ZHCMP.Portal.Interop.Defs).Backup(name)
    quit ##class(%ZHCMP.Portal.Interop.Defs).Finish(name, backup, def.SaveAs(name))
}

/// New rule class. kind: routing (EnsLib.MsgRouter), hl7 (EnsLib.HL7.MsgRouter) or general (any context class).
ClassMethod Create(ns As %String, body As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    new $NAMESPACE
    quit:'##class(%ZHCMP.Portal.Interop.Util).Enter(ns, .sc) {}
    set name = body.%Get("name"), kind = body.%Get("kind"), context = body.%Get("context"), production = body.%Get("production")
    if '##class(%ZHCMP.Portal.Interop.Defs).ValidName(name) {
        set sc = $$$ERROR($$$GeneralError, "Invalid class name (use package.Name, letters and digits): " _ name)
        quit {}
    }
    if ##class(%Dictionary.ClassDefinition).%ExistsId(name) || ##class(%Dictionary.CompiledClass).%ExistsId(name) {
        set sc = $$$ERROR($$$GeneralError, "Class already exists: " _ name)
        quit {}
    }
    if kind = "routing" { set context = "EnsLib.MsgRouter.RoutingEngine", assist = "EnsLib.MsgRouter.RuleAssist" }
    elseif kind = "hl7" { set context = "EnsLib.HL7.MsgRouter.RoutingEngine", assist = "EnsLib.HL7.MsgRouter.RuleAssist" }
    elseif kind = "general" { set assist = "Ens.Rule.GeneralBusinessRuleAssist" }
    else {
        set sc = $$$ERROR($$$GeneralError, "kind must be routing, hl7 or general")
        quit {}
    }
    if (context = "") || '##class(%Dictionary.CompiledClass).%ExistsId(context) {
        set sc = $$$ERROR($$$GeneralError, "Context class does not exist: " _ context)
        quit {}
    }
    if (production '= "") && '##class(%ZHCMP.Portal.Interop.Util).CheckProduction(production, .sc) quit {}
    set def = ##class(Ens.Rule.Model.ruleDefinition).%New()
    set def.context = context, def.production = production, def.assistClass = assist, def.description = body.%Get("description")
    set rs = ##class(Ens.Rule.Model.ruleSet).%New()
    do def.ruleSets.Insert(rs)
    set result = ##class(%ZHCMP.Portal.Interop.Defs).Finish(name, "", def.SaveAs(name))
    do result.%Set("name", name)
    quit result
}

ClassMethod Delete(ns As %String, name As %String, Output sc As %Status) As %DynamicObject
{
    new $NAMESPACE
    quit:'##class(%ZHCMP.Portal.Interop.Util).Enter(ns, .sc) {}
    quit:'##class(%ZHCMP.Portal.Interop.Defs).Check(name, "Ens.Rule.Definition", "Business rule", .sc) {}
    quit:'##class(%ZHCMP.Portal.Interop.Defs).Editable(name, .sc) {}
    set sc = ##class(%ZHCMP.Portal.Interop.Defs).Remove(name)
    quit {"deleted": (name)}
}

/// Evaluate the rule on a test input. Routing rules get a fresh routing engine object as context (Document = the message,
/// Source = the sending item); general rules get a new context object with the property values of body.context.
/// Result {returnValue, reason, fired:[{rule, name, branch}], actions:[text], error}; evaluation errors are in `error`.
ClassMethod Test(ns As %String, name As %String, body As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    new $NAMESPACE
    quit:'##class(%ZHCMP.Portal.Interop.Util).Enter(ns, .sc) {}
    quit:'##class(%ZHCMP.Portal.Interop.Defs).Check(name, "Ens.Rule.Definition", "Business rule", .sc) {}
    set sc = ##class(Ens.Rule.Model.ruleDefinition).LoadFromClass(name, .def, 0)
    quit:$$$ISERR(sc) {}
    set context = def.context
    if (context = "") || '##class(%Dictionary.CompiledClass).%ExistsId(context) {
        set sc = $$$ERROR($$$GeneralError, "Context class does not exist: " _ context)
        quit {}
    }
    set err = "", rv = "", reason = ""
    if $CLASSMETHOD(context, "%Extends", "Ens.BusinessProcess") {
        // routing context: the message is the Document (the class the router handles)
        set doc = ##class(%ZHCMP.Portal.Interop.Defs).Input(body, body.%Get("docClass"), .source, .sc)
        quit:$$$ISERR(sc) {}
        set ctx = $CLASSMETHOD(context, "%New", "HCMPRuleTest")
        set ctx.Document = doc, ctx.Source = source
    } else {
        set ctx = $CLASSMETHOD(context, "%New")
        set props = body.%Get("context")
        if $ISOBJECT(props) {
            set it = props.%GetIterator()
            while it.%GetNext(.pn, .pv) {
                if '$MATCH(pn, "^[A-Za-z][A-Za-z0-9]*$") || '##class(%Dictionary.CompiledProperty).%ExistsId(context _ "||" _ pn) {
                    set sc = $$$ERROR($$$GeneralError, "Unknown property of " _ context _ ": " _ pn)
                    quit
                }
                set $PROPERTY(ctx, pn) = pv
            }
            quit:$$$ISERR(sc) {}
        }
    }
    // the rule may write trace output: keep it off the HTTP response
    set old = $IO, null = $SELECT($ZVERSION [ "Windows": "NUL", 1: "/dev/null")
    open null:"NW"
    use null
    try { set esc = ##class(Ens.Rule.Definition).EvaluateRules(name, "", ctx, "", .rv, .reason, "") } catch e { set esc = e.AsStatus() }
    use old
    close null
    if $$$ISERR(esc) set err = $SYSTEM.Status.GetErrorText(esc)
    set fired = [], actions = []
    set m = ##class(%Regex.Matcher).%New("rule#(\d+)\(([^)]*)\):(when#\d+|otherwise)", reason)
    while m.Locate() { do fired.%Push({"rule": (+m.Group(1)), "name": (m.Group(2)), "branch": (m.Group(3))}) }
    for i = 1:1:$LENGTH(rv, ";") { if $PIECE(rv, ";", i) '= "" do actions.%Push($PIECE(rv, ";", i)) }
    quit {"returnValue": (rv), "reason": (reason), "fired": (fired), "actions": (actions), "error": (err), "context": (context), "routing": (''$CLASSMETHOD(context, "%Extends", "Ens.BusinessProcess"))}
}

}
