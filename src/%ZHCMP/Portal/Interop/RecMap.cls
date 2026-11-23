/// Interoperability -> Record Mapper (M18 phase 4; EnsPortal.RecordMapper). A record map is a subclass of EnsLib.RecordMap.RecordMap whose XData
/// `RecordMap` holds the record structure (EnsLib.RecordMap.Model.Record). The SPA edits it as a generic node tree (%ZHCMP.Portal.Interop.Xml);
/// Save rebuilds the XML, reads it back through the model (validation = the product's own %ValidateObject), writes it with
/// Model.Record:SaveToClass and compiles (old class put back on error). "Generate" regenerates the object class
/// (EnsLib.RecordMap.Generator:GenerateObject) and the map's own GetObject/PutObject. Test parses pasted sample data with the compiled map and
/// returns the objects; nothing is stored. Complex record maps (EnsLib.RecordMap.ComplexMap) are listed and shown, not edited.
Class %ZHCMP.Portal.Interop.RecMap Extends %RegisteredObject
{

Parameter Super = "EnsLib.RecordMap.RecordMap";

Parameter NS = "http://www.intersystems.com/Ensemble/RecordMap";

ClassMethod List(ns As %String, Output sc As %Status) As %DynamicArray
{
    new $NAMESPACE
    quit:'##class(%ZHCMP.Portal.Interop.Util).Enter(ns, .sc) []
    set out = []
    for kind = "simple", "complex" {
        set rows = ##class(%ZHCMP.Portal.Interop.Monitor).Subclasses($SELECT(kind = "simple": ..#Super, 1: "EnsLib.RecordMap.ComplexMap"), 0)
        set it = rows.%GetIterator()
        while it.%GetNext(, .r) {
            continue:((r.name = ..#Super) || (r.name = "EnsLib.RecordMap.ComplexMap"))
            do r.%Set("kind", kind)
            do r.%Set("target", ..Target(r.name))
            do out.%Push(r)
        }
    }
    quit out
}

/// The object class a map generates (its OBJECTNAME parameter).
ClassMethod Target(name As %String) As %String
{
    set v = ""
    try { set v = $PARAMETER(name, "OBJECTNAME") } catch { }
    quit v
}

ClassMethod Kind(name As %String) As %String [ Private ]
{
    quit $SELECT(##class(%Dictionary.CompiledClass).%ExistsId(name) && $CLASSMETHOD(name, "%Extends", "EnsLib.RecordMap.ComplexMap"): "complex", 1: "simple")
}

/// {name, kind, editable, doc (root node), target, generated}.
ClassMethod Get(ns As %String, name As %String, Output sc As %Status) As %DynamicObject
{
    new $NAMESPACE
    quit:'##class(%ZHCMP.Portal.Interop.Util).Enter(ns, .sc) {}
    set kind = ..Kind(name)
    quit:'##class(%ZHCMP.Portal.Interop.Defs).Check(name, $SELECT(kind = "complex": "EnsLib.RecordMap.ComplexMap", 1: ..#Super), "Record map", .sc) {}
    set xname = $SELECT(kind = "complex": "ComplexMap", 1: "RecordMap")
    set x = ##class(%Dictionary.XDataDefinition).%OpenId(name _ "||" _ xname)
    if '$ISOBJECT(x) {
        set sc = $$$ERROR($$$GeneralError, "Record map has no " _ xname _ " definition of its own: " _ name)
        quit {}
    }
    set doc = ##class(%ZHCMP.Portal.Interop.Xml).ToJson(x.Data, .sc)
    quit:$$$ISERR(sc) {}
    set target = ..Target(name)
    quit {"name": (name), "kind": (kind), "doc": (doc), "target": (target),
          "editable": ($SELECT(kind = "complex": 0, 1: +##class(%ZHCMP.Portal.Interop.Defs).Editable(name))),
          "generated": ($SELECT(target = "": 0, 1: +##class(%Dictionary.CompiledClass).%ExistsId(target)))}
}

/// Node tree -> record model object (validated), sc = the error.
ClassMethod Model(name As %String, doc As %DynamicObject, Output sc As %Status) As %RegisteredObject [ Private ]
{
    set sc = $$$OK
    try {
        if '$ISOBJECT(doc) || (doc.%Get("t") '= "Record") throw ##class(%Exception.StatusException).CreateFromStatus($$$ERROR($$$GeneralError, "doc must be a Record element"))
        do doc.a.%Set("name", name)
        set xml = ##class(%ZHCMP.Portal.Interop.Xml).FromJson(doc, ..#NS)
        set reader = ##class(%XML.Reader).%New()
        set sc = reader.OpenString(xml)
        quit:$$$ISERR(sc)
        do reader.Correlate("Record", "EnsLib.RecordMap.Model.Record")
        if 'reader.Next(.rec, .sc) {
            if $$$ISOK(sc) set sc = $$$ERROR($$$GeneralError, "No Record element found")
            quit
        }
        set sc = rec.%ValidateObject(1)
    } catch e {
        set sc = e.AsStatus()
    }
    quit $SELECT($$$ISOK(sc): rec, 1: "")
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

/// Result {saved, compiled, errors}. The map is compiled; the object class is NOT regenerated (POST generate).
ClassMethod Save(ns As %String, name As %String, body As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    new $NAMESPACE
    quit:'##class(%ZHCMP.Portal.Interop.Util).Enter(ns, .sc) {}
    quit:'##class(%ZHCMP.Portal.Interop.Defs).Check(name, ..#Super, "Record map", .sc) {}
    quit:'##class(%ZHCMP.Portal.Interop.Defs).Editable(name, .sc) {}
    set rec = ..Model(name, body.%Get("doc"), .msc)
    quit:$$$ISERR(msc) ..Failed(msc)
    set backup = ##class(%ZHCMP.Portal.Interop.Defs).Backup(name)
    quit ##class(%ZHCMP.Portal.Interop.Defs).Finish(name, backup, rec.SaveToClass())
}

/// New record map: {name, target (object class), type delimited|fixedwidth}; one text field to start with.
ClassMethod Create(ns As %String, body As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    new $NAMESPACE
    quit:'##class(%ZHCMP.Portal.Interop.Util).Enter(ns, .sc) {}
    set name = body.%Get("name"), target = body.%Get("target"), type = body.%Get("type")
    if type = "" set type = "delimited"
    if '##class(%ZHCMP.Portal.Interop.Defs).ValidName(name) || '##class(%ZHCMP.Portal.Interop.Defs).ValidName(target) || '((type = "delimited") || (type = "fixedwidth")) {
        set sc = $$$ERROR($$$GeneralError, "Give a record map class name, an object class name (package.Name) and a type (delimited or fixedwidth)")
        quit {}
    }
    if ##class(%Dictionary.ClassDefinition).%ExistsId(name) || ##class(%Dictionary.CompiledClass).%ExistsId(name) {
        set sc = $$$ERROR($$$GeneralError, "Class already exists: " _ name)
        quit {}
    }
    set a = {"name": (name), "type": (type), "char_encoding": "UTF-8", "targetClassname": (target)}
    do a.%Set("recordTerminator", "\x0d\x0a") // the product's notation for CR LF (a JSON literal would swallow the backslash)
    set kids = []
    if type = "delimited" {
        do kids.%Push({"t": "Separators", "a": {}, "c": [{"t": "Separator", "a": {}, "x": ",", "c": []}]})
    } else {
        do a.%Set("paddingChars", " ")
    }
    set f = {"name": "Field1", "datatype": "%String"}
    if type = "fixedwidth" do f.%Set("width", "10")
    do kids.%Push({"t": "Field", "a": (f), "c": []})
    set rec = ..Model(name, {"t": "Record", "a": (a), "c": (kids)}, .msc)
    quit:$$$ISERR(msc) ..Failed(msc)
    set result = ##class(%ZHCMP.Portal.Interop.Defs).Finish(name, "", rec.SaveToClass())
    do result.%Set("name", name)
    quit result
}

/// Regenerate the object class(es) and the map's GetObject/PutObject. body: {structure 1..5 (default 1 = persistent), target}. Result {generated:[...], errors}.
ClassMethod Generate(ns As %String, name As %String, body As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    new $NAMESPACE
    quit:'##class(%ZHCMP.Portal.Interop.Util).Enter(ns, .sc) {}
    quit:'##class(%ZHCMP.Portal.Interop.Defs).Check(name, ..#Super, "Record map", .sc) {}
    quit:'##class(%ZHCMP.Portal.Interop.Defs).Editable(name, .sc) {}
    set structure = ##class(%ZHCMP.Portal.Interop.Util).Num(body.%Get("structure"), 1, 1, 5)
    set target = body.%Get("target")
    if (target '= "") && ('##class(%ZHCMP.Portal.Interop.Defs).ValidName(target) || ##class(%ZHCMP.Portal.Interop.Monitor).IsProduct(target)) {
        set sc = $$$ERROR($$$GeneralError, "Invalid object class name: " _ target)
        quit {}
    }
    set gsc = ##class(EnsLib.RecordMap.Generator).GenerateObject(name, .target, structure, 1, 2, 0, "ck-d", 0, .gen)
    set generated = [], k = ""
    for {
        set k = $ORDER(gen(k))
        quit:(k = "")
        do generated.%Push(k)
    }
    quit:$$$ISOK(gsc) {"generated": (generated), "target": (target), "errors": []}
    set r = ..Failed(gsc)
    quit {"generated": (generated), "target": (target), "errors": (r.errors)}
}

/// Delete the map; target=1 also its object class.
ClassMethod Delete(ns As %String, name As %String, target As %Boolean, Output sc As %Status) As %DynamicObject
{
    new $NAMESPACE
    quit:'##class(%ZHCMP.Portal.Interop.Util).Enter(ns, .sc) {}
    quit:'##class(%ZHCMP.Portal.Interop.Defs).Check(name, ..#Super, "Record map", .sc) {}
    quit:'##class(%ZHCMP.Portal.Interop.Defs).Editable(name, .sc) {}
    set sc = ##class(EnsLib.RecordMap.RecordMap).DeleteRecordMap(name, +target, 0, 1, .tc)
    quit:$$$ISERR(sc) {}
    set sc = ##class(%ZHCMP.Portal.Interop.Defs).Remove(name)
    if $$$ISOK(sc) && (tc '= "") && ##class(%Dictionary.ClassDefinition).%ExistsId(tc) && '##class(%ZHCMP.Portal.Interop.Monitor).IsProduct(tc) set sc = ##class(%ZHCMP.Portal.Interop.Defs).Remove(tc)
    quit {"deleted": (name)}
}

/// Parse the pasted sample records with the compiled map: {records:[{format,text}], count, error, rest}. At most 100 records.
ClassMethod Test(ns As %String, name As %String, body As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    new $NAMESPACE
    quit:'##class(%ZHCMP.Portal.Interop.Util).Enter(ns, .sc) {}
    quit:'##class(%ZHCMP.Portal.Interop.Defs).Check(name, ..#Super, "Record map", .sc) {}
    set data = body.%Get("data")
    if $ISOBJECT(data) || (data = "") {
        set sc = $$$ERROR($$$GeneralError, "Give the sample data to parse")
        quit {}
    }
    if '##class(%Dictionary.CompiledMethod).%ExistsId(name _ "||GetObject") || (..Target(name) = "") || '##class(%Dictionary.CompiledClass).%ExistsId(..Target(name)) {
        set sc = $$$ERROR($$$GeneralError, "The object class of " _ name _ " is not generated yet: run Regenerate first")
        quit {}
    }
    // GetObject reads from a device stream; a temp file is the supported test input ("for testing purposes, a file name may be passed")
    set file = ##class(%File).TempFilename("txt")
    set fs = ##class(%Stream.FileBinary).%New() // binary + UTF-8: a character stream would turn CR LF into LF
    set fs.Filename = file
    do fs.Write($ZCONVERT(data, "O", "UTF8"))
    do fs.%Save()
    kill fs
    set stream = ##class(%IO.FileStream).%New(file)
    set records = [], err = "", look = ""
    try {
        for n = 1:1:100 {
            quit:(stream.AtEnd && (look = ""))
            kill obj
            set psc = $CLASSMETHOD(name, "GetObject", stream, .obj, 0, .look)
            if $$$ISERR(psc) {
                // "no more data" after the last record is the normal end of the sample
                if $SYSTEM.Status.GetErrorText(psc) '[ "ErrStreamAtEnd" set err = $SYSTEM.Status.GetErrorText(psc)
                quit
            }
            quit:'$ISOBJECT($GET(obj))
            do records.%Push(##class(%ZHCMP.Portal.Interop.Defs).Dump(obj))
        }
    } catch e {
        set err = $SYSTEM.Status.GetErrorText(e.AsStatus())
    }
    kill stream
    do ##class(%File).Delete(file)
    quit {"records": (records), "count": (records.%Size()), "error": (err), "target": (..Target(name))}
}

}
