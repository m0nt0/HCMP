/// Node-level sharding (M17, doc/plan.md §15.13). Same calls the stock portal makes
/// (%CSP.UI.Portal.Sharding.NodelevelConfig / Dialog.Enable / Dialog.Configure / Dialog.Rebalance /
/// Dialog.Settings / Dialog.TableDetails): $SYSTEM.Sharding.* (EnableSharding, VerifyShards,
/// Rebalance, CheckRebalanceProgress, Get/SetOption), $SYSTEM.Cluster.* (Initialize, AttachAs*Node,
/// Detach, ClusterNamespace, GetMetadata, ListNodes) and the %SQL.Manager.Catalog queries
/// ListShards / ShardedTables / ShardTableDataDistribution. Everything but Status refuses without the
/// sharding license (bit 18); detach refuses without confirm = true.
/// Not covered: mirrored clusters (InitializeMirrored / AttachAsMirroredNode), compute nodes and the legacy
/// namespace-level wizard (AssignShard etc.).
Class %ZHCMP.Portal.Sharding Extends %RegisteredObject
{

Parameter OPTIONS = "AutoVerify,DropIgnoreError,MasterIPAddress,ConnectTimeout,MirrorConnectAttempts";

/// Error status unless the license allows sharding (the portal's own check, %SYS.LICENSE).
ClassMethod CheckLicense() As %Status [ Private ]
{
    quit:$$Sharding^%SYS.LICENSE() $$$OK
    quit $$$ERROR($$$GeneralError, "Sharding is not available with the current license")
}

ClassMethod Confirmed(payload As %DynamicObject, what As %String) As %Status [ Private ]
{
    quit:payload.confirm=1 $$$OK
    quit $$$ERROR($$$GeneralError, what _ " changes the cluster topology and requires confirm: true")
}

/// {"ok": true|false}
ClassMethod Result(sc As %Status) As %DynamicObject [ Private ]
{
    set r = {}
    do r.%Set("ok", $$$ISOK(sc), "boolean")
    quit r
}

/// Result of Initialize/Attach. These create databases/mappings in the CPF; IRIS then verifies the shards and
/// fails with ERROR #9378 "requires restart" until the instance is restarted. That is not a failure of the
/// configuration: report it as ok + restartRequired (+ the IRIS text as warning), as the portal does not.
ClassMethod Configured(ByRef sc As %Status) As %DynamicObject [ Private ]
{
    set text = $select($$$ISERR(sc):$SYSTEM.Status.GetErrorText(sc), 1:"")
    set restart = (text [ "#9378")
    set:restart sc = $$$OK
    set r = ..Result(sc)
    do r.%Set("restartRequired", restart, "boolean")
    set:restart r.warning = text
    quit r
}

/// Runs a %SQL.Manager.Catalog query in the cluster namespace; rows as objects keyed by lower-case column name.
ClassMethod Catalog(query As %String, arg As %String = "") As %DynamicArray [ Private ]
{
    new $namespace
    set rows = []
    set ns = $SYSTEM.Cluster.ClusterNamespace()
    quit:ns="" rows
    set $namespace = ns
    set rs = ##class(%ResultSet).%New("%SQL.Manager.Catalog:" _ query)
    set sc = $select(arg="":rs.Execute(), 1:rs.Execute(arg))
    quit:$$$ISERR(sc) rows
    while rs.Next() {
        set row = {}
        for i = 1:1:rs.GetColumnCount() { do row.%Set($zcvt(rs.GetColumnName(i), "L"), rs.GetData(i)) }
        do rows.%Push(row)
    }
    quit rows
}

/// Node ids flagged for pending removal: ListNodes prints them as "[2**]".
ClassMethod PendingRemoval() As %String [ Private ]
{
    set file = ##class(%File).TempFilename("txt"), ids = ""
    do $SYSTEM.Cluster.ListNodes(file)
    set stream = ##class(%Stream.FileCharacter).%New()
    do stream.LinkToFile(file)
    while 'stream.AtEnd {
        set line = stream.ReadLine()
        if $extract(line) = "[" set ids = ids _ $lb(+$extract($piece(line, "*"), 2, *))
    }
    kill stream
    do ##class(%File).Delete(file)
    quit ids
}

ClassMethod Status() As %DynamicObject
{
    set r = {"licensed": false, "enabled": false, "clusterNamespace": "", "nodes": []}
    do r.%Set("licensed", $$Sharding^%SYS.LICENSE() = 1, "boolean")
    quit:'r.licensed r
    new $namespace
    set $namespace = "%SYS"
    set sc = ##class(Security.Services).Get("%Service_ECP", .e)
    set sc = ##class(Security.Services).Get("%Service_Sharding", .s)
    do r.%Set("enabled", ($get(e("Enabled")) = 1) && ($get(s("Enabled")) = 1), "boolean")
    set sc = ##class(Config.config).Get(.cfg)
    set r.maxConn = +$get(cfg("MaxServers"))
    set ns = $SYSTEM.Cluster.ClusterNamespace()
    set r.clusterNamespace = ns
    set r.rebalance = ..RebalanceState(ns)
    quit:ns="" r
    set sc = $SYSTEM.Cluster.GetMetadata(.m)
    set r.masterNamespace = $get(m("MasterNamespace"))
    set pending = ..PendingRemoval()
    set active = {}
    set it = ..Catalog("ListShards").%GetIterator()
    while it.%GetNext(, .row) { do active.%Set(+row.shard, row.active = "Yes", "boolean") }
    set id = ""
    for {
        set id = $order(m("Node", id))
        quit:id=""
        set n = +id
        set node = {
            "nodeId": (n), "id": (id),
            "nodeType": ($get(m("Node", id, "NodeType"))),
            "host": ($get(m("Node", id, "Host"))),
            "port": ($get(m("Node", id, "SuperServerPort"))),
            "shardDatabase": ($get(m("Node", id, "ShardDatabase"))),
            "dataNodeId": ($get(m("Node", id, "DataNodeId"))),
            "irisVersion": ($get(m("Node", id, "IRISVersion"))),
            "local": ($$hostsEqual^%SYS.SHARDSRV($$getmyhostname^%SYS.SHARDSRV(), $get(m("Node", id, "Host"))) && ($get(m("Node", id, "SuperServerPort")) = ##class(%SQL.Manager.API).GetPort())),
            "active": (active.%Get(n) = 1),
            "pendingRemoval": ($listfind(pending, n) > 0)
        }
        for f = "local", "active", "pendingRemoval" { do node.%Set(f, node.%Get(f), "boolean") }
        do r.nodes.%Push(node)
    }
    quit r
}

ClassMethod Enable(payload As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    set sc = ..CheckLicense()
    quit:$$$ISERR(sc) {}
    set max = $select(payload.maxConn="":64, 1:+payload.maxConn)
    if (max < 0) || (max > 254) {
        set sc = $$$ERROR($$$GeneralError, "maxConn must be 0-254")
        quit {}
    }
    set sc = $SYSTEM.Sharding.EnableSharding(max, 1)
    set r = ..Result(sc)
    do r.%Set("restartRequired", $$$ISOK(sc), "boolean")
    quit r
}

ClassMethod Initialize(payload As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    set sc = ..CheckLicense()
    quit:$$$ISERR(sc) {}
    set sc = $SYSTEM.Cluster.Initialize($select(payload.clusterNamespace'="":payload.clusterNamespace, 1:"IRISCLUSTER"), $select(payload.masterNamespace'="":payload.masterNamespace, 1:"IRISDM"), "", payload.hostIPAddress)
    quit ..Configured(.sc)
}

/// Adds THIS instance to an existing cluster as a (non-mirrored) data node (portal Dialog.Configure, "Add",
/// role data). Compute nodes: AttachAsComputeNode failed in the 2-node lab (ERROR #5002 in
/// %BigData.SQMMessaging cliclose) and is not offered.
ClassMethod Attach(payload As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    set sc = ..CheckLicense()
    quit:$$$ISERR(sc) {}
    if payload.clusterUrl = "" {
        set sc = $$$ERROR($$$GeneralError, "clusterUrl is required (IRIS://host:port/ClusterNamespace)")
        quit {}
    }
    set sc = $SYSTEM.Cluster.AttachAsDataNode(payload.clusterUrl, payload.hostName)
    quit ..Configured(.sc)
}

/// Detaches THIS instance from its cluster ($SYSTEM.Cluster.Detach; refused by IRIS on node 1). With sharded
/// tables the node is only flagged pending removal until the next Rebalance on node 1.
ClassMethod Detach(payload As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    set sc = ..CheckLicense()
    quit:$$$ISERR(sc) {}
    set sc = ..Confirmed(payload, "Detaching this node")
    quit:$$$ISERR(sc) {}
    set sc = $SYSTEM.Cluster.Detach()
    quit ..Result(sc)
}

ClassMethod Verify(Output sc As %Status) As %DynamicObject
{
    set sc = ..CheckLicense()
    quit:$$$ISERR(sc) {}
    set ns = $SYSTEM.Cluster.ClusterNamespace()
    if ns = "" {
        set sc = $$$ERROR($$$GeneralError, "This instance is not part of a cluster")
        quit {}
    }
    set sc = $SYSTEM.Sharding.VerifyShards(ns)
    quit ..Result(sc)
}

/// Rebalance runs in a background job (like the portal's ShardRebalance task); poll Status().rebalance.
ClassMethod Rebalance(payload As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    set sc = ..CheckLicense()
    quit:$$$ISERR(sc) {}
    set ns = $SYSTEM.Cluster.ClusterNamespace()
    if ns = "" {
        set sc = $$$ERROR($$$GeneralError, "This instance is not part of a cluster")
        quit {}
    }
    if ..RebalanceState(ns).running {
        set sc = $$$ERROR($$$GeneralError, "A rebalance is already running")
        quit {}
    }
    set limit = +payload.timeLimit
    set ^%ZHCMP.Sharding("rebalance") = $lb("running", $zdatetime($ztimestamp, 3, 1, 0), "", "")
    job ##class(%ZHCMP.Portal.Sharding).RebalanceJob(ns, limit)::5
    if '$test {
        kill ^%ZHCMP.Sharding("rebalance")
        set sc = $$$ERROR($$$GeneralError, "Could not start the rebalance job")
        quit {}
    }
    set ^%ZHCMP.Sharding("rebalance", "job") = $zchild
    set r = ..Result($$$OK)
    do r.%Set("started", 1, "boolean")
    quit r
}

ClassMethod RebalanceJob(ns As %String, limit As %Integer)
{
    set $namespace = ns
    set sc = $SYSTEM.Sharding.Rebalance(ns, limit, .rep)
    set $namespace = "%SYS" // the record lives in %SYS
    set ^%ZHCMP.Sharding("rebalance") = $lb($select($$$ISOK(sc):"done", 1:"error"), $list(^%ZHCMP.Sharding("rebalance"), 2), $select($$$ISOK(sc):"", 1:$SYSTEM.Status.GetErrorText(sc)), $zdatetime($ztimestamp, 3, 1, 0))
}

/// {running, state, status, started, finished, message, tables:[{name,moved,toMove,operation}]}. State is
/// $SYSTEM.Sharding.CheckRebalanceProgress; the job record is ours (a dead job with state "running" = terminated).
ClassMethod RebalanceState(ns As %String) As %DynamicObject
{
    set rec = $get(^%ZHCMP.Sharding("rebalance"))
    set st = $listget(rec, 1)
    if (st = "running") && '$data(^$JOB(+$get(^%ZHCMP.Sharding("rebalance", "job")))) {
        set st = "terminated", $list(rec, 1) = st, ^%ZHCMP.Sharding("rebalance") = rec
    }
    set r = {"running": (st = "running"), "status": (st), "started": ($listget(rec, 2)), "message": ($listget(rec, 3)), "finished": ($listget(rec, 4)), "state": "", "tables": []}
    do r.%Set("running", st = "running", "boolean")
    quit:ns="" r
    new $namespace
    set $namespace = ns
    set sc = $SYSTEM.Sharding.CheckRebalanceProgress(ns, .rep)
    quit:$$$ISERR(sc) r
    set r.state = $get(rep("State"))
    set t = ""
    for {
        set t = $order(rep("Tables", t))
        quit:t=""
        do r.tables.%Push({"name": (t), "moved": (+$get(rep("Tables", t, "Buckets Moved"))), "toMove": (+$get(rep("Tables", t, "Buckets To Move"))), "operation": ($get(rep("Tables", t, "Operation")))})
    }
    quit r
}

/// Cluster-wide options (portal Dialog.Settings -> $SYSTEM.Sharding.Get/SetOption) plus the instance's MaxServers.
ClassMethod Settings(Output sc As %Status) As %DynamicObject
{
    set sc = ..CheckLicense()
    quit:$$$ISERR(sc) {}
    set ns = $SYSTEM.Cluster.ClusterNamespace()
    if ns = "" {
        set sc = $$$ERROR($$$GeneralError, "This instance is not part of a cluster")
        quit {}
    }
    set r = {}
    for i = 1:1:$length(..#OPTIONS, ",") {
        set o = $piece(..#OPTIONS, ",", i)
        kill v
        set sc = $SYSTEM.Sharding.GetOption(ns, o, .v)
        quit:$$$ISERR(sc)
        do r.%Set(o, $get(v))
    }
    quit r
}

ClassMethod SetSettings(payload As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    set sc = ..CheckLicense()
    quit:$$$ISERR(sc) {}
    set ns = $SYSTEM.Cluster.ClusterNamespace()
    if ns = "" {
        set sc = $$$ERROR($$$GeneralError, "This instance is not part of a cluster")
        quit {}
    }
    for i = 1:1:$length(..#OPTIONS, ",") {
        set o = $piece(..#OPTIONS, ",", i)
        continue:'payload.%IsDefined(o)
        set sc = $SYSTEM.Sharding.SetOption(ns, o, payload.%Get(o))
        quit:$$$ISERR(sc)
    }
    quit:$$$ISERR(sc) {}
    quit ..Settings(.sc)
}

ClassMethod Tables(Output sc As %Status) As %DynamicObject
{
    set sc = ..CheckLicense()
    quit:$$$ISERR(sc) {}
    quit {"tables": (..Catalog("ShardedTables"))}
}

/// Rows per shard of one sharded table (portal TableDetails -> ShardTableDataDistribution).
ClassMethod TableDetails(name As %String, Output sc As %Status) As %DynamicObject
{
    set sc = ..CheckLicense()
    quit:$$$ISERR(sc) {}
    quit {"shards": (..Catalog("ShardTableDataDistribution", name))}
}

}
