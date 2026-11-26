/// Interoperability -> Message Viewer and Event Log (SQL on Ens.MessageHeader / Ens_Util.Log, as EnsPortal.MessageViewer and
/// EnsPortal.EventLog do). Phase 1 of M18: search, detail + session trace (ordered list), resend, log search.
Class %ZHCMP.Portal.Interop.Messages Extends %RegisteredObject
{

/// Ens.DataType.MessageStatus / MessageType / LogType value lists: the logical (SQL) value is the 1-based position.
Parameter StatusNames = "Created,Queued,Delivered,Discarded,Suspended,Deferred,Aborted,Error,Completed";

Parameter TypeNames = "Request,Response";

Parameter LogTypeNames = "Assert,Error,Warning,Info,Trace,Alert";

Parameter Columns = "ID, SessionId, SuperSession, %EXTERNAL(Type) AS TypeName, %EXTERNAL(Status) AS StatusName, IsError, SourceConfigName, TargetConfigName, MessageBodyClassName, MessageBodyId, TimeCreated, TimeProcessed, Priority, Description, CorrespondingMessageId, BusinessProcessId, Resent";

/// f: from, to (UTC ISO), source, target, status (csv names), type, session, error (1 = only errors), page, pageSize.
ClassMethod Search(ns As %String, f As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    new $NAMESPACE
    quit:'##class(%ZHCMP.Portal.Interop.Util).Enter(ns, .sc) {}
    set where = "1 = 1", n = 0
    set v = ##class(%ZHCMP.Portal.Interop.Util).Ts(f.%Get("from"))
    if v '= "" set where = where _ " AND TimeCreated >= ?", n = n + 1, p(n) = v
    set v = ##class(%ZHCMP.Portal.Interop.Util).Ts(f.%Get("to"))
    if v '= "" set where = where _ " AND TimeCreated <= ?", n = n + 1, p(n) = v
    if f.%Get("source") '= "" set where = where _ " AND SourceConfigName = ?", n = n + 1, p(n) = f.%Get("source")
    if f.%Get("target") '= "" set where = where _ " AND TargetConfigName = ?", n = n + 1, p(n) = f.%Get("target")
    if f.%Get("session") '= "" {
        set where = where _ " AND SessionId = ?", n = n + 1, p(n) = +f.%Get("session")
    }
    if f.%Get("status") '= "" {
        set ids = ..Ids(f.%Get("status"), ..#StatusNames)
        set where = where _ " AND Status IN (" _ $SELECT(ids = "": "0", 1: $LISTTOSTRING(ids)) _ ")"
    }
    if f.%Get("type") '= "" {
        set ids = ..Ids(f.%Get("type"), ..#TypeNames)
        set where = where _ " AND Type IN (" _ $SELECT(ids = "": "0", 1: $LISTTOSTRING(ids)) _ ")"
    }
    if +f.%Get("error") set where = where _ " AND IsError = 1"
    set size = ##class(%ZHCMP.Portal.Interop.Util).Num(f.%Get("pageSize"), 50, 1, 200)
    set page = ##class(%ZHCMP.Portal.Interop.Util).Num(f.%Get("page"), 1, 1, 1000000)
    quit ..Page("Ens.MessageHeader", ..#Columns, where, .p, n, "ID DESC", page, size, "message", .sc)
}

/// Names (csv, case-insensitive) -> $LB of logical values within the value list.
ClassMethod Ids(csv As %String, names As %String) As %List
{
    set out = ""
    for i = 1:1:$LENGTH(csv, ",") {
        set k = $LISTFIND($LISTFROMSTRING($ZCONVERT(names, "L")), $ZCONVERT($ZSTRIP($PIECE(csv, ",", i), "<>W"), "L"))
        set:k out = out _ $LB(k)
    }
    quit out
}

/// One page of a query. TOP + %VID instead of LIMIT/OFFSET, which only exist from IRIS 2025.1.
ClassMethod PageSQL(cols As %String, table As %String, where As %String, order As %String, page As %Integer, size As %Integer) As %String
{
    set off = (page - 1) * size
    quit "SELECT * FROM (SELECT TOP " _ (off + size) _ " " _ cols _ " FROM " _ table _ " WHERE " _ where _ " ORDER BY " _ order _ ") WHERE %VID > " _ off
}

/// Shared pager: total + one page of rows as objects.
ClassMethod Page(table As %String, cols As %String, where As %String, ByRef p, n As %Integer, order As %String, page As %Integer, size As %Integer, kind As %String, Output sc As %Status) As %DynamicObject
{
    set sc = $$$OK, p = n
    set statement = ##class(%SQL.Statement).%New()
    set sc = statement.%Prepare("SELECT COUNT(*) FROM " _ table _ " WHERE " _ where)
    quit:$$$ISERR(sc) {}
    set rs = statement.%Execute(p...)
    do rs.%Next()
    set total = rs.%GetData(1)
    set statement = ##class(%SQL.Statement).%New()
    set sc = statement.%Prepare(..PageSQL(cols, table, where, order, page, size))
    quit:$$$ISERR(sc) {}
    set rs = statement.%Execute(p...)
    set rows = []
    while rs.%Next() {
        do rows.%Push($SELECT(kind = "message": ..MessageRow(rs), 1: ..LogRow(rs)))
    }
    quit {"total": (total), "page": (page), "pageSize": (size), "rows": (rows)}
}

ClassMethod MessageRow(rs) As %DynamicObject
{
    quit {
        "id": (rs.%Get("ID")), "sessionId": (rs.%Get("SessionId")), "superSession": (rs.%Get("SuperSession")),
        "type": (rs.%Get("TypeName")), "status": (rs.%Get("StatusName")), "isError": (''rs.%Get("IsError")),
        "source": (rs.%Get("SourceConfigName")), "target": (rs.%Get("TargetConfigName")),
        "bodyClass": (rs.%Get("MessageBodyClassName")), "bodyId": (rs.%Get("MessageBodyId")),
        "timeCreated": (##class(%ZHCMP.Portal.Interop.Util).Iso(rs.%Get("TimeCreated"))), "timeProcessed": (##class(%ZHCMP.Portal.Interop.Util).Iso(rs.%Get("TimeProcessed"))),
        "priority": (rs.%Get("Priority")), "description": (rs.%Get("Description")),
        "correspondingId": (rs.%Get("CorrespondingMessageId")), "processId": (rs.%Get("BusinessProcessId")),
        "resent": (''rs.%Get("Resent"))
    }
}

/// Header + body + the other messages of its session (ordered by id = the order they were created).
ClassMethod Detail(ns As %String, id As %String, Output sc As %Status) As %DynamicObject
{
    new $NAMESPACE
    quit:'##class(%ZHCMP.Portal.Interop.Util).Enter(ns, .sc) {}
    set header = ..One(id, .sc)
    quit:$$$ISERR(sc) {}
    set trace = []
    set statement = ##class(%SQL.Statement).%New()
    set sc = statement.%Prepare("SELECT TOP 500 " _ ..#Columns _ " FROM Ens.MessageHeader WHERE SessionId = ? ORDER BY ID")
    quit:$$$ISERR(sc) {}
    set rs = statement.%Execute(header.sessionId)
    while rs.%Next() { do trace.%Push(..MessageRow(rs)) }
    quit {"header": (header), "body": (..Body(header.bodyClass, header.bodyId)), "trace": (trace)}
}

ClassMethod One(id As %String, Output sc As %Status) As %DynamicObject
{
    set sc = $$$OK
    set statement = ##class(%SQL.Statement).%New()
    set sc = statement.%Prepare("SELECT " _ ..#Columns _ " FROM Ens.MessageHeader WHERE ID = ?")
    quit:$$$ISERR(sc) {}
    set rs = statement.%Execute(+id)
    if 'rs.%Next() {
        set sc = $$$ERROR($$$GeneralError, "Message not found: " _ id)
        quit {}
    }
    quit ..MessageRow(rs)
}

/// The message body as text: a stream's content, else XML (when the class is XML-enabled) and a property list.
ClassMethod Body(class As %String, id As %String) As %DynamicObject
{
    set out = {"class": (class), "id": (id), "kind": "none", "text": "", "xml": "", "properties": [], "truncated": 0}
    quit:((class = "") || (id = "")) out
    try {
        if '##class(%Dictionary.CompiledClass).%ExistsId(class) {
            set out.kind = "missing"
            quit
        }
        set obj = $CLASSMETHOD(class, "%OpenId", id)
        if '$ISOBJECT(obj) {
            set out.kind = "missing"
            quit
        }
        set max = 65536
        set stream = ""
        if ##class(%Dictionary.CompiledProperty).%ExistsId(class _ "||Stream") && $ISOBJECT(obj.Stream) && obj.Stream.%IsA("%Stream.Object") { set stream = obj.Stream }
        elseif obj.%IsA("%Stream.Object") { set stream = obj }
        if $ISOBJECT(stream) {
            do stream.Rewind()
            set out.text = stream.Read(max)
            set out.truncated = ('stream.AtEnd)
            set out.kind = "text"
        }
        // property list of the scalar, non-private properties
        set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT Name, Type, Collection, Private, Calculated FROM %Dictionary.CompiledProperty WHERE parent = ? AND Private = 0 AND Internal = 0 ORDER BY SequenceNumber", class)
        set count = 0
        while rs.%Next() && ($INCREMENT(count) <= 60) {
            set pn = rs.%Get("Name")
            continue:(pn [ "%")
            set pt = rs.%Get("Type")
            if (rs.%Get("Collection") '= "") || (pt = "") || '##class(%Dictionary.CompiledClass).%ExistsId(pt) || (##class(%Dictionary.CompiledClass).%OpenId(pt).ClassType '= "datatype") {
                // streams, objects, collections: only their class
                if (pt [ "Stream") && (out.kind = "none") { set out.kind = "stream" }
                continue
            }
            set val = $PROPERTY(obj, pn)
            do out.properties.%Push({"name": (pn), "type": (pt), "value": ($EXTRACT(val, 1, 2000))})
        }
        if (out.kind = "none") && out.properties.%Size() set out.kind = "properties"
        if obj.%IsA("%XML.Adaptor") && (out.kind '= "text") {
            set xs = ##class(%Stream.TmpCharacter).%New()
            set w = ##class(%XML.Writer).%New()
            set w.Indent = 1, w.NoXMLDeclaration = 1
            set sc = w.OutputToStream(xs)
            if $$$ISOK(sc) set sc = w.RootObject(obj)
            if $$$ISOK(sc) {
                do xs.Rewind()
                set out.xml = xs.Read(max)
                set out.kind = $SELECT(out.properties.%Size(): "properties", 1: "xml")
            }
        }
        // M18 phase 5: HL7 v2 bodies segment by segment (field names from the schema), DICOM documents as an element tree
        if obj.%IsA("EnsLib.HL7.Message") { set out.hl7 = ##class(%ZHCMP.Portal.Interop.Schemas).Render(obj) }
        elseif obj.%IsA("EnsLib.DICOM.Document") { set out.dicom = ##class(%ZHCMP.Portal.Interop.Dicom).Render(obj) }
    } catch e {
        set out.error = $SYSTEM.Status.GetErrorText(e.AsStatus())
    }
    quit out
}

/// Resend as a NEW message (what the portal's Resend does: a duplicate of the original, put on the target's queue).
ClassMethod Resend(ns As %String, id As %String, Output sc As %Status) As %DynamicObject
{
    new $NAMESPACE
    quit:'##class(%ZHCMP.Portal.Interop.Util).Enter(ns, .sc) {}
    do ..One(id, .sc)
    quit:$$$ISERR(sc) {}
    set sc = ##class(Ens.MessageHeader).ResendDuplicatedMessage(+id, .newId, "", $$$NULLOREF, "", 0)
    quit {"resent": ($$$ISOK(sc)), "newId": ($GET(newId))}
}

/// Event Log: f = types (csv names), source, session, text (contains), from, to, page, pageSize.
ClassMethod Log(ns As %String, f As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    new $NAMESPACE
    quit:'##class(%ZHCMP.Portal.Interop.Util).Enter(ns, .sc) {}
    set where = "1 = 1", n = 0
    if f.%Get("type") '= "" {
        set ids = ..Ids(f.%Get("type"), ..#LogTypeNames)
        set where = where _ " AND Type IN (" _ $SELECT(ids = "": "0", 1: $LISTTOSTRING(ids)) _ ")"
    }
    set v = ##class(%ZHCMP.Portal.Interop.Util).Ts(f.%Get("from"))
    if v '= "" set where = where _ " AND TimeLogged >= ?", n = n + 1, p(n) = v
    set v = ##class(%ZHCMP.Portal.Interop.Util).Ts(f.%Get("to"))
    if v '= "" set where = where _ " AND TimeLogged <= ?", n = n + 1, p(n) = v
    if f.%Get("source") '= "" set where = where _ " AND ConfigName = ?", n = n + 1, p(n) = f.%Get("source")
    if f.%Get("session") '= "" set where = where _ " AND SessionId = ?", n = n + 1, p(n) = +f.%Get("session")
    if f.%Get("text") '= "" set where = where _ " AND Text [ ?", n = n + 1, p(n) = f.%Get("text")
    set size = ##class(%ZHCMP.Portal.Interop.Util).Num(f.%Get("pageSize"), 50, 1, 200)
    set page = ##class(%ZHCMP.Portal.Interop.Util).Num(f.%Get("page"), 1, 1, 1000000)
    quit ..Page("Ens_Util.Log", "ID, %EXTERNAL(Type) AS TypeName, TimeLogged, ConfigName, Job, SessionId, MessageId, SourceClass, SourceMethod, Text, TraceCat", where, .p, n, "ID DESC", page, size, "log", .sc)
}

ClassMethod LogRow(rs) As %DynamicObject
{
    quit {
        "id": (rs.%Get("ID")), "type": (rs.%Get("TypeName")), "time": (##class(%ZHCMP.Portal.Interop.Util).Iso(rs.%Get("TimeLogged"))),
        "source": (rs.%Get("ConfigName")), "job": (rs.%Get("Job")), "sessionId": (rs.%Get("SessionId")),
        "messageId": (rs.%Get("MessageId")), "sourceClass": (rs.%Get("SourceClass")), "sourceMethod": (rs.%Get("SourceMethod")),
        "text": (rs.%Get("Text")), "category": (rs.%Get("TraceCat"))
    }
}

}
