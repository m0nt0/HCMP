/// Health -> FHIR server administration (M18 phase 6, doc/health-fhir.md). IRIS for Health has no ZEN page for it: the 2026.3 FHIR Server
/// Configuration SPA sits on HS.FHIRServer.Management.REST.v1.* (Utils = the real logic) and HS.FHIRServer.Installer / ServiceAdmin; HCMP calls
/// the same Utils/Installer methods, so validation, the background jobs (HSMOD.REST.Async) and the stored config are exactly the product's.
/// A FHIR server lives in a "foundation" namespace (HS.Util.Installer.Foundation, row in HSLIB's HS_Util_Installer.ConfigItem). Like the Interop
/// pages, every method that touches one does NEW $NAMESPACE, then Enter (licence + namespace check) and only calls HS.* inside.
/// Errors that mean "no such namespace/endpoint/package" contain "not found" (Dispatch: 404), the licence refusal "not licensed" (403).
Class %ZHCMP.Portal.Health Extends %RegisteredObject
{

/// Progress of the background creation of a foundation namespace; IRISTEMP, cleared at restart.
Parameter Temp = "^IRIS.Temp.HCMPHealth";

Parameter Utils = "HS.FHIRServer.Management.REST.v1.Utils";

/// Gate of the Health menu (doc/plan.md 15.7): licence feature `fhir` (%LMF bit 24) AND the HSLIB namespace. Never `healthShare` (bit 5):
/// that bit is false on the IRIS for Health Enterprise key and true on Community.
ClassMethod Licensed() As %Boolean
{
    quit ($SYSTEM.License.GetFeature(24) = 1) && ##class(%SYS.Namespace).Exists("HSLIB")
}

ClassMethod NotLicensed() As %Status
{
    quit $$$ERROR($$$GeneralError, "FHIR administration is not licensed on this instance (needs license feature fhir and the HSLIB namespace)")
}

/// Readable text of a status. The product's messages live in the message domain HSFHIRErr, which is loaded in HSLIB and the foundation
/// namespaces but not in %SYS (where HCMP runs: it would read "Unknown status code: <HSFHIRErr>Name (args)"): format it in HSLIB.
ClassMethod ErrorText(sc As %Status) As %String
{
    new $NAMESPACE
    set text = ""
    try {
        if ##class(%SYS.Namespace).Exists("HSLIB") set $NAMESPACE = "HSLIB"
        set text = $SYSTEM.Status.GetErrorText(sc)
    } catch {
        set text = ""
    }
    set:(text = "") text = $SYSTEM.Status.GetErrorText(sc)
    quit $REPLACE(text, "<HSFHIRErr>", "")
}

/// Gating facts for the UI/tests.
ClassMethod Info() As %DynamicObject
{
    quit {
        "licensed": (..Licensed() + 0),
        "fhir": (($SYSTEM.License.GetFeature(24) = 1) + 0),
        "hslib": (##class(%SYS.Namespace).Exists("HSLIB") + 0),
        "healthShare": (($SYSTEM.License.GetFeature(5) = 1) + 0),
        "product": ($SYSTEM.License.KeyProduct())
    }
}

/// Namespaces HealthShare knows as installed (HSLIB: HS_Util_Installer.ConfigItem), as a $LIST, only those that exist.
ClassMethod FoundationList() As %List
{
    new $NAMESPACE
    set list = ""
    try {
        set $NAMESPACE = "HSLIB"
        set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT Name FROM HS_Util_Installer.ConfigItem ORDER BY Name")
        while rs.%Next() {
            if ##class(%SYS.Namespace).Exists(rs.%Get("Name")) set list = list _ $LISTBUILD(rs.%Get("Name"))
        }
    } catch {
        set list = ""
    }
    quit list
}

/// Switches to foundation namespace ns (CALLER does NEW $NAMESPACE).
ClassMethod Enter(ns As %String, Output sc As %Status) As %Boolean
{
    set sc = $$$OK
    if '..Licensed() {
        set sc = ..NotLicensed()
        quit 0
    }
    if (ns = "") || '$LISTFIND(..FoundationList(), ns) {
        set sc = $$$ERROR($$$GeneralError, "FHIR namespace not found: " _ ns)
        quit 0
    }
    set $NAMESPACE = ns
    // shortcut: 2024.1 has only the older HS.FHIRServer.Config.REST.v1 handler, not this API; port to it if FHIR admin is needed there
    if '##class(%Dictionary.CompiledClass).%ExistsId(..#Utils) {
        set sc = $$$ERROR($$$GeneralError, "FHIR server administration needs IRIS for Health 2025.1 or later (this instance is " _ $SYSTEM.Version.GetNumber() _ ")")
        quit 0
    }
    quit 1
}

ClassMethod Now() As %String
{
    quit ##class(%ZHCMP.Portal.Interop.Util).Iso($ZDATETIME($ZTIMESTAMP, 3, 1, 3))
}

// ---------------------------------------------------------------- foundation namespaces

/// Foundation namespaces with their endpoint count, plus namespaces being created right now (job).
ClassMethod Namespaces(Output sc As %Status, hs As %Boolean = 0) As %DynamicArray
{
    set sc = $$$OK, result = []
    // hs = 1: the HealthShare registries (Portal.HS) list/create the same foundation namespaces under their own licence feature
    if '$SELECT(hs: ##class(%ZHCMP.Portal.HS).Licensed(), 1: ..Licensed()) {
        set sc = $SELECT(hs: ##class(%ZHCMP.Portal.HS).NotLicensed(), 1: ..NotLicensed())
        quit result
    }
    set list = ..FoundationList(), pos = 0
    while $LISTNEXT(list, pos, ns) {
        set seen(ns) = 1
        do result.%Push({"name": (ns), "endpoints": (..EndpointCount(ns)), "job": (..NsJob(ns))})
    }
    set ns = ""
    for {
        set ns = $ORDER(@..#Temp@("ns", ns))
        quit:(ns = "")
        if '$DATA(seen(ns)) {
            // only a creation still running or failed is shown; a finished one whose namespace is gone (uninstalled) is forgotten
            if $LG(@..#Temp@("ns", ns), 1) = "done" {
                kill @..#Temp@("ns", ns)
            } else {
                do result.%Push({"name": (ns), "endpoints": 0, "job": (..NsJob(ns))})
            }
        }
    }
    quit result
}

/// The stored creation state; a "running" one whose worker process is gone (killed, instance restarted) becomes "error".
ClassMethod NsState(ns As %String) As %List
{
    set d = $GET(@..#Temp@("ns", ns)), pid = $LG(d, 4)
    if ($LG(d, 1) = "running") && (pid '= "") && '$DATA(^$JOB(pid)) {
        set d = $LB("error", "The background job ended before the namespace was created", ..Now())
        set @..#Temp@("ns", ns) = d
    }
    quit d
}

ClassMethod NsJob(ns As %String) As %DynamicObject
{
    set d = ..NsState(ns)
    quit:(d = "") {}
    quit {"state": ($LG(d, 1)), "message": ($LG(d, 2)), "time": ($LG(d, 3))}
}

/// Number of FHIR endpoints in the namespace (only HS.* classes run in it).
ClassMethod EndpointCount(ns As %String) As %Integer
{
    new $NAMESPACE
    set n = 0
    try {
        set $NAMESPACE = ns
        set n = ##class(HS.FHIRServer.RepoInstance).GetAll().Count()
    } catch {
        set n = 0
    }
    quit n
}

/// Creates a foundation namespace (new database + namespace + HealthShare mappings, HS.Util.Installer.Foundation:Install). 202, poll Namespaces.
ClassMethod CreateNamespace(name As %String, Output sc As %Status, hs As %Boolean = 0) As %DynamicObject
{
    set sc = $$$OK
    if '$SELECT(hs: ##class(%ZHCMP.Portal.HS).Licensed(), 1: ..Licensed()) {
        set sc = $SELECT(hs: ##class(%ZHCMP.Portal.HS).NotLicensed(), 1: ..NotLicensed())
        quit {}
    }
    if '$MATCH(name, "[A-Za-z][A-Za-z0-9]{0,29}") {
        set sc = $$$ERROR($$$GeneralError, "Invalid namespace name (letters and digits, starting with a letter, 30 characters at most): " _ name)
        quit {}
    }
    if ##class(%SYS.Namespace).Exists(name) || ($LISTFIND(..FoundationList(), name)) {
        set sc = $$$ERROR($$$GeneralError, "Namespace already exists: " _ name)
        quit {}
    }
    if $LG(..NsState(name), 1) = "running" {
        set sc = $$$ERROR($$$GeneralError, "Namespace " _ name _ " is already being created")
        quit {}
    }
    kill @..#Temp@("xfer", name)
    set @..#Temp@("ns", name) = $LB("running", "Creating the foundation namespace (about a minute)", ..Now())
    job ##class(%ZHCMP.Portal.Health).RunCreateNamespace(name)::5
    if '$TEST {
        set @..#Temp@("ns", name) = $LB("error", "Could not start the background job", ..Now())
        set sc = $$$ERROR($$$GeneralError, "Could not start the background job")
        quit {}
    }
    set $LIST(@..#Temp@("ns", name), 4) = $ZCHILD
    quit {"accepted": 1, "name": (name)}
}

/// Background worker of CreateNamespace.
ClassMethod RunCreateNamespace(name As %String)
{
    try {
        set $NAMESPACE = "HSLIB"
        set sc = ##class(HS.Util.Installer.Foundation).Install(name)
        set $NAMESPACE = "%SYS"
    } catch e {
        set sc = e.AsStatus()
    }
    set @..#Temp@("ns", name) = $SELECT($$$ISOK(sc): $LB("done", "Namespace created", ..Now()), 1: $LB("error", ..ErrorText(sc), ..Now()))
}

// ---------------------------------------------------------------- endpoints

/// What the create/edit forms offer (strategies, packages, defaults, which settings are editable): the product's own GetSetup, plus the OAuth clients.
ClassMethod Setup(ns As %String, Output sc As %Status) As %DynamicObject
{
    new $NAMESPACE
    quit:'..Enter(ns, .sc) {}
    set result = {}
    try {
        set result = $CLASSMETHOD(..#Utils, "GetSetup")
        set clients = []
        try {
            set it = $CLASSMETHOD(..#Utils, "OAuthClientList").%GetIterator()
            while it.%GetNext(, .v) {
                do clients.%Push($PIECE(v, "|", 1))
            }
        } catch {
        }
        set result.oauthClients = clients
    } catch e {
        set sc = e.AsStatus()
    }
    quit result
}

/// The endpoints of the namespace (the product's GetEndpoint JSON per serviceId) and their pending/finished jobs.
ClassMethod Endpoints(ns As %String, Output sc As %Status) As %DynamicObject
{
    new $NAMESPACE
    quit:'..Enter(ns, .sc) {}
    set result = {"endpoints": [], "jobs": []}
    try {
        set list = ##class(HS.FHIRServer.RepoInstance).GetAll()
        for i = 1:1:list.Count() {
            do result.endpoints.%Push($CLASSMETHOD(..#Utils, "GetEndpoint", list.GetAt(i).serviceId))
        }
        set result.jobs = $CLASSMETHOD(..#Utils, "GetJobs", 0, ns)
    } catch e {
        set sc = e.AsStatus()
    }
    quit result
}

/// The endpoint as the product reports it, or "" + not found.
ClassMethod Get(id As %String, Output sc As %Status) As %DynamicObject [ Private ]
{
    set sc = $$$OK
    set e = ""
    try {
        set e = $CLASSMETHOD(..#Utils, "GetEndpoint", +id)
    } catch ex {
        set sc = ex.AsStatus()
    }
    if $$$ISOK(sc) && (e = "") set sc = $$$ERROR($$$GeneralError, "FHIR endpoint not found: " _ id)
    quit e
}

/// Detail: endpoint + repository counts per resource type + jobs + reindex state.
ClassMethod Endpoint(ns As %String, id As %String, Output sc As %Status) As %DynamicObject
{
    new $NAMESPACE
    quit:'..Enter(ns, .sc) {}
    set e = ..Get(id, .sc)
    quit:$$$ISERR(sc) {}
    set result = {"endpoint": (e), "metrics": {}, "jobs": [], "reindexTables": []}
    try {
        set result.metrics = $CLASSMETHOD(..#Utils, "EndpointMetrics", +id, "all")
    } catch ex {
        set result.metricsError = ..ErrorText(ex.AsStatus())
    }
    try {
        set result.jobs = $CLASSMETHOD(..#Utils, "GetJobs", 0, ns, "", +id)
        set repo = ##class(HS.FHIRServer.RepoInstance).ServiceIdIdxOpen(+id).repo
        set repoId = repo.%Id()
        // own databases of the repo ("" = the namespace's default database)
        set result.databases = {"resource": (repo.resourceDBName), "version": (repo.versionDBName), "resourcePath": (repo.resourcePath), "versionPath": (repo.versionPath)}
        set t = $ORDER(^HS.Reindex(repoId, ""))
        while t '= "" {
            do result.reindexTables.%Push(t)
            set t = $ORDER(^HS.Reindex(repoId, t))
        }
    } catch ex {
    }
    quit result
}

/// Job status (the product's JobRecordToJson), for polling after create/update/delete/reset.
ClassMethod Job(ns As %String, key As %String, Output sc As %Status) As %DynamicObject
{
    new $NAMESPACE
    quit:'..Enter(ns, .sc) {}
    set job = ""
    try {
        set rec = ##class(HSMOD.REST.Async.API).GetJobRecordFromKey(key)
        if $ISOBJECT(rec) && (rec.Namespace = ns) set job = $CLASSMETHOD(..#Utils, "JobRecordToJson", rec)
    } catch e {
        set sc = e.AsStatus()
    }
    if $$$ISOK(sc) && '$ISOBJECT(job) set sc = $$$ERROR($$$GeneralError, "FHIR job not found: " _ key)
    quit job
}

/// Jobs of the namespace's endpoints (create/update/delete/reset/decommission), newest state included.
ClassMethod Jobs(ns As %String, Output sc As %Status) As %DynamicArray
{
    new $NAMESPACE
    quit:'..Enter(ns, .sc) []
    set r = []
    try {
        set r = $CLASSMETHOD(..#Utils, "GetJobs", 0, ns)
    } catch e {
        set sc = e.AsStatus()
    }
    quit r
}

/// Is a job on this url/serviceId still pending? -> error status.
ClassMethod CheckNoPending(ns As %String, url As %String, id As %String = "") As %Status [ Private ]
{
    set it = $CLASSMETHOD(..#Utils, "GetJobs", 0, ns, url, id).%GetIterator()
    while it.%GetNext(, .j) {
        if (j.status = "pending") || (j.status = "running") quit
    }
    quit $SELECT($ISOBJECT($GET(j)) && ((j.status = "pending") || (j.status = "running")): $$$ERROR($$$GeneralError, "Endpoint " _ url _ " is being modified by a running job (" _ j.method _ ")"), 1: $$$OK)
}

/// Creates an endpoint: body {name, url, strategy, metadataSet (array or comma list), oauthClientName}. Validated like the product, then run as a
/// background job (202); poll Job. The foundation namespace must exist (Namespaces / CreateNamespace).
ClassMethod CreateEndpoint(ns As %String, b As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    new $NAMESPACE
    quit:'..Enter(ns, .sc) {}
    try {
        set set = b.%Get("metadataSet")
        if $ISOBJECT(set) {
            set csv = "", it = set.%GetIterator()
            while it.%GetNext(, .p) {
                set csv = csv _ $SELECT(csv = "": "", 1: ",") _ p
            }
            set set = csv
        }
        set p = {
            "name": (b.%Get("name")), "url": (b.%Get("url")),
            "service_config_data": {"interactions_strategy_class": (b.%Get("strategy")), "fhir_metadata_set": (set)},
            "csp_config": {"oauth_client_name": (b.%Get("oauthClientName"))}
        }
        set rsrc = ..Location(b.%Get("rsrcDb"), .sc)
        if $$$ISOK(sc) set ver = ..Location(b.%Get("verDb"), .sc)
        // (the product fails to create the second database when both go to the same directory: AddEndpoint job error "No such directory")
        if $$$ISOK(sc) && (rsrc '= "") && (rsrc = ver) set sc = $$$ERROR($$$GeneralError, "Resource and version databases need different locations")
        if $$$ISOK(sc) {
            // the product creates NEW databases in these directories (rsrc_db_location / ver_db_location); empty = the namespace's default database
            if rsrc '= "" set p."rsrc_db_location" = rsrc
            if ver '= "" set p."ver_db_location" = ver
            set sc = $CLASSMETHOD(..#Utils, "ValidateNewEndpoint", p)
        }
        if $$$ISOK(sc) && '$MATCH(p.url, "/[A-Za-z0-9/_.\-]+") set sc = $$$ERROR($$$GeneralError, "Invalid endpoint URL: " _ p.url)
        if $$$ISOK(sc) set sc = ..CheckNoPending(ns, p.url)
        quit:$$$ISERR(sc)
        set job = $CLASSMETHOD(..#Utils, "Job", ..#Utils, "AddEndpoint", p.%ToJSON())
    } catch e {
        set sc = e.AsStatus()
        quit
    }
    quit:$$$ISERR(sc) {}
    quit {"accepted": 1, "job": (job), "url": (p.url)}
}

/// Location of a new repository database from the create form: "" (the namespace's default database), the name of a LOCAL database (the new
/// databases are created next to it, in that database's parent directory) or a full directory path. The product (InstallInstance with
/// pResourcePath / pVersionPath) creates the new databases <ns><key>R / <ns><key>V in a folder of their own name inside that directory.
ClassMethod Location(value As %String, Output sc As %Status) As %String
{
    new $NAMESPACE
    set sc = $$$OK, value = $ZSTRIP(value, "<>W"), dir = value
    quit:(value = "") ""
    if '$MATCH(value, "([/\\]|[A-Za-z]:[/\\]).*") {
        set $NAMESPACE = "%SYS"
        if '##class(Config.Databases).Exists(value) {
            set sc = $$$ERROR($$$GeneralError, "Database " _ value _ " does not exist")
            quit ""
        }
        set sc = ##class(Config.Databases).Get(value, .props)
        if $$$ISERR(sc) quit ""
        if $GET(props("Server")) '= "" {
            set sc = $$$ERROR($$$GeneralError, "Database " _ value _ " is remote: pick a local database")
            quit ""
        }
        set dir = ##class(%File).ParentDirectoryName(##class(%File).NormalizeDirectory(props("Directory")))
    }
    set dir = ##class(%File).NormalizeDirectory(dir)
    if (dir [ "..") || '$MATCH(dir, "[^\x00-\x1f""<>|?*;]+") {
        set sc = $$$ERROR($$$GeneralError, "Invalid database location: " _ value)
    } elseif ##class(%File).Exists($EXTRACT(dir, 1, *-1)) && '##class(%File).DirectoryExists(dir) {
        set sc = $$$ERROR($$$GeneralError, "Database location is a file: " _ value)
    }
    quit $SELECT($$$ISOK(sc): dir, 1: "")
}

/// Edits the configuration: body {name, enabled, oauthClientName, serviceConfig: {default_search_page_size, ...}, strategyConfig: {...}} (any subset).
/// Same checks as the product (settings that may not be changed are refused). A changed metadata set needs a background job (202 + job), else done.
ClassMethod UpdateEndpoint(ns As %String, id As %String, b As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    new $NAMESPACE
    quit:'..Enter(ns, .sc) {}
    set p = ..Get(id, .sc)
    quit:$$$ISERR(sc) {}
    try {
        set oldSet = p."service_config_data"."fhir_metadata_set"
        if b.%IsDefined("name") set p.name = b.name
        if b.%IsDefined("enabled") do p.%Set("enabled", +b.enabled, "boolean")
        if b.%IsDefined("oauthClientName") set p."csp_config"."oauth_client_name" = b.oauthClientName
        for part = "serviceConfig", "strategyConfig" {
            set o = b.%Get(part)
            continue:'$ISOBJECT(o)
            set target = p.%Get($SELECT(part = "serviceConfig": "service_config_data", 1: "strategy_config_data"))
            set it = o.%GetIterator()
            while it.%GetNext(.k, .v) {
                if o.%GetTypeOf(k) = "boolean" { do target.%Set(k, v, "boolean") } else { do target.%Set(k, v) }
            }
        }
        // service data come back from the form as strings/numbers; the product stores search_filtering as a boolean
        if p."service_config_data".%IsDefined("search_filtering") do p."service_config_data".%Set("search_filtering", +p."service_config_data"."search_filtering", "boolean")
        set sc = ..CheckNoPending(ns, p.url, +id)
        if $$$ISOK(sc) set sc = $CLASSMETHOD(..#Utils, "ValidateExistingEndpoint", p)
        // 2025.3 only knows how to ADD packages to an endpoint (Installer.AddPackagesToInstance); refuse a removal instead of leaving the config and the schema out of step
        if (oldSet '= p."service_config_data"."fhir_metadata_set") && '##class(%Dictionary.CompiledMethod).%ExistsId(..#Utils _ "||UpdateEndpoint") {
            set oldList = $LISTFROMSTRING(oldSet), newList = $LISTFROMSTRING(p."service_config_data"."fhir_metadata_set"), ptr = 0
            while $LISTNEXT(oldList, ptr, oldItem) {
                if '$LISTFIND(newList, oldItem) set sc = $$$ERROR($$$GeneralError, "This IRIS version cannot remove a package from an endpoint (only add): " _ oldItem)
            }
        }
        quit:$$$ISERR(sc)
        do ##class(HS.FHIRServer.ServiceAdmin).SetInstanceStrategyConfigData(p.serviceId, p."strategy_config_data")
        if oldSet '= p."service_config_data"."fhir_metadata_set" {
            // the background job: Utils.UpdateEndpoint exists in 2026.3 only; 2025.3 runs the Installer's UpdateInstance (same arguments)
            set jobCls = $SELECT(##class(%Dictionary.CompiledMethod).%ExistsId(..#Utils _ "||UpdateEndpoint"): ..#Utils, 1: "HS.FHIRServer.Installer")
            set job = $CLASSMETHOD(..#Utils, "Job", jobCls, $SELECT(jobCls = ..#Utils: "UpdateEndpoint", 1: "UpdateInstance"), p.url, p."service_config_data".%ToJSON(), p.enabled, p."csp_config"."service_config_name", p."csp_config"."oauth_client_name", p.name)
            set result = {"accepted": 1, "job": (job)}
        } else {
            // 2026.3 has a 7th parameter (status by reference), 2025.3 takes 6 (pAppKey..pDisplayName)
            set cb = $$$OK
            if $LENGTH(##class(%Dictionary.CompiledMethod).%OpenId("HS.FHIRServer.Installer||UpdateInstance").FormalSpec, ",") > 6 {
                do ##class(HS.FHIRServer.Installer).UpdateInstance(p.url, p."service_config_data".%ToJSON(), p.enabled, p."csp_config"."service_config_name", p."csp_config"."oauth_client_name", p.name, .cb)
            } else {
                do ##class(HS.FHIRServer.Installer).UpdateInstance(p.url, p."service_config_data".%ToJSON(), p.enabled, p."csp_config"."service_config_name", p."csp_config"."oauth_client_name", p.name)
            }
            set result = {"accepted": 0, "endpoint": ($CLASSMETHOD(..#Utils, "GetEndpoint", +id))}
            if $$$ISERR($GET(cb)) set result.warning = ..ErrorText(cb)
        }
    } catch e {
        set sc = e.AsStatus()
        quit
    }
    quit:$$$ISERR(sc) {}
    quit result
}

/// Adds metadata packages to the endpoint's set (background job when something is added).
ClassMethod AddPackages(ns As %String, id As %String, add As %DynamicArray, Output sc As %Status) As %DynamicObject
{
    new $NAMESPACE
    quit:'..Enter(ns, .sc) {}
    set e = ..Get(id, .sc)
    quit:$$$ISERR(sc) {}
    set csv = e."service_config_data"."fhir_metadata_set"
    if $ISOBJECT(add) {
        set it = add.%GetIterator()
        while it.%GetNext(, .p) {
            if '$LISTFIND($LISTFROMSTRING(csv), p) set csv = csv _ $SELECT(csv = "": "", 1: ",") _ p
        }
    }
    quit ..UpdateEndpoint(ns, id, {"serviceConfig": {"fhir_metadata_set": (csv)}}, .sc)
}

/// action = delete (endpoint, its web app and ALL its data), reset (keeps the endpoint, deletes the data), decommission (keeps the data, the
/// endpoint answers 503). Background job, 202.
ClassMethod DeleteEndpoint(ns As %String, id As %String, action As %String, Output sc As %Status) As %DynamicObject
{
    new $NAMESPACE
    quit:'..Enter(ns, .sc) {}
    set e = ..Get(id, .sc)
    quit:$$$ISERR(sc) {}
    if '$LISTFIND($LB("delete", "reset", "decommission"), action) {
        set sc = $$$ERROR($$$GeneralError, "Unknown action (delete, reset or decommission): " _ action)
        quit {}
    }
    try {
        set sc = ..CheckNoPending(ns, e.url, +id)
        quit:$$$ISERR(sc)
        if action = "decommission" {
            // Utils.DecommissionEndpoint/DeleteEndpoint exist in 2026.3 only; 2025.3 runs the Installer methods they wrap
            if ##class(%Dictionary.CompiledMethod).%ExistsId(..#Utils _ "||DecommissionEndpoint") {
                set job = $CLASSMETHOD(..#Utils, "Job", ..#Utils, "DecommissionEndpoint", +id)
            } else {
                set job = $CLASSMETHOD(..#Utils, "Job", "HS.FHIRServer.Installer", "DecommissionInstance", +id)
            }
        } elseif action = "reset" {
            set job = $CLASSMETHOD(..#Utils, "Job", "HS.FHIRServer.Installer", "Reset", +id)
        } else {
            set url = $SELECT(e.decommissioned: "svc:" _ id, 1: e.url)
            if ##class(%Dictionary.CompiledMethod).%ExistsId(..#Utils _ "||DeleteEndpoint") {
                set job = $CLASSMETHOD(..#Utils, "Job", ..#Utils, "DeleteEndpoint", url, 1)
            } else {
                set job = $CLASSMETHOD(..#Utils, "Job", "HS.FHIRServer.Installer", "UninstallInstance", e.url, 1)
            }
            kill @..#Temp@("xfer", ns, +id)
        }
    } catch ex {
        set sc = ex.AsStatus()
        quit
    }
    quit:$$$ISERR(sc) {}
    quit {"accepted": 1, "job": (job), "action": (action)}
}

// ---------------------------------------------------------------- repository data

/// Resource counts per type (rows of the resource table; includes deleted/old versions' current rows as the product's own metrics do).
ClassMethod Counts(ns As %String, id As %String, Output sc As %Status) As %DynamicObject
{
    new $NAMESPACE
    quit:'..Enter(ns, .sc) {}
    set e = ..Get(id, .sc)
    quit:$$$ISERR(sc) {}
    set r = {}
    try {
        set r = $CLASSMETHOD(..#Utils, "EndpointMetrics", +id, "all")
    } catch ex {
        set sc = ex.AsStatus()
    }
    quit r
}

/// GET against the endpoint through the server's own API (HS.FHIRServer.API.Service:DispatchRequest, no HTTP, no web gateway).
/// type = resource type, "metadata", or "Type/id"; query = the search string. Returns {status, resource}. Read-only by construction: the method is fixed to GET.
ClassMethod Search(ns As %String, id As %String, type As %String, query As %String, Output sc As %Status) As %DynamicObject
{
    new $NAMESPACE
    quit:'..Enter(ns, .sc) {}
    set e = ..Get(id, .sc)
    quit:$$$ISERR(sc) {}
    if '$MATCH(type, "[A-Za-z][A-Za-z0-9]{0,63}(/[A-Za-z0-9.\-]{1,64})?") {
        set sc = $$$ERROR($$$GeneralError, "Invalid resource type: " _ type)
        quit {}
    }
    set query = $ZSTRIP(query, "<>W")
    if $EXTRACT(query) = "?" set query = $EXTRACT(query, 2, *)
    set result = {}
    try {
        set result = ..Fetch(+id, e.url, type, query)
    } catch ex {
        set sc = ex.AsStatus()
    }
    quit result
}

/// One GET through the server's own API (CALLER is in the foundation namespace): {status, resource}.
ClassMethod Fetch(id As %Integer, url As %String, type As %String, query As %String) As %DynamicObject [ Private ]
{
    set result = {}
    set req = ##class(HS.FHIRServer.API.Data.Request).%New()
    set req.RequestMethod = "GET"
    set req.RequestPath = "/" _ type
    set req.QueryString = query
    set req.RequestFormatCode = "JSON", req.ResponseFormatCode = "JSON"
    set req.BaseURL = url, req.LocalBaseURL = url
    set svc = ##class(HS.FHIRServer.Service).EnsureInstance(id)
    do svc.DispatchRequest(req, .resp)
    // 2026.x: status line text ("200 OK"); 2025.3: the bare code
    set st = resp.Status
    if st = +st set st = st _ $CASE(st, 200: " OK", 201: " Created", 204: " No Content", 400: " Bad Request", 401: " Unauthorized", 403: " Forbidden", 404: " Not Found", 409: " Conflict", 410: " Gone", 412: " Precondition Failed", 422: " Unprocessable Entity", 500: " Internal Server Error", : "")
    set result.status = st
    set json = resp.Json
    if $ISOBJECT(json) && json.%Extends("%Stream.Object") {
        set text = json.Read(3000000)
        set result.resource = {}.%FromJSON(text)
    } elseif $ISOBJECT(json) {
        set result.resource = json
    }
    quit result
}

// ---------------------------------------------------------------- maintenance

/// Reindex: flags the given resource types (or, without types, the search tables whose definition changed, as the product does) and runs
/// HS.FHIRServer.Storage.Json.Tools.Index:upgradeRepoMDVersionEx in a background job. Progress: Endpoint (reindexTables + metrics.table_stats[].reindex_count).
ClassMethod Reindex(ns As %String, id As %String, types As %DynamicArray, Output sc As %Status) As %DynamicObject
{
    new $NAMESPACE
    quit:'..Enter(ns, .sc) {}
    set e = ..Get(id, .sc)
    quit:$$$ISERR(sc) {}
    try {
        set repoId = ##class(HS.FHIRServer.RepoInstance).ServiceIdIdxOpen(+id).repo.%Id()
        if $DATA(^HS.Reindex(repoId)) {
            set sc = $$$ERROR($$$GeneralError, "A reindex is already running on this endpoint")
            quit
        }
        set createGlobal = 1
        if $ISOBJECT(types) && types.%Size() {
            set createGlobal = 0, ^HS.Reindex(repoId) = 1, it = types.%GetIterator()
            while it.%GetNext(, .t) {
                if '$MATCH(t, "[A-Za-z][A-Za-z0-9]{0,63}") {
                    kill ^HS.Reindex(repoId)
                    set sc = $$$ERROR($$$GeneralError, "Invalid resource type: " _ t)
                    quit
                }
                set ^HS.Reindex(repoId, t) = 1
            }
            quit:$$$ISERR(sc)
        }
        job ##class(HS.FHIRServer.Storage.Json.Tools.Index).upgradeRepoMDVersionEx(repoId, createGlobal)::5
        if '$TEST {
            kill ^HS.Reindex(repoId)
            set sc = $$$ERROR($$$GeneralError, "Could not start the background job")
        }
    } catch ex {
        set sc = ex.AsStatus()
    }
    quit {"accepted": 1}
}

/// Cancels a reindex (drops the flags; the job stops after its current table).
ClassMethod StopReindex(ns As %String, id As %String, Output sc As %Status) As %DynamicObject
{
    new $NAMESPACE
    quit:'..Enter(ns, .sc) {}
    set e = ..Get(id, .sc)
    quit:$$$ISERR(sc) {}
    try {
        kill ^HS.Reindex(##class(HS.FHIRServer.RepoInstance).ServiceIdIdxOpen(+id).repo.%Id())
    } catch ex {
        set sc = ex.AsStatus()
    }
    quit {"stopped": 1}
}

// ---------------------------------------------------------------- search parameters

/// Custom search parameters are SearchParameter resources in a one-file FHIR package `hcmp.sp.<id>@1.0.0` that is imported (NpmLoader) and
/// added to the endpoint's metadata set: the product's own way. Their canonical url starts with SpUrl, which is how they are told apart.
Parameter SpPrefix = "hcmp.sp.";

Parameter SpUrl = "http://hcmp.local/SearchParameter/";

/// The endpoint's resource types, and the search parameters of `type` (params) and all custom ones (custom).
ClassMethod SearchParams(ns As %String, id As %String, type As %String, Output sc As %Status) As %DynamicObject
{
    new $NAMESPACE
    quit:'..Enter(ns, .sc) {}
    set e = ..Get(id, .sc)
    quit:$$$ISERR(sc) {}
    set result = {"types": [], "params": [], "custom": []}
    try {
        set api = ##class(HS.FHIRServer.Service).EnsureInstance(+id).Schema
        set t = api.NextSearchParamResourceType("")
        while t '= "" {
            do result.types.%Push(t)
            set sp = api.NextSearchParamForResourceType(t, "")
            while $ISOBJECT(sp) {
                set row = ..SpRow(sp)
                if row.custom do result.custom.%Push(row)
                if t = type do result.params.%Push(row)
                set sp = api.NextSearchParamForResourceType(t, sp)
            }
            set t = api.NextSearchParamResourceType(t)
        }
    } catch ex {
        set sc = ex.AsStatus()
    }
    quit result
}

ClassMethod SpRow(sp As %RegisteredObject) As %DynamicObject [ Private ]
{
    if ##class(%Dictionary.CompiledProperty).%ExistsId("HS.FHIRMeta.SearchParam||definition") {
        // 2026.x: id and definition ("url|version") on the search parameter
        set url = $PIECE(sp.definition, "|", 1), ver = $PIECE(sp.definition, "|", 2), spid = sp.id
    } else {
        // 2025.3: neither id nor definition; our own parameters are recognised by their name (hcmp_<type>_<code>, see AddSearchParam)
        set custom = ($EXTRACT(sp.name, 1, 5) = "hcmp_")
        set spid = $SELECT(custom: $TRANSLATE(sp.name, "_", "-"), 1: sp.resourceType _ "-" _ sp.code)
        set url = $SELECT(custom: ..#SpUrl _ spid, 1: ""), ver = ""
    }
    set row = {"id": (spid), "code": (sp.code), "type": (sp.type), "resourceType": (sp.resourceType), "expression": (sp.fhirPath), "url": (url)}
    set custom = ($EXTRACT(url, 1, $LENGTH(..#SpUrl)) = ..#SpUrl)
    do row.%Set("custom", custom, "boolean")
    if custom set row.package = ..#SpPrefix _ spid _ "@" _ $SELECT(ver = "": "1.0.0", 1: ver)
    quit row
}

/// Adds a custom search parameter {code, resourceType, type, expression, description}: builds the package, imports it, adds it to the endpoint
/// (background job, 202, poll Job); afterwards the endpoint needs a reindex of the resource type (POST .../reindex).
ClassMethod AddSearchParam(ns As %String, id As %String, b As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    new $NAMESPACE
    quit:'..Enter(ns, .sc) {}
    set e = ..Get(id, .sc)
    quit:$$$ISERR(sc) {}
    set tmp = "", result = {}
    try {
        set code = b.%Get("code"), base = b.%Get("resourceType"), type = b.%Get("type"), expr = $ZSTRIP(b.%Get("expression"), "<>W")
        if '$MATCH(code, "[a-z][a-z0-9\-]{0,39}") {
            set sc = $$$ERROR($$$GeneralError, "Invalid search parameter code (lower case letters, digits and hyphens): " _ code)
            quit
        }
        if '$LISTFIND($LB("string", "token", "date", "number", "reference", "quantity", "uri"), type) {
            set sc = $$$ERROR($$$GeneralError, "Invalid search parameter type: " _ type)
            quit
        }
        set api = ##class(HS.FHIRServer.Service).EnsureInstance(+id).Schema
        if '$MATCH(base, "[A-Za-z][A-Za-z0-9]{0,63}") || 'api.IsValidResourceType(base) {
            set sc = $$$ERROR($$$GeneralError, "Invalid resource type: " _ base)
            quit
        }
        if $ISOBJECT(api.FindSearchParam(base, code)) {
            set sc = $$$ERROR($$$GeneralError, "Search parameter " _ code _ " already exists on " _ base)
            quit
        }
        if ($EXTRACT(expr, 1, $LENGTH(base) + 1) '= (base _ ".")) || '$MATCH(expr, "[^\x00-\x1f]{1,500}") {
            set sc = $$$ERROR($$$GeneralError, "The FHIRPath expression must start with the resource type and a dot (e.g. " _ base _ ".name.text)")
            quit
        }
        set spid = "hcmp-" _ $ZCONVERT(base, "L") _ "-" _ code, pkgName = ..#SpPrefix _ spid, pkgId = pkgName _ "@1.0.0"
        set csv = e."service_config_data"."fhir_metadata_set"
        if $LISTFIND($LISTFROMSTRING(csv), pkgId) {
            set sc = $$$ERROR($$$GeneralError, "Search parameter " _ code _ " already exists on " _ base)
            quit
        }
        // a package left over from an earlier add/remove that no endpoint uses any more is replaced
        if ##class(HS.FHIRMeta.Storage.Package).FindById(pkgId) '= "" {
            if ##class(HS.FHIRServer.ServiceInstance).GetIdListByPackageId(pkgId) '= "" {
                set sc = $$$ERROR($$$GeneralError, "Package " _ pkgId _ " is in use by another endpoint")
                quit
            }
            do ##class(HS.FHIRServer.ServiceAdmin).DeleteMetadataPackage(pkgId)
        }
        set core = $PIECE(csv, ",", 1), url = ..#SpUrl _ spid
        set tmp = ##class(%File).NormalizeDirectory($SYSTEM.Util.ManagerDirectory() _ "temp/hcmpfhir" _ $TRANSLATE($SYSTEM.Util.CreateGUID(), "{}-", ""))
        do ##class(%File).CreateDirectoryChain(tmp)
        set desc = $EXTRACT(b.%Get("description"), 1, 500)
        set sp = {"resourceType": "SearchParameter", "id": (spid), "url": (url), "version": "1.0.0", "name": ($TRANSLATE(spid, "-", "_")), "status": "active",
            "description": ($SELECT(desc = "": "Custom search parameter added with HCMP", 1: desc)), "code": (code), "base": [(base)], "type": (type), "expression": (expr)}
        set pj = {"name": (pkgName), "version": "1.0.0", "type": "fhir.ig", "canonical": ("http://hcmp.local/ig/" _ spid), "title": ("HCMP search parameter " _ code),
            "description": "Custom search parameter", "fhirVersions": [(e."service_config_data"."fhir_version")], "dependencies": {}}
        do pj.dependencies.%Set($PIECE(core, "@", 1), $PIECE(core, "@", 2))
        set idx = {"index-version": 1, "files": [{"filename": ("SearchParameter-" _ spid _ ".json"), "resourceType": "SearchParameter", "id": (spid), "url": (url), "version": "1.0.0"}]}
        do ..WriteJson(tmp _ "package.json", pj)
        do ..WriteJson(tmp _ "SearchParameter-" _ spid _ ".json", sp)
        do ..WriteJson(tmp _ ".index.json", idx)
        do ..Import(ns, tmp, .sc)
        quit:$$$ISERR(sc)
        set result = ..AddPackages(ns, id, [(pkgId)], .sc)
        quit:$$$ISERR(sc)
        set result.package = pkgId, result.id = spid
    } catch ex {
        set sc = ex.AsStatus()
    }
    do:(tmp '= "") ##class(%File).RemoveDirectoryTree(tmp)
    quit result
}

ClassMethod WriteJson(path As %String, obj As %DynamicObject) [ Private ]
{
    set f = ##class(%Stream.FileCharacter).%New()
    set f.Filename = path, f.TranslateTable = "UTF8"
    do f.Write(obj.%ToJSON())
    $$$ThrowOnError(f.%Save())
}

/// Removes a custom search parameter from the endpoint (metadata set update, background job, 202). The package stays installed until it is
/// deleted (DELETE .../packages/:package, refused while the job has not finished).
ClassMethod RemoveSearchParam(ns As %String, id As %String, spid As %String, Output sc As %Status) As %DynamicObject
{
    new $NAMESPACE
    quit:'..Enter(ns, .sc) {}
    set e = ..Get(id, .sc)
    quit:$$$ISERR(sc) {}
    set result = {}
    try {
        set pkgId = ..#SpPrefix _ spid _ "@1.0.0", list = $LISTFROMSTRING(e."service_config_data"."fhir_metadata_set"), pos = $LISTFIND(list, pkgId)
        if '$MATCH(spid, "hcmp-[a-z0-9]+-[a-z][a-z0-9\-]*") || 'pos {
            set sc = $$$ERROR($$$GeneralError, "Custom search parameter not found: " _ spid)
            quit
        }
        set $LIST(list, pos, pos) = ""
        set csv = ""
        set p = 0
        while $LISTNEXT(list, p, item) {
            if item '= "" set csv = csv _ $SELECT(csv = "": "", 1: ",") _ item
        }
        set result = ..UpdateEndpoint(ns, id, {"serviceConfig": {"fhir_metadata_set": (csv)}}, .sc)
        quit:$$$ISERR(sc)
        set result.package = pkgId
    } catch ex {
        set sc = ex.AsStatus()
    }
    quit result
}

// ---------------------------------------------------------------- bulk export / import

/// Export and import run as background jobs; their state is in ^IRIS.Temp.HCMPHealth("xfer", ns, serviceId, key) (cleared at restart):
/// $LB(kind, state, message, started, ended, path) and the subnodes jid (DataLoader job), types, cur, total, done, n, pid, cancel, res.
/// The product's Bulk FHIR Coordinator (HS.BulkFHIR) is not used: it fetches over HTTP from the endpoint (RestClient + its own web apps and
/// credentials). Export reads through HS.FHIRServer.Service:DispatchRequest (as the search tester does), import is the product's DataLoader.
Parameter MaxTransfers = 30;

/// A server path for export/import: absolute, no "..", no control characters (the same trust as the package import: HCMP_Config).
ClassMethod ServerPath(path As %String, Output sc As %Status) As %String
{
    set sc = $$$OK, path = $ZSTRIP(path, "<>W")
    if '$MATCH(path, "([/\\]|[A-Za-z]:[/\\])[^\x00-\x1f""<>|?*;]*") || (path [ "..") {
        set sc = $$$ERROR($$$GeneralError, "Invalid server path (absolute path expected): " _ path)
        quit ""
    }
    quit ##class(%File).NormalizeFilename(path)
}

ClassMethod Node(ns As %String, id As %Integer, key As %Integer) As %String [ Private ]
{
    quit $NAME(@..#Temp@("xfer", ns, id, key))
}

/// Error when a transfer of the endpoint is still running (one at a time).
ClassMethod CheckNoTransfer(ns As %String, id As %Integer) As %Status [ Private ]
{
    set key = ""
    for {
        set key = $ORDER(@..#Temp@("xfer", ns, id, key), -1)
        quit:(key = "")
        set t = ..TransferJson(ns, id, key)
        if t.state = "running" quit
    }
    quit $SELECT(key '= "": $$$ERROR($$$GeneralError, "A transfer is still running on this endpoint"), 1: $$$OK)
}

/// Keeps the newest MaxTransfers records of the endpoint.
ClassMethod Prune(ns As %String, id As %Integer) [ Private ]
{
    set key = "", n = 0
    for {
        set key = $ORDER(@..#Temp@("xfer", ns, id, key), -1)
        quit:(key = "")
        set n = n + 1
        kill:(n > ..#MaxTransfers) @..#Temp@("xfer", ns, id, key)
    }
}

/// Starts an export of the endpoint's data as NDJSON files (one <ResourceType>.ndjson per type) in a server directory. b = {types: [] (default:
/// all types holding data), path (default <mgr>/export/hcmp-fhir/<ns>-<id>-<key>/)}. 202, poll Transfer.
ClassMethod StartExport(ns As %String, id As %String, b As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    new $NAMESPACE
    quit:'..Enter(ns, .sc) {}
    set e = ..Get(id, .sc)
    quit:$$$ISERR(sc) {}
    set result = {}
    try {
        set sc = ..CheckNoTransfer(ns, +id)
        quit:$$$ISERR(sc)
        set types = "", arr = b.%Get("types")
        if $ISOBJECT(arr) {
            set it = arr.%GetIterator()
            while it.%GetNext(, .t) {
                if '$MATCH(t, "[A-Za-z][A-Za-z0-9]{0,63}") {
                    set sc = $$$ERROR($$$GeneralError, "Invalid resource type: " _ t)
                    quit
                }
                set types = types _ $LB(t)
            }
            quit:$$$ISERR(sc)
        }
        set key = $INCREMENT(@..#Temp@("seq"))
        set path = $ZSTRIP(b.%Get("path"), "<>W")
        if path = "" {
            set path = ##class(%File).NormalizeDirectory($SYSTEM.Util.ManagerDirectory() _ "export/hcmp-fhir/" _ ns _ "-" _ +id _ "-" _ key)
        } else {
            set path = ..ServerPath(path, .sc)
            quit:$$$ISERR(sc)
            set path = ##class(%File).NormalizeDirectory(path)
        }
        if '##class(%File).DirectoryExists(path) && '##class(%File).CreateDirectoryChain(path) {
            set sc = $$$ERROR($$$GeneralError, "Could not create the export directory " _ path)
            quit
        }
        set node = ..Node(ns, +id, key)
        set @node = $LB("export", "running", "Starting", ..Now(), "", path)
        set @node@("types") = types
        job ##class(%ZHCMP.Portal.Health).RunExport(ns, +id, key)::5
        if '$TEST {
            kill @node
            set sc = $$$ERROR($$$GeneralError, "Could not start the background job")
            quit
        }
        do ..Prune(ns, +id)
        set result = {"accepted": 1, "key": (key), "path": (path)}
    } catch ex {
        set sc = ex.AsStatus()
    }
    quit result
}

/// Background worker of StartExport.
ClassMethod RunExport(ns As %String, id As %Integer, key As %Integer)
{
    set node = ..Node(ns, id, key), state = "complete", msg = "Export finished"
    set @node@("pid") = $JOB
    try {
        set $NAMESPACE = ns
        set e = $CLASSMETHOD(..#Utils, "GetEndpoint", id)
        set path = $LISTGET(@node, 6), types = $GET(@node@("types"))
        if types = "" {
            set it = $CLASSMETHOD(..#Utils, "EndpointMetrics", id, "all")."table_stats".%GetIterator()
            while it.%GetNext(, .row) {
                if row.count > 0 set types = types _ $LB(row.resourceType)
            }
        }
        set @node@("total") = $LISTLENGTH(types), @node@("done") = 0, @node@("n") = 0
        for i = 1:1:$LISTLENGTH(types) {
            set t = $LISTGET(types, i), @node@("cur") = t
            set f = ##class(%Stream.FileCharacter).%New()
            set f.Filename = path _ t _ ".ndjson", f.TranslateTable = "UTF8"
            set query = "_count=500"
            while 1 {
                if $GET(@node@("cancel")) {
                    set state = "canceled", msg = "Canceled"
                    quit
                }
                set r = ..Fetch(id, e.url, t, query)
                if $EXTRACT(r.status, 1, 3) '= "200" {
                    $$$ThrowOnError($$$ERROR($$$GeneralError, "Reading " _ t _ " failed: " _ r.status))
                }
                set bundle = r.resource, next = ""
                if $ISOBJECT(bundle.entry) {
                    set it = bundle.entry.%GetIterator()
                    while it.%GetNext(, .en) {
                        if $ISOBJECT(en.resource) {
                            do f.WriteLine(en.resource.%ToJSON())
                            set @node@("n") = @node@("n") + 1
                        }
                    }
                }
                if $ISOBJECT(bundle.link) {
                    set it = bundle.link.%GetIterator()
                    while it.%GetNext(, .l) {
                        if l.relation = "next" set next = l.url
                    }
                }
                quit:(next = "")
                set query = $PIECE(next, "?", 2, *)
            }
            $$$ThrowOnError(f.%Save())
            quit:(state = "canceled")
            set @node@("done") = i
        }
    } catch ex {
        set state = "error", msg = ..ErrorText(ex.AsStatus())
    }
    set d = @node
    set $LIST(d, 2) = state, $LIST(d, 3) = msg, $LIST(d, 5) = ..Now()
    set @node = d
}

/// Starts an import of FHIR files (resources, Bundles, .ndjson, .xml) from a server file or directory into the endpoint with the product's
/// HS.FHIRServer.Tools.DataLoader (background job with progress). A single file is staged in a temp folder of its own. 202, poll Transfer.
ClassMethod StartImport(ns As %String, id As %String, path As %String, Output sc As %Status) As %DynamicObject
{
    new $NAMESPACE
    quit:'..Enter(ns, .sc) {}
    set e = ..Get(id, .sc)
    quit:$$$ISERR(sc) {}
    set result = {}, stage = ""
    try {
        set sc = ..CheckNoTransfer(ns, +id)
        quit:$$$ISERR(sc)
        set path = ..ServerPath(path, .sc)
        quit:$$$ISERR(sc)
        if '##class(%File).Exists(path) {
            set sc = $$$ERROR($$$GeneralError, "Import file or folder not found: " _ path)
            quit
        }
        set cleanup = 0
        if '##class(%File).DirectoryExists(path) {
            set stage = ##class(%File).NormalizeDirectory($SYSTEM.Util.ManagerDirectory() _ "temp/hcmpfhir-in" _ $TRANSLATE($SYSTEM.Util.CreateGUID(), "{}-", ""))
            do ##class(%File).CreateDirectoryChain(stage)
            if '##class(%File).CopyFile(path, stage _ ##class(%File).GetFilename(path)) {
                set sc = $$$ERROR($$$GeneralError, "Could not read " _ path)
                quit
            }
            set dir = stage, cleanup = 1
        } else {
            set dir = ##class(%File).NormalizeDirectory(path)
        }
        set n = 0, rs = ##class(%SQL.Statement).%New()
        set sc = rs.%PrepareClassQuery("%File", "FileSet")
        quit:$$$ISERR(sc)
        set rs = rs.%Execute(dir, "*", "Name", 0, 0)
        while rs.%Next() {
            if rs.%Get("Type") '= "D" set n = n + 1
        }
        if 'n {
            set sc = $$$ERROR($$$GeneralError, "No files to import in " _ dir)
            quit
        }
        set key = $INCREMENT(@..#Temp@("seq")), node = ..Node(ns, +id, key), jid = ""
        // the loader prints progress to the current device, which here is the HTTP response: send it to the null device
        set io = $IO, null = $SELECT($ZVERSION [ "Windows": "//./nul", 1: "/dev/null")
        open null:"WNS"
        use null
        try {
            do ##class(HS.FHIRServer.Tools.DataLoader).Job(dir, "FHIRServer", e.url, "", "", "UTF8", 2, .jid, cleanup)
        } catch inner {
            use io
            close null
            throw inner
        }
        use io
        close null
        set stage = $SELECT(cleanup: "", 1: stage)
        set @node = $LB("import", "running", "Importing", ..Now(), "", path)
        set @node@("jid") = jid
        do ..Prune(ns, +id)
        set result = {"accepted": 1, "key": (key), "path": (path)}
    } catch ex {
        set sc = ex.AsStatus()
    }
    // the loader removes a staged folder itself when it finishes; remove it here when the job did not start
    do:(stage '= "") ##class(%File).RemoveDirectoryTree(stage)
    quit result
}

/// One transfer (state, progress, errors; for a finished export the files).
ClassMethod Transfer(ns As %String, id As %String, key As %String, Output sc As %Status) As %DynamicObject
{
    new $NAMESPACE
    quit:'..Enter(ns, .sc) {}
    set e = ..Get(id, .sc)
    quit:$$$ISERR(sc) {}
    if '$DATA(@..#Temp@("xfer", ns, +id, +key)) {
        set sc = $$$ERROR($$$GeneralError, "Transfer not found: " _ key)
        quit {}
    }
    quit ..TransferJson(ns, +id, +key)
}

/// The transfers of the endpoint, newest first.
ClassMethod Transfers(ns As %String, id As %String, Output sc As %Status) As %DynamicArray
{
    new $NAMESPACE
    quit:'..Enter(ns, .sc) []
    set e = ..Get(id, .sc)
    quit:$$$ISERR(sc) []
    set r = [], key = ""
    for {
        set key = $ORDER(@..#Temp@("xfer", ns, +id, key), -1)
        quit:(key = "")
        do r.%Push(..TransferJson(ns, +id, key))
    }
    quit r
}

/// Record of a transfer (caller is in the foundation namespace). An import reads the DataLoader's status while it runs and keeps its final one.
ClassMethod TransferJson(ns As %String, id As %Integer, key As %Integer) As %DynamicObject [ Private ]
{
    set node = ..Node(ns, id, key), d = @node, kind = $LISTGET(d, 1), st = ""
    if (kind = "export") && ($LISTGET(d, 2) = "running") && ($GET(@node@("pid")) '= "") && '$DATA(^$JOB($GET(@node@("pid")))) {
        set $LIST(d, 2) = "error", $LIST(d, 3) = "The export job ended unexpectedly", $LIST(d, 5) = ..Now()
        set @node = d
    }
    if kind = "import" {
        if $LISTGET(d, 2) = "running" {
            try {
                set st = ##class(HS.FHIRServer.Tools.DataLoader).Status(@node@("jid"))
            } catch {
                set st = ""
            }
            if $ISOBJECT(st) && (st.status '= "Running") {
                set $LIST(d, 2) = $CASE(st.status, "Complete": "complete", "Canceled": "canceled", : "error")
                set $LIST(d, 3) = $CASE(st.status, "Complete": "Import finished", "Canceled": "Canceled", : $REPLACE(st.status, "<HSFHIRErr>", ""))
                set $LIST(d, 5) = ..Now()
                set @node = d, @node@("res") = st.%ToJSON()
            }
        } elseif $GET(@node@("res")) '= "" {
            set st = {}.%FromJSON(@node@("res"))
        }
    }
    set r = {"key": (+key), "kind": (kind), "state": ($LISTGET(d, 2)), "message": ($LISTGET(d, 3)), "started": ($LISTGET(d, 4)), "ended": ($LISTGET(d, 5)), "path": ($LISTGET(d, 6))}
    if kind = "export" {
        set r.types = $LISTTOSTRING($GET(@node@("types")))
        set r.current = $GET(@node@("cur")), r.total = +$GET(@node@("total")), r.done = +$GET(@node@("done")), r.resources = +$GET(@node@("n"))
        set r.files = []
        if $LISTGET(d, 2) '= "running" {
            set stmt = ##class(%SQL.Statement).%New()
            if $$$ISOK(stmt.%PrepareClassQuery("%File", "FileSet")) {
                set rs = stmt.%Execute($LISTGET(d, 6), "*.ndjson", "Name", 0, 0)
                while rs.%Next() {
                    do r.files.%Push({"name": (##class(%File).GetFilename(rs.%Get("Name"))), "size": (+rs.%Get("Size"))})
                }
            }
        }
    } elseif $ISOBJECT(st) {
        set r.files = +st."filesTotal", r.resources = +st."resourcesTotal", r.errorCount = +st."errorCount", r.errors = []
        if $ISOBJECT(st.errors) {
            set it = st.errors.%GetIterator()
            while it.%GetNext(, .er) && (r.errors.%Size() < 50) {
                do r.errors.%Push({"file": (er.file), "message": ($REPLACE(er.message, "<HSFHIRErr>", ""))})
            }
        }
    }
    quit r
}

/// Stops a running transfer (an export after its current page, an import through the loader's own Cancel).
ClassMethod CancelTransfer(ns As %String, id As %String, key As %String, Output sc As %Status) As %DynamicObject
{
    new $NAMESPACE
    quit:'..Enter(ns, .sc) {}
    set e = ..Get(id, .sc)
    quit:$$$ISERR(sc) {}
    if '$DATA(@..#Temp@("xfer", ns, +id, +key)) {
        set sc = $$$ERROR($$$GeneralError, "Transfer not found: " _ key)
        quit {}
    }
    set node = ..Node(ns, +id, +key)
    set t = ..TransferJson(ns, +id, +key)
    if t.state '= "running" {
        set sc = $$$ERROR($$$GeneralError, "The transfer is not running")
        quit {}
    }
    try {
        if $LISTGET(@node, 1) = "export" {
            set @node@("cancel") = 1
        } else {
            do ##class(HS.FHIRServer.Tools.DataLoader).Cancel(@node@("jid"), 1)
        }
    } catch ex {
        set sc = ex.AsStatus()
    }
    quit {"canceled": 1}
}

// ---------------------------------------------------------------- packages

/// Installed packages (base specs, profiles, IGs) with hasDependency / inUse, as the product lists them.
ClassMethod Packages(ns As %String, Output sc As %Status) As %DynamicArray
{
    new $NAMESPACE
    quit:'..Enter(ns, .sc) []
    set arr = []
    try {
        set arr = ##class(HS.FHIRMeta.Storage.Package).GetAllPackagesJSON()
        set it = arr.%GetIterator()
        while it.%GetNext(, .pkg) {
            do pkg.%Set("hasDependency", '$$$ISOK(##class(HS.FHIRMeta.Load.NpmLoader).CanUninstallPackage(pkg.id)), "boolean")
            do pkg.%Set("inUse", (##class(HS.FHIRServer.ServiceInstance).GetIdListByPackageId(pkg.id) '= ""), "boolean")
        }
    } catch e {
        set sc = e.AsStatus()
    }
    quit arr
}

ClassMethod Package(ns As %String, id As %String, Output sc As %Status) As %DynamicObject
{
    new $NAMESPACE
    quit:'..Enter(ns, .sc) {}
    set r = {}
    try {
        set pkg = ##class(HS.FHIRMeta.Storage.Package).FindById(id)
        if pkg = "" {
            set sc = $$$ERROR($$$GeneralError, "FHIR package not found: " _ id)
            quit
        }
        $$$ThrowOnError(pkg.%JSONExportToString(.json))
        set r = {}.%FromJSON(json)
        do r.%Set("hasDependency", '$$$ISOK(##class(HS.FHIRMeta.Load.NpmLoader).CanUninstallPackage(pkg.id)), "boolean")
        do r.%Set("inUse", (##class(HS.FHIRServer.ServiceInstance).GetIdListByPackageId(pkg.id) '= ""), "boolean")
    } catch e {
        set sc = e.AsStatus()
    }
    quit r
}

/// Imports an NPM FHIR package from the SERVER: path = a .tgz (npm pack format, folder "package/" inside) or an unpacked folder with package.json.
/// The package is copied to <ns globals database>/fhir_packages/<name>@<version> (as the product's own upload does) and loaded.
ClassMethod Import(ns As %String, path As %String, Output sc As %Status) As %DynamicObject
{
    new $NAMESPACE
    quit:'..Enter(ns, .sc) {}
    set tmp = "", r = {}
    try {
        set path = ##class(%File).NormalizeFilename(path)
        if ##class(%File).Exists(path) && '##class(%File).DirectoryExists(path) {
            set tmp = ##class(%File).NormalizeDirectory($SYSTEM.Util.ManagerDirectory() _ "temp/hcmpfhir" _ $TRANSLATE($SYSTEM.Util.CreateGUID(), "{}-", ""))
            do ##class(%File).CreateDirectoryChain(tmp)
            set rc = $ZF(-100, "", "tar", "-xzf", path, "-C", tmp)
            if rc '= 0 {
                set sc = $$$ERROR($$$GeneralError, "Could not unpack " _ path _ " (npm .tgz expected)")
                quit
            }
            set src = ##class(%File).NormalizeDirectory(tmp _ "package")
            if '##class(%File).DirectoryExists(src) set src = tmp
        } elseif ##class(%File).DirectoryExists(path) {
            set src = ##class(%File).NormalizeDirectory(path)
        } else {
            set sc = $$$ERROR($$$GeneralError, "Package file or folder not found: " _ path)
            quit
        }
        set pj = ##class(%File).NormalizeFilename("package.json", src)
        if '##class(%File).Exists(pj) {
            set sc = $$$ERROR($$$GeneralError, "No package.json in " _ src)
            quit
        }
        set meta = ##class(%DynamicObject).%FromJSONFile(pj)
        set id = meta.name _ "@" _ meta.version
        if '$MATCH(id, "[A-Za-z0-9@._/\-]+@[A-Za-z0-9._\-+]+") || (id [ "..") {
            set sc = $$$ERROR($$$GeneralError, "Invalid package name/version in package.json: " _ id)
            quit
        }
        do ##class(%ZHSLIB.HealthShareMgr).GetDBNSInfo(ns, .out)
        set root = ##class(%File).NormalizeDirectory("fhir_packages", out.globalsDatabase.directory)
        do ##class(%File).CreateDirectoryChain(root)
        set dest = ##class(%File).NormalizeDirectory($TRANSLATE(id, "/", "_"), root)
        if ##class(%File).DirectoryExists(dest) do ##class(%File).RemoveDirectoryTree(dest)
        if '##class(%File).CopyDir(src, dest, 1) {
            set sc = $$$ERROR($$$GeneralError, "Could not copy the package to " _ dest)
            quit
        }
        if ##class(HS.FHIRMeta.Storage.Package).FindById(id) '= "" {
            set sc = $$$ERROR($$$GeneralError, "Package " _ id _ " is already installed; delete it first to re-import")
            quit
        }
        // importPackages prints its progress ("Saving ...") to the current device, which here is the HTTP response: send it to the null device
        set io = $IO, null = $SELECT($ZVERSION [ "Windows": "//./nul", 1: "/dev/null")
        open null:"WNS"
        use null
        try {
            do ##class(HS.FHIRMeta.Load.NpmLoader).importPackages(dest)
        } catch inner {
            use io
            close null
            throw inner
        }
        use io
        close null
        set r = {"id": (id)}
    } catch e {
        set sc = e.AsStatus()
    }
    do:(tmp '= "") ##class(%File).RemoveDirectoryTree(tmp)
    quit r
}

/// Removes a package (refused while an endpoint uses it or another package depends on it: the product throws).
ClassMethod DeletePackage(ns As %String, id As %String, Output sc As %Status) As %DynamicObject
{
    new $NAMESPACE
    quit:'..Enter(ns, .sc) {}
    try {
        if ##class(HS.FHIRMeta.Storage.Package).FindById(id) = "" {
            set sc = $$$ERROR($$$GeneralError, "FHIR package not found: " _ id)
            quit
        }
        do ##class(HS.FHIRServer.ServiceAdmin).DeleteMetadataPackage(id)
    } catch e {
        set sc = e.AsStatus()
    }
    quit {"deleted": (id)}
}

}
