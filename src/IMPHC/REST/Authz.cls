/// IMPHC's own authorization (doc/authorization.md, doc/plan.md 15.16). ONE place: the Policy table below
/// maps (method, url pattern) -> required IRIS resource; IMPHC.REST.Dispatch:OnPreDispatch calls Check before
/// any handler runs. %All passes everything (IRIS resource checks). Resources/roles are created by
/// IMPHC.Install:SetupSecurity.
Class IMPHC.REST.Authz Extends %RegisteredObject
{

/// Every IMPHC resource, in the order GET /me reports them.
Parameter Resources = "IMPHC_View,IMPHC_Operate,IMPHC_Security,IMPHC_Config,IMPHC_Mirror";

/// Rules, first match wins. Columns: METHOD (GET, W = any write: POST/PUT/DELETE/PATCH, * = any),
/// URL pattern (* = any characters, relative to /api/imphc), required resource ("-" = any authenticated user).
/// A GET that matches no rule needs IMPHC_View; a write that matches no rule is DENIED (default-deny).
XData Policy
{
<Policy>
GET  /health               -
GET  /me                   -
GET  /license/features     -
*    /encryption*          IMPHC_Security
*    /nodes*               IMPHC_Mirror
*    /sync/*               IMPHC_Mirror
*    /install/*            IMPHC_Mirror
W    /sharding/*           IMPHC_Mirror
W    /mirror/copy*         IMPHC_Mirror
W    /mirror/*             IMPHC_Mirror
W    /databases/*/mount    IMPHC_Operate
W    /databases/*/dismount IMPHC_Operate
W    /licensing/key/*      IMPHC_Security
W    /users*               IMPHC_Security
W    /roles*               IMPHC_Security
W    /resources*           IMPHC_Security
W    /applications*        IMPHC_Security
W    /certificates*        IMPHC_Security
W    /ssl-configs*         IMPHC_Security
W    /services*            IMPHC_Security
W    /security-settings*   IMPHC_Security
W    /audit/*              IMPHC_Security
W    /phone-providers*     IMPHC_Security
W    /x509-credentials*    IMPHC_Security
W    /ldap-configs*        IMPHC_Security
W    /oauth2-clients*      IMPHC_Security
W    /namespaces*          IMPHC_Config
W    /databases*           IMPHC_Config
W    /mappings*            IMPHC_Config
W    /config-singleton/*   IMPHC_Config
W    /config-list/*        IMPHC_Config
W    /servers*             IMPHC_Config
W    /report-servers*      IMPHC_Config
W    /mft-connections*     IMPHC_Config
W    /ml-configs*          IMPHC_Config
W    /ml-default           IMPHC_Config
W    /processes/*          IMPHC_Operate
W    /background-tasks/*   IMPHC_Operate
W    /csp-sessions/*       IMPHC_Operate
W    /tasks*               IMPHC_Security
W    /sql*                 IMPHC_Operate
W    /globals/*            IMPHC_Operate
W    /classes/*            IMPHC_Operate
W    /routines/*           IMPHC_Operate
W    /xdbc-errors*         IMPHC_Operate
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
    quit:'$GET(found) $SELECT(write: "?", 1: "IMPHC_View")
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
        set msg = "No IMPHC authorization rule for " _ method _ " " _ url _ " (denied by default)"
        quit 0
    }
    quit:(..HasResource(resource)) 1
    set msg = "Requires " _ resource _ ":USE"
    quit 0
}

/// Endpoints that execute user-supplied code or touch arbitrary data: they run with the CALLER'S OWN roles, not the engine
/// role, so an IMPHC_Operator is not turned into %All by SQL/globals/classes. Same pattern syntax as Policy (method ignored).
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

/// Drop the engine role from this process: $ROLES = the user's own roles (+ IMPHCStatic = %DB_IRISSYS:R, without which the
/// IMPHC code itself, stored in IRISSYS, could not be read any more).
ClassMethod DropEngine()
{
    // the user's own roles = what Security.Users says (the app role %All is in $ROLES but not in the user record)
    set sc = ##class(Security.Users).Get($USERNAME, .props)
    set keep = $SELECT($$$ISOK(sc): $GET(props("Roles")), 1: "")
    set $ROLES = keep _ $SELECT(keep = "": "", 1: ",") _ ##class(IMPHC.Install).#StaticRole
}

/// Does the CALLER (own roles, not the application role) hold the IMPHC resource? NEW $ROLES restores the engine on exit.
ClassMethod HasResource(resource As %String) As %Boolean
{
    new $ROLES
    do ..DropEngine()
    quit +$SYSTEM.Security.Check(resource, "USE")
}

/// GET /me: who am I and what may I do. permissions = the IMPHC resources the user holds (%All holds all).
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

