/// Security → Auditing. Two real portal pages folded into one backend class:
/// - "Edit Auditing" (which system/user events get audited) — Security.Events, a fixed catalog of
///   events (no create/delete, only enable/disable per event, same fixed-set shape as Services).
/// - "Audit Log Viewer" — reads the %SYS.Audit extent directly via SQL (confirmed live: %SYS.Audit
///   is a normal SQL-projected persistent class, so filtering/sorting is a plain SELECT rather than
///   dealing with the ListExecute/ListFetch class-query's undocumented row-column order).
Class %ZHCMP.Portal.Auditing Extends %RegisteredObject
{

ClassMethod EventsList() As %DynamicArray
{
    set result = []
    set stmt = ##class(%SQL.Statement).%New()
    set sc = stmt.%Prepare("SELECT Source,Type,Name,Description,Enabled FROM Security.Events ORDER BY Source,Type,Name")
    quit:$$$ISERR(sc) result
    set rs = stmt.%Execute()
    while rs.%Next() {
        do result.%Push({
            "source": (rs.%Get("Source")),
            "type": (rs.%Get("Type")),
            "name": (rs.%Get("Name")),
            "description": (rs.%Get("Description")),
            "enabled": (rs.%Get("Enabled"))
        })
    }
    quit result
}

ClassMethod EventsSet(source As %String, type As %String, name As %String, payload As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    set props("Enabled") = payload."Enabled"
    set sc = ##class(Security.Events).Modify(source, type, name, .props)
    quit {"ok": ($$$ISOK(sc))}
}

/// query params (all optional): begin, end (ODBC "yyyy-mm-dd hh:mm:ss"), source, type, event,
/// username, namespace (LIKE-matched), limit (default 200, capped at 1000).
ClassMethod LogList(filters As %DynamicObject) As %DynamicArray
{
    set result = []
    set limit = +filters.limit
    if (limit'>0) || (limit>1000) { set limit = 200 }

    set where = ""
    set args = 0
    if filters.begin '= "" { set where = where_" AND UTCTimeStamp >= ?", args=args+1, arg(args)=filters.begin }
    if filters."end" '= "" { set where = where_" AND UTCTimeStamp <= ?", args=args+1, arg(args)=filters."end" }
    if filters.source '= "" { set where = where_" AND EventSource = ?", args=args+1, arg(args)=filters.source }
    if filters.type '= "" { set where = where_" AND EventType = ?", args=args+1, arg(args)=filters.type }
    if filters.event '= "" { set where = where_" AND Event = ?", args=args+1, arg(args)=filters.event }
    if filters.username '= "" { set where = where_" AND Username LIKE ?", args=args+1, arg(args)="%"_filters.username_"%" }
    if filters.namespace '= "" { set where = where_" AND Namespace = ?", args=args+1, arg(args)=filters.namespace }
    if where '= "" { set where = "WHERE "_$extract(where,6,*) }

    set sql = "SELECT TOP "_limit_" UTCTimeStamp,SystemID,AuditIndex,EventSource,EventType,Event,"_
        "Username,ClientIPAddress,Namespace,Description FROM %SYS.Audit "_where_" ORDER BY UTCTimeStamp DESC"
    set stmt = ##class(%SQL.Statement).%New()
    set sc = stmt.%Prepare(sql)
    quit:$$$ISERR(sc) result
    set rs = $CASE(args,
        0: stmt.%Execute(),
        1: stmt.%Execute(arg(1)),
        2: stmt.%Execute(arg(1),arg(2)),
        3: stmt.%Execute(arg(1),arg(2),arg(3)),
        4: stmt.%Execute(arg(1),arg(2),arg(3),arg(4)),
        5: stmt.%Execute(arg(1),arg(2),arg(3),arg(4),arg(5)),
        6: stmt.%Execute(arg(1),arg(2),arg(3),arg(4),arg(5),arg(6)),
        7: stmt.%Execute(arg(1),arg(2),arg(3),arg(4),arg(5),arg(6),arg(7)))
    while rs.%Next() {
        do result.%Push({
            "utcTimeStamp": (rs.%Get("UTCTimeStamp")),
            "systemId": (rs.%Get("SystemID")),
            "auditIndex": (rs.%Get("AuditIndex")),
            "eventSource": (rs.%Get("EventSource")),
            "eventType": (rs.%Get("EventType")),
            "event": (rs.%Get("Event")),
            "username": (rs.%Get("Username")),
            "clientIPAddress": (rs.%Get("ClientIPAddress")),
            "namespace": (rs.%Get("Namespace")),
            "description": (rs.%Get("Description"))
        })
    }
    quit result
}

ClassMethod LogGet(utcTimeStamp As %String, systemId As %String, auditIndex As %Integer, Output sc As %Status) As %DynamicObject
{
    set sc = ##class(%SYS.Audit).Get(utcTimeStamp, systemId, auditIndex, .props)
    quit:$$$ISERR(sc) {}
    quit ##class(%ZHCMP.Util.Json).ArrayToObject(.props)
}

}
