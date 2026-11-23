/// Health -> FHIR server administration (M18 phase 6, doc/health-fhir.md). IRIS for Health has no ZEN page for it: the 2026.3 FHIR Server
/// Configuration SPA sits on HS.FHIRServer.Management.REST.v1.* (Utils = the real logic) and HS.FHIRServer.Installer / ServiceAdmin; HCMP calls
/// the same Utils/Installer methods, so validation, the background jobs (HSMOD.REST.Async) and the stored config are exactly the product's.
/// A FHIR server lives in a "foundation" namespace (HS.Util.Installer.Foundation, row in HSLIB's HS_Util_Installer.ConfigItem). Like the Interop
/// pages, every method that touches one does NEW $NAMESPACE, then Enter (licence + namespace check + HCMP mapped into it) and only calls HS.* inside.
/// Errors that mean "no such namespace/endpoint/package" contain "not found" (Dispatch: 404), the licence refusal "not licensed" (403).
Class HCMP.Portal.Health Extends %RegisteredObject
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

/// Switches to foundation namespace ns (CALLER does NEW $NAMESPACE). Maps HCMP into it on first use.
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
    set sc = ##class(HCMP.Portal.Interop.Util).EnsureMapped(ns)
    quit:$$$ISERR(sc) 0
    set $NAMESPACE = ns
    quit 1
}

/// Maps HCMP into every foundation namespace (done at install, see HCMP.Install:Setup; Uninstall removes the mappings of all namespaces).
ClassMethod MapAll() As %Status
{
    set sc = $$$OK, list = ..FoundationList(), pos = 0
    while $LISTNEXT(list, pos, ns) && $$$ISOK(sc) {
        set sc = ##class(HCMP.Portal.Interop.Util).EnsureMapped(ns)
    }
    quit sc
}

ClassMethod Now() As %String
{
    quit ##class(HCMP.Portal.Interop.Util).Iso($ZDATETIME($ZTIMESTAMP, 3, 1, 3))
}

// ---------------------------------------------------------------- foundation namespaces

/// Foundation namespaces with their endpoint count, plus namespaces being created right now (job).
ClassMethod Namespaces(Output sc As %Status) As %DynamicArray
{
    set sc = $$$OK, result = []
    if '..Licensed() {
        set sc = ..NotLicensed()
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

ClassMethod NsJob(ns As %String) As %DynamicObject
{
    set d = $GET(@..#Temp@("ns", ns))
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
ClassMethod CreateNamespace(name As %String, Output sc As %Status) As %DynamicObject
{
    set sc = $$$OK
    if '..Licensed() {
        set sc = ..NotLicensed()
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
    if $LG($GET(@..#Temp@("ns", name)), 1) = "running" {
        set sc = $$$ERROR($$$GeneralError, "Namespace " _ name _ " is already being created")
        quit {}
    }
    set @..#Temp@("ns", name) = $LB("running", "Creating the foundation namespace (about a minute)", ..Now())
    job ##class(HCMP.Portal.Health).RunCreateNamespace(name)::5
    if '$TEST {
        set @..#Temp@("ns", name) = $LB("error", "Could not start the background job", ..Now())
        set sc = $$$ERROR($$$GeneralError, "Could not start the background job")
        quit {}
    }
    quit {"accepted": 1, "name": (name)}
}

/// Background worker of CreateNamespace.
ClassMethod RunCreateNamespace(name As %String)
{
    try {
        set $NAMESPACE = "HSLIB"
        set sc = ##class(HS.Util.Installer.Foundation).Install(name)
        set $NAMESPACE = "%SYS"
        if $$$ISOK(sc) set sc = ##class(HCMP.Portal.Interop.Util).EnsureMapped(name)
    } catch e {
        set sc = e.AsStatus()
    }
    set @..#Temp@("ns", name) = $SELECT($$$ISOK(sc): $LB("done", "Namespace created", ..Now()), 1: $LB("error", $SYSTEM.Status.GetErrorText(sc), ..Now()))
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
        set result.metricsError = $SYSTEM.Status.GetErrorText(ex.AsStatus())
    }
    try {
        set result.jobs = $CLASSMETHOD(..#Utils, "GetJobs", 0, ns, "", +id)
        set repoId = ##class(HS.FHIRServer.RepoInstance).ServiceIdIdxOpen(+id).repo.%Id()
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
        set sc = $CLASSMETHOD(..#Utils, "ValidateNewEndpoint", p)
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
        quit:$$$ISERR(sc)
        do ##class(HS.FHIRServer.ServiceAdmin).SetInstanceStrategyConfigData(p.serviceId, p."strategy_config_data")
        if oldSet '= p."service_config_data"."fhir_metadata_set" {
            set job = $CLASSMETHOD(..#Utils, "Job", ..#Utils, "UpdateEndpoint", p.url, p."service_config_data".%ToJSON(), p.enabled, p."csp_config"."service_config_name", p."csp_config"."oauth_client_name", p.name)
            set result = {"accepted": 1, "job": (job)}
        } else {
            do ##class(HS.FHIRServer.Installer).UpdateInstance(p.url, p."service_config_data".%ToJSON(), p.enabled, p."csp_config"."service_config_name", p."csp_config"."oauth_client_name", p.name, .cb)
            set result = {"accepted": 0, "endpoint": ($CLASSMETHOD(..#Utils, "GetEndpoint", +id))}
            if $$$ISERR($GET(cb)) set result.warning = $SYSTEM.Status.GetErrorText(cb)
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
            set job = $CLASSMETHOD(..#Utils, "Job", ..#Utils, "DecommissionEndpoint", +id)
        } elseif action = "reset" {
            set job = $CLASSMETHOD(..#Utils, "Job", "HS.FHIRServer.Installer", "Reset", +id)
        } else {
            set url = $SELECT(e.decommissioned: "svc:" _ id, 1: e.url)
            set job = $CLASSMETHOD(..#Utils, "Job", ..#Utils, "DeleteEndpoint", url, 1)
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
        set req = ##class(HS.FHIRServer.API.Data.Request).%New()
        set req.RequestMethod = "GET"
        set req.RequestPath = "/" _ type
        set req.QueryString = query
        set req.RequestFormatCode = "JSON", req.ResponseFormatCode = "JSON"
        set req.BaseURL = e.url, req.LocalBaseURL = e.url
        set svc = ##class(HS.FHIRServer.Service).EnsureInstance(+id)
        do svc.DispatchRequest(req, .resp)
        set result.status = resp.Status
        set json = resp.Json
        if $ISOBJECT(json) && json.%Extends("%Stream.Object") {
            set text = json.Read(3000000)
            set result.resource = {}.%FromJSON(text)
        } elseif $ISOBJECT(json) {
            set result.resource = json
        }
    } catch ex {
        set sc = ex.AsStatus()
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
