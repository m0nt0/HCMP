/// System Operations → Transactions / System Monitor. Confirmed live by reading the real portal's
/// %CSP.UI.Portal.Transactions:DrawHTML — it reads pre-computed top-5 long-running local and ECP
/// transactions straight out of ^IRIS.Temp.SysMetrics, gated on SYS.Metrics:SystemMonitorStatus()
/// being "OK" (System Monitor is what populates that global; if it's not running there's no data,
/// same as the real page's "Transaction data not available" message).
Class %ZHCMP.Portal.Monitoring Extends %RegisteredObject
{

/// System Monitor Dashboard: the top-level status/value System Monitor keeps for each subsystem it
/// watches (confirmed live via ^IRIS.Temp.SysMetrics — most report "OK"/"Warning"/"Troubled", a
/// few report a raw number). Same gating on SystemMonitorStatus() as Transactions above.
ClassMethod Dashboard() As %DynamicObject
{
    set running = (##class(SYS.Metrics).SystemMonitorStatus() = "OK")
    set result = {"systemMonitorRunning": (running), "metrics": {}}
    quit:'running result

    set keys = "ApplicationErrors,CacheEfficiency,CSPSessions,DatabaseSpace,ECPClients,ECPServers,"_
        "GlobalRefsPerSecond,JournalSpace,LastBackup,LockTable,Paging,Processes,SeriousAlerts,"_
        "ShadowConnections,Shadows,SMHState,WriteDaemon"
    for i=1:1:$LENGTH(keys, ",") {
        set key = $PIECE(keys, ",", i)
        do result.metrics.%Set(key, $GET(^IRIS.Temp.SysMetrics(key)))
    }
    quit result
}

ClassMethod Transactions() As %DynamicObject
{
    set running = (##class(SYS.Metrics).SystemMonitorStatus() = "OK")
    set result = {"systemMonitorRunning": (running), "local": [], "ecp": []}
    quit:'running result

    set row = $ORDER(^IRIS.Temp.SysMetrics("Transactions", ""))
    while row '= "" {
        do result.local.%Push({
            "pid": ($GET(^IRIS.Temp.SysMetrics("Transactions", row, "pid"))),
            "seconds": ($GET(^IRIS.Temp.SysMetrics("Transactions", row, "secs")))
        })
        set row = $ORDER(^IRIS.Temp.SysMetrics("Transactions", row))
    }

    set row = $ORDER(^IRIS.Temp.SysMetrics("ECPTransactions", ""))
    while row '= "" {
        do result.ecp.%Push({
            "pid": ($GET(^IRIS.Temp.SysMetrics("ECPTransactions", row, "pid"))),
            "seconds": ($GET(^IRIS.Temp.SysMetrics("ECPTransactions", row, "secs")))
        })
        set row = $ORDER(^IRIS.Temp.SysMetrics("ECPTransactions", row))
    }
    quit result
}

}
