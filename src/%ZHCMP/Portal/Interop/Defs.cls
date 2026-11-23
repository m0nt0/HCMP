/// Shared by the rule editor (%ZHCMP.Portal.Interop.Rules) and the DTL editor (%ZHCMP.Portal.Interop.Dtl), M18 phase 3: class checks,
/// "save = write the class + compile, put the old class back when the compile fails", property trees, and building a test input
/// (message body of an existing header, or pasted XML / HL7 text) without sending anything.
/// Errors that mean "no such class / message" contain "not found" (Dispatch -> 404).
Class %ZHCMP.Portal.Interop.Defs Extends %RegisteredObject
{

/// Class names the editors accept: package.Class, plain identifiers only (they reach $CLASSMETHOD only after Exists + IsA checks).
ClassMethod ValidName(name As %String) As %Boolean
{
    quit ($LENGTH(name) <= 200) && $MATCH(name, "^[A-Za-z][A-Za-z0-9]*(\.[A-Za-z][A-Za-z0-9]*)+$")
}

/// The class exists in the current namespace and extends super; else sc = "<kind> not found: name".
ClassMethod Check(name As %String, super As %String, kind As %String, Output sc As %Status) As %Boolean
{
    set sc = $$$OK
    if '..ValidName(name) || '##class(%Dictionary.CompiledClass).%ExistsId(name) || '$CLASSMETHOD(name, "%Extends", super) {
        set sc = $$$ERROR($$$GeneralError, kind _ " not found: " _ name)
        quit 0
    }
    quit 1
}

/// Writes need an own, non-product, non-deployed class definition.
ClassMethod Editable(name As %String, Output sc As %Status) As %Boolean
{
    set sc = $$$OK
    if ##class(%ZHCMP.Portal.Interop.Monitor).IsProduct(name) || '##class(%Dictionary.ClassDefinition).%ExistsId(name) || ##class(%Dictionary.CompiledClass).%OpenId(name).Deployed {
        set sc = $$$ERROR($$$GeneralError, name _ " cannot be edited here (product class, or deployed)")
        quit 0
    }
    quit 1
}

/// Class definition text as a stream, to put back after a failed compile; "" when the class does not exist yet.
ClassMethod Backup(name As %String) As %Stream.TmpCharacter
{
    quit:'##class(%Dictionary.ClassDefinition).%ExistsId(name) ""
    set stream = ##class(%Stream.TmpCharacter).%New()
    set items(name _ ".CLS") = ""
    set sc = $SYSTEM.OBJ.ExportToStream(.items, .stream, "/nodisplay")
    quit $SELECT($$$ISOK(sc): stream, 1: "")
}

/// Compile after a successful write (saveSC); on any failure put the class back (or remove a new one). Never throws: the result is
/// {saved, compiled, errors:[lines]} (compile errors are a result, not an HTTP error).
ClassMethod Finish(name As %String, backup, saveSC As %Status) As %DynamicObject
{
    set sc = saveSC
    if $$$ISOK(sc) set sc = $SYSTEM.OBJ.Compile(name, "ck-d")
    quit:$$$ISOK(sc) {"saved": 1, "compiled": 1, "errors": []}
    set errors = []
    set text = $TRANSLATE($SYSTEM.Status.GetErrorText(sc), $CHAR(13))
    for i = 1:1:$LENGTH(text, $CHAR(10)) {
        if $ZSTRIP($PIECE(text, $CHAR(10), i), "<>W") '= "" do errors.%Push($ZSTRIP($PIECE(text, $CHAR(10), i), "<>W"))
    }
    if $ISOBJECT(backup) {
        do backup.Rewind()
        do $SYSTEM.OBJ.LoadStream(backup, "ck-d")
    } else {
        do $SYSTEM.OBJ.Delete(name, "-d")
    }
    quit {"saved": 0, "compiled": 0, "errors": (errors)}
}

/// Delete a definition class (the caller checked it).
ClassMethod Remove(name As %String) As %Status
{
    quit $SYSTEM.OBJ.Delete(name, "-d")
}

/// Class names containing q (letters, digits, dots), for the class pickers: message/data classes (persistent, serial, registered),
/// the product's own only with system=1; at most 50.
ClassMethod Classes(ns As %String, q As %String, system As %Boolean = 0, Output sc As %Status) As %DynamicArray
{
    new $NAMESPACE
    set out = []
    quit:'##class(%ZHCMP.Portal.Interop.Util).Enter(ns, .sc) out
    if '$MATCH(q, "^[A-Za-z0-9.]{0,100}$") {
        set sc = $$$ERROR($$$GeneralError, "Invalid search text")
        quit out
    }
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT TOP 2000 Name FROM %Dictionary.CompiledClass WHERE Name LIKE ? AND Name NOT LIKE '%.%Adaptor' AND ClassType IN ('persistent', 'serial', '') AND Abstract = 0 ORDER BY Name", "%" _ q _ "%")
    while rs.%Next() && (out.%Size() < 50) {
        set n = rs.%Get("Name")
        if 'system && ##class(%ZHCMP.Portal.Interop.Monitor).IsProduct(n) continue
        do out.%Push(n)
    }
    quit out
}

/// Props in a namespace (Enter first).
ClassMethod PropsIn(ns As %String, class As %String, depth As %Integer, Output sc As %Status) As %DynamicArray
{
    new $NAMESPACE
    quit:'##class(%ZHCMP.Portal.Interop.Util).Enter(ns, .sc) []
    quit ..Props(class, depth, .sc)
}

/// Properties of a class as a flat list for pickers: {path (dotted), type, collection, object, depth}; objects are walked down to
/// `depth` levels (each class once per branch), %-properties are left out, at most 400 entries.
ClassMethod Props(class As %String, depth As %Integer = 3, Output sc As %Status) As %DynamicArray
{
    set sc = $$$OK, out = []
    if '$MATCH(class, "^%?[A-Za-z][A-Za-z0-9.]*$") || '##class(%Dictionary.CompiledClass).%ExistsId(class) {
        set sc = $$$ERROR($$$GeneralError, "Class not found: " _ class)
        quit out
    }
    set trail(class) = 1
    do ..Walk(class, "", 0, $SELECT(depth < 1: 1, depth > 5: 5, 1: depth), out, .trail)
    quit out
}

ClassMethod Walk(class As %String, prefix As %String, level As %Integer, max As %Integer, out As %DynamicArray, ByRef trail)
{
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT Name, Type, Collection FROM %Dictionary.CompiledProperty WHERE parent = ? AND Private = 0 AND Internal = 0 ORDER BY SequenceNumber", class)
    while rs.%Next() {
        quit:(out.%Size() >= 400)
        set n = rs.%Get("Name"), type = rs.%Get("Type")
        continue:($EXTRACT(n) = "%")
        set object = 0
        if (type '= "") && ##class(%Dictionary.CompiledClass).%ExistsId(type) {
            set kind = ##class(%Dictionary.CompiledClass).%OpenId(type).ClassType
            set object = ((kind = "persistent") || (kind = "serial") || (kind = ""))
        }
        do out.%Push({"path": (prefix _ n), "type": (type), "collection": (rs.%Get("Collection")), "object": (object), "depth": (level)})
        if object && ((level + 1) < max) && '$DATA(trail(type)) {
            set trail(type) = 1
            do ..Walk(type, prefix _ n _ ".", level + 1, max, out, .trail)
            kill trail(type)
        }
    }
}

/// Test input -> (object, sourceConfigName). From an existing message header id (needs HCMP_Messages, the HANDLER checks it) or from
/// pasted text: XML for %XML.Adaptor classes, HL7/EDI text for EnsLib.EDI.Document classes. class limits what can be instantiated.
ClassMethod Input(body As %DynamicObject, class As %String, Output source As %String, Output sc As %Status) As %RegisteredObject
{
    set sc = $$$OK, source = body.%Get("source")
    set id = body.%Get("messageId"), text = body.%Get("xml")
    if id '= "" {
        if '(id ? 1.N) || '##class(Ens.MessageHeader).%ExistsId(id) {
            set sc = $$$ERROR($$$GeneralError, "Message not found: " _ id)
            quit ""
        }
        set h = ##class(Ens.MessageHeader).%OpenId(id)
        set bc = h.MessageBodyClassName
        if (bc = "") || '##class(%Dictionary.CompiledClass).%ExistsId(bc) || (h.MessageBodyId = "") || '$CLASSMETHOD(bc, "%ExistsId", h.MessageBodyId) {
            set sc = $$$ERROR($$$GeneralError, "Message body not found: message " _ id)
            quit ""
        }
        if source = "" set source = h.SourceConfigName
        quit $CLASSMETHOD(bc, "%OpenId", h.MessageBodyId)
    }
    if text = "" {
        set sc = $$$ERROR($$$GeneralError, "Give a message id or the message text (XML)")
        quit ""
    }
    set class = $SELECT(body.%Get("docClass") '= "": body.%Get("docClass"), 1: class)
    if '..ValidName(class) || '##class(%Dictionary.CompiledClass).%ExistsId(class) {
        set sc = $$$ERROR($$$GeneralError, "Class not found: " _ class)
        quit ""
    }
    if $CLASSMETHOD(class, "%Extends", "EnsLib.EDI.Document") {
        quit $CLASSMETHOD(class, "ImportFromString", text, .sc)
    }
    if '$CLASSMETHOD(class, "%Extends", "%XML.Adaptor") {
        set sc = $$$ERROR($$$GeneralError, class _ " cannot be read from text (not XML-enabled)")
        quit ""
    }
    set reader = ##class(%XML.Reader).%New()
    set sc = reader.OpenString(text)
    quit:$$$ISERR(sc) ""
    do reader.Correlate(##class(%ZHCMP.Portal.Interop.Ops).XmlName(class), class)
    if 'reader.Next(.obj, .sc) || '$ISOBJECT($GET(obj)) {
        if $$$ISOK(sc) set sc = $$$ERROR($$$GeneralError, "No " _ class _ " element found in the text")
        quit ""
    }
    quit obj
}

/// An object as text for the test result: {format: xml|hl7|json|properties, text}.
ClassMethod Dump(obj) As %DynamicObject
{
    quit:'$ISOBJECT(obj) {"format": "none", "text": ""}
    set text = ""
    if obj.%Extends("EnsLib.EDI.Document") {
        do obj.OutputToString(.text)
        quit {"format": "hl7", "text": (text)}
    }
    if obj.%Extends("%XML.Adaptor") {
        set writer = ##class(%XML.Writer).%New()
        set writer.Indent = 1
        set sc = writer.OutputToString()
        if $$$ISOK(sc) set sc = writer.RootObject(obj)
        if $$$ISOK(sc) quit {"format": "xml", "text": (writer.GetXMLString())}
    }
    if obj.%Extends("%JSON.Adaptor") {
        set sc = obj.%JSONExportToString(.text, "aelsw")
        if $$$ISOK(sc) quit {"format": "json", "text": (text)}
    }
    set out = {}
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT Name FROM %Dictionary.CompiledProperty WHERE parent = ? AND Private = 0 AND Internal = 0 AND Collection = '' ORDER BY SequenceNumber", $CLASSNAME(obj))
    while rs.%Next() {
        set n = rs.%Get("Name")
        if $EXTRACT(n) '= "%" try { do out.%Set(n, $PROPERTY(obj, n)) } catch { }
    }
    quit {"format": "properties", "text": (out.%ToJSON())}
}

}
