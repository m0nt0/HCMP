/// Monitoring → Journals. Files from %SYS.Journal.File:ByTimeReverseOrder, records read through %SYS.Journal.File /
/// %SYS.Journal.Record, purges through %SYS.Journal.File:Purge / PurgeAll (both keep files needed for rollback or
/// crash recovery). Files are only ever removed by those IRIS APIs.
Class %ZHCMP.Portal.Journals Extends %RegisteredObject
{

ClassMethod List() As %DynamicArray
{
    set result = []
    set current = ##class(%SYS.Journal.System).GetCurrentFileName()
    set rs = ##class(%ResultSet).%New("%SYS.Journal.File:ByTimeReverseOrder")
    quit:$$$ISERR(rs.Execute()) result
    while rs.Next() {
        do result.%Push({
            "name": (rs.GetData(1)),
            "size": (rs.GetData(2)),
            "created": (rs.GetData(3)),
            "reason": (rs.GetData(4)),
            "dataSize": (rs.GetData(5)),
            "current": ($S(rs.GetData(1) = current: 1, 1: 0))
        })
    }
    quit result
}

/// One page of records starting at address `from` (default: first record of the file). `next` is the address to
/// pass as `from` for the following page, "" at the end of the file. Only files the list returns can be read.
ClassMethod Records(file As %String, from As %String = "", Output sc As %Status) As %DynamicObject
{
    set sc = $$$OK, rows = []
    set known = 0
    set rs = ##class(%ResultSet).%New("%SYS.Journal.File:ByTimeReverseOrder")
    do rs.Execute()
    while rs.Next() { if rs.GetData(1) = file { set known = 1  quit } }
    if 'known { set sc = $$$ERROR($$$GeneralError, "Journal file not found")  quit {"rows": (rows), "next": ""} }
    set jf = ##class(%SYS.Journal.File).%OpenId(file)
    if '$ISOBJECT(jf) { set sc = $$$ERROR($$$GeneralError, "Cannot open journal file")  quit {"rows": (rows), "next": ""} }
    set rec = $S(from '= "": jf.GetRecordAt(+from), 1: jf.FirstRecord)
    if from '= "", '$ISOBJECT(rec) { set sc = $$$ERROR($$$GeneralError, "No journal record at that address")  quit {"rows": (rows), "next": ""} }
    for n = 1:1:100 {
        quit:'$ISOBJECT(rec)
        set row = {"address": (rec.Address), "type": (rec.TypeName), "time": (rec.TimeStamp), "process": (rec.ProcessID), "inTransaction": (+rec.InTransaction)}
        if rec.%IsA("%SYS.Journal.SetKillRecord") {
            // values cut at 200 chars: one record can hold a whole string or stream chunk
            set row.reference = rec.GlobalReference, row.newValue = $E(rec.NewValue, 1, 200), row.oldValue = $E(rec.OldValue, 1, 200)
        }
        do rows.%Push(row)
        set rec = rec.Next
    }
    quit {"rows": (rows), "next": ($S($ISOBJECT(rec): rec.Address, 1: ""))}
}

/// Purge per the configured policy (Config.Journal DaysBeforePurge / BackupsBeforePurge).
ClassMethod Purge(Output sc As %Status) As %DynamicObject
{
    do ##class(Config.Journal).Get(.p)
    set sc = ##class(%SYS.Journal.File).Purge(+$G(p("DaysBeforePurge")), +$G(p("BackupsBeforePurge")))
    quit {"days": (+$G(p("DaysBeforePurge"))), "backups": (+$G(p("BackupsBeforePurge")))}
}

ClassMethod PurgeAll(Output sc As %Status) As %DynamicObject
{
    set sc = ##class(%SYS.Journal.File).PurgeAll()
    quit {}
}

}
