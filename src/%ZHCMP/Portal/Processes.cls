/// System Operations → Processes. Backed by the same %SYS.ProcessQuery:CONTROLPANEL query the
/// stock Management Portal's Processes page uses (confirmed against a live instance in Phase 0 —
/// see doc/portal-inventory.md). List is read-only live state; Get/Terminate add the detail
/// drill-down and kill action the stock portal has (M9).
Class %ZHCMP.Portal.Processes Extends %RegisteredObject
{

ClassMethod List() As %DynamicArray
{
    set result = []
    set statement = ##class(%SQL.Statement).%New()
    set sc = statement.%PrepareClassQuery("%SYS.ProcessQuery", "CONTROLPANEL")
    quit:$$$ISERR(sc) result
    set resultset = statement.%Execute(1, "")
    while resultset.%Next() {
        do result.%Push({
            "job": (resultset.%Get("Job#")),
            "pid": (resultset.%Get("Pid")),
            "username": (resultset.%Get("Username")),
            "namespace": (resultset.%Get("Nspace")),
            "routine": (resultset.%Get("Routine")),
            "state": (resultset.%Get("State")),
            "commands": (resultset.%Get("Commands")),
            "globals": (resultset.%Get("Globals")),
            "device": (resultset.%Get("Device")),
            "clientIP": (resultset.%Get("IP Address")),
            "cpuTime": (resultset.%Get("CPUTime")),
            "elapsedTime": (##class(%ZHCMP.Util.Compat).Col(resultset, "ElapsedTime"))
        })
    }
    quit result
}

/// Full detail row for one job (same columns as List plus the ones the summary table hides:
/// Commands/Globals counters, OS username, parent PID, and the three Can-Be-* capability flags
/// the real portal uses to decide whether to show Suspend/Terminate/Examine buttons at all).
ClassMethod Get(job As %String, Output sc As %Status) As %DynamicObject
{
    set sc = $$$OK
    set statement = ##class(%SQL.Statement).%New()
    do statement.%PrepareClassQuery("%SYS.ProcessQuery", "CONTROLPANEL")
    set resultset = statement.%Execute(1, "")
    set found = 0
    while resultset.%Next() {
        if resultset.%Get("Job#") = job {
            set found = 1
            quit
        }
    }
    if 'found {
        set sc = $$$ERROR($$$GeneralError, "Process not found")
        quit {}
    }
    quit {
        "job": (resultset.%Get("Job#")),
        "pid": (resultset.%Get("Pid")),
        "username": (resultset.%Get("Username")),
        "namespace": (resultset.%Get("Nspace")),
        "routine": (resultset.%Get("Routine")),
        "commands": (resultset.%Get("Commands")),
        "globals": (resultset.%Get("Globals")),
        "state": (resultset.%Get("State")),
        "device": (resultset.%Get("Device")),
        "clientName": (resultset.%Get("Client Name")),
        "exeName": (resultset.%Get("EXE Name")),
        "clientIP": (resultset.%Get("IP Address")),
        "osUsername": (resultset.%Get("OSUserName")),
        "parentPid": (##class(%ZHCMP.Util.Compat).Col(resultset, "ParentPid")),
        "cpuTime": (resultset.%Get("CPUTime")),
        "elapsedTime": (##class(%ZHCMP.Util.Compat).Col(resultset, "ElapsedTime")),
        "canBeTerminated": (resultset.%Get("Can Be Terminated")),
        "canBeSuspended": (resultset.%Get("Can Be Suspended")),
        "canBeExamined": (resultset.%Get("Can Be Examined"))
    }
}

/// Same call as the stock portal's ProcessTerminate dialog: SYS.Process:Terminate(resjob); resjob=1 makes the
/// process get a <RESJOB> error (it logs its status as it ends), 0 kills it without one.
ClassMethod Terminate(job As %String, resjob As %Boolean = 1, Output sc As %Status) As %DynamicObject
{
    set pid = ..Get(job, .sc).pid // SYS.Process is keyed by pid, the API by job number
    set:$$$ISOK(sc) sc = ##class(SYS.Process).%OpenId(pid).Terminate(resjob)
    quit {"job": (job), "ok": ($$$ISOK(sc)), "resjob": (resjob)}
}

/// Local variables of one job (stock portal's Process Details > Variables): %SYS.ProcessQuery:VariableByJobNumber.
ClassMethod Variables(job As %String) As %DynamicArray
{
    set result = []
    set resultset = ##class(%ResultSet).%New("%SYS.ProcessQuery:VariableByJobNumber")
    do resultset.Execute(+job, "", 0, 1000, "")
    while resultset.Next() { do result.%Push({"name": (resultset.GetData(1)), "value": (resultset.GetData(2))}) }
    quit result
}

}
