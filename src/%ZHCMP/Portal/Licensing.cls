/// System Operations → Licensing. Key details, current unit consumption and active
/// connections/servers, backed by $SYSTEM.License (confirmed live — this is a $SYSTEM API, not a
/// normal compiled class, so its list queries are read via ...ListExecute/Fetch, not
/// %PrepareClassQuery). The home dashboard already shows live unit usage (doc/plan.md); this is
/// the rest of the area. Key upload/activation (Validate/Activate below) is M15, doc/plan.md §15.3a.
Class %ZHCMP.Portal.Licensing Extends %RegisteredObject
{

ClassMethod Key() As %DynamicObject
{
    quit {
        "customerName": ($SYSTEM.License.KeyCustomerName()),
        "product": ($SYSTEM.License.KeyProduct()),
        "licenseType": ($SYSTEM.License.KeyLicenseType()),
        "licenseUnits": ($SYSTEM.License.KeyLicenseUnits()),
        "enforcedUnits": ($SYSTEM.License.KeyEnforcedUnits()),
        "expirationDate": ($ZDATE($SYSTEM.License.KeyExpirationDate(), 3)),
        "orderNumber": ($SYSTEM.License.KeyOrderNumber()),
        "machineId": ($SYSTEM.License.KeyMachineID()),
        "unitsAvailable": ($SYSTEM.License.LUAvailable()),
        "unitsConsumed": ($SYSTEM.License.LUConsumed()),
        "unitsMaxConsumed": ($SYSTEM.License.LUMaxConsumed())
    }
}

/// Dialog.LicenseActivate step 1 (portal PrepareActivate, confirmed live): validates an uploaded key
/// file (uploaded via the Certificates upload into <mgr>/certs) and lists what activating it would
/// reduce vs. the key now active. Changes nothing.
ClassMethod Validate(filename As %String, Output sc As %Status) As %DynamicObject
{
    set path = ..UploadedPath(filename, .sc)
    quit:$$$ISERR(sc) {"valid": 0}
    set sc = ##class(%SYSTEM.License).IsValidKey(path, .restart, .reason)
    quit:$$$ISERR(sc) {"valid": 0}
    set reductions = []
    if ##class(%SYSTEM.License).CheckKeyForUpgrade(path, .red, .sc) {
        set k = ""
        for {
            set k = $ORDER(red(k))
            quit:k=""
            do reductions.%Push(k _ ": " _ $S(k = "Feature": ..ReductionFeatures(.red), 1: $LISTGET(red(k), 1) _ " -> " _ $LISTGET(red(k), 2)))
        }
    }
    quit {"valid": 1, "requiresRestart": (+restart), "restartReason": ($GET(reason)), "reductions": (reductions)}
}

ClassMethod ReductionFeatures(ByRef red) As %String
{
    set (f, out) = ""
    for {
        set f = $ORDER(red("Feature", f))
        quit:f=""
        set out = out _ $S(out = "": "", 1: ", ") _ f
    }
    quit "removes " _ out
}

/// Dialog.LicenseActivate step 2: validates again, copies the file over <mgr>/iris.key (what the
/// portal does when the chosen file is not already that file) and calls %SYSTEM.License.Upgrade().
/// A key that reduces anything (units, cores, features...) needs confirm=1, like the portal's
/// confirmation prompt.
ClassMethod Activate(filename As %String, confirm As %Boolean = 0, Output sc As %Status) As %DynamicObject
{
    set info = ..Validate(filename, .sc)
    quit:$$$ISERR(sc) {"ok": 0}
    if info.reductions.%Size() && 'confirm {
        set sc = $$$ERROR($$$GeneralError, "Activating this key would reduce the current license (" _ info.reductions.%ToJSON() _ "); resend with confirm=true")
        quit {"ok": 0, "reductions": (info.reductions)}
    }
    set path = ..UploadedPath(filename)
    set target = ##class(%File).NormalizeFilename($SYSTEM.Util.ManagerDirectory() _ "iris.key")
    if $ZCONVERT(##class(%File).NormalizeFilename(path), "L") '= $ZCONVERT(target, "L") {
        if '##class(%File).CopyFile(path, target, 1) {
            set sc = $$$ERROR($$$GeneralError, "Could not copy the key file to " _ target)
            quit {"ok": 0}
        }
    }
    set sc = ##class(%SYSTEM.License).Upgrade()
    quit {"ok": ($$$ISOK(sc)), "requiresRestart": (info.requiresRestart), "restartReason": (info.restartReason)}
}

ClassMethod UploadedPath(filename As %String, Output sc As %Status) As %String
{
    set sc = $$$OK
    set path = ##class(%ZHCMP.Portal.Certificates).CertsDirectory() _ ##class(%File).GetFilename(filename)
    if (filename = "") || '##class(%File).Exists(path) set sc = $$$ERROR($$$GeneralError, "Key file not uploaded: " _ filename)
    quit path
}

/// Menu gating (doc/plan.md §15 "License-gated menu"). THE single feature-name -> license-check map:
/// bit numbers from %LMF.inc ($SYSTEM.License.GetFeature(n)); mirror/ecp have no bit, they follow
/// NetworkEnabled()/MaxECPServers() (verified live: Community refuses %Service_Mirror, Enterprise allows).
ClassMethod Features() As %DynamicObject
{
    set bit = {
        "interoperability": 1, "analytics": 9, "healthShare": 5, "sharding": 18,
        "integratedML": 19, "fhir": 24, "columnar": 25, "vectorSearch": 28
    }
    set f = {}
    do f.%Set("mirror", $SYSTEM.License.NetworkEnabled() = 1, "boolean")
    do f.%Set("ecp", $SYSTEM.License.MaxECPServers() > 0, "boolean")
    set iter = bit.%GetIterator()
    while iter.%GetNext(.name, .n) { do f.%Set(name, $SYSTEM.License.GetFeature(n) = 1, "boolean") }
    set exp = $SYSTEM.License.KeyExpirationDate()
    set status = $SYSTEM.License.GetKeyStatus() // Valid | Troubled (expiring) | Invalid
    set r = {
        "product": ($SYSTEM.License.KeyProduct()),
        "capacity": ($SYSTEM.License.KeyLicenseCapacity()),
        "status": (status),
        "expirationDate": ($case(exp, "": "", : $ZDATE(exp, 3))),
        "features": (f)
    }
    do r.%Set("community", $SYSTEM.License.KeyLicenseCapacity() [ "Community", "boolean")
    // the Health/FHIR menu = feature `fhir` + this (never healthShare), %ZHCMP.Portal.Health:Licensed
    do r.%Set("hslib", ##class(%SYS.Namespace).Exists("HSLIB"), "boolean")
    do r.%Set("valid", status '= "Invalid", "boolean")
    quit r
}

/// Columns confirmed live from %Dictionary.CompiledQuery on %SYSTEM.License||ConnectionList:
/// UserId, LicenseUnits, Connections, ServerIP, Instance.
ClassMethod Connections() As %DynamicArray
{
    set result = []
    set sc = $SYSTEM.License.ConnectionListExecute(.qh)
    quit:$$$ISERR(sc) result
    for {
        do $SYSTEM.License.ConnectionListFetch(.qh, .row, .atEnd)
        quit:atEnd
        do result.%Push({
            "userId": ($LG(row, 1)),
            "licenseUnits": ($LG(row, 2)),
            "connections": ($LG(row, 3)),
            "serverIP": ($LG(row, 4)),
            "instance": ($LG(row, 5))
        })
    }
    quit result
}

/// Columns confirmed live: Address, InstanceName, OrderNumber (only populated when this instance
/// is a client of a separate license server, not the standalone-key case).
ClassMethod Servers() As %DynamicArray
{
    set result = []
    set sc = $SYSTEM.License.ActiveServerListExecute(.qh)
    quit:$$$ISERR(sc) result
    for {
        do $SYSTEM.License.ActiveServerListFetch(.qh, .row, .atEnd)
        quit:atEnd
        do result.%Push({
            "address": ($LG(row, 1)),
            "instanceName": ($LG(row, 2)),
            "orderNumber": ($LG(row, 3))
        })
    }
    quit result
}

}
