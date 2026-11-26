/// HCMP's own authorization (doc/authorization.md, doc/plan.md 15.16). ONE place: the Policy table below
/// maps (method, url pattern) -> required IRIS resource; %ZHCMP.REST.Dispatch:OnPreDispatch calls Check before
/// any handler runs. %All passes everything (IRIS resource checks). Resources/roles are created by
/// %ZHCMP.Install:SetupSecurity.
Class %ZHCMP.REST.Authz Extends %RegisteredObject
{

/// Every HCMP resource, in the order GET /me reports them.
Parameter Resources = "HCMP_View,HCMP_Operate,HCMP_Security,HCMP_Config,HCMP_Mirror,HCMP_Messages";

/// Rules, first match wins. Columns: METHOD (GET, W = any write: POST/PUT/DELETE/PATCH, * = any),
/// URL pattern (* = any characters, relative to /api/hcmp), required resource ("-" = any authenticated user).
/// A GET that matches no rule needs HCMP_View; a write that matches no rule is DENIED (default-deny).
XData Policy
{
<Policy>
GET  /health               -
GET  /me                   -
GET  /license/features     -
*    /remote/*             HCMP_View
*    /encryption*          HCMP_Security
*    /nodes*               HCMP_Mirror
W    /instances/discover   HCMP_View
*    /sync/*               HCMP_Mirror
*    /install/*            HCMP_Mirror
W    /sharding/*           HCMP_Mirror
W    /mirror/copy*         HCMP_Mirror
W    /mirror/*             HCMP_Mirror
W    /databases/*/mount    HCMP_Operate
W    /databases/*/dismount HCMP_Operate
W    /databases/*/encrypt  HCMP_Security
W    /licensing/key/*      HCMP_Security
W    /users*               HCMP_Security
W    /roles*               HCMP_Security
W    /resources*           HCMP_Security
W    /applications*        HCMP_Security
W    /certificates*        HCMP_Security
W    /ssl-configs*         HCMP_Security
W    /services*            HCMP_Security
W    /security-settings*   HCMP_Security
W    /audit/*              HCMP_Security
W    /phone-providers*     HCMP_Security
W    /x509-credentials*    HCMP_Security
W    /ldap-configs*        HCMP_Security
W    /oauth2-clients*      HCMP_Security
W    /external-language-servers/* HCMP_Operate
W    /zen-report-servers/* HCMP_Operate
W    /namespaces*          HCMP_Config
W    /databases*           HCMP_Config
W    /mappings*            HCMP_Config
W    /config-singleton/*   HCMP_Config
W    /config-list/*        HCMP_Config
W    /servers*             HCMP_Config
W    /report-servers*      HCMP_Config
W    /mft-connections*     HCMP_Config
W    /ml-configs*          HCMP_Config
W    /ml-default           HCMP_Config
GET  /interop/*/messages/* HCMP_Messages
GET  /interop/*/suspended/*/body HCMP_Messages
*    /interop/*/credentials* HCMP_Security
W    /interop/*/rules/*/test HCMP_Operate
W    /interop/*/dtls/*/test HCMP_Operate
W    /interop/*/recmaps/*/test HCMP_Operate
GET  /audit-log            HCMP_Security
GET  /interop/*/workflow/worklist* HCMP_Operate
W    /interop/*/workflow/worklist/* HCMP_Operate
GET  /interop/*/workflow/tasks* HCMP_Config
W    /interop/*/schemas/render HCMP_View
W    /interop/enable       HCMP_Config
W    /interop/*/productions HCMP_Config
W    /interop/*/schemas*   HCMP_Config
W    /interop/*/dicom/*    HCMP_Config
W    /interop/*/pubsub/*   HCMP_Config
W    /interop/*/workflow/* HCMP_Config
W    /interop/*/registry/* HCMP_Config
W    /interop/*/bpls*      HCMP_Config
W    /interop/*/recmaps*   HCMP_Config
W    /interop/*/deploy/*   HCMP_Config
W    /interop/*/rules*     HCMP_Config
W    /interop/*/dtls*      HCMP_Config
W    /interop/*/config/*   HCMP_Config
W    /interop/*/default-settings* HCMP_Config
W    /interop/*/lookup*    HCMP_Config
W    /interop/*/suspended/*/edit-resubmit HCMP_Messages
W    /interop/*            HCMP_Operate
GET  /fhir/*/search        HCMP_Messages
W    /fhir/*/reindex       HCMP_Operate
W    /fhir/*               HCMP_Config
W    /hs/*                 HCMP_Config
GET  /processes/*/variables HCMP_Operate
GET  /journals/records HCMP_Operate
W    /journals/*           HCMP_Operate
W    /processes/*          HCMP_Operate
W    /background-tasks/*   HCMP_Operate
W    /csp-sessions/*       HCMP_Operate
W    /locks/*              HCMP_Operate
W    /tasks*               HCMP_Security
W    /sql*                 HCMP_Operate
W    /globals/*            HCMP_Operate
W    /classes/*            HCMP_Operate
W    /routines/*           HCMP_Operate
W    /xdbc-errors*         HCMP_Operate
</Policy>
}

/// Required resource for a request: "" = any authenticated user, or "<resource>"; "?" = no rule (write: deny).
ClassMethod Required(method As %String, url As %String) As %String
{
    set method = $ZCONVERT(method, "U")
    set write = (method '= "GET") && (method '= "HEAD")
    set stream = ##class(%Dictionary.CompiledXData).%OpenId($CLASSNAME() _ "||Policy").Data
    while 'stream.AtEnd {
        set line = $ZSTRIP($ZSTRIP(stream.ReadLine(), "<>W"), "=W")
        continue:(($EXTRACT(line) = "<") || (line = ""))
        set m = $PIECE(line, " ", 1), pattern = $PIECE(line, " ", 2), resource = $PIECE(line, " ", 3)
        continue:'((m = "*") || ((m = "W") && write) || (m = method))
        set regex = $REPLACE($REPLACE(pattern, ".", "\."), "*", ".*")
        if $MATCH(url, regex) set found = 1 quit
    }
    quit:'$GET(found) $SELECT(write: "?", 1: "HCMP_View")
    quit $SELECT(resource = "-": "", 1: resource)
}

/// 1 when the current user may run the request; otherwise 0 with the 403 message in msg.
ClassMethod Check(method As %String, url As %String, Output msg As %String) As %Boolean
{
    set msg = ""
    set url = $PIECE(url, "?")
    set resource = ..Required(method, url)
    quit:(resource = "") 1
    if resource = "?" {
        set msg = "No HCMP authorization rule for " _ method _ " " _ url _ " (denied by default)"
        quit 0
    }
    quit:(..HasResource(resource)) 1
    set msg = "Requires " _ resource _ ":USE"
    quit 0
}

/// Endpoints that execute user-supplied code or touch arbitrary data: they run with the CALLER'S OWN roles, not the engine
/// role, so an HCMP_Operator is not turned into %All by SQL/globals/classes. Same pattern syntax as Policy (method ignored).
XData UserContext
{
<UserContext>
/sql
/sql/explain
/globals
/globals/*
/classes
/classes/*
/routines
/routines/*
</UserContext>
}

/// 1 when the request must run without the engine role.
ClassMethod IsUserContext(url As %String) As %Boolean
{
    set stream = ##class(%Dictionary.CompiledXData).%OpenId($CLASSNAME() _ "||UserContext").Data
    while 'stream.AtEnd {
        set pattern = $ZSTRIP(stream.ReadLine(), "<>W")
        continue:(($EXTRACT(pattern) = "<") || (pattern = ""))
        if $MATCH(url, $REPLACE($REPLACE(pattern, ".", "\."), "*", ".*")) set found = 1 quit
    }
    quit +$GET(found)
}

/// Drop the engine role from this process: $ROLES = the user's own roles (+ HCMPContext = %DB_HCMP:R, without which the HCMP
/// code itself could not be read any more, and %DB_IRISSYS:R, which the %SYS namespace needs, e.g. to prepare SQL).
ClassMethod DropEngine()
{
    // the user's own roles = what Security.Users says (the app role %All is in $ROLES but not in the user record)
    set sc = ##class(Security.Users).Get($USERNAME, .props)
    set keep = $SELECT($$$ISOK(sc): $GET(props("Roles")), 1: "")
    set $ROLES = keep _ $SELECT(keep = "": "", 1: ",") _ ##class(%ZHCMP.Install).#ContextRole
}

/// Does the CALLER (own roles, not the application role) hold the HCMP resource? NEW $ROLES restores the engine on exit.
ClassMethod HasResource(resource As %String) As %Boolean
{
    new $ROLES
    do ..DropEngine()
    quit +$SYSTEM.Security.Check(resource, "USE")
}

/// GET /me: who am I and what may I do. permissions = the HCMP resources the user holds (%All holds all).
ClassMethod Me() As %DynamicObject
{
    set perms = []
    for i = 1:1:$LENGTH(..#Resources, ",") {
        set r = $PIECE(..#Resources, ",", i)
        do:..HasResource(r) perms.%Push(r)
    }
    set roles = []
    do ##class(Security.Users).Get($USERNAME, .props)
    for i = 1:1:$LENGTH($GET(props("Roles")), ",") {
        if $PIECE(props("Roles"), ",", i) '= "" do roles.%Push($PIECE(props("Roles"), ",", i))
    }
    quit {"username": ($USERNAME), "roles": (roles), "permissions": (perms)}
}

}

