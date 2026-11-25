/// System Operations → Locks. Locks are transient runtime state: viewing/troubleshooting, plus
/// removing one stuck lock (SYS.Lock:DeleteOneLock with LockRefType 1, by the DelKey %SYS.LockQuery:List returns).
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
            "delKey": (resultset.%Get("DelKey")),
            "resource": (resultset.%Get("LockString")),
            "owner": (resultset.%Get("Owner")),
            "mode": (resultset.%Get("Mode")),
            "counts": (resultset.%Get("Counts")),
            "namespace": (resultset.%Get("FullReference"))
        })
    }
    quit result
}

/// Remove one lock, identified by the DelKey from List(). The key is looked up in the live table first,
/// so a stale key (lock already released) is a clean error instead of deleting nothing silently.
ClassMethod Remove(delKey As %String, Output sc As %Status) As %DynamicObject
{
    set found = 0
    set rows = ..List()
    set iter = rows.%GetIterator()
    while iter.%GetNext(.i, .row) { if row.delKey = delKey { set found = 1  quit } }
    set sc = $S(found:##class(SYS.Lock).DeleteOneLock(delKey, "", 1), 1:$$$ERROR($$$GeneralError, "Lock not found (already released?)"))
    quit {"delKey": (delKey), "removed": ($$$ISOK(sc))}
}

}
