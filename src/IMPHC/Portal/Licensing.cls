/// System Operations → Licensing. Key details, current unit consumption and active
/// connections/servers, backed by $SYSTEM.License (confirmed live — this is a $SYSTEM API, not a
/// normal compiled class, so its list queries are read via ...ListExecute/Fetch, not
/// %PrepareClassQuery). The home dashboard already shows live unit usage (doc/plan.md); this is
/// the rest of the area. No key upload/activation here — that's a license-file upload wizard, same
/// deferred-for-now reasoning as SSL/TLS cert upload (doc/plan.md M8).
Class IMPHC.Portal.Licensing Extends %RegisteredObject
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
