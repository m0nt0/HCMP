/// System Explorer → Routines. Same %Library.RoutineMgr:StudioOpenDialog mechanism as
/// %ZHCMP.Portal.Classes, scoped to .mac/.int/.inc instead of .cls.
Class %ZHCMP.Portal.Routines Extends %RegisteredObject
{

Parameter MaxUnfiltered = 300;

ClassMethod List(namespace As %String, filter As %String = "") As %DynamicArray
{
    set result = []
    new $namespace
    set $namespace = namespace
    set stmt = ##class(%SQL.Statement).%New()
    set sc = stmt.%PrepareClassQuery("%Library.RoutineMgr", "StudioOpenDialog")
    quit:$$$ISERR(sc) result
    set rs = stmt.%Execute("*.mac,*.int,*.inc", 0, 1, 1, 1, 0, 1, "", 0, 1)
    if rs.%SQLCODE < 0 throw ##class(%Exception.SQL).CreateFromSQLCODE(rs.%SQLCODE, rs.%Message)
    set needle = $ZCONVERT(filter, "L")
    while rs.%Next() {
        set nm = rs.%GetData(1)
        if (needle = "") || ($ZCONVERT(nm, "L") [ needle) {
            do result.%Push({"name": (nm), "size": (rs.%GetData(4)), "date": (rs.%GetData(5))})
        }
        if (needle = "") && (result.%Size() >= ..#MaxUnfiltered) quit
    }
    quit result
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
