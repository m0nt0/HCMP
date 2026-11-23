/// Interoperability -> Business Process (BPL) editor (M18 phase 4; EnsPortal.BPLEditor). The model is the BPL XML of the class XData `BPL`,
/// handed to the SPA as a generic node tree (%ZHCMP.Portal.Interop.Xml) so every activity round-trips; Save rebuilds the XML, checks it with
/// Ens.BPL.Parser, writes the XData (same steps as Ens.BPL.UI.BPLDocument:SaveBPLClass) and COMPILES the class. A parse or compile error is a
/// result ({saved:false, errors}), the old class is put back (%ZHCMP.Portal.Interop.Defs:Finish).
/// Errors that mean "no such class" contain "not found" (Dispatch -> 404).
Class %ZHCMP.Portal.Interop.Bpl Extends %RegisteredObject
{

Parameter Super = "Ens.BusinessProcessBPL";

ClassMethod List(ns As %String, system As %Boolean, Output sc As %Status) As %DynamicArray
{
    new $NAMESPACE
    quit:'##class(%ZHCMP.Portal.Interop.Util).Enter(ns, .sc) []
    quit ##class(%ZHCMP.Portal.Interop.Monitor).Subclasses(..#Super, system)
}

/// {name, editable, doc (root node), description}. A class whose BPL is stored as BPLError (saved with errors) is read as that text.
ClassMethod Get(ns As %String, name As %String, Output sc As %Status) As %DynamicObject
{
    new $NAMESPACE
    quit:'##class(%ZHCMP.Portal.Interop.Util).Enter(ns, .sc) {}
    quit:'##class(%ZHCMP.Portal.Interop.Defs).Check(name, ..#Super, "Business process", .sc) {}
    set x = ##class(%Dictionary.XDataDefinition).%OpenId(name _ "||BPL")
    if '$ISOBJECT(x) {
        set sc = $$$ERROR($$$GeneralError, "Business process has no BPL definition of its own (BPL block missing): " _ name)
        quit {}
    }
    set doc = ##class(%ZHCMP.Portal.Interop.Xml).ToJson(x.Data, .sc)
    quit:$$$ISERR(sc) {}
    set d = ##class(%Dictionary.ClassDefinition).%OpenId(name)
    quit {"name": (name), "doc": (doc), "description": ($SELECT($ISOBJECT(d): d.Description, 1: "")),
          "editable": (+##class(%ZHCMP.Portal.Interop.Defs).Editable(name)), "superClass": ($SELECT($ISOBJECT(d): d.Super, 1: ""))}
}

/// Node tree -> BPL XML text, checked with Ens.BPL.Parser (sc = the parse error). The root must be a process element.
ClassMethod Prepare(doc As %DynamicObject, Output xml As %String, Output sc As %Status) As %Boolean [ Private ]
{
    set sc = $$$OK
    try {
        if '$ISOBJECT(doc) || (doc.%Get("t") '= "process") throw ##class(%Exception.StatusException).CreateFromStatus($$$ERROR($$$GeneralError, "doc must be a <process> element"))
        set xml = ##class(%ZHCMP.Portal.Interop.Xml).FromJson(doc)
        set s = ##class(%GlobalCharacterStream).%New()
        do s.Write(xml)
        do s.Rewind()
        set parser = $CLASSMETHOD("Ens.BPL.Parser", "%New")
        set sc = parser.ParseStream(s, .proc)
        if $$$ISOK(sc) && ('$ISOBJECT($GET(proc))) set sc = $$$ERROR($$$GeneralError, "Not a BPL process")
    } catch e {
        set sc = e.AsStatus()
    }
    quit $$$ISOK(sc)
}

/// Write the BPL block (new class if needed); returns the save status. Mirrors Ens.BPL.UI.BPLDocument:SaveBPLClass.
ClassMethod Write(name As %String, xml As %String, Output parsedContext As %String) As %Status [ Private ]
{
    set sc = $$$OK
    try {
        set s = ##class(%GlobalCharacterStream).%New()
        do s.Write(xml)
        do s.Rewind()
        set parser = $CLASSMETHOD("Ens.BPL.Parser", "%New")
        set sc = parser.ParseStream(s, .proc)
        quit:$$$ISERR(sc)
        do s.Rewind()
        set def = ##class(%Dictionary.ClassDefinition).%OpenId(name)
        if $ISOBJECT(def) {
            set i = def.XDatas.FindObjectId(name _ "||BPL")
            if i '= "" do def.XDatas.RemoveAt(i)
            set i = def.XDatas.FindObjectId(name _ "||BPLError")
            if i '= "" do def.XDatas.RemoveAt(i)
        } else {
            set def = ##class(%Dictionary.ClassDefinition).%New()
            set def.Name = name, def.Super = ..#Super, def.ClassType = "persistent", def.ProcedureBlock = 1
        }
        if proc.ContextSuperClass '= "" { set def.DependsOn = proc.ContextSuperClass } else { do def.DependsOnReset() }
        set x = ##class(%Dictionary.XDataDefinition).%New()
        set x.Name = "BPL", x.Description = "BPL Definition", x.XMLNamespace = "http://www.intersystems.com/bpl"
        set x.parent = def
        set sc = x.Data.CopyFrom(s)
        quit:$$$ISERR(sc)
        set sc = def.%Save()
    } catch e {
        set sc = e.AsStatus()
    }
    quit sc
}

/// Result {saved, compiled, errors}: parse errors and compile errors alike.
ClassMethod Save(ns As %String, name As %String, body As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    new $NAMESPACE
    quit:'##class(%ZHCMP.Portal.Interop.Util).Enter(ns, .sc) {}
    quit:'##class(%ZHCMP.Portal.Interop.Defs).Check(name, ..#Super, "Business process", .sc) {}
    quit:'##class(%ZHCMP.Portal.Interop.Defs).Editable(name, .sc) {}
    if '..Prepare(body.%Get("doc"), .xml, .psc) quit ..Failed(psc)
    set backup = ##class(%ZHCMP.Portal.Interop.Defs).Backup(name)
    quit ##class(%ZHCMP.Portal.Interop.Defs).Finish(name, backup, ..Write(name, xml))
}

ClassMethod Failed(sc As %Status) As %DynamicObject [ Private ]
{
    set errors = []
    set text = $TRANSLATE($SYSTEM.Status.GetErrorText(sc), $CHAR(13))
    for i = 1:1:$LENGTH(text, $CHAR(10)) {
        if $ZSTRIP($PIECE(text, $CHAR(10), i), "<>W") '= "" do errors.%Push($ZSTRIP($PIECE(text, $CHAR(10), i), "<>W"))
    }
    quit {"saved": 0, "compiled": 0, "errors": (errors)}
}

/// New business process: empty sequence, request/response classes optional.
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
    set a = {}
    if body.%Get("request") = "" do body.%Set("request", "Ens.Request") // the BPL schema requires a request class
    for k = "request", "response" {
        set v = body.%Get(k)
        if (v '= "") && '##class(%ZHCMP.Portal.Interop.Defs).ValidName(v) {
            set sc = $$$ERROR($$$GeneralError, "Invalid " _ k _ " class: " _ v)
            quit
        }
        if v '= "" do a.%Set(k, v)
    }
    quit:$$$ISERR(sc) {}
    do a.%Set("language", "objectscript"), a.%Set("height", "2000"), a.%Set("width", "2000")
    set doc = {"t": "process", "a": (a), "c": [{"t": "sequence", "a": {}, "c": []}]}
    if '..Prepare(doc, .xml, .psc) quit ..Failed(psc)
    set result = ##class(%ZHCMP.Portal.Interop.Defs).Finish(name, "", ..Write(name, xml))
    do result.%Set("name", name)
    quit result
}

ClassMethod Delete(ns As %String, name As %String, Output sc As %Status) As %DynamicObject
{
    new $NAMESPACE
    quit:'##class(%ZHCMP.Portal.Interop.Util).Enter(ns, .sc) {}
    quit:'##class(%ZHCMP.Portal.Interop.Defs).Check(name, ..#Super, "Business process", .sc) {}
    quit:'##class(%ZHCMP.Portal.Interop.Defs).Editable(name, .sc) {}
    set sc = ##class(%ZHCMP.Portal.Interop.Defs).Remove(name)
    quit {"deleted": (name)}
}

}
