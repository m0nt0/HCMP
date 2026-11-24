/// Interoperability -> EDI schemas (HL7 v2, X12, ASTM; EnsLib.HL7.Schema, EnsLib.EDI.X12.Schema, EnsLib.EDI.ASTM.Schema), M18 phase 5.
/// Read: categories, message types / document structures, segments, data structures, the structure tree and the fields of an element.
/// Write: import a custom schema (XML text, via the product's SchemaXML.Import), delete a custom category. Render: an HL7 message
/// segment by segment against its DocType (also used by the Message Viewer). EDIFACT has no schema store of its own in 2026.3 (it
/// uses the X12 one), so it is listed under X12. Errors containing "not found" -> 404 (Dispatch).
Class %ZHCMP.Portal.Interop.Schemas Extends %RegisteredObject
{

/// The schema class of a standard, "" when unknown. Only these three names ever reach $CLASSMETHOD.
ClassMethod Cls(std As %String) As %String
{
    quit $CASE($ZCONVERT(std, "U"), "HL7": "EnsLib.HL7.Schema", "X12": "EnsLib.EDI.X12.Schema", "ASTM": "EnsLib.EDI.ASTM.Schema", : "")
}

ClassMethod Std(std As %String, Output sc As %Status) As %String
{
    set sc = $$$OK, c = ..Cls(std)
    if c = "" set sc = $$$ERROR($$$GeneralError, "Schema standard not found: " _ std)
    quit c
}

/// Category/type names are used in query arguments and global subscripts only; keep them plain.
ClassMethod Plain(s As %String) As %Boolean
{
    quit $MATCH(s, "[A-Za-z0-9_.-]{1,64}")
}

/// Rows of a class query as a list of $LB(col1..colN).
ClassMethod Rows(query As %String, args...) As %DynamicArray [ Private ]
{
    set out = [], rs = ##class(%ResultSet).%New(query)
    set sc = rs.Execute(args...)
    quit:$$$ISERR(sc) out
    set n = rs.GetColumnCount()
    while rs.Next() {
        set row = []
        for i = 1:1:n do row.%Push(rs.GetData(i))
        do out.%Push(row)
    }
    quit out
}

ClassMethod Categories(ns As %String, Output sc As %Status) As %DynamicArray
{
    new $NAMESPACE
    set result = []
    quit:'##class(%ZHCMP.Portal.Interop.Util).Enter(ns, .sc) result
    for std = "HL7", "X12", "ASTM" {
        set cats = []
        set rows = ..Rows(..Cls(std) _ ":TypeCategories", "")
        set it = rows.%GetIterator()
        while it.%GetNext(, .r) {
            do cats.%Push({"name": (r.%Get(0)), "description": (r.%Get(1)), "standard": (''r.%Get(2)), "base": (r.%Get(3))})
        }
        do result.%Push({"standard": (std), "categories": (cats)})
    }
    quit result
}

/// Contents of one category: HL7 message types + message structures, X12/ASTM document structures, segments, data structures.
ClassMethod Category(ns As %String, std As %String, cat As %String, Output sc As %Status) As %DynamicObject
{
    new $NAMESPACE
    quit:'##class(%ZHCMP.Portal.Interop.Util).Enter(ns, .sc) {}
    set cls = ..Std(std, .sc)
    quit:$$$ISERR(sc) {}
    if '..Exists(cls, cat, .info) { set sc = $$$ERROR($$$GeneralError, "Schema category not found: " _ cat) quit {} }
    set prefix = cat _ ":", out = {"standard": ($ZCONVERT(std, "U")), "category": (cat), "isStandard": (''info.%Get(2)), "base": (info.%Get(3)), "description": (info.%Get(1))}
    set out.messageTypes = $SELECT(cls [ "HL7": ..Names(cls _ ":MessageTypes", prefix, 1, cat), 1: [])
    set out.structures = ..Names($SELECT(cls [ "HL7": cls _ ":MessageStructures", 1: cls _ ":DocStructures"), prefix, 1, cat)
    set out.segments = ..Names(cls _ ":SegTypes", prefix, 1, cat, "0")
    set out.dataStructures = $SELECT(cls [ "ASTM": [], 1: ..Names(cls _ ":DataStructures", prefix, 1, cat))
    quit out
}

/// Names of a query with prefix "cat:" removed (+ description); at most 3000 rows.
ClassMethod Names(query As %String, prefix As %String, base As %Boolean, cat As %String, level As %String = "") As %DynamicArray [ Private ]
{
    set out = [], n = 0
    set rs = ##class(%ResultSet).%New(query)
    if level '= "" { set sc = rs.Execute(cat, level) } else { set sc = rs.Execute(cat) }
    quit:$$$ISERR(sc) out
    while rs.Next() && ($INCREMENT(n) <= 3000) {
        set name = rs.GetData(1)
        if $EXTRACT(name, 1, $LENGTH(prefix)) = prefix set name = $EXTRACT(name, $LENGTH(prefix) + 1, *)
        do out.%Push({"name": (name), "description": (rs.GetData($SELECT(level = "": 2, 1: 3)))})
    }
    quit out
}

ClassMethod Exists(cls As %String, cat As %String, Output info) As %Boolean [ Private ]
{
    quit:'..Plain(cat) 0
    set rows = ..Rows(cls _ ":TypeCategories", ""), it = rows.%GetIterator()
    while it.%GetNext(, .r) {
        if r.%Get(0) = cat set info = r quit
    }
    quit $ISOBJECT($GET(info))
}

/// Structure tree of a message type / document structure.
ClassMethod Structure(ns As %String, std As %String, cat As %String, name As %String, Output sc As %Status) As %DynamicObject
{
    new $NAMESPACE
    quit:'##class(%ZHCMP.Portal.Interop.Util).Enter(ns, .sc) {}
    set cls = ..Std(std, .sc)
    quit:$$$ISERR(sc) {}
    if '..Exists(cls, cat) || '..Plain(name) { set sc = $$$ERROR($$$GeneralError, "Schema structure not found: " _ cat _ ":" _ name) quit {} }
    kill c
    set type = cat _ ":" _ name
    // an HL7 message type (ADT_A04) is shown through the structure it maps to (ADT_A01)
    if cls [ "HL7" { set dt = $CLASSMETHOD(cls, "ResolveSchemaTypeToDocType", cat, name, .tsc) if ($$$ISOK(tsc)) && (dt '= "") set type = dt }
    do $CLASSMETHOD(cls, "GetContentArray", .c, "source", type, 1, 1)
    if '$DATA(c) { set sc = $$$ERROR($$$GeneralError, "Schema structure not found: " _ cat _ ":" _ name) quit {} }
    quit {"standard": ($ZCONVERT(std, "U")), "category": (cat), "name": (name), "items": (..Items(.c))}
}

/// Content array to nested JSON. A group has numeric children, a name ending in two parentheses repeats.
ClassMethod Tree(ByRef c As %String, Output out As %DynamicArray)
{
    set out = [], k = ""
    for {
        set k = $ORDER(c(k))
        quit:(k = "")
        continue:(k '= +k)
        set name = $GET(c(k, "name")), node = {}
        do node.%Set("name", $PIECE($PIECE(name, "()"), ":", 1, *)), node.%Set("repeating", (name [ "()")), node.%Set("optional", (''$GET(c(k, "opt"))))
        set type = $GET(c(k, "type"))
        do node.%Set("type", $PIECE(type, "()"))
        if $GET(c(k)) > 0 {
            merge sub = c(k)
            do ..Tree(.sub, .kids), node.%Set("children", kids)
            kill sub
        }
        do out.%Push(node)
    }
}

ClassMethod Items(ByRef c As %String) As %DynamicArray
{
    do ..Tree(.c, .out)
    quit out
}

/// kind: segments (fields of a segment) or datastructures (components of a data structure).
ClassMethod Element(ns As %String, std As %String, cat As %String, kind As %String, name As %String, Output sc As %Status) As %DynamicObject
{
    new $NAMESPACE
    quit:'##class(%ZHCMP.Portal.Interop.Util).Enter(ns, .sc) {}
    set cls = ..Std(std, .sc)
    quit:$$$ISERR(sc) {}
    if '..Exists(cls, cat) || '..Plain(name) { set sc = $$$ERROR($$$GeneralError, "Schema element not found: " _ cat _ ":" _ name) quit {} }
    kill c
    if kind = "segments" {
        if cls [ "HL7" { do ..Content(cls, "getFieldsContentArray", .c, cat, name, $LISTBUILD(1, 0, 1)) } else { do ..Content(cls, "getFieldsContentArray", .c, cat, name, $LISTBUILD(1, 1)) }
    } elseif cls [ "X12" {
        do ..Content(cls, "getCompositesContentArray", .c, cat, name, $LISTBUILD(1, 1))
    } elseif cls [ "HL7" {
        do ..Content(cls, "getComponentsContentArray", .c, cat, name, $LISTBUILD(1, 0, 1))
    } else {
        do ..Content(cls, "getComponentsContentArray", .c, cat, name, $LISTBUILD(1, 1))
    }
    if '$DATA(c) { set sc = $$$ERROR($$$GeneralError, "Schema element not found: " _ cat _ ":" _ name) quit {} }
    set fields = [], k = ""
    for {
        set k = $ORDER(c(k))
        quit:(k = "")
        continue:(k '= +k)
        set nm = $GET(c(k, "name")), type = $GET(c(k, "type")), req = $GET(c(k, "opt")), vals = $GET(c(k, "vals"))
        // 2025.3: the content array carries no description/required/values (2026.x does, via the extra options). Required and allowed
        // values are rebuilt for HL7 from the schema global; descriptions do not exist in 2025.3 and stay empty.
        set desc = $GET(c(k, "desc"))
        if (desc = "") && (req = "") && (vals = "") { do ..Detail(cls, cat, kind, name, k, .desc, .req, .vals) }
        // 2026.x names carry a leading ":" (segment fields) - 2025.3 component names do not
        do fields.%Push({"n": (k), "name": ($PIECE($PIECE(nm, "()"), ":", $SELECT(nm [ ":": 2, 1: 1), *)), "repeating": (nm [ "()"), "description": (desc), "required": (req),
            "type": ($PIECE($PIECE(type, "()"), ":", $LENGTH($PIECE(type, "()"), ":"))), "typeIsStructure": (type [ ":"), "values": (vals)})
    }
    quit {"standard": ($ZCONVERT(std, "U")), "category": (cat), "kind": (kind), "name": (name), "fields": (fields)}
}

/// Import a custom schema from XML text (the product's own schema XML, <Category ...>). The category is created or replaced.
ClassMethod Import(ns As %String, std As %String, xml As %String, Output sc As %Status) As %DynamicObject
{
    new $NAMESPACE
    quit:'##class(%ZHCMP.Portal.Interop.Util).Enter(ns, .sc) {}
    set cls = ..Std(std, .sc)
    quit:$$$ISERR(sc) {}
    if $ZSTRIP(xml, "<>W") = "" { set sc = $$$ERROR($$$GeneralError, "The schema XML is empty") quit {} }
    set file = ##class(%File).TempFilename("xml")
    set s = ##class(%Stream.FileCharacter).%New()
    set s.Filename = file
    do s.Write(xml)
    set sc = s.%Save()
    kill s
    set cat = "", old = $IO, null = $SELECT($ZVERSION [ "Windows": "NUL", 1: "/dev/null")
    if $$$ISOK(sc) {
        open null:"NW"
        use null
        try { set sc = $CLASSMETHOD(cls _ "XML", "Import", file, .cat) } catch e { set sc = e.AsStatus() }
        use old
        close null
    }
    do ##class(%File).Delete(file)
    quit:$$$ISERR(sc) {}
    quit {"imported": (cat), "standard": ($ZCONVERT(std, "U"))}
}

/// Delete a custom category (the standard ones are read-only).
ClassMethod Delete(ns As %String, std As %String, cat As %String, Output sc As %Status) As %DynamicObject
{
    new $NAMESPACE
    quit:'##class(%ZHCMP.Portal.Interop.Util).Enter(ns, .sc) {}
    set cls = ..Std(std, .sc)
    quit:$$$ISERR(sc) {}
    if '..Exists(cls, cat, .info) { set sc = $$$ERROR($$$GeneralError, "Schema category not found: " _ cat) quit {} }
    if info.%Get(2) { set sc = $$$ERROR($$$GeneralError, "Category " _ cat _ " is a standard schema and cannot be deleted") quit {} }
    set doc = $CASE($ZCONVERT(std, "U"), "HL7": "HL7", "X12": "X12", : "ASTM")
    set old = $IO, null = $SELECT($ZVERSION [ "Windows": "NUL", 1: "/dev/null")
    open null:"NW"
    use null
    try { set sc = $CLASSMETHOD(cls _ "Document", "Delete", cat _ "." _ doc) } catch e { set sc = e.AsStatus() }
    use old
    close null
    if $$$ISOK(sc) && ..Exists(cls, cat) { set sc = $$$ERROR($$$GeneralError, "Category " _ cat _ " could not be deleted") }
    quit:$$$ISERR(sc) {}
    quit {"deleted": (cat)}
}

// ---- HL7 rendering

/// Segment by segment: [{name, inStructure, fields:[{n, name, description, type, required, value}]}] of an HL7 message object against
/// its DocType. Field names/descriptions come from the schema category of the DocType ("2.5:ADT_A01" -> category 2.5).
ClassMethod Render(msg) As %DynamicObject
{
    if msg.DocType = "" do ..Guess(msg)
    set docType = msg.DocType, cat = $PIECE(docType, ":", 1), struct = $PIECE(docType, ":", 2)
    do ..StructureSegments(cat, struct, .known, .resolved)
    set segs = [], n = msg.SegCount, max = 400
    for i = 1:1:$SELECT(n > max: max, 1: n) {
        set seg = msg.GetSegmentAt(i)
        continue:'$ISOBJECT(seg)
        set name = seg.Name
        if '$DATA(meta(name)) do ..SegMeta(cat, name, .meta)
        set fields = [], fc = seg.Count
        for f = 1:1:fc {
            set v = seg.GetValueAt(f)
            continue:(v = "")
            do fields.%Push({"n": (f), "name": ($GET(meta(name, f, "name"))), "description": ($GET(meta(name, f, "desc"))), "type": ($GET(meta(name, f, "type"))),
                "required": ($GET(meta(name, f, "opt"))), "value": ($EXTRACT(v, 1, 2000))})
        }
        do segs.%Push({"name": (name), "inStructure": ('resolved || $DATA(known(name))), "fields": (fields)})
    }
    quit {"docType": (docType), "category": (cat), "structure": (struct), "segmentCount": (n), "truncated": (n > max), "segments": (segs)}
}

/// The distinct segment names of a message structure go to the array known. Returns 0 when the structure cannot be resolved.
ClassMethod StructureSegments(cat As %String, struct As %String, ByRef known As %String, Output ok As %Boolean)
{
    set ok = 0
    quit:('..Plain(cat) || '..Plain(struct))
    kill c, known
    try { do ##class(EnsLib.HL7.Schema).GetContentArray(.c, "source", cat _ ":" _ struct, 1, 1) } catch { quit }
    quit:'$DATA(c)
    do ..Collect(.c, .known)
    set ok = 1
}

/// DocType of a message that has none: version (MSH-12) + type (MSH-9 "ADT^A01" -> ADT_A01) resolved through the schema.
ClassMethod Guess(msg) [ Private ]
{
    try {
        set msh = msg.GetSegmentAt(1), ver = $PIECE(msh.GetValueAt(12), "^", 1), t = msh.GetValueAt(9)
        set type = $PIECE(t, "^", 1) _ $SELECT($PIECE(t, "^", 2) = "": "", 1: "_" _ $PIECE(t, "^", 2))
        quit:('..Plain(ver) || '..Plain(type))
        set dt = ##class(EnsLib.HL7.Schema).ResolveSchemaTypeToDocType(ver, type, .sc)
        if $$$ISOK(sc) && (dt '= "") set msg.DocType = dt
    } catch { }
}

ClassMethod Collect(ByRef c As %String, ByRef known As %String) [ Private ]
{
    set k = ""
    for {
        set k = $ORDER(c(k))
        quit:(k = "")
        continue:(k '= +k)
        set nm = $PIECE($GET(c(k, "name")), "()")
        if nm '= "" set known($EXTRACT(nm, 1, 3)) = 1
        if $GET(c(k)) > 0 {
            merge sub = c(k)
            do ..Collect(.sub, .known)
            kill sub
        }
    }
}

/// 2025.3 detail of one field/component: description (the product's GetDescription, all standards), and for HL7 the usage (R/O/B...)
/// and allowed values from the schema global ^EnsHL7.Schema (same layout in 2025.3 and 2026.x).
ClassMethod Detail(cls As %String, cat As %String, kind As %String, name As %String, k As %Integer, Output desc As %String, Output req As %String, Output vals As %String) [ Private ]
{
    set desc = "", req = "", vals = ""
    quit:('..Plain(cat) || '..Plain(name))
    set node = $SELECT(kind = "segments": "SS", cls [ "HL7": "DT", 1: "CS")
    try { set desc = $CLASSMETHOD(cls, "GetDescription", node _ ":" _ cat _ ":" _ name, k) } catch { }
    quit:(cls '[ "HL7")
    set fld = $LISTGET($GET(^EnsHL7.Schema(cat, node, name)), k)
    set req = $SELECT(node = "SS": $LISTGET(fld, 5), 1: $LISTGET(fld, 4))
    set t = $GET(^EnsHL7.Schema(cat, node, name, "tables", k)), v = ""
    quit:(t = "")
    for {
        set v = $ORDER(^EnsHL7.Schema($PIECE(t, ":"), "CT", $PIECE(t, ":", 2), v))
        quit:(v = "")
        set vals = vals _ $SELECT(vals = "": "", 1: ",") _ v
    }
}

/// The product's get*ContentArray(.c, "source", cat, name, <options>) take more trailing options in 2026.x than in 2025.3
/// (getFieldsContentArray: 2025.3 = pLevel only): pass only as many of the options as the method declares.
ClassMethod Content(cls As %String, method As %String, ByRef c, cat As %String, name As %String, options As %List) [ Private ]
{
    set spec = ##class(%Dictionary.CompiledMethod).%OpenId(cls _ "||" _ method).FormalSpec
    set n = $SELECT(($LENGTH(spec, ",") - 4) < $LISTLENGTH(options): $LENGTH(spec, ",") - 4, 1: $LISTLENGTH(options)), a = 0
    for i = 1:1:n { set a(i) = $LIST(options, i), a = i }
    do $CLASSMETHOD(cls, method, .c, "source", cat, name, a...)
}

ClassMethod SegMeta(cat As %String, name As %String, ByRef meta As %String) [ Private ]
{
    set meta(name) = 1
    quit:('..Plain(cat) || '..Plain(name))
    kill c
    try { do ..Content("EnsLib.HL7.Schema", "getFieldsContentArray", .c, cat, name, $LISTBUILD(1, 1, 1)) } catch { quit }
    set k = ""
    for {
        set k = $ORDER(c(k))
        quit:(k = "")
        continue:(k '= +k)
        set meta(name, k, "name") = $PIECE($PIECE($GET(c(k, "name")), "()"), ":", 2, *)
        set meta(name, k, "desc") = $GET(c(k, "desc")), meta(name, k, "opt") = $GET(c(k, "opt"))
        if meta(name, k, "desc") = "" && (meta(name, k, "opt") = "") { do ..Detail("EnsLib.HL7.Schema", cat, "segments", name, k, .d, .r, .v) set meta(name, k, "desc") = d, meta(name, k, "opt") = r }
        set meta(name, k, "type") = $PIECE($PIECE($GET(c(k, "type")), "()"), ":", $LENGTH($PIECE($GET(c(k, "type")), "()"), ":"))
    }
}

/// POST /schemas/render: text (HL7 v2) + optional docType ("2.5:ADT_A01"); nothing is stored.
ClassMethod RenderText(ns As %String, text As %String, docType As %String, Output sc As %Status) As %DynamicObject
{
    new $NAMESPACE
    quit:'##class(%ZHCMP.Portal.Interop.Util).Enter(ns, .sc) {}
    if $ZSTRIP(text, "<>W") = "" { set sc = $$$ERROR($$$GeneralError, "The message text is empty") quit {} }
    set msg = ##class(EnsLib.HL7.Message).ImportFromString($TRANSLATE(text, $CHAR(10), $CHAR(13)), .sc)
    quit:$$$ISERR(sc) {}
    if '$ISOBJECT(msg) { set sc = $$$ERROR($$$GeneralError, "The text is not an HL7 v2 message") quit {} }
    if docType '= "" set msg.DocType = docType
    quit ..Render(msg)
}

}
