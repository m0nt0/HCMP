/// System Operations → Background Tasks. Confirmed live that the real portal's Compact/Defragment
/// wizards both go through the same public, reusable job launcher IMPHC calls here directly —
/// %CSP.UI.System.BackgroundTask:RunTask("CompactDBSpace"/"DefragmentDB", namespace, &parms, ,
/// &job) — rather than anything IMPHC has to reimplement itself. Truncate isn't in that task list;
/// the real portal's Truncate dialog calls SYS.Database:ReturnUnusedSpace synchronously instead
/// (confirmed by reading %CSP.UI.Portal.DatabaseTruncate's own save handler), so IMPHC does the same.
Class IMPHC.Portal.BackgroundTasks Extends %RegisteredObject
{

/// Running/recently-finished background jobs of any kind (not just DB maintenance) — same
/// %SYS.BackgroundTask extent the real portal's "Background Tasks" list page reads.
ClassMethod List() As %DynamicArray
{
    set result = []
    set stmt = ##class(%SQL.Statement).%New()
    set sc = stmt.%Prepare("SELECT ID,Class,DisplayType,Namespace,PID,RunningState,ProgressCurrent,ProgressTotal,ProgressUnits,ProgressDetails,StartTime,HasEnded FROM %SYS.BackgroundTask ORDER BY StartTime DESC")
    quit:$$$ISERR(sc) result
    set rs = stmt.%Execute()
    while rs.%Next() {
        do result.%Push({
            "id": (rs.%Get("ID")),
            "class": (rs.%Get("Class")),
            "displayType": (rs.%Get("DisplayType")),
            "namespace": (rs.%Get("Namespace")),
            "pid": (rs.%Get("PID")),
            "runningState": (rs.%Get("RunningState")),
            "progressCurrent": (rs.%Get("ProgressCurrent")),
            "progressTotal": (rs.%Get("ProgressTotal")),
            "progressUnits": (rs.%Get("ProgressUnits")),
            "progressDetails": (rs.%Get("ProgressDetails")),
            "startTime": (rs.%Get("StartTime")),
            "hasEnded": (rs.%Get("HasEnded"))
        })
    }
    quit result
}

/// targetPercent: compact until at least this % of each block is free space (stock portal default 90).
ClassMethod Compact(directory As %String, targetPercent As %Integer = 90, Output sc As %Status) As %DynamicObject
{
    set parms("Directory") = directory
    set parms("Target") = targetPercent
    set sc = ##class(%CSP.UI.System.BackgroundTask).RunTask("CompactDBSpace", "%SYS", .parms, , .job)
    quit {"job": (job), "ok": ($$$ISOK(sc))}
}

ClassMethod Defragment(directory As %String, Output sc As %Status) As %DynamicObject
{
    set parms("Directory") = directory
    set sc = ##class(%CSP.UI.System.BackgroundTask).RunTask("DefragmentDB", "%SYS", .parms, , .job)
    quit {"job": (job), "ok": ($$$ISOK(sc))}
}

/// Runs synchronously (matches the real portal — Truncate isn't backgrounded). targetSize in MB,
/// 0 = shrink as much as possible.
ClassMethod Truncate(directory As %String, targetSize As %Integer = 0, Output sc As %Status) As %DynamicObject
{
    set sc = ##class(SYS.Database).ReturnUnusedSpace(directory, targetSize, .returnSize)
    quit {"directory": (directory), "returnedMB": (+$G(returnSize)), "ok": ($$$ISOK(sc))}
}

}
