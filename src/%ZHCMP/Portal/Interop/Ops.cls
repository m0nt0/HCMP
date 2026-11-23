/// Interoperability operational tools (M18 phase 2): visual trace data, suspended messages (resubmit, edit-and-resubmit, discard),
/// purge of management data and the testing service. Every method runs in the selected namespace (NEW $NAMESPACE + Util:Enter).
Class %ZHCMP.Portal.Interop.Ops Extends %RegisteredObject
{

// ---- visual trace

/// Headers of one session in the order they were created + the Error entries of the event log for it. Hosts (the diagram's columns) are
/// the sources and targets in order of first appearance. No bodies (those need HCMP_Messages through the message detail).
ClassMethod Trace(ns As %String, session As %String, Output sc As %Status) As %DynamicObject
{
    new $NAMESPACE
    quit:'##class(%ZHCMP.Portal.Interop.Util).Enter(ns, .sc) {}
    if session '? 1.N { set sc = $$$ERROR($$$GeneralError, "Session id must be a number") quit {} }
    set messages = [], hosts = [], n = 0
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT TOP 1000 " _ ##class(%ZHCMP.Portal.Interop.Messages).#Columns _ " FROM Ens.MessageHeader WHERE SessionId = ? ORDER BY ID", session)
    while rs.%Next() {
        set row = ##class(%ZHCMP.Portal.Interop.Messages).MessageRow(rs)
        do messages.%Push(row)
        set n = n + 1
        for h = row.source, row.target {
            if (h '= "") && '$DATA(seen(h)) { set seen(h) = 1 do hosts.%Push(h) }
        }
    }
    if n = 0 { set sc = $$$ERROR($$$GeneralError, "Session not found: " _ session) quit {} }
    set errors = []
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT TOP 50 TimeLogged, ConfigName, Text FROM Ens_Util.Log WHERE SessionId = ? AND Type = 2 ORDER BY ID", session)
    while rs.%Next() {
        do errors.%Push({"time": (##class(%ZHCMP.Portal.Interop.Util).Iso(rs.%Get("TimeLogged"))), "source": (rs.%Get("ConfigName")), "text": (rs.%Get("Text"))})
    }
    quit {"sessionId": (+session), "hosts": (hosts), "messages": (messages), "errors": (errors)}
}

// ---- suspended messages

ClassMethod Suspended(ns As %String, f As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    new $NAMESPACE
    quit:'##class(%ZHCMP.Portal.Interop.Util).Enter(ns, .sc) {}
    set size = ##class(%ZHCMP.Portal.Interop.Util).Num(f.%Get("pageSize"), 50, 1, 200)
    set page = ##class(%ZHCMP.Portal.Interop.Util).Num(f.%Get("page"), 1, 1, 1000000)
    set where = "Status = 5"
    if f.%Get("target") '= "" set where = where _ " AND TargetConfigName = ?", p(1) = f.%Get("target"), n = 1
    quit ##class(%ZHCMP.Portal.Interop.Messages).Page("Ens.MessageHeader", ##class(%ZHCMP.Portal.Interop.Messages).#Columns, where, .p, +$GET(n), "ID DESC", page, size, "message", .sc)
}

/// The header of a suspended message (404 "not found" otherwise; 400 when it is in another state).
ClassMethod OneSuspended(id As %String, Output sc As %Status) As %DynamicObject
{
    set h = ##class(%ZHCMP.Portal.Interop.Messages).One(id, .sc)
    quit:$$$ISERR(sc) {}
    if h.status '= "Suspended" {
        set sc = $$$ERROR($$$GeneralError, "Message " _ id _ " is " _ h.status _ ", not Suspended")
        quit {}
    }
    quit h
}

/// Put the original suspended message back on its target's queue (what the portal's Resubmit does).
ClassMethod Resubmit(ns As %String, id As %String, Output sc As %Status) As %DynamicObject
{
    new $NAMESPACE
    quit:'##class(%ZHCMP.Portal.Interop.Util).Enter(ns, .sc) {}
    do ..OneSuspended(id, .sc)
    quit:$$$ISERR(sc) {}
    set sc = ##class(Ens.MessageHeader).ResubmitMessage(+id, "", $$$NULLOREF, 0)
    quit {"resubmitted": ($$$ISOK(sc)), "id": (id)}
}

ClassMethod Discard(ns As %String, id As %String, Output sc As %Status) As %DynamicObject
{
    new $NAMESPACE
    quit:'##class(%ZHCMP.Portal.Interop.Util).Enter(ns, .sc) {}
    do ..OneSuspended(id, .sc)
    quit:$$$ISERR(sc) {}
    set h = ##class(Ens.MessageHeader).%OpenId(+id)
    do h.SetStatus(4)
    quit {"discarded": 1, "id": (id)}
}

/// How the body of a message class can be edited as text: "xml", "json" or "" (resend only).
ClassMethod EditKind(class As %String) As %String
{
    quit:((class = "") || '##class(%Dictionary.CompiledClass).%ExistsId(class)) ""
    quit:($CLASSMETHOD(class, "%Extends", "%XML.Adaptor")) "xml"
    quit:($CLASSMETHOD(class, "%Extends", "%JSON.Adaptor")) "json"
    quit ""
}

/// The XML element name a %XML.Adaptor class is written with (its XMLNAME, else the short class name).
ClassMethod XmlName(class As %String) As %String
{
    set n = $PARAMETER(class, "XMLNAME")
    quit $SELECT(n '= "": n, 1: $PIECE(class, ".", $LENGTH(class, ".")))
}

/// Body text of a suspended message for editing: {kind, class, text}; kind "" = not editable (resend only).
ClassMethod EditBody(ns As %String, id As %String, Output sc As %Status) As %DynamicObject
{
    new $NAMESPACE
    quit:'##class(%ZHCMP.Portal.Interop.Util).Enter(ns, .sc) {}
    set h = ..OneSuspended(id, .sc)
    quit:$$$ISERR(sc) {}
    set kind = ..EditKind(h.bodyClass), text = ""
    if kind '= "" {
        set obj = $CLASSMETHOD(h.bodyClass, "%OpenId", h.bodyId)
        if '$ISOBJECT(obj) {
            set kind = ""
        } elseif kind = "xml" {
            set xs = ##class(%Stream.TmpCharacter).%New()
            set w = ##class(%XML.Writer).%New()
            set w.Indent = 1, w.NoXMLDeclaration = 1
            set sc = w.OutputToStream(xs)
            if $$$ISOK(sc) set sc = w.RootObject(obj)
            quit:$$$ISERR(sc) {}
            do xs.Rewind()
            set text = xs.Read(1000000)
        } else {
            set sc = obj.%JSONExportToString(.text)
            quit:$$$ISERR(sc) {}
        }
    }
    quit {"id": (id), "class": (h.bodyClass), "target": (h.target), "kind": (kind), "text": (text)}
}

/// Resubmit with the body replaced by the edited text (parsed into a new object of the same class).
ClassMethod EditResubmit(ns As %String, id As %String, text As %String, Output sc As %Status) As %DynamicObject
{
    new $NAMESPACE
    quit:'##class(%ZHCMP.Portal.Interop.Util).Enter(ns, .sc) {}
    set h = ..OneSuspended(id, .sc)
    quit:$$$ISERR(sc) {}
    set kind = ..EditKind(h.bodyClass)
    if kind = "" { set sc = $$$ERROR($$$GeneralError, "The body class " _ h.bodyClass _ " cannot be edited as text; resend it unchanged") quit {} }
    if $ZSTRIP(text, "<>W") = "" { set sc = $$$ERROR($$$GeneralError, "The body text is empty") quit {} }
    set obj = ""
    if kind = "xml" {
        set reader = ##class(%XML.Reader).%New()
        set sc = reader.OpenString(text)
        if $$$ISOK(sc) {
            do reader.Correlate(..XmlName(h.bodyClass), h.bodyClass)
            if 'reader.Next(.obj, .sc) || '$ISOBJECT($GET(obj)) {
                if $$$ISOK(sc) set sc = $$$ERROR($$$GeneralError, "No " _ h.bodyClass _ " element found in the XML")
            }
        }
    } else {
        set obj = $CLASSMETHOD(h.bodyClass, "%New")
        set sc = obj.%JSONImport(text)
    }
    quit:$$$ISERR(sc) {}
    set sc = obj.%Save()
    quit:$$$ISERR(sc) {}
    set sc = ##class(Ens.MessageHeader).ResubmitMessage(+id, "", obj, 0)
    quit {"resubmitted": ($$$ISOK(sc)), "id": (id)}
}

// ---- purge

Parameter PurgeTypes = "messages,log,processes,alerts";

/// Counts (dry run, what a purge keeping `days` days would look at) or does the purge. types = array of messages|log|processes|alerts.
/// Counts are by age only: with keepIntegrity messages of unfinished sessions are kept, so the real purge can delete fewer.
ClassMethod Purge(ns As %String, body As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    new $NAMESPACE
    quit:'##class(%ZHCMP.Portal.Interop.Util).Enter(ns, .sc) {}
    set days = body.%Get("keepDays")
    if (days '? 1.N) || (days > 36500) { set sc = $$$ERROR($$$GeneralError, "keepDays must be a whole number of days between 0 and 36500") quit {} }
    set types = body.%Get("types"), list = ""
    if '$ISOBJECT(types) || (types.%Size() = 0) { set sc = $$$ERROR($$$GeneralError, "Choose at least one data type to purge") quit {} }
    set it = types.%GetIterator()
    while it.%GetNext(, .t) {
        if '$LISTFIND($LISTFROMSTRING(..#PurgeTypes), t) { set sc = $$$ERROR($$$GeneralError, "Unknown purge type: " _ t) quit }
        set list = list _ $LB(t)
    }
    quit:$$$ISERR(sc) {}
    set dry = +body.%Get("dryRun"), integrity = $SELECT(body.%IsDefined("keepIntegrity"): +body.%Get("keepIntegrity"), 1: 1), bodies = +body.%Get("bodiesToo")
    // cut-off in UTC, the way Ensemble stores times
    set cutoff = ##class(Ens.Purge).GetDoNotDeleteDate(days)
    set out = {"dryRun": (dry), "keepDays": (+days), "cutoff": (##class(%ZHCMP.Portal.Interop.Util).Iso(cutoff)), "counts": {}}
    for i = 1:1:$LISTLENGTH(list) {
        set t = $LIST(list, i), n = 0
        if dry {
            if t = "messages" { set n = ..Count("SELECT COUNT(*) FROM Ens.MessageHeader WHERE TimeCreated < ?", cutoff) }
            elseif t = "log" { set n = ..Count("SELECT COUNT(*) FROM Ens_Util.Log WHERE TimeLogged < ?", cutoff) }
            elseif t = "alerts" { set n = ..Count("SELECT COUNT(*) FROM Ens_Alerting.ManagedAlert WHERE AlertTime < ?", cutoff) }
            else { set n = ..Count("SELECT COUNT(DISTINCT BusinessProcessId) FROM Ens.MessageHeader WHERE TimeCreated < ? AND BusinessProcessId IS NOT NULL", cutoff) }
        } else {
            if t = "messages" { set sc = ##class(Ens.MessageHeader).Purge(.n, +days, integrity, bodies) }
            elseif t = "log" { set sc = ##class(Ens.Util.Log).Purge(.n, +days) }
            elseif t = "alerts" { set sc = ##class(Ens.Alerting.ManagedAlert).Purge(.n, +days, integrity) }
            else { set sc = ##class(Ens.Purge).PurgeBusinessProcessesByDate(+days, .n, integrity) }
            quit:$$$ISERR(sc)
        }
        do out.counts.%Set(t, +$GET(n))
    }
    quit:$$$ISERR(sc) {}
    quit out
}

ClassMethod Count(sql As %String, cutoff As %String) As %Integer
{
    set rs = ##class(%SQL.Statement).%ExecDirect(, sql, cutoff)
    do rs.%Next()
    quit +rs.%GetData(1)
}

// ---- testing service

/// Targets of the namespace's production a test request can be sent to (processes, operations), with the production state.
ClassMethod TestTargets(ns As %String, Output sc As %Status) As %DynamicObject
{
    new $NAMESPACE
    quit:'##class(%ZHCMP.Portal.Interop.Util).Enter(ns, .sc) {}
    set sc = ##class(Ens.Director).GetProductionStatus(.name, .code, 2, 1)
    set name = $GET(name), running = ($GET(code) = 1), targets = [], testing = 0
    if (name '= "") && ##class(Ens.Config.Production).%ExistsId(name) {
        set prod = ##class(Ens.Config.Production).%OpenId(name)
        set testing = ''prod.TestingEnabled
        for i = 1:1:prod.Items.Count() {
            set it = prod.Items.GetAt(i), bt = it.BusinessType()
            continue:((bt '= 2) && (bt '= 3))
            do targets.%Push({"name": (it.Name), "className": (it.ClassName), "type": ($SELECT(bt = 2: "process", 1: "operation")), "enabled": (''it.Enabled), "requests": (..RequestClasses(it.ClassName))})
        }
    }
    quit {"production": (name), "running": (running), "testingEnabled": (testing), "targets": (targets)}
}

/// Request classes a host class declares it handles (its message map / request class list).
ClassMethod RequestClasses(class As %String) As %DynamicArray
{
    set out = []
    try {
        set l = $CLASSMETHOD(class, "GetMessageList")
        set l = $SELECT($LISTVALID(l): $LISTTOSTRING(l), 1: l)
        for i = 1:1:$LENGTH(l, ",") { if $PIECE(l, ",", i) '= "" do out.%Push($PIECE(l, ",", i)) }
    } catch { }
    quit out
}

/// Message classes (Ens.Request subclasses, concrete, persistent) - the product's own ones only with system=1.
ClassMethod RequestClassList(ns As %String, system As %Boolean = 0, Output sc As %Status) As %DynamicArray
{
    new $NAMESPACE
    set result = []
    quit:'##class(%ZHCMP.Portal.Interop.Util).Enter(ns, .sc) result
    set statement = ##class(%SQL.Statement).%New()
    set sc = statement.%PrepareClassQuery("%Dictionary.ClassDefinition", "SubclassOf")
    quit:$$$ISERR(sc) result
    set rs = statement.%Execute("Ens.Request")
    while rs.%Next() {
        set name = rs.%Get("Name")
        continue:('system && ##class(%ZHCMP.Portal.Interop.Monitor).IsProduct(name))
        set d = ##class(%Dictionary.CompiledClass).%OpenId(name)
        continue:('$ISOBJECT(d) || d.Abstract)
        do result.%Push(name)
    }
    quit result
}

/// Scalar properties of a message class, to build the test form; xml says whether the body can also be pasted as XML.
ClassMethod RequestClassInfo(ns As %String, class As %String, Output sc As %Status) As %DynamicObject
{
    new $NAMESPACE
    quit:'##class(%ZHCMP.Portal.Interop.Util).Enter(ns, .sc) {}
    if '..IsRequest(class) { set sc = $$$ERROR($$$GeneralError, "Unknown request class: " _ class) quit {} }
    set props = []
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT Name, Type, Collection, Required FROM %Dictionary.CompiledProperty WHERE parent = ? AND Private = 0 AND Internal = 0 ORDER BY SequenceNumber", class)
    while rs.%Next() {
        set type = rs.%Get("Type")
        continue:(rs.%Get("Name") [ "%")
        continue:((rs.%Get("Collection") '= "") || (type = "") || '##class(%Dictionary.CompiledClass).%ExistsId(type))
        continue:(##class(%Dictionary.CompiledClass).%OpenId(type).ClassType '= "datatype")
        do props.%Push({"name": (rs.%Get("Name")), "type": (type), "required": (+rs.%Get("Required"))})
    }
    quit {"class": (class), "xml": (..EditKind(class) = "xml"), "properties": (props)}
}

ClassMethod IsRequest(class As %String) As %Boolean
{
    quit:((class = "") || '##class(%Dictionary.CompiledClass).%ExistsId(class)) 0
    quit +$CLASSMETHOD(class, "%Extends", "Ens.Request")
}

/// Send a test request to target (a process or operation of the running production), wait for the response. body: target, requestClass,
/// properties {name: value} or xml (the body as XML). Answers {sessionId, responseClass, response (XML or properties), error}.
ClassMethod Test(ns As %String, body As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    new $NAMESPACE
    quit:'##class(%ZHCMP.Portal.Interop.Util).Enter(ns, .sc) {}
    set target = body.%Get("target"), class = body.%Get("requestClass")
    set sc = ##class(Ens.Director).GetProductionStatus(.name, .code, 2, 1)
    if ($GET(code) '= 1) { set sc = $$$ERROR($$$GeneralError, "The production is not running; start it first") quit {} }
    set prod = ##class(Ens.Config.Production).%OpenId(name)
    if 'prod.TestingEnabled { set sc = $$$ERROR($$$GeneralError, "Testing is not enabled for " _ name _ " (production setting Testing Enabled)") quit {} }
    set item = ##class(%ZHCMP.Portal.Interop.Config).FindItem(prod, target)
    if '$ISOBJECT(item) { set sc = $$$ERROR($$$GeneralError, "Production item not found: " _ target) quit {} }
    if '..IsRequest(class) { set sc = $$$ERROR($$$GeneralError, "Unknown request class: " _ class) quit {} }
    // build the request
    if body.%Get("xml") '= "" {
        set reader = ##class(%XML.Reader).%New()
        set sc = reader.OpenString(body.%Get("xml"))
        quit:$$$ISERR(sc) {}
        do reader.Correlate(..XmlName(class), class)
        if 'reader.Next(.req, .sc) || '$ISOBJECT($GET(req)) {
            if $$$ISOK(sc) set sc = $$$ERROR($$$GeneralError, "No " _ class _ " element found in the XML")
            quit {}
        }
    } else {
        set req = $CLASSMETHOD(class, "%New")
        set props = body.%Get("properties")
        if $ISOBJECT(props) {
            set it = props.%GetIterator()
            while it.%GetNext(.pn, .pv) {
                if '##class(%Dictionary.CompiledProperty).%ExistsId(class _ "||" _ pn) || (pn [ "%") {
                    set sc = $$$ERROR($$$GeneralError, "Unknown property of " _ class _ ": " _ pn)
                    quit
                }
                set $PROPERTY(req, pn) = pv
            }
            quit:$$$ISERR(sc) {}
        }
    }
    // the portal's Testing Service call (EnsLib.Testing.Service); a status error is the result, not an HTTP error
    set err = "", resp = $$$NULLOREF, session = ""
    set old = $IO, null = $SELECT($ZVERSION [ "Windows": "NUL", 1: "/dev/null")
    open null:"NW"
    use null
    try { set tsc = ##class(EnsLib.Testing.Service).SendTestRequest(target, req, .resp, .session, 1) } catch e { set tsc = e.AsStatus() }
    use old
    close null
    if $$$ISERR(tsc) set err = $SYSTEM.Status.GetErrorText(tsc)
    set out = {"target": (target), "requestClass": (class), "sessionId": (session), "error": (err), "responseClass": "", "response": "", "responseKind": "none"}
    if $ISOBJECT($GET(resp)) {
        set out.responseClass = resp.%ClassName(1)
        if resp.%Extends("%XML.Adaptor") {
            set xs = ##class(%Stream.TmpCharacter).%New()
            set w = ##class(%XML.Writer).%New()
            set w.Indent = 1, w.NoXMLDeclaration = 1
            if $$$ISOK(w.OutputToStream(xs)) && $$$ISOK(w.RootObject(resp)) {
                do xs.Rewind()
                set out.response = xs.Read(200000), out.responseKind = "xml"
            }
        } else {
            set out.response = "(" _ out.responseClass _ ")", out.responseKind = "class"
        }
    }
    quit out
}

}
