/// Security → LDAP. Backed by Security.LDAPConfigs (per-connection LDAP configurations — the
/// system-wide LDAP defaults on Security.System are covered by %ZHCMP.Portal.SecuritySettings).
/// Full CRUD, same Create/Get/Modify/Delete shape as Users/Roles/Resources.
Class %ZHCMP.Portal.LDAPConfigs Extends %RegisteredObject
{

ClassMethod List() As %DynamicArray
{
    set result = []
    set stmt = ##class(%SQL.Statement).%New()
    set sc = stmt.%Prepare("SELECT Name,Description,LDAPHostNames,LDAPBaseDN FROM Security.LDAPConfigs ORDER BY Name")
    quit:$$$ISERR(sc) result
    set rs = stmt.%Execute()
    while rs.%Next() {
        do result.%Push({
            "name": (rs.%Get("Name")),
            "description": (rs.%Get("Description")),
            "ldapHostNames": (rs.%Get("LDAPHostNames")),
            "ldapBaseDN": (rs.%Get("LDAPBaseDN"))
        })
    }
    quit result
}

ClassMethod Get(name As %String, Output sc As %Status) As %DynamicObject
{
    set sc = ##class(Security.LDAPConfigs).Get(name, .props)
    quit:$$$ISERR(sc) {}
    quit ##class(%ZHCMP.Util.Json).ArrayToObject(.props)
}

ClassMethod Create(payload As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    do ##class(%ZHCMP.Util.Json).ObjectToArray(payload, .props)
    set name = payload.Name
    kill props("Name")
    set sc = ##class(Security.LDAPConfigs).Create(name, .props)
    quit {"name": (name), "ok": ($$$ISOK(sc))}
}

ClassMethod Modify(name As %String, payload As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    do ##class(%ZHCMP.Util.Json).ObjectToArray(payload, .props)
    kill props("Name")
    set sc = ##class(Security.LDAPConfigs).Modify(name, .props)
    quit {"name": (name), "ok": ($$$ISOK(sc))}
}

ClassMethod Delete(name As %String, Output sc As %Status) As %DynamicObject
{
    set sc = ##class(Security.LDAPConfigs).Delete(name)
    quit {"name": (name), "ok": ($$$ISOK(sc))}
}

}
