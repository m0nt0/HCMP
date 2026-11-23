/// System Explorer → Globals. List backed by %SYS.GlobalQuery:NameSpaceList; browsing/editing node
/// values backed by %Library.Global:Get (read, paginated via LastNode — confirmed live this is the
/// same mechanism the real portal's GlobalViewPane uses) and %Studio.Global:Set/Kill (write —
/// confirmed live this is what the real portal's own delete-node action calls).
Class %ZHCMP.Portal.Globals Extends %RegisteredObject
{

ClassMethod List(namespace As %String, mask As %String = "*") As %DynamicArray
{
    set result = []
    new $namespace
    set $namespace = namespace
    set stmt = ##class(%SQL.Statement).%New()
    set sc = stmt.%PrepareClassQuery("%SYS.GlobalQuery", "NameSpaceList")
    quit:$$$ISERR(sc) result
    set rs = stmt.%Execute(namespace, mask, 1, "", .idx, 0, 1)
    while rs.%Next() {
        do result.%Push({
            "name": (rs.%GetData(1)),
            "hasData": (rs.%GetData(10)),
            "hasSubscripts": (rs.%GetData(13)),
            "journal": (rs.%GetData(11)),
            "location": (rs.%GetData(2))
        })
    }
    quit result
}

/// `ref` is a global reference without the namespace, e.g. "^MyGlobal" or "^MyGlobal(1,2". Returns
/// up to `maxRows` subscript/value pairs plus `lastNode` to pass back in for the next page.
ClassMethod Browse(namespace As %String, ref As %String, lastNode As %String = "", maxRows As %Integer = 100) As %DynamicObject
{
    set result = {"nodes": []}
    set rset = ##class(%ResultSet).%New("%Library.Global:Get")
    set sc = rset.Execute(namespace, ref, lastNode, 2, 2, 0)
    if $$$ISERR(sc) quit result
    set n = 0
    while rset.%Next() {
        set subs = rset.%GetData(1)
        if (subs = "") quit
        do result.nodes.%Push({"ref": (subs), "value": (rset.%GetData(2))})
        set lastNode = subs
        set n = n + 1
        if (n >= maxRows) quit
    }
    set result.lastNode = lastNode
    set result.atEnd = (n < maxRows)
    quit result
}

ClassMethod SetNode(namespace As %String, ref As %String, value As %String, Output sc As %Status) As %DynamicObject
{
    new $namespace
    set $namespace = namespace
    set sc = ##class(%Studio.Global).Set(ref, value, 2)
    quit {"ref": (ref), "ok": ($$$ISOK(sc))}
}

ClassMethod KillNode(namespace As %String, ref As %String, killSubtree As %Boolean = 1, Output sc As %Status) As %DynamicObject
{
    new $namespace
    set $namespace = namespace
    set sc = ##class(%Studio.Global).Kill(ref, killSubtree)
    quit {"ref": (ref), "ok": ($$$ISOK(sc))}
}

}
