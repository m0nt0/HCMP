/// System Operation → System Logs → View xDBC Error Log (portal xDBCErrorNamespaces / xDBCErrors).
/// List queries and purge calls are the portal's own (confirmed live from the page classes):
/// %SQL.Manager.Catalog:NamespacesWithXdbcErrors, %SQL.Manager.Catalog:XdbcErrors(namespace, filter),
/// KillLastErrorOne^%SYS.SQLSRV(pid) and KillLastErrorAll^%SYS.SQLSRV(namespace). XdbcErrors needs
/// a namespace (raises <SUBSCRIPT> without one, and hung on Community Edition), so Errors() refuses
/// an empty/unknown namespace instead of calling it.
Class %ZHCMP.Portal.XdbcErrors Extends %RegisteredObject
{

ClassMethod Namespaces() As %DynamicArray
{
    set result = []
    set stmt = ##class(%SQL.Statement).%New()
    quit:$$$ISERR(stmt.%PrepareClassQuery("%SQL.Manager.Catalog", "NamespacesWithXdbcErrors")) result
    set rs = stmt.%Execute()
    while rs.%Next() { do result.%Push(rs.%GetData(1)) }
    quit result
}

ClassMethod Errors(namespace As %String, filter As %String = "", Output sc As %Status) As %DynamicArray
{
    set sc = $$$OK
    set result = []
    if (namespace = "") || '##class(%SYS.Namespace).Exists(namespace) {
        set sc = $$$ERROR($$$GeneralError, "A valid namespace is required")
        quit result
    }
    set stmt = ##class(%SQL.Statement).%New()
    set sc = stmt.%PrepareClassQuery("%SQL.Manager.Catalog", "XdbcErrors")
    quit:$$$ISERR(sc) result
    set rs = stmt.%Execute(namespace, filter)
    while rs.%Next() {
        do result.%Push({"dateTime": (rs.%Get("DATE_TIME")), "processId": (rs.%Get("PROCESS_ID")), "sqlCode": (rs.%Get("SQLCODE")),
            "error": (rs.%Get("IRIS_ERROR")), "location": (rs.%Get("LOCATION")), "message": (rs.%Get("MESSAGE")),
            "connectionInfo": (rs.%Get("CONNECTION_INFO")), "protocol": (rs.%Get("PROTOCOL"))})
    }
    quit result
}

/// pid given: purge that one process's error; otherwise purge every error in the namespace.
ClassMethod Purge(namespace As %String, pid As %String = "", Output sc As %Status) As %DynamicObject
{
    set sc = $$$OK
    if (namespace = "") || '##class(%SYS.Namespace).Exists(namespace) {
        set sc = $$$ERROR($$$GeneralError, "A valid namespace is required")
        quit {"ok": 0}
    }
    if pid '= "" {
        // the portal page runs in the chosen namespace and the per-process purge is namespace-local
        new $NAMESPACE
        set $NAMESPACE = namespace
        do KillLastErrorOne^%SYS.SQLSRV(pid)
    } else {
        do KillLastErrorAll^%SYS.SQLSRV(namespace)
    }
    quit {"ok": 1}
}

}
