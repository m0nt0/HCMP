/// Interoperability -> Data Transformation (DTL) editor (M18 phase 3; EnsPortal.DTLEditor). The model is Ens.DTL.Transform, parsed from
/// the class XData `DTL` (Ens.DTL.Compiler:ParseStream); the SPA edits it as a JSON tree and Save rebuilds the objects, writes the
/// class (Ens.DTL.Utils:SaveDTLToClass) and COMPILES it. A compile error is a result ({saved:false, errors}); the old class is put
/// back (Defs.Finish). Test calls the compiled class's Transform() on an input object and returns the target; nothing is saved.
/// Code and SQL actions are kept as they are and shown read-only. Virtual document (HL7) property trees are not offered: the actions of
/// such transforms are still editable as text.
Class %ZHCMP.Portal.Interop.Dtl Extends %RegisteredObject
{

Parameter Types = ",assign,code,if,foreach,subtransform,switch,case,default,trace,group,comment,break,sql,";

// ---------------------------------------------------------------- model -> JSON

ClassMethod List(list) As %DynamicArray
{
    set out = []
    quit:'$ISOBJECT(list) out
    for i = 1:1:list.Count() { do out.%Push(..Node(list.GetAt(i))) }
    quit out
}

ClassMethod Node(n) As %DynamicObject
{
    set c = $ZCONVERT($PIECE(n.%ClassName(1), ".", 3), "L")
    set o = {"type": (c), "annotation": (n.Annotation), "languageOverride": (##class(%ZHCMP.Util.Compat).Prop(n, "LanguageOverride"))}
    do o.%Set("disabled", +n.Disabled, "boolean")
    if c = "assign" {
        do o.%Set("property", n.Property), o.%Set("value", n.Value), o.%Set("action", n.Action), o.%Set("key", n.Key)
    } elseif c = "code" {
        do n.Code.Rewind()
        do o.%Set("code", $SELECT(n.Code.Size: n.Code.Read(n.Code.Size), 1: ""))
    } elseif c = "sql" {
        do n.SQL.Rewind()
        do o.%Set("sql", $SELECT(n.SQL.Size: n.SQL.Read(n.SQL.Size), 1: ""))
    } elseif c = "if" {
        do o.%Set("condition", n.Condition), o.%Set("true", ..List(n.True)), o.%Set("false", ..List(n.False))
    } elseif c = "foreach" {
        do o.%Set("property", n.Property), o.%Set("key", n.Key), o.%Set("unload", +n.Unload, "boolean"), o.%Set("actions", ..List(n.Actions))
    } elseif c = "subtransform" {
        do o.%Set("class", n.Class), o.%Set("targetObj", n.TargetObj), o.%Set("sourceObj", n.SourceObj), o.%Set("aux", n.Aux)
    } elseif c = "switch" {
        set cases = []
        for i = 1:1:n.Cases.Count() { do cases.%Push(..Node(n.Cases.GetAt(i))) }
        do o.%Set("cases", cases)
    } elseif c = "case" {
        do o.%Set("condition", n.Condition), o.%Set("actions", ..List(n.Actions))
    } elseif (c = "default") || (c = "group") {
        do o.%Set("actions", ..List(n.Actions))
    } elseif (c = "trace") || (c = "break") {
        do o.%Set("value", n.Value)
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

ClassMethod Fill(list, arr As %DynamicArray, depth As %Integer)
{
    if depth > 40 do ..Fail("DTL nesting is too deep")
    quit:'$ISOBJECT(arr)
    for i = 0:1:arr.%Size() - 1 {
        set j = arr.%Get(i)
        if '$ISOBJECT(j) do ..Fail("Action expected")
        do list.Insert(..Build(j, depth + 1))
    }
}

ClassMethod Build(j As %DynamicObject, depth As %Integer)
{
    set t = ..Str(j, "type")
    if '(..#Types [ ("," _ t _ ",")) || (t = "") do ..Fail("Unknown DTL element: " _ t)
    set n = $CLASSMETHOD($CASE(t, "sql": "Ens.DTL.SQL", "subtransform": "Ens.DTL.SubTransform", "foreach": "Ens.DTL.ForEach", :"Ens.DTL." _ $ZCONVERT($EXTRACT(t), "U") _ $EXTRACT(t, 2, *)), "%New")
    set n.Annotation = ..Str(j, "annotation"), n.Disabled = +j.%Get("disabled")
    do ##class(%ZHCMP.Util.Compat).Set(n, "LanguageOverride", ..Str(j, "languageOverride"))
    if t = "assign" {
        set n.Property = ..Str(j, "property"), n.Value = ..Str(j, "value"), n.Action = ..Str(j, "action")
        if ..Str(j, "key") '= "" set n.Key = ..Str(j, "key")
        if n.Action = "" set n.Action = "set"
    } elseif t = "code" {
        do n.Code.Write(..Str(j, "code"))
    } elseif t = "sql" {
        do n.SQL.Write(..Str(j, "sql"))
    } elseif t = "if" {
        set n.Condition = ..Str(j, "condition")
        do ..Fill(n.True, j.true, depth), ..Fill(n.False, j.false, depth)
    } elseif t = "foreach" {
        set n.Property = ..Str(j, "property"), n.Unload = +j.%Get("unload")
        if ..Str(j, "key") '= "" set n.Key = ..Str(j, "key")
        do ..Fill(n.Actions, j.actions, depth)
    } elseif t = "subtransform" {
        set n.Class = ..Str(j, "class"), n.TargetObj = ..Str(j, "targetObj"), n.SourceObj = ..Str(j, "sourceObj"), n.Aux = ..Str(j, "aux")
    } elseif t = "switch" {
        if $ISOBJECT(j.cases) {
            for i = 0:1:j.cases.%Size() - 1 { do n.Cases.Insert(..Build(j.cases.%Get(i), depth + 1)) }
        }
    } elseif t = "case" {
        set n.Condition = ..Str(j, "condition")
        do ..Fill(n.Actions, j.actions, depth)
    } elseif (t = "default") || (t = "group") {
        do ..Fill(n.Actions, j.actions, depth)
    } elseif (t = "trace") || (t = "break") {
        set n.Value = ..Str(j, "value")
    }
    quit n
}

/// The transform object from the editor's JSON header (sourceClass, targetClass, ...) and action tree.
ClassMethod BuildTransform(j As %DynamicObject)
{
    set t = ##class(Ens.DTL.Transform).%New()
    set:'$ISOBJECT(t.Actions) t.Actions = ##class(Ens.DTL.ActionList).%New()  // 2024.1's %New leaves it empty
    set t.SourceClass = ..Str(j, "sourceClass"), t.TargetClass = ..Str(j, "targetClass")
    set t.SourceDocType = ..Str(j, "sourceDocType"), t.TargetDocType = ..Str(j, "targetDocType")
    set t.Create = $SELECT(..Str(j, "create") = "": "new", 1: ..Str(j, "create")), t.Language = $SELECT(..Str(j, "language") = "": "objectscript", 1: ..Str(j, "language"))
    set t.IgnoreMissingSource = ..Str(j, "ignoreMissingSource"), t.ReportErrors = ..Str(j, "reportErrors")
    do ##class(%ZHCMP.Util.Compat).Set(t, "GenerateEmptySegments", ..Str(j, "generateEmptySegments"))
    set t.TreatEmptyAsNull = +j.%Get("treatEmptyAsNull"), t.Annotation = ..Str(j, "annotation")
    if '$MATCH(t.Create, "^(new|copy|existing)$") do ..Fail("create must be new, copy or existing")
    if '$MATCH(t.Language, "^(objectscript|basic|python)$") do ..Fail("language must be objectscript, basic or python")
    do ..Fill(t.Actions, j.actions, 0)
    quit t
}

// ---------------------------------------------------------------- API

ClassMethod Header(t, name As %String) As %DynamicObject
{
    quit {"name": (name), "sourceClass": (t.SourceClass), "targetClass": (t.TargetClass), "sourceDocType": (t.SourceDocType), "targetDocType": (t.TargetDocType),
          "create": (t.Create), "language": (t.Language), "ignoreMissingSource": (t.IgnoreMissingSource), "reportErrors": (t.ReportErrors),
          "generateEmptySegments": (##class(%ZHCMP.Util.Compat).Prop(t, "GenerateEmptySegments")), "treatEmptyAsNull": (''t.TreatEmptyAsNull), "annotation": (t.Annotation)}
}

/// The transform of a DTL class: header attributes + action tree.
ClassMethod Get(ns As %String, name As %String, Output sc As %Status) As %DynamicObject
{
    new $NAMESPACE
    quit:'##class(%ZHCMP.Portal.Interop.Util).Enter(ns, .sc) {}
    quit:'##class(%ZHCMP.Portal.Interop.Defs).Check(name, "Ens.DataTransformDTL", "Data transformation", .sc) {}
    set x = ##class(%Dictionary.XDataDefinition).%OpenId(name _ "||DTL")
    if '$ISOBJECT(x) {
        set sc = $$$ERROR($$$GeneralError, "Data transformation has no DTL definition of its own: " _ name)
        quit {}
    }
    set sc = ##class(Ens.DTL.Compiler).ParseStream(.t, x.Data)
    quit:$$$ISERR(sc) {}
    set result = ..Header(t, name)
    do result.%Set("actions", ..List(t.Actions))
    do result.%Set("editable", +##class(%ZHCMP.Portal.Interop.Defs).Editable(name), "boolean")
    quit result
}

/// Write + compile; result {saved, compiled, errors}.
ClassMethod Save(ns As %String, name As %String, body As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    new $NAMESPACE
    quit:'##class(%ZHCMP.Portal.Interop.Util).Enter(ns, .sc) {}
    quit:'##class(%ZHCMP.Portal.Interop.Defs).Check(name, "Ens.DataTransformDTL", "Data transformation", .sc) {}
    quit:'##class(%ZHCMP.Portal.Interop.Defs).Editable(name, .sc) {}
    try {
        set t = ..BuildTransform(body)
    } catch e {
        set sc = e.AsStatus()
    }
    quit:$$$ISERR(sc) {}
    set backup = ##class(%ZHCMP.Portal.Interop.Defs).Backup(name)
    quit ##class(%ZHCMP.Portal.Interop.Defs).Finish(name, backup, ..SaveClass(name, t))
}

/// Writes the class. Ens.DTL.Utils has SaveDTLToClass from 2025.1; 2024.1 has only the editor page's (same signature).
ClassMethod SaveClass(name As %String, t) As %Status [ Private ]
{
    quit $CLASSMETHOD($SELECT(##class(%Dictionary.CompiledMethod).%ExistsId("Ens.DTL.Utils||SaveDTLToClass"): "Ens.DTL.Utils", 1: "EnsPortal.DTLEditor"), "SaveDTLToClass", name, t)
}

/// New, empty DTL class (sourceClass and targetClass are required).
ClassMethod Create(ns As %String, body As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    new $NAMESPACE
    quit:'##class(%ZHCMP.Portal.Interop.Util).Enter(ns, .sc) {}
    set name = body.%Get("name")
    if '##class(%ZHCMP.Portal.Interop.Defs).ValidName(name) {
        set sc = $$$ERROR($$$GeneralError, "Invalid class name (use package.Name, letters and digits): " _ name)
        quit {}
    }
    if ##class(%Dictionary.ClassDefinition).%ExistsId(name) || ##class(%Dictionary.CompiledClass).%ExistsId(name) {
        set sc = $$$ERROR($$$GeneralError, "Class already exists: " _ name)
        quit {}
    }
    if body.%Get("sourceDocType") = "" && '##class(%Dictionary.CompiledClass).%ExistsId(body.%Get("sourceClass")) {
        set sc = $$$ERROR($$$GeneralError, "Source class does not exist: " _ body.%Get("sourceClass"))
        quit {}
    }
    if body.%Get("targetDocType") = "" && '##class(%Dictionary.CompiledClass).%ExistsId(body.%Get("targetClass")) {
        set sc = $$$ERROR($$$GeneralError, "Target class does not exist: " _ body.%Get("targetClass"))
        quit {}
    }
    try {
        do body.%Set("actions", [])
        set t = ..BuildTransform(body)
    } catch e {
        set sc = e.AsStatus()
    }
    quit:$$$ISERR(sc) {}
    set result = ##class(%ZHCMP.Portal.Interop.Defs).Finish(name, "", ..SaveClass(name, t))
    do result.%Set("name", name)
    quit result
}

ClassMethod Delete(ns As %String, name As %String, Output sc As %Status) As %DynamicObject
{
    new $NAMESPACE
    quit:'##class(%ZHCMP.Portal.Interop.Util).Enter(ns, .sc) {}
    quit:'##class(%ZHCMP.Portal.Interop.Defs).Check(name, "Ens.DataTransformDTL", "Data transformation", .sc) {}
    quit:'##class(%ZHCMP.Portal.Interop.Defs).Editable(name, .sc) {}
    set sc = ##class(%ZHCMP.Portal.Interop.Defs).Remove(name)
    quit {"deleted": (name)}
}

/// Run the transform on a test input (message id or pasted text). Result {format, text, error, sourceClass, targetClass}.
ClassMethod Test(ns As %String, name As %String, body As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    new $NAMESPACE
    quit:'##class(%ZHCMP.Portal.Interop.Util).Enter(ns, .sc) {}
    quit:'##class(%ZHCMP.Portal.Interop.Defs).Check(name, "Ens.DataTransformDTL", "Data transformation", .sc) {}
    set source = $CLASSMETHOD(name, "GetSourceType")
    set in = ##class(%ZHCMP.Portal.Interop.Defs).Input(body, source, , .sc)
    quit:$$$ISERR(sc) {}
    set err = "", tgt = "", aux = ""
    set old = $IO, null = $SELECT($ZVERSION [ "Windows": "NUL", 1: "/dev/null")
    open null:"NW"
    use null
    try { set tsc = $CLASSMETHOD(name, "Transform", in, .tgt, .aux) } catch e { set tsc = e.AsStatus() }
    use old
    close null
    if $$$ISERR(tsc) set err = $SYSTEM.Status.GetErrorText(tsc)
    set out = ##class(%ZHCMP.Portal.Interop.Defs).Dump($GET(tgt))
    do out.%Set("error", err), out.%Set("sourceClass", source), out.%Set("targetClass", $CLASSMETHOD(name, "GetTargetType"))
    quit out
}

}
