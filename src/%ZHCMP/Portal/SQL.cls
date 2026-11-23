/// System Explorer → SQL. Runs an arbitrary SQL statement (same capability as the stock
/// Management Portal's SQL tool) in the given namespace and returns column names + rows.
/// Row count capped defensively; this is an admin tool for an already-authenticated user, not a
/// public endpoint, so the statement itself isn't restricted to SELECT.
Class %ZHCMP.Portal.SQL Extends %RegisteredObject
{

Parameter MaxRows = 200;

ClassMethod Execute(namespace As %String, query As %String, Output sc As %Status) As %DynamicObject
{
    set sc = $$$OK
    set originalNamespace = $NAMESPACE
    try {
        if (namespace '= "") {
            zn namespace
        }
        set statement = ##class(%SQL.Statement).%New()
        set qStatus = statement.%Prepare(query)
        if $$$ISERR(qStatus) {
            set sc = qStatus
            quit
        }
        set resultset = statement.%Execute()
        if (resultset.%SQLCODE < 0) {
            set sc = $$$ERROR($$$SQLError, resultset.%SQLCODE, resultset.%Message)
            quit
        }
        // DDL/INSERT/UPDATE/DELETE have no result columns (and no metadata object)
        if (resultset.%ResultColumnCount = 0) {
            set result = {"columns": [], "rows": [], "rowCount": (resultset.%ROWCOUNT)}
            quit
        }
        set metadata = resultset.%GetMetadata()
        set columns = []
        for i=1:1:metadata.columns.Count() {
            do columns.%Push(metadata.columns.GetAt(i).colName)
        }
        set rows = []
        set count = 0
        while resultset.%Next() {
            quit:(count >= ..#MaxRows)
            set row = []
            for i=1:1:metadata.columns.Count() {
                do row.%Push(resultset.%GetData(i))
            }
            do rows.%Push(row)
            set count = count + 1
        }
        set result = {"columns": (columns), "rows": (rows), "rowCount": (count)}
    } catch ex {
        set sc = ex.AsStatus()
    }
    zn originalNamespace
    quit:$$$ISERR(sc) {}
    quit result
}

/// "Show Plan" — same engine the stock Management Portal's SQL tool uses under the hood
/// (%SQL.Manager.ShowPlan, a CSP/Zen page) confirmed live to be $SYSTEM.SQL.Explain(): returns a
/// human-readable plan (cost, which index/map gets read, the execution strategy) as text.
ClassMethod Explain(namespace As %String, query As %String, Output sc As %Status) As %DynamicObject
{
    set sc = $$$OK
    set originalNamespace = $NAMESPACE
    try {
        if (namespace '= "") {
            zn namespace
        }
        set sqlText = query
        set sc = $SYSTEM.SQL.Explain(.sqlText, {"silent": 1}, , .plan)
    } catch ex {
        set sc = ex.AsStatus()
    }
    zn originalNamespace
    quit:$$$ISERR(sc) {}
    quit {"plan": (plan)}
}

}
