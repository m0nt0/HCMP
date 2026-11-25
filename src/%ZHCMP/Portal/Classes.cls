/// System Explorer → Classes. Backed by %Library.RoutineMgr:StudioOpenDialog (confirmed live —
/// same query Studio's "Open" dialog and the real portal's Classes page use), scoped to a
/// namespace switched into for the call. A namespace like %SYS can hold thousands of classes, so
/// List filters by substring (applied here rather than via the query's own Filter parameter —
/// confirmed live that parameter doesn't behave as a simple substring match and returned 0 rows
/// for every pattern tried), then returns one page: {total, page, pageSize, rows}.
Class %ZHCMP.Portal.Classes Extends %RegisteredObject
{

ClassMethod List(namespace As %String, filter As %String = "", page As %Integer = 1, pageSize As %Integer = 50) As %DynamicObject
{
    set rows = []
    set total = 0
    set page = $select(page < 1: 1, 1: page), pageSize = $select(pageSize < 1: 50, pageSize > 1000: 1000, 1: pageSize)
    set first = (page - 1) * pageSize
    new $namespace
    set $namespace = namespace
    set stmt = ##class(%SQL.Statement).%New()
    set sc = stmt.%PrepareClassQuery("%Library.RoutineMgr", "StudioOpenDialog")
    quit:$$$ISERR(sc) {"total": 0, "page": (page), "pageSize": (pageSize), "rows": (rows)}
    set rs = stmt.%Execute("*.cls", 0, 1, 1, 1, 0, 1, "", 0, 1)
    if rs.%SQLCODE < 0 throw ##class(%Exception.SQL).CreateFromSQLCODE(rs.%SQLCODE, rs.%Message)
    set needle = $ZCONVERT(filter, "L")
    while rs.%Next() {
        set nm = rs.%GetData(1)
        if (needle = "") || ($ZCONVERT(nm, "L") [ needle) {
            // filter first, then page: the total counts every match
            if (total >= first) && (rows.%Size() < pageSize) do rows.%Push({"name": (nm), "size": (rs.%GetData(4)), "date": (rs.%GetData(5))})
            set total = total + 1
        }
    }
    quit {"total": (total), "page": (page), "pageSize": (pageSize), "rows": (rows)}
}

ClassMethod Get(namespace As %String, name As %String, Output sc As %Status) As %DynamicObject
{
    new $namespace
    set $namespace = namespace
    set tmpFile = "/tmp/hcmp_src_"_$JOB_"_"_$INCREMENT(^IRIS.TempHCMPSrc)_".txt"
    set sc = $SYSTEM.OBJ.ExportUDL(name, tmpFile, "-d")
    if $$$ISERR(sc) quit {}
    set stream = ##class(%Stream.FileCharacter).%New()
    set stream.TranslateTable = "UTF8"
    do stream.LinkToFile(tmpFile)
    set source = stream.Read(10000000)
    do ##class(%File).Delete(tmpFile)
    quit {"name": (name), "source": (source)}
}

ClassMethod Delete(namespace As %String, name As %String, Output sc As %Status) As %DynamicObject
{
    new $namespace
    set $namespace = namespace
    set sc = $SYSTEM.OBJ.Delete(name, "ck-d")
    quit {"name": (name), "ok": ($$$ISOK(sc))}
}

}
