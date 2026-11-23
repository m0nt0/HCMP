/// System Explorer / SQL — the extensions beyond the query runner + Show Plan already in
/// %ZHCMP.Portal.SQL: currently-running statements (with Cancel) and the per-namespace statement
/// cache with its runtime stats (confirmed live via the real portal's own
/// %CSP.UI.Portal.SQL.CurrentStatements: both are plain INFORMATION_SCHEMA views, not a bespoke
/// data source — CURRENT_STATEMENTS is cross-namespace already; STATEMENTS (the cache) is scoped to
/// whatever namespace you're connected in, so CachedQueries switches namespace first).
/// "Saved queries" (%SQL.Manager.API:GetQueryHistory) turned out to be per-session command history,
/// not named/persistent saved queries — skipped as low value for a stateless REST API.
/// The plan's other SQL-adjacent item, the Troubleshooting Report, needs no new code at all: it's
/// %SYS.Task.DiagnosticReport, a normal %SYS.Task type already fully usable through the generic
/// Task Manager (%ZHCMP.Portal.Tasks) built in M1/M7 — confirmed live it already shows up in
/// /task-types with a working settings schema.
Class %ZHCMP.Portal.SqlAdmin Extends %RegisteredObject
{

ClassMethod CurrentStatements() As %DynamicArray
{
    set result = []
    set stmt = ##class(%SQL.Statement).%New()
    set sc = stmt.%Prepare("SELECT Server,ProcessID,UserName,Namespace,QueryRunTypeExec,ExecutionDuration,SQLStatementID,StartTime,ChildStatements FROM (SELECT Server,ProcessID,UserName,Namespace,CASE WHEN Parent IS NULL THEN QueryRunType ELSE (ParentType || ' Query') END AS QueryRunTypeExec,ROUND(ExecutionDuration,3) AS ExecutionDuration,SQLStatementID,ExecutionStart AS StartTime,ChildStatements FROM INFORMATION_SCHEMA.CURRENT_STATEMENTS) ORDER BY ExecutionDuration DESC")
    quit:$$$ISERR(sc) result
    set rs = stmt.%Execute()
    while rs.%Next() {
        do result.%Push({
            "processId": (rs.%Get("ProcessID")),
            "userName": (rs.%Get("UserName")),
            "namespace": (rs.%Get("Namespace")),
            "queryRunType": (rs.%Get("QueryRunTypeExec")),
            "executionDuration": (rs.%Get("ExecutionDuration")),
            "sqlStatementId": (rs.%Get("SQLStatementID")),
            "startTime": (rs.%Get("StartTime")),
            "childStatements": (rs.%Get("ChildStatements"))
        })
    }
    quit result
}

ClassMethod CancelStatement(processId As %String, sqlStatementId As %Integer, Output sc As %Status) As %DynamicObject
{
    set sc = $SYSTEM.SQL.CancelQuery(processId, sqlStatementId, 10)
    quit {"processId": (processId), "ok": ($$$ISOK(sc))}
}

/// Top `limit` cached queries by execution count in `namespace` — the statement cache doubles as
/// the real portal's runtime-statistics view (StatCount/StatAverage/StatTotal/StatStdDev are all
/// columns on the same INFORMATION_SCHEMA.STATEMENTS row, no separate stats query needed).
ClassMethod CachedQueries(namespace As %String, limit As %Integer = 200) As %DynamicArray
{
    set result = []
    new $namespace
    set $namespace = namespace
    set stmt = ##class(%SQL.Statement).%New()
    set sc = stmt.%Prepare("SELECT TOP ? Statement,SQLStatementID,StatCount,StatAverage,StatTotal,StatStdDev,UserName,Timestamp FROM INFORMATION_SCHEMA.STATEMENTS ORDER BY StatCount DESC")
    quit:$$$ISERR(sc) result
    set rs = stmt.%Execute(limit)
    while rs.%Next() {
        do result.%Push({
            "statement": (rs.%Get("Statement")),
            "sqlStatementId": (rs.%Get("SQLStatementID")),
            "execCount": (rs.%Get("StatCount")),
            "avgTime": (rs.%Get("StatAverage")),
            "totalTime": (rs.%Get("StatTotal")),
            "stdDev": (rs.%Get("StatStdDev")),
            "userName": (rs.%Get("UserName")),
            "timestamp": (rs.%Get("Timestamp"))
        })
    }
    quit result
}

ClassMethod PurgeCache(namespace As %String, Output sc As %Status) As %DynamicObject
{
    new $namespace
    set $namespace = namespace
    set sc = ##class(%SQL.Manager.API).PurgeAllQueries(0)
    quit {"namespace": (namespace), "ok": ($$$ISOK(sc))}
}

}
