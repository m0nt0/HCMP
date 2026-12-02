/// Security → System Security Settings. Backed by Security.System, IRIS's single system-wide
/// security-settings record (Get/Modify take a Name that defaults to the system security domain
/// name — there's only ever one row, same singleton shape as %ZHCMP.Data.Settings). Covers auditing
/// on/off, password policy, login-throttling, two-factor defaults and security-domain settings;
/// LDAP defaults also live on this record but per-connection LDAP config is %ZHCMP.Portal.LDAPConfigs.
Class %ZHCMP.Portal.SecuritySettings Extends %RegisteredObject
{

ClassMethod Get(Output sc As %Status) As %DynamicObject
{
    set sc = ##class(Security.System).Get(, .props)
    quit:$$$ISERR(sc) {}
    quit ##class(%ZHCMP.Util.Json).ArrayToObject(.props)
}

ClassMethod Modify(payload As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    do ##class(%ZHCMP.Util.Json).ObjectToArray(payload, .props)
    kill props("Name")
    set sc = ##class(Security.System).Modify(, .props)
    quit {"ok": ($$$ISOK(sc))}
}

}
