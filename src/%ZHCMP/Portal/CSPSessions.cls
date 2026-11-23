/// System Operations → Web Sessions. Backed by %CSP.Session:SessionInfo (confirmed live — same
/// query the real portal's CSPSessions page uses); ending one calls the same entry point the real
/// portal's "End Session" button does, $$DeleteSession^%SYS.cspServer(id).
Class %ZHCMP.Portal.CSPSessions Extends %RegisteredObject
{

ClassMethod List() As %DynamicArray
{
    set result = []
    set stmt = ##class(%SQL.Statement).%New()
    set sc = stmt.%PrepareClassQuery("%CSP.Session", "SessionInfo")
    quit:$$$ISERR(sc) result
    set rs = stmt.%Execute()
    while rs.%Next() {
        do result.%Push({
            "id": (rs.%GetData(1)),
            "username": (rs.%GetData(2)),
            "preserve": (rs.%GetData(3)),
            "application": (rs.%GetData(4)),
            "timeout": (rs.%GetData(5)),
            "licenseId": (rs.%GetData(6)),
            "sesProcessId": (rs.%GetData(7)),
            "allowEndSession": (rs.%GetData(8))
        })
    }
    quit result
}

ClassMethod EndSession(id As %String, Output sc As %Status) As %DynamicObject
{
    set sc = $$DeleteSession^%SYS.cspServer(id)
    quit {"id": (id), "ok": ($$$ISOK(sc))}
}

}
