/// System Operations → Locks. Read-only (locks are transient runtime state, not something you
/// edit — viewing/troubleshooting is the real use case). Backed by %SYS.LockQuery:List.
Class %ZHCMP.Portal.Locks Extends %RegisteredObject
{

ClassMethod List() As %DynamicArray
{
    set result = []
    set statement = ##class(%SQL.Statement).%New()
    set sc = statement.%PrepareClassQuery("%SYS.LockQuery", "List")
    quit:$$$ISERR(sc) result
    set resultset = statement.%Execute()
    while resultset.%Next() {
        do result.%Push({
            "resource": (resultset.%Get("LockString")),
            "owner": (resultset.%Get("Owner")),
            "mode": (resultset.%Get("Mode")),
            "counts": (resultset.%Get("Counts")),
            "namespace": (resultset.%Get("FullReference"))
        })
    }
    quit result
}

}
