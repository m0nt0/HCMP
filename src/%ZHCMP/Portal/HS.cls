/// Health -> HealthShare registries (M18 phase 7, doc/health-fhir.md "HealthShare Hub / registries"). The product's pages HS.UI.Hub.*,
/// HS.UI.Registry.* and HS.UI.OIDRegistry* maintain a handful of registries in a foundation namespace (HS.Util.Installer.Foundation).
/// Their page methods are ZEN client/server hybrids (instance methods, &js output), so HCMP does what the pages do underneath: the same
/// persistent classes (HS.Facility.Config, HS.Data.OIDMap, HS.Registry.Service.*, ...), the same list queries (ZEN tablePane datasources),
/// the same product helpers (HS.Data.OIDMap:CreateOrUpdateOID/ExportToFile/ImportFromFile, HS.UI.Registry.Services:GetSSL, ...).
/// Licence: feature healthShare (%LMF bit 5) and the HSLIB namespace. Like Health, every method that touches a namespace does NEW $NAMESPACE,
/// then Enter. Errors that mean "no such namespace/record" contain "not found" (Dispatch: 404), the licence refusal "not licensed" (403).
Class %ZHCMP.Portal.HS Extends %RegisteredObject
{

/// State of the OID import job, per foundation namespace; IRISTEMP, cleared at restart.
Parameter Temp = "^IRIS.Temp.HCMPHS";

ClassMethod Licensed() As %Boolean
{
    quit ($SYSTEM.License.GetFeature(5) = 1) && ##class(%SYS.Namespace).Exists("HSLIB")
}

ClassMethod NotLicensed() As %Status
{
    quit $$$ERROR($$$GeneralError, "HealthShare registries are not licensed on this instance (needs license feature healthShare and the HSLIB namespace)")
}

ClassMethod Info() As %DynamicObject
{
    quit {
        "licensed": (..Licensed() + 0),
        "healthShare": (($SYSTEM.License.GetFeature(5) = 1) + 0),
        "hslib": (##class(%SYS.Namespace).Exists("HSLIB") + 0),
        "product": ($SYSTEM.License.KeyProduct()),
        "kinds": (..Kinds())
    }
}

ClassMethod Kinds() As %DynamicArray
{
    set a = []
    for k = "facilities", "oids", "coded-entries", "configuration", "rsa-keys", "xua", "services", "fhir-csp", "assigning-authorities", "audit-exclusions" do a.%Push(k)
    quit a
}

/// Switches to foundation namespace ns (CALLER does NEW $NAMESPACE).
ClassMethod Enter(ns As %String, Output sc As %Status) As %Boolean
{
    set sc = $$$OK
    if '..Licensed() {
        set sc = ..NotLicensed()
        quit 0
    }
    if (ns = "") || '$LISTFIND(##class(%ZHCMP.Portal.Health).FoundationList(), ns) {
        set sc = $$$ERROR($$$GeneralError, "HealthShare namespace not found: " _ ns)
        quit 0
    }
    set $NAMESPACE = ns
    quit 1
}

ClassMethod Err(text As %String) As %Status
{
    quit $$$ERROR($$$GeneralError, text)
}

// ---------------------------------------------------------------- helpers

/// "RegKey" -> "regKey", "ID" -> "id".
ClassMethod Camel(name As %String) As %String
{
    quit:(name = $ZCONVERT(name, "U")) $ZCONVERT(name, "L")
    // a leading run of capitals is an acronym ("FHIRVersion" -> "fhirVersion"), its last capital starts the next word
    set n = 1
    while ($EXTRACT(name, n + 1) '= "") && ($EXTRACT(name, n + 1) ?1U) {
        set n = n + 1
    }
    set:(n > 1) n = n - 1
    quit $ZCONVERT($EXTRACT(name, 1, n), "L") _ $EXTRACT(name, n + 1, *)
}

/// The rows of a result set as an array of objects (column name -> camelCase key).
ClassMethod Rows(rs As %ResultSet) As %DynamicArray
{
    set a = [], n = rs.GetColumnCount()
    while rs.Next() {
        set o = {}
        for i = 1:1:n do o.%Set(..Camel(rs.GetColumnName(i)), rs.GetData(i))
        do a.%Push(o)
    }
    quit a
}

/// A product list query (the ZEN tablePane datasource) with up to two arguments.
ClassMethod Query(name As %String, a1 As %String = "", a2 As %String = "", n As %Integer = 0, Output sc As %Status) As %DynamicArray
{
    set sc = $$$OK, rows = []
    try {
        set rs = ##class(%ResultSet).%New(name)
        set sc = $CASE(n, 0: rs.Execute(), 1: rs.Execute(a1), 2: rs.Execute(a1, a2))
        set:$$$ISOK(sc) rows = ..Rows(rs)
    } catch ex {
        set sc = ex.AsStatus()
    }
    quit rows
}

/// Copies the scalar fields of spec ("Property=jsonKey:t,...", t: s string, b boolean) from body into obj, only the keys the body has
/// (so PUT is a partial update). Booleans are stored as 1/0.
ClassMethod Apply(obj, body As %DynamicObject, spec As %String)
{
    for i = 1:1:$LENGTH(spec, ",") {
        set item = $PIECE(spec, ",", i), prop = $PIECE(item, "="), key = $PIECE($PIECE(item, "=", 2), ":"), t = $PIECE(item, ":", 2)
        continue:'body.%IsDefined(key)
        set v = body.%Get(key)
        set:(t = "b") v = (v = 1) || (v = "true")
        set $PROPERTY(obj, prop) = v
    }
}

/// The inverse of Apply: the fields of obj as an object.
ClassMethod Dump(obj, spec As %String, o As %DynamicObject = "") As %DynamicObject
{
    set:'$ISOBJECT(o) o = {}
    for i = 1:1:$LENGTH(spec, ",") {
        set item = $PIECE(spec, ",", i), prop = $PIECE(item, "="), key = $PIECE($PIECE(item, "=", 2), ":"), t = $PIECE(item, ":", 2)
        set v = $PROPERTY(obj, prop)
        if t = "b" { do o.%Set(key, (v = 1), "boolean") } else { do o.%Set(key, v) }
    }
    quit o
}

ClassMethod Status(sc As %Status) As %String
{
    quit ##class(%ZHCMP.Portal.Health).ErrorText(sc)
}

ClassMethod ClassOf(kind As %String) As %String
{
    quit $CASE(kind, "facilities": "HS.Facility.Config", "oids": "HS.Data.OIDMap", "coded-entries": "HS.IHE.CodedEntry",
        "configuration": "HS.Registry.Config", "rsa-keys": "HS.Registry.RSAKey", "xua": "HS.IHE.XUA.Config",
        "services": "HS.Registry.Service.Abstract", "fhir-csp": "HS.Registry.FHIRCSPConfig",
        "assigning-authorities": "HS.AssignAuth.Config", "audit-exclusions": "HS.IHE.ATNA.Repository.Exclusion", : "")
}

/// The record `id` of the kind, or "" (and sc "not found").
ClassMethod Open(kind As %String, id As %String, Output sc As %Status) As %RegisteredObject
{
    set sc = $$$OK, class = ..ClassOf(kind), obj = ""
    if (class = "") || (id = "") || '$CLASSMETHOD(class, "%ExistsId", id) {
        set sc = ..Err(kind _ " record not found: " _ id)
        quit ""
    }
    set obj = $CLASSMETHOD(class, "%OpenId", id,, .sc)
    quit obj
}

// ---------------------------------------------------------------- namespaces (the product's foundation installer, like Health -> Foundation)

ClassMethod Namespaces(Output sc As %Status) As %DynamicArray
{
    quit ##class(%ZHCMP.Portal.Health).Namespaces(.sc, 1)
}

ClassMethod CreateNamespace(name As %String, Output sc As %Status) As %DynamicObject
{
    quit ##class(%ZHCMP.Portal.Health).CreateNamespace(name, .sc, 1)
}

// ---------------------------------------------------------------- list / get / save / delete

/// `q` = search text, `type` = type filter (oids, coded entries, services), `typeId` of the assigning authorities = type.
ClassMethod List(ns As %String, kind As %String, q As %String = "", type As %String = "", Output sc As %Status) As %DynamicObject
{
    new $NAMESPACE
    set result = {"items": []}
    try {
        if '..Enter(ns, .sc) quit
        if ..ClassOf(kind) = "" {
            set sc = ..Err("registry not found: " _ kind)
            quit
        }
        set items = []
        if kind = "facilities" {
            set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT ID,Name,FacilityCode,Description,Contact_FirstName||CHAR(32)||Contact_LastName As Contact,FacilityId,Gateway->Name As GatewayName FROM HS_Facility.Config ORDER BY FacilityCode")
            while rs.%Next(.sc) {
                do items.%Push({"id": (rs.%Get("ID")), "name": (rs.%Get("Name")), "facilityCode": (rs.%Get("FacilityCode")), "description": (rs.%Get("Description")), "contact": ($ZSTRIP(rs.%Get("Contact"), "<>W")), "facilityId": (rs.%Get("FacilityId")), "gatewayName": (rs.%Get("GatewayName"))})
            }
        } elseif kind = "oids" {
            set items = ..Query("HS.Data.OIDMap:OIDItems", type, q, 2, .sc)
        } elseif kind = "coded-entries" {
            set items = ..Query("HS.IHE.CodedEntry:Items", type, q, 2, .sc)
        } elseif kind = "configuration" {
            set items = ..Query("HS.Registry.Config:ConfigItems", "", "", 0, .sc)
        } elseif kind = "rsa-keys" {
            set items = ..Query("HS.Registry.RSAKey:Items", "", "", 0, .sc)
        } elseif kind = "xua" {
            set items = ..Query("HS.IHE.XUA.Config:Items", "", "", 0, .sc)
        } elseif kind = "services" {
            set items = ..Query("HS.Registry.Service.Abstract:Services", type, q, 2, .sc)
        } elseif kind = "fhir-csp" {
            set items = ..Query("HS.Registry.FHIRCSPConfig:FHIRCSPConfigItems", "", "", 0, .sc)
        } elseif kind = "assigning-authorities" {
            set items = ..Query("HS.AssignAuth.Config:ListAssigningAuthorities", type, "", 1, .sc)
        } elseif kind = "audit-exclusions" {
            set items = ..Query("HS.IHE.ATNA.Repository.Exclusion:ListExcludedEvents", "", "", 0, .sc)
        }
        set result = {"items": (items)}
    } catch ex {
        set sc = ex.AsStatus()
    }
    quit result
}

ClassMethod Get(ns As %String, kind As %String, id As %String, Output sc As %Status) As %DynamicObject
{
    new $NAMESPACE
    set result = {}
    try {
        if '..Enter(ns, .sc) quit
        set obj = ..Open(kind, id, .sc)
        if $$$ISERR(sc) quit
        set result = ..Describe(kind, obj)
    } catch ex {
        set sc = ex.AsStatus()
    }
    quit result
}

/// One record as JSON (the fields the product page's UpdateDetails shows).
ClassMethod Describe(kind As %String, obj) As %DynamicObject
{
    set o = {"id": (obj.%Id())}
    if kind = "facilities" {
        do ..Dump(obj, "Name=name:s,FacilityCode=facilityCode:s,Description=description:s,ConsentGroup=consentGroup:s,Tier=tier:s,HomeFacility=home:b,AssigningAuthority=assigningAuthority:b,ExternalHIE=externalHIE:b,FacilityId=facilityId:s,Timezone=timezone:s,LastUpdate=lastUpdate:s", o)
        do o.%Set("contact", {"firstName": (obj.Contact.FirstName), "lastName": (obj.Contact.LastName), "organization": (obj.Contact.Organization), "email": (obj.Contact.EMail), "telephone": (obj.Contact.Telephone)})
        do o.%Set("oid", ##class(HS.Data.OIDMap).OIDForType(obj.FacilityCode, "Facility", ""))
        do o.%Set("gateway", obj.GatewayGetObjectId())
        set ips = [], roles = []
        for i = 1:1:obj.IPAddresses.Count() do ips.%Push(obj.IPAddresses.GetAt(i))
        for i = 1:1:obj.Roles.Count() do roles.%Push(obj.Roles.GetAt(i))
        do o.%Set("ipAddresses", ips), o.%Set("roles", roles)
    } elseif kind = "oids" {
        do ..Dump(obj, "IdentityCode=identityCode:s,OID=oid:s,URL=url:s,Description=description:s", o)
        set types = [], aliases = []
        for i = 1:1:obj.IdentityTypes.Count() {
            set t = obj.IdentityTypes.GetAt(i)
            do:$ISOBJECT(t) types.%Push(t.%Id())
        }
        for i = 1:1:obj.IdentityCodeAliases.Count() do aliases.%Push(obj.IdentityCodeAliases.GetAt(i))
        do o.%Set("types", types), o.%Set("aliases", aliases)
    } elseif kind = "coded-entries" {
        do ..Dump(obj, "CodeType=codeType:s,Code=code:s,CodingScheme=scheme:s,Description=description:s,ToHTML=toHTML:s,ToOther=toOther:s,ToSDA=toSDA:s", o)
    } elseif kind = "configuration" {
        do ..Dump(obj, "RegKey=regKey:s,RegValue=regValue:s", o)
    } elseif kind = "rsa-keys" {
        do o.%Set("alias", obj.Alias)
        do o.%Set("modulus", ##class(%Binary).LogicalToXSD(obj.Modulus)), o.%Set("exponent", ##class(%Binary).LogicalToXSD(obj.Exponent))
    } elseif kind = "xua" {
        do ..Dump(obj, ..XuaSpec(), o)
        do o.%Set("organizationOID", $SELECT(obj.OrganizationOID = "": "", 1: obj.OrganizationOIDGetObjectId()))
    } elseif kind = "services" {
        do ..DescribeService(obj, o)
    } elseif kind = "fhir-csp" {
        do ..Dump(obj, ..CspSpec(), o)
    } elseif kind = "assigning-authorities" {
        do ..Dump(obj, "Name=name:s,Code=code:s,OtherId=otherId:s,NumberType=numberType:s", o)
        do o.%Set("identifierType", obj.IdentifierTypeGetObjectId())
    } elseif kind = "audit-exclusions" {
        do o.%Set("eventType", obj.EventType)
    }
    quit o
}

ClassMethod XuaSpec() As %String
{
    quit "Name=name:s,SAMLCreatorClass=creatorClass:s,SAMLProcessorClass=processorClass:s,Issuer=issuer:s,IssuerX509=issuerX509:s,SignCreatedAssertion=signCreatedAssertion:b,DomainPrefix=domainPrefix:s,DefaultSecurityDomain=defaultSecurityDomain:s,OrganizationURL=organizationURL:s,RequireSignature=requireSignature:b,UseWSSSignature=useWSSSignature:b,CheckSignerIdentity=checkSignerIdentity:b"
}

ClassMethod CspSpec() As %String
{
    quit "URL=url:s,ServiceConfigName=serviceConfigName:s,ServiceClassName=serviceClassName:s,ConformanceId=conformanceId:s,FHIRVersion=fhirVersion:s,DisableCORS=disableCORS:b,UseOAuth=useOAuth:b,ResourceServerOAuthClient=resourceServerOAuthClient:s"
}

/// Create (id = "") or edit one record. Returns the record as Get does.
ClassMethod Save(ns As %String, kind As %String, id As %String, body As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    new $NAMESPACE
    set result = {}
    try {
        if '..Enter(ns, .sc) quit
        set class = ..ClassOf(kind)
        if class = "" {
            set sc = ..Err("registry not found: " _ kind)
            quit
        }
        set obj = ""
        if id '= "" {
            set obj = ..Open(kind, id, .sc)
            if $$$ISERR(sc) quit
        }
        set newId = ""
        if kind = "facilities" {
            set newId = ..SaveFacility(obj, id, body, .sc)
        } elseif kind = "oids" {
            set newId = ..SaveOID(obj, body, .sc)
        } elseif kind = "coded-entries" {
            set newId = ..SaveCodedEntry(obj, body, .sc)
        } elseif kind = "configuration" {
            set newId = ..SaveConfiguration(obj, body, .sc)
        } elseif kind = "rsa-keys" {
            set newId = ..SaveRSA(obj, body, .sc)
        } elseif kind = "xua" {
            set newId = ..SaveXUA(obj, body, .sc)
        } elseif kind = "services" {
            set newId = ..SaveService(obj, body, .sc)
        } elseif kind = "fhir-csp" {
            set newId = ..SaveCSP(obj, body, .sc)
        } elseif kind = "assigning-authorities" {
            set newId = ..SaveAssigningAuthority(obj, body, .sc)
        } elseif kind = "audit-exclusions" {
            set newId = ..SaveExclusion(obj, body, .sc)
        }
        if $$$ISERR(sc) quit
        set result = ..Describe(kind, $CLASSMETHOD(class, "%OpenId", newId))
    } catch ex {
        set sc = ex.AsStatus()
    }
    quit result
}

ClassMethod Need(body As %DynamicObject, key As %String, label As %String, Output sc As %Status) As %Boolean
{
    quit:($ZSTRIP(body.%Get(key), "<>W") '= "") 1
    set sc = ..Err(label _ " is required")
    quit 0
}

ClassMethod Persist(obj, Output sc As %Status) As %String
{
    set sc = obj.%Save()
    quit:$$$ISERR(sc) ""
    quit obj.%Id()
}

/// HS.UI.Hub.Facilities:SaveData. A facility code is the id and cannot change on edit (the page creates a NEW facility when it is changed:
/// POST another code). The OID goes to the OID registry through HS.Data.OIDMap:CreateOrUpdateOID, as the page does.
ClassMethod SaveFacility(obj, id As %String, body As %DynamicObject, Output sc As %Status) As %String
{
    set code = $SELECT(id '= "": id, 1: $ZSTRIP(body.%Get("facilityCode"), "<>W"))
    if code = "" {
        set sc = ..Err("Facility code is required")
        quit ""
    }
    if ##class(HS.UI.BaseUtil).CheckFormatting(code) {
        set sc = ..Err("Invalid facility code: remove any spaces or apostrophes")
        quit ""
    }
    if id = "" {
        set overwrite = (body.%Get("overwrite") = 1)
        if ##class(HS.Facility.Config).%ExistsId(code) {
            if 'overwrite {
                set sc = ..Err("This facility code already exists (send overwrite: true to replace it): " _ code)
                quit ""
            }
            set obj = ##class(HS.Facility.Config).%OpenId(code)
        } else {
            set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT c.%ID FROM HS_Facility.Config c WHERE LOWER(%ID) = ?", $ZCONVERT(code, "L"))
            if rs.%Next() {
                if ##class(%ZHSLIB.HealthShareMgr).IsHealthShareInstance() {
                    set sc = ..Err("Facility code is case-insensitive: a facility with this code already exists")
                    quit ""
                }
                if 'overwrite {
                    set sc = ..Err("A similar facility code exists (send overwrite: true to create it anyway)")
                    quit ""
                }
            }
            set obj = ##class(HS.Facility.Config).%New()
        }
        set obj.FacilityCode = code
    }
    set:((id = "") && 'body.%IsDefined("assigningAuthority")) obj.AssigningAuthority = 1
    do ..Apply(obj, body, "Name=name:s,Description=description:s,ConsentGroup=consentGroup:s,Tier=tier:s,HomeFacility=home:b,AssigningAuthority=assigningAuthority:b,ExternalHIE=externalHIE:b,FacilityId=facilityId:s,Timezone=timezone:s")
    set c = body.%Get("contact")
    if $ISOBJECT(c) {
        do ..Apply(obj.Contact, c, "FirstName=firstName:s,LastName=lastName:s,Organization=organization:s,EMail=email:s,Telephone=telephone:s")
    }
    if body.%IsDefined("gateway") do obj.GatewaySetObjectId(body.%Get("gateway"))
    if body.%IsDefined("roles") {
        do obj.Roles.Clear()
        set a = body.%Get("roles")
        for i = 0:1:a.%Size() - 1 do:(a.%Get(i) '= "") obj.Roles.Insert(a.%Get(i))
    }
    if body.%IsDefined("ipAddresses") {
        do obj.IPAddresses.Clear()
        set a = body.%Get("ipAddresses")
        for i = 0:1:a.%Size() - 1 set:(a.%Get(i) '= "") ips(a.%Get(i)) = ""
        set ip = ""
        for {
            set ip = $ORDER(ips(ip))
            quit:(ip = "")
            do obj.IPAddresses.Insert(ip)
        }
    }
    // the OID registry entry the page keeps in step (an empty OID removes it); AssignAuth = also an "AssigningAuthority" identity type
    if body.%IsDefined("oid") || (id = "") {
        set description = body.%Get("description")
        kill:(description = "") description
        set sc = ##class(HS.Data.OIDMap).CreateOrUpdateOID(code, "Facility", body.%Get("oid"), .description, $SELECT(obj.AssigningAuthority: "AssigningAuthority", 1: ""))
        quit:$$$ISERR(sc) ""
    }
    quit ..Persist(obj, .sc)
}

/// HS.UI.OIDRegistry:SaveData.
ClassMethod SaveOID(obj, body As %DynamicObject, Output sc As %Status) As %String
{
    if '$ISOBJECT(obj) {
        quit:'..Need(body, "identityCode", "Code", .sc) ""
        if ($ZSTRIP(body.%Get("oid"), "<>W") = "") && ($ZSTRIP(body.%Get("url"), "<>W") = "") {
            set sc = ..Err("At least one of OID or URL is required")
            quit ""
        }
        set obj = ##class(HS.Data.OIDMap).%New()
    }
    do ..Apply(obj, body, "IdentityCode=identityCode:s,Description=description:s")
    if body.%IsDefined("oid") set obj.OID = $ZSTRIP(body.%Get("oid"), "<>W")
    if body.%IsDefined("url") set obj.URL = $ZSTRIP(body.%Get("url"), "<>W")
    if body.%IsDefined("types") {
        do obj.IdentityTypes.Clear()
        set a = body.%Get("types")
        for i = 0:1:a.%Size() - 1 {
            set t = ##class(HS.Data.OIDType).%OpenId(a.%Get(i))
            do:$ISOBJECT(t) obj.IdentityTypes.Insert(t)
        }
    }
    if body.%IsDefined("aliases") {
        do obj.IdentityCodeAliases.Clear()
        set a = body.%Get("aliases")
        for i = 0:1:a.%Size() - 1 do:(a.%Get(i) '= "") obj.IdentityCodeAliases.Insert(a.%Get(i))
    }
    quit ..Persist(obj, .sc)
}

/// HS.UI.Registry.CodedEntry:SaveData.
ClassMethod SaveCodedEntry(obj, body As %DynamicObject, Output sc As %Status) As %String
{
    if '$ISOBJECT(obj) {
        if '(..Need(body, "code", "Code", .sc) && ..Need(body, "scheme", "Scheme", .sc) && ..Need(body, "codeType", "Code type", .sc)) quit ""
        set type = body.%Get("codeType"), code = body.%Get("code"), scheme = body.%Get("scheme")
        &sql(select ID INTO :existing FROM HS_IHE.CodedEntry where CodeType=:type and Code=:code and CodingScheme=:scheme)
        if 'SQLCODE {
            set sc = ..Err("A record already exists with this Code, Scheme and CodeType.")
            quit ""
        }
        set obj = ##class(HS.IHE.CodedEntry).%New()
    }
    do ..Apply(obj, body, "CodeType=codeType:s,Code=code:s,CodingScheme=scheme:s,Description=description:s,ToHTML=toHTML:s,ToOther=toOther:s,ToSDA=toSDA:s")
    quit ..Persist(obj, .sc)
}

/// HS.UI.Registry.Configuration:SaveData.
ClassMethod SaveConfiguration(obj, body As %DynamicObject, Output sc As %Status) As %String
{
    if '$ISOBJECT(obj) {
        quit:'..Need(body, "regKey", "Key", .sc) ""
        set obj = ##class(HS.Registry.Config).%New()
    }
    if body.%IsDefined("regKey") set obj.RegKey = $ZSTRIP(body.%Get("regKey"), "<>W")
    if body.%IsDefined("regValue") set obj.RegValue = body.%Get("regValue")
    quit ..Persist(obj, .sc)
}

/// HS.UI.Registry.RSAConfig:SaveData (modulus and exponent are base64).
ClassMethod SaveRSA(obj, body As %DynamicObject, Output sc As %Status) As %String
{
    if '$ISOBJECT(obj) {
        if '(..Need(body, "alias", "Alias", .sc) && ..Need(body, "modulus", "Public key modulus", .sc) && ..Need(body, "exponent", "Public key exponent", .sc)) quit ""
        set obj = ##class(HS.Registry.RSAKey).%New()
    }
    if body.%IsDefined("alias") set obj.Alias = body.%Get("alias")
    if body.%IsDefined("modulus") set obj.Modulus = ##class(%Binary).XSDToLogical(body.%Get("modulus"))
    if body.%IsDefined("exponent") set obj.Exponent = ##class(%Binary).XSDToLogical(body.%Get("exponent"))
    quit ..Persist(obj, .sc)
}

/// HS.UI.Registry.XUAConfig:SaveData.
ClassMethod SaveXUA(obj, body As %DynamicObject, Output sc As %Status) As %String
{
    if '$ISOBJECT(obj) {
        quit:'..Need(body, "name", "Name", .sc) ""
        set obj = ##class(HS.IHE.XUA.Config).%New()
    }
    do ..Apply(obj, body, ..XuaSpec())
    if body.%IsDefined("organizationOID") do obj.OrganizationOIDSetObjectId(body.%Get("organizationOID"))
    quit ..Persist(obj, .sc)
}

/// HS.UI.Registry.FHIRCSPConfig:SaveData (deprecated page, the FHIR server administration replaces it).
ClassMethod SaveCSP(obj, body As %DynamicObject, Output sc As %Status) As %String
{
    if '$ISOBJECT(obj) {
        if '(..Need(body, "url", "URL", .sc) && ..Need(body, "serviceConfigName", "Service Config Name", .sc) && ..Need(body, "serviceClassName", "Service Class Name", .sc) && ..Need(body, "conformanceId", "Conformance or CapabilityStatement Resource Id", .sc) && ..Need(body, "fhirVersion", "FHIR Version", .sc)) quit ""
        set obj = ##class(HS.Registry.FHIRCSPConfig).%New()
    }
    do ..Apply(obj, body, ..CspSpec())
    // the page's normalization: the URL starts with a slash and does not end with one; the text fields lose surrounding blanks
    set url = $ZSTRIP(obj.URL, "<>W")
    set:((url '= "") && ($EXTRACT(url) '= "/")) url = "/" _ url
    set:(($EXTRACT(url, *) = "/") && (url '= "/")) url = $EXTRACT(url, 1, *-1)
    set obj.URL = url, obj.ServiceConfigName = $ZSTRIP(obj.ServiceConfigName, "<>W"), obj.ServiceClassName = $ZSTRIP(obj.ServiceClassName, "<>W")
    set obj.ConformanceId = $ZSTRIP(obj.ConformanceId, "<>W"), obj.FHIRVersion = $ZSTRIP(obj.FHIRVersion, "<>W")
    if obj.UseOAuth && (obj.ResourceServerOAuthClient = "") {
        set sc = ..Err("Resource server OAuth client is required when using OAuth")
        quit ""
    }
    quit ..Persist(obj, .sc)
}

/// HS.UI.HC.AssigningAuthorities:SaveData (the foundation/local variant; HS.UI.Hub.AssigningAuthorities sends the same container to the Hub web service).
ClassMethod SaveAssigningAuthority(obj, body As %DynamicObject, Output sc As %Status) As %String
{
    if '$ISOBJECT(obj) {
        if '(..Need(body, "name", "Name", .sc) && ..Need(body, "code", "Code", .sc) && ..Need(body, "identifierType", "Identifier type", .sc)) quit ""
        set obj = ##class(HS.AssignAuth.Config).%New()
    }
    if body.%IsDefined("code") && ##class(HS.UI.BaseUtil).CheckFormatting(body.%Get("code")) {
        set sc = ..Err("Invalid code: remove any spaces or apostrophes")
        quit ""
    }
    do ..Apply(obj, body, "Name=name:s,Code=code:s,OtherId=otherId:s,NumberType=numberType:s")
    if body.%IsDefined("identifierType") do obj.IdentifierTypeSetObjectId(body.%Get("identifierType"))
    quit ..Persist(obj, .sc)
}

/// HS.UI.Hub.AuditExclusion:SaveData: an event type that the audit repository does not store/aggregate.
ClassMethod SaveExclusion(obj, body As %DynamicObject, Output sc As %Status) As %String
{
    if $ISOBJECT(obj) {
        set sc = ..Err("An excluded event type cannot be edited: delete it and add another")
        quit ""
    }
    quit:'..Need(body, "eventType", "Event type", .sc) ""
    set obj = ##class(HS.IHE.ATNA.Repository.Exclusion).%New()
    set obj.EventType = body.%Get("eventType")
    quit ..Persist(obj, .sc)
}

// ---------------------------------------------------------------- service registry (HS.UI.Registry.Services)

/// The type-specific fields of the page, per service type: "Property:kind" with kind s string, b boolean, i integer, o OID-registry code
/// (stored in OIDMapCode), x XUA configuration (object reference).
ClassMethod ServiceFields(type As %String) As %String
{
    set file = "Filename:s,FilePath:s,Overwrite:b"
    set tcp = "Host:s,Port:i,SSLConfig:s"
    set http = "ProxyHost:s,ProxyPort:i,URL:s,HTTPCredentialsConfig:s,ProxyHTTPS:b,ProxyHTTPTunnel:b,ProxyHTTPSSLConnect:b,SignX509TokenProfile:s"
    quit $CASE(type,
        "FileType": file,
        "FTP": file _ ",Host:s,Port:i,UserCredentialsConfig:s,UsePassive:b",
        "TCP": tcp _ ",StayConnected:b,ReceivingApplication:o,ReceivingFacility:o",
        "HTTP": tcp _ "," _ http,
        "SOAP": tcp _ "," _ http _ ",SOAPVersion:s,UsernameTokenProfileConfig:s,EncryptX509TokenProfile:s,MTOM:b,XUAConfiguration:x,SendSAMLAssertion:i,SecurityClass:s,SSLCheckServerIdentity:b",
        "UDP": "Host:s,Port:i,UDPSenderCommand:s",
        : "")
}

ClassMethod DescribeService(obj, o As %DynamicObject)
{
    set type = obj.%ClassName(0)
    set:(type = "Abstract") type = ""
    do ..Dump(obj, "Name=name:s,Timeout=timeout:s,DeviceFunction=deviceFunction:s,Push=push:b", o)
    do o.%Set("type", type)
    set aliases = []
    for i = 1:1:obj.ServiceAliases.Count() do aliases.%Push(obj.ServiceAliases.GetAt(i))
    do o.%Set("aliases", aliases)
    do o.%Set("deviceID", obj.OIDMapCode.GetAt("Device")), o.%Set("homeCommunityID", obj.OIDMapCode.GetAt("HomeCommunity"))
    do o.%Set("assigningAuthorityID", obj.OIDMapCode.GetAt("AssigningAuthority")), o.%Set("repositoryID", obj.OIDMapCode.GetAt("Repository"))
    set s = {}, fields = ..ServiceFields(type)
    for i = 1:1:$LENGTH(fields, ",") {
        set f = $PIECE(fields, ",", i), p = $PIECE(f, ":"), k = $PIECE(f, ":", 2)
        continue:(f = "")
        if k = "o" {
            do s.%Set(p, obj.OIDMapCode.GetAt(p))
        } elseif k = "x" {
            set x = $PROPERTY(obj, p)
            do s.%Set(p, $SELECT($ISOBJECT(x): x.%Id(), 1: ""))
        } elseif k = "b" {
            do s.%Set(p, ($PROPERTY(obj, p) = 1), "boolean")
        } else {
            do s.%Set(p, $PROPERTY(obj, p))
        }
    }
    do o.%Set("settings", s)
}

/// HS.UI.Registry.Services:SaveData: a service is HS.Registry.Service.<type>, unique by name and type. `type` cannot change on edit.
ClassMethod SaveService(obj, body As %DynamicObject, Output sc As %Status) As %String
{
    set type = $SELECT($ISOBJECT(obj): obj.%ClassName(0), 1: body.%Get("type"))
    if ..ServiceFields(type) = "" {
        set sc = ..Err("Service type must be one of FileType, FTP, HTTP, SOAP, TCP, UDP")
        quit ""
    }
    if '$ISOBJECT(obj) {
        quit:'..Need(body, "name", "Name", .sc) ""
        set obj = $CLASSMETHOD("HS.Registry.Service." _ type, "%New")
    }
    if $ISOBJECT(obj) && (body.%IsDefined("type")) && (body.%Get("type") '= type) {
        set sc = ..Err("The type of a service cannot be changed")
        quit ""
    }
    set s = body.%Get("settings")
    if $ISOBJECT(s) {
        set fields = ..ServiceFields(type)
        for i = 1:1:$LENGTH(fields, ",") {
            set f = $PIECE(fields, ",", i), p = $PIECE(f, ":"), k = $PIECE(f, ":", 2)
            continue:'s.%IsDefined(p)
            set v = s.%Get(p)
            if k = "o" {
                if v '= "" { do obj.OIDMapCode.SetAt(v, p) } else { do obj.OIDMapCode.RemoveAt(p) }
            } elseif k = "x" {
                do obj.XUAConfigurationSetObjectId(v)
            } else {
                set:(k = "b") v = (v = 1)
                set $PROPERTY(obj, p) = v
            }
        }
    }
    // the page's client-side checks, on the values the service will have
    if (type = "TCP") || (type = "SOAP") || (type = "HTTP") || (type = "FTP") || (type = "UDP") {
        if $PROPERTY(obj, "Host") = "" {
            set sc = ..Err("Host must be defined")
            quit ""
        }
        set port = $PROPERTY(obj, "Port")
        if ((port = "") && ((type = "TCP") || (type = "FTP") || (type = "UDP"))) || ((port '= "") && '..ValidPort(port)) {
            set sc = ..Err("Port must be between 1 and 65535")
            quit ""
        }
    }
    if ((type = "SOAP") || (type = "HTTP")) && ($PROPERTY(obj, "URL") = "") {
        set sc = ..Err("URL must be defined")
        quit ""
    }
    if ((type = "SOAP") || (type = "HTTP")) && ($PROPERTY(obj, "ProxyPort") '= "") && '..ValidPort($PROPERTY(obj, "ProxyPort")) {
        set sc = ..Err("Port must be between 1 and 65535")
        quit ""
    }
    if ($ZSTRIP(body.%Get("timeout"), "<>W") '= "") && '$ISVALIDNUM(body.%Get("timeout")) {
        set sc = ..Err("Timeout must be a number")
        quit ""
    }
    set obj.Type = type
    do ..Apply(obj, body, "Name=name:s,Timeout=timeout:s,DeviceFunction=deviceFunction:s,Push=push:b")
    for m = "Device=deviceID", "HomeCommunity=homeCommunityID", "AssigningAuthority=assigningAuthorityID", "Repository=repositoryID" {
        set code = $PIECE(m, "="), key = $PIECE(m, "=", 2)
        continue:'body.%IsDefined(key)
        if body.%Get(key) '= "" { do obj.OIDMapCode.SetAt(body.%Get(key), code) } else { do obj.OIDMapCode.RemoveAt(code) }
    }
    if body.%IsDefined("aliases") {
        do obj.ServiceAliases.Clear()
        set a = body.%Get("aliases")
        for i = 0:1:a.%Size() - 1 do:(a.%Get(i) '= "") obj.ServiceAliases.Insert(a.%Get(i))
    }
    set existing = ##class(HS.Registry.Service.Abstract).IDForNameType(obj.Name, obj.Type)
    if (existing '= "") && (existing '= obj.%Id()) {
        set sc = ..Err("Service with this Name and Service Type already exists")
        quit ""
    }
    quit ..Persist(obj, .sc)
}

ClassMethod ValidPort(port As %String) As %Boolean
{
    quit ($ISVALIDNUM(port, 0, 1, 65535) = 1)
}

/// "Parse WebService URL": host, port and URL of a SOAP service (HS.Registry.Service.SOAP:ParseURL).
ClassMethod ParseURL(ns As %String, url As %String, Output sc As %Status) As %DynamicObject
{
    new $NAMESPACE
    set result = {}
    try {
        if '..Enter(ns, .sc) quit
        if url = "" {
            set sc = ..Err("URL is required")
            quit
        }
        set ws = ##class(HS.Registry.Service.SOAP).%New()
        do ws.ParseURL(url)
        set result = {"URL": (ws.URL), "Host": (ws.Host), "Port": (ws.Port)}
    } catch ex {
        set sc = ex.AsStatus()
    }
    quit result
}

// ---------------------------------------------------------------- delete

ClassMethod Delete(ns As %String, kind As %String, id As %String, Output sc As %Status) As %DynamicObject
{
    new $NAMESPACE
    set result = {}
    try {
        if '..Enter(ns, .sc) quit
        set class = ..ClassOf(kind)
        set obj = ..Open(kind, id, .sc)
        if $$$ISERR(sc) quit
        kill obj
        if kind = "oids" {
            // as the page: an OID that an XUA configuration uses stays
            if ##class(HS.IHE.XUA.Config).OrganizationOIDIndexExists(id) {
                set sc = ..Err("Unable to delete this item as it is associated with an XUA registry entry")
                quit
            }
        } elseif kind = "xua" {
            set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT TOP 1 %ID FROM HS_Registry_Service.SOAP WHERE XUAConfiguration = ?", id)
            if rs.%Next() {
                set sc = ..Err("Unable to delete this XUA configuration: a SOAP service in the service registry uses it")
                quit
            }
        }
        set sc = $CLASSMETHOD(class, "%DeleteId", id)
        set:$$$ISOK(sc) result = {"id": (id), "deleted": 1}
    } catch ex {
        set sc = ex.AsStatus()
    }
    quit result
}

// ---------------------------------------------------------------- form options (what the pages' combo boxes list)

/// what: oid-types, identifier-types, number-types, code-types, gateways, timezone-regions, timezones (q = region), roles,
/// device-functions, ssl-configs, credentials, x509, xua-configs, organization-oids, audit-event-types.
ClassMethod Options(ns As %String, what As %String, q As %String = "", Output sc As %Status) As %DynamicObject
{
    new $NAMESPACE
    set result = {}
    try {
        if '..Enter(ns, .sc) quit
        set items = []
        if what = "oid-types" {
            set items = ..Query("HS.Data.OIDType:DistinctTypes", "", "", 0, .sc)
        } elseif what = "identifier-types" {
            set items = ..Query("HS.AssignAuth.IdentifierType:ListIdentifierTypes", 1, "", 1, .sc)
        } elseif what = "number-types" {
            set l = $PARAMETER("HS.HC.UI.AssigningAuthorities", "NUMBERTYPELIST")
            for i = 1:1:$LENGTH(l, ",") do:($PIECE(l, ",", i) '= "") items.%Push($PIECE(l, ",", i))
        } elseif what = "code-types" {
            set l = ##class(%Dictionary.CompiledProperty).%OpenId("HS.IHE.CodedEntry||CodeType").Parameters.GetAt("VALUELIST")
            for i = 1:1:$LENGTH(l, ",") do:($PIECE(l, ",", i) '= "") items.%Push($PIECE(l, ",", i))
        } elseif what = "gateways" {
            set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT ID, Name FROM HS_Gateway.Config WHERE Type = 'E'")
            while rs.%Next() {
                do items.%Push({"id": (rs.%Get("ID")), "name": (rs.%Get("Name"))})
            }
        } elseif what = "timezone-regions" {
            set a = ##class(HS.Timezone.API.Service).Instance().ListRegions()
            for i = 0:1:a.%Size() - 1 do items.%Push(a.%Get(i))
        } elseif what = "timezones" {
            set svc = ##class(HS.Timezone.API.Service).Instance()
            set a = svc.ListTimezonesByRegion(q)
            for i = 0:1:a.%Size() - 1 do items.%Push({"id": (a.%Get(i)), "name": ($PIECE(svc.GetFormattedName(a.%Get(i)), "/", 2, *))})
        } elseif what = "roles" {
            set rs = ##class(%ResultSet).%New("%ZHSLIB.UsersAndRoles:QueryAvailableRoles")
            do rs.Execute()
            while rs.Next() {
                do items.%Push(rs.GetData(1))
            }
            set rs = ##class(%ResultSet).%New("%ZHSLIB.UsersAndRoles:QueryAvailableGroups")
            do rs.Execute()
            while rs.Next() {
                do items.%Push(rs.GetData(1))
            }
        } elseif what = "organization-oids" {
            set items = ..Query("HS.Data.OIDMap:OrganizationItems", "", "", 0, .sc)
        } elseif what = "xua-configs" {
            set items = ..Query("HS.IHE.XUA.Config:Items", "", "", 0, .sc)
        } elseif (what = "device-functions") || (what = "ssl-configs") || (what = "credentials") || (what = "x509") {
            // the pages' own GenericQuery helpers (HS.UI.Registry.Services), which read the Interoperability configuration lists
            if what = "device-functions" { set sc = ##class(HS.UI.Registry.Services).GetDeviceFunction(.arr, q) }
            elseif what = "ssl-configs" { set sc = ##class(HS.UI.Registry.Services).GetSSL(.arr, q) }
            elseif what = "credentials" { set sc = ##class(HS.UI.Registry.Services).GetUsernameTokenProfile(.arr, q) }
            else { set sc = ##class(HS.UI.Registry.Services).GetX509Configs(.arr, q) }
            for i = 1:1:+$GET(arr) do items.%Push($LIST(arr(i), 1))
        } elseif what = "audit-event-types" {
            // HS.UI.Hub.AuditExclusion:ListEventTypes: the types the audit service knows, minus those already excluded; the audit
            // service is a Hub/Audit web service, so without one the list is empty and any text can be typed
            set rs = ##class(%ResultSet.SQL).%Prepare("select EventType from HS_IHE_ATNA_Repository.Exclusion", .sc)
            while rs.%Next() {
                set excluded(rs.%Get("EventType")) = ""
            }
            set sc = ##class(HS.Util.AuditServices).InvokeAuditService("HS.Audit.WebServices", "HS.Audit.WebServicesClient", "ListEventTypes", .obj)
            set:$$$ISOK(sc) sc = obj.Status
            if $$$ISOK(sc) {
                for i = 1:1:obj.StringCollection.Count() do:'$DATA(excluded(obj.StringCollection.GetAt(i))) items.%Push(obj.StringCollection.GetAt(i))
            } else {
                set sc = $$$OK
            }
        } else {
            set sc = ..Err("option list not found: " _ what)
        }
        set result = {"items": (items)}
    } catch ex {
        set sc = ex.AsStatus()
    }
    quit result
}

// ---------------------------------------------------------------- OID registry export / import (HS.UI.OIDRegistry.Export / Import)

/// Writes the OID registry (ids = the selected rows, [] = all) as XML to a server file, as the page does (HS.Data.OIDMap:ExportToFile).
/// An existing file is never overwritten; the default name is OIDRegistryExport_<date>.xml in <mgr>/export/hcmp-hs/.
ClassMethod ExportOIDs(ns As %String, body As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    new $NAMESPACE
    set result = {}
    try {
        if '..Enter(ns, .sc) quit
        set path = $ZSTRIP(body.%Get("path"), "<>W")
        if path '= "" {
            set path = ##class(%ZHCMP.Portal.Health).ServerPath(path, .sc)
            if $$$ISERR(sc) quit
        } else {
            set dir = ##class(%File).NormalizeDirectory(##class(%File).ManagerDirectory() _ "export/hcmp-hs")
            do ##class(%File).CreateDirectoryChain(dir)
            set path = dir _ "OIDRegistryExport_" _ $ZDATE($HOROLOG, 3) _ "_" _ $TRANSLATE($ZTIME($PIECE($HOROLOG, ",", 2), 1), ":", "") _ ".xml"
        }
        if ##class(%File).Exists(path) {
            set sc = ..Err("Cannot overwrite existing file: " _ path)
            quit
        }
        set list = "", ids = body.%Get("ids")
        if $ISOBJECT(ids) && ids.%Size() {
            for i = 0:1:ids.%Size() - 1 {
                if '$ISVALIDNUM(ids.%Get(i), 0, 1) {
                    set sc = ..Err("Invalid OID registry id: " _ ids.%Get(i))
                    quit
                }
                set list = list _ $SELECT(list = "": "(", 1: ",") _ "'" _ ids.%Get(i) _ "'"
            }
            if $$$ISERR(sc) quit
            set list = list _ ")"
        }
        set sc = ##class(HS.Data.OIDMap).ExportToFile(path, list)
        if $$$ISOK(sc) {
            set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT COUNT(*) AS n FROM HS_Data.OIDMap" _ $SELECT(list = "": "", 1: " WHERE ID IN " _ list))
            do rs.%Next()
            set result = {"path": (path), "count": (rs.%Get("n"))}
        }
    } catch ex {
        set sc = ex.AsStatus()
    }
    quit result
}

/// Starts the import of an exported file (a server path) in a background job (HS.Data.OIDMap:ImportFromFile). 202, poll ImportState.
ClassMethod ImportOIDs(ns As %String, path As %String, Output sc As %Status, staged As %Boolean = 0) As %DynamicObject
{
    new $NAMESPACE
    set result = {}
    try {
        if '..Enter(ns, .sc) quit
        set path = ##class(%ZHCMP.Portal.Health).ServerPath(path, .sc)
        if $$$ISERR(sc) quit
        if (path = "") || '##class(%File).Exists(path) {
            set sc = ..Err("File not found: " _ path)
            quit
        }
        if $LG($GET(@..#Temp@("oidimport", ns)), 1) = "running" {
            set sc = ..Err("An OID import is already running in " _ ns)
            quit
        }
        set user = $USERNAME
        set @..#Temp@("oidimport", ns) = $LB("running", "", ##class(%ZHCMP.Portal.Health).Now(), path, 0, 0)
        job ##class(%ZHCMP.Portal.HS).RunImport(ns, path, staged)::5
        if '$TEST {
            set @..#Temp@("oidimport", ns) = $LB("error", "Could not start the background job", ##class(%ZHCMP.Portal.Health).Now(), path, 0, 0)
            set sc = ..Err("Could not start the background job")
            quit
        }
        set result = {"accepted": 1, "path": (path)}
    } catch ex {
        set sc = ex.AsStatus()
    }
    quit result
}

/// Background worker of ImportOIDs. The product records its counts in ^ISC.HS.OIDRegistry(<user>): total and errors (text per code).
ClassMethod RunImport(ns As %String, path As %String, staged As %Boolean = 0)
{
    set errors = ""
    try {
        set $NAMESPACE = ns
        set io = $IO, null = "/dev/null"
        open null:"WNS":1
        use null
        set sc = ##class(HS.Data.OIDMap).ImportFromFile(path)
        use io
        close null
        set total = +$GET(^ISC.HS.OIDRegistry($USERNAME, "Total")), n = +$GET(^ISC.HS.OIDRegistry($USERNAME, "Errors"))
        set code = ""
        for {
            set code = $ORDER(^ISC.HS.OIDRegistry($USERNAME, "Errors", code))
            quit:(code = "")
            set errors = errors _ $SELECT(errors = "": "", 1: $CHAR(10)) _ code _ ": " _ ^ISC.HS.OIDRegistry($USERNAME, "Errors", code)
        }
        set $NAMESPACE = "%SYS"
    } catch e {
        set sc = e.AsStatus(), total = 0, n = 0
        set $NAMESPACE = "%SYS"
    }
    do:staged ##class(%File).Delete(path)
    set @..#Temp@("oidimport", ns) = $LB($SELECT($$$ISERR(sc): "error", 1: "done"), $SELECT($$$ISERR(sc): ##class(%ZHCMP.Portal.Health).ErrorText(sc), 1: errors), ##class(%ZHCMP.Portal.Health).Now(), path, total, n)
}

ClassMethod ImportState(ns As %String, Output sc As %Status) As %DynamicObject
{
    new $NAMESPACE
    set result = {}
    try {
        if '..Enter(ns, .sc) quit
        set d = $GET(@..#Temp@("oidimport", ns))
        set result = $SELECT(d = "": {"state": "none"}, 1: {"state": ($LG(d, 1)), "message": ($LG(d, 2)), "time": ($LG(d, 3)), "path": ($LG(d, 4)), "total": ($LG(d, 5)), "errors": ($LG(d, 6))})
    } catch ex {
        set sc = ex.AsStatus()
    }
    quit result
}

}
