/// Interoperability -> credentials (Ens.Config.Credentials), system default settings (Ens.Config.DefaultSettings) and lookup tables
/// (Ens.Util.LookupTable), M18 phase 2. Every method runs in the selected namespace (NEW $NAMESPACE + Util:Enter), errors that mean
/// "no such thing" contain "not found" (Dispatch -> 404). A credential's password is write-only: it is never returned.
Class %ZHCMP.Portal.Interop.Admin Extends %RegisteredObject
{

// ---- credentials

ClassMethod Credentials(ns As %String, Output sc As %Status) As %DynamicArray
{
    new $NAMESPACE
    set result = []
    quit:'##class(%ZHCMP.Portal.Interop.Util).Enter(ns, .sc) result
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT SystemName FROM Ens_Config.Credentials ORDER BY SystemName")
    while rs.%Next() {
        set c = ##class(Ens.Config.Credentials).%OpenId(rs.%Get("SystemName"))
        continue:'$ISOBJECT(c)
        do result.%Push({"name": (c.%Id()), "username": (c.Username), "hasPassword": (c.Password '= ""), "businessPartner": (c.BusinessPartner)})
    }
    quit result
}

/// id "" = create (body.name); otherwise edit. body: username, password (optional on edit: absent or "" keeps the stored one), businessPartner.
ClassMethod CredentialSave(ns As %String, id As %String, body As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    new $NAMESPACE
    quit:'##class(%ZHCMP.Portal.Interop.Util).Enter(ns, .sc) {}
    if id = "" {
        set id = $ZSTRIP(body.%Get("name"), "<>W")
        if id = "" { set sc = $$$ERROR($$$GeneralError, "A credential name is required") quit {} }
        if ##class(Ens.Config.Credentials).%ExistsId(id) { set sc = $$$ERROR($$$GeneralError, "Credential " _ id _ " already exists") quit {} }
        set c = ##class(Ens.Config.Credentials).%New()
        set c.SystemName = id
    } else {
        set c = ##class(Ens.Config.Credentials).%OpenId(id)
        if '$ISOBJECT(c) { set sc = $$$ERROR($$$GeneralError, "Credential not found: " _ id) quit {} }
    }
    if body.%IsDefined("username") set c.Username = body.%Get("username")
    if body.%IsDefined("businessPartner") set c.BusinessPartner = body.%Get("businessPartner")
    if body.%Get("password") '= "" set c.Password = body.%Get("password")
    set sc = c.%Save()
    quit {"name": (id), "username": (c.Username), "hasPassword": (c.Password '= "")}
}

ClassMethod CredentialDelete(ns As %String, id As %String, Output sc As %Status) As %DynamicObject
{
    new $NAMESPACE
    quit:'##class(%ZHCMP.Portal.Interop.Util).Enter(ns, .sc) {}
    if '##class(Ens.Config.Credentials).%ExistsId(id) { set sc = $$$ERROR($$$GeneralError, "Credential not found: " _ id) quit {} }
    set sc = ##class(Ens.Config.Credentials).%DeleteId(id)
    quit {"deleted": (id)}
}

// ---- system default settings

ClassMethod DefaultSettings(ns As %String, Output sc As %Status) As %DynamicArray
{
    new $NAMESPACE
    set result = []
    quit:'##class(%ZHCMP.Portal.Interop.Util).Enter(ns, .sc) result
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT ID FROM Ens_Config.DefaultSettings ORDER BY ProductionName, ItemName, HostClassName, SettingName")
    while rs.%Next() {
        set d = ##class(Ens.Config.DefaultSettings).%OpenId(rs.%Get("ID"))
        do:$ISOBJECT(d) result.%Push(..DefRow(d))
    }
    quit result
}

ClassMethod DefRow(d) As %DynamicObject
{
    quit {
        "id": (d.%Id()), "production": (d.ProductionName), "item": (d.ItemName), "hostClass": (d.HostClassName),
        "setting": (d.SettingName), "value": (d.SettingValue), "description": (d.Description), "deployable": (''d.Deployable)
    }
}

/// id "" = create. body: production, item, hostClass (each "*" = any), setting, value, description, deployable.
ClassMethod DefaultSettingSave(ns As %String, id As %String, body As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    new $NAMESPACE
    quit:'##class(%ZHCMP.Portal.Interop.Util).Enter(ns, .sc) {}
    if id = "" {
        set d = ##class(Ens.Config.DefaultSettings).%New()
    } else {
        set d = ##class(Ens.Config.DefaultSettings).%OpenId(id)
        if '$ISOBJECT(d) { set sc = $$$ERROR($$$GeneralError, "Default setting not found: " _ id) quit {} }
    }
    if (id = "") && ($ZSTRIP(body.%Get("setting"), "<>W") = "") { set sc = $$$ERROR($$$GeneralError, "A setting name is required") quit {} }
    // the four key fields are never empty: "*" means "any"
    set d.ProductionName = $SELECT(body.%Get("production") = "": $SELECT(id = "": "*", 1: d.ProductionName), 1: body.%Get("production"))
    set d.ItemName = $SELECT(body.%Get("item") = "": $SELECT(id = "": "*", 1: d.ItemName), 1: body.%Get("item"))
    set d.HostClassName = $SELECT(body.%Get("hostClass") = "": $SELECT(id = "": "*", 1: d.HostClassName), 1: body.%Get("hostClass"))
    if body.%Get("setting") '= "" set d.SettingName = body.%Get("setting")
    if body.%IsDefined("value") set d.SettingValue = body.%Get("value")
    if body.%IsDefined("description") set d.Description = body.%Get("description")
    if body.%IsDefined("deployable") set d.Deployable = +body.%Get("deployable")
    set sc = d.%Save()
    quit:$$$ISERR(sc) {}
    try { do ##class(Ens.Config.DefaultSettings).UpdateProductionModFlags(d.ProductionName) } catch { }
    quit ..DefRow(d)
}

ClassMethod DefaultSettingDelete(ns As %String, id As %String, Output sc As %Status) As %DynamicObject
{
    new $NAMESPACE
    quit:'##class(%ZHCMP.Portal.Interop.Util).Enter(ns, .sc) {}
    set d = ##class(Ens.Config.DefaultSettings).%OpenId(id)
    if '$ISOBJECT(d) { set sc = $$$ERROR($$$GeneralError, "Default setting not found: " _ id) quit {} }
    set prod = d.ProductionName
    kill d
    set sc = ##class(Ens.Config.DefaultSettings).%DeleteId(id)
    try { do ##class(Ens.Config.DefaultSettings).UpdateProductionModFlags(prod) } catch { }
    quit {"deleted": (id)}
}

// ---- lookup tables

ClassMethod LookupTables(ns As %String, Output sc As %Status) As %DynamicArray
{
    new $NAMESPACE
    set result = []
    quit:'##class(%ZHCMP.Portal.Interop.Util).Enter(ns, .sc) result
    // IsSystemCreated exists only in newer releases (2026.x), not in 2025.3
    set hasSys = ##class(%Dictionary.CompiledMethod).%ExistsId("Ens.Util.LookupTable||IsSystemCreated")
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT TableName, COUNT(*) AS N FROM Ens_Util.LookupTable GROUP BY TableName ORDER BY TableName")
    while rs.%Next() {
        set t = rs.%Get("TableName")
        do result.%Push({"name": (t), "entries": (+rs.%Get("N")), "system": (hasSys && ''##class(Ens.Util.LookupTable).IsSystemCreated(t))})
    }
    quit result
}

/// Up to 5000 entries of the table, ordered by key.
ClassMethod LookupEntries(ns As %String, table As %String, Output sc As %Status) As %DynamicObject
{
    new $NAMESPACE
    quit:'##class(%ZHCMP.Portal.Interop.Util).Enter(ns, .sc) {}
    set rows = [], n = 0
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT TOP 5000 KeyName, DataValue FROM Ens_Util.LookupTable WHERE TableName = ? ORDER BY KeyName", table)
    while rs.%Next() { do rows.%Push({"key": (rs.%Get("KeyName")), "value": (rs.%Get("DataValue"))}) set n = n + 1 }
    if n = 0 { set sc = $$$ERROR($$$GeneralError, "Lookup table not found: " _ table) quit {} }
    quit {"table": (table), "entries": (rows), "truncated": (n >= 5000)}
}

/// Adds the entry or changes its value; a table exists as long as it has entries (so this also creates a table).
ClassMethod LookupSet(ns As %String, table As %String, key As %String, value As %String, Output sc As %Status) As %DynamicObject
{
    new $NAMESPACE
    quit:'##class(%ZHCMP.Portal.Interop.Util).Enter(ns, .sc) {}
    if (table = "") || (key = "") { set sc = $$$ERROR($$$GeneralError, "Table and key are required") quit {} }
    set id = table _ "||" _ key
    set e = ##class(Ens.Util.LookupTable).%OpenId(id)
    if '$ISOBJECT(e) {
        set e = ##class(Ens.Util.LookupTable).%New()
        set e.TableName = table, e.KeyName = key
    }
    set e.DataValue = value
    set sc = e.%Save()
    do:$$$ISOK(sc) ##class(Ens.Util.LookupTable).updateTimestamp(table)
    quit {"table": (table), "key": (key), "value": (value)}
}

ClassMethod LookupDelete(ns As %String, table As %String, key As %String, Output sc As %Status) As %DynamicObject
{
    new $NAMESPACE
    quit:'##class(%ZHCMP.Portal.Interop.Util).Enter(ns, .sc) {}
    if '##class(Ens.Util.LookupTable).%ExistsId(table _ "||" _ key) { set sc = $$$ERROR($$$GeneralError, "Lookup entry not found: " _ table _ " / " _ key) quit {} }
    set sc = ##class(Ens.Util.LookupTable).%DeleteId(table _ "||" _ key)
    do:$$$ISOK(sc) ##class(Ens.Util.LookupTable).updateTimestamp(table)
    quit {"deleted": (key)}
}

ClassMethod LookupDeleteTable(ns As %String, table As %String, Output sc As %Status) As %DynamicObject
{
    new $NAMESPACE
    quit:'##class(%ZHCMP.Portal.Interop.Util).Enter(ns, .sc) {}
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT COUNT(*) FROM Ens_Util.LookupTable WHERE TableName = ?", table)
    do rs.%Next()
    if 'rs.%GetData(1) { set sc = $$$ERROR($$$GeneralError, "Lookup table not found: " _ table) quit {} }
    set rs = ##class(%SQL.Statement).%ExecDirect(, "DELETE FROM Ens_Util.LookupTable WHERE TableName = ?", table)
    if rs.%SQLCODE < 0 { set sc = $$$ERROR($$$GeneralError, rs.%Message) quit {} }
    do ##class(Ens.Util.LookupTable).updateTimestamp(table)
    quit {"deleted": (table), "entries": (rs.%ROWCOUNT)}
}

/// The table as the XML the Management Portal exports (<lookupTable><entry table= key=>value</entry></lookupTable>), as text.
ClassMethod LookupExport(ns As %String, table As %String, Output sc As %Status) As %DynamicObject
{
    new $NAMESPACE
    quit:'##class(%ZHCMP.Portal.Interop.Util).Enter(ns, .sc) {}
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT COUNT(*) FROM Ens_Util.LookupTable WHERE TableName = ?", table)
    do rs.%Next()
    if 'rs.%GetData(1) { set sc = $$$ERROR($$$GeneralError, "Lookup table not found: " _ table) quit {} }
    set file = ##class(%File).TempFilename("xml")
    set sc = ##class(Ens.Util.LookupTable).%Export(file, table)
    set text = ""
    if $$$ISOK(sc) {
        set stream = ##class(%Stream.FileCharacter).%New()
        set stream.Filename = file
        set text = stream.Read(4000000)
    }
    do ##class(%File).Delete(file)
    quit:$$$ISERR(sc) {}
    quit {"table": (table), "xml": (text)}
}

/// Merges the entries of pasted XML into the tables it names (entries of the same key are overwritten). 4 MB at most.
ClassMethod LookupImport(ns As %String, xml As %String, Output sc As %Status) As %DynamicObject
{
    new $NAMESPACE
    quit:'##class(%ZHCMP.Portal.Interop.Util).Enter(ns, .sc) {}
    if $ZSTRIP(xml, "<>W") = "" { set sc = $$$ERROR($$$GeneralError, "Paste the lookup table XML to import") quit {} }
    set file = ##class(%File).TempFilename("xml")
    set stream = ##class(%Stream.FileCharacter).%New()
    set stream.Filename = file
    do stream.Write(xml)
    set sc = stream.%Save()
    kill stream
    if $$$ISOK(sc) {
        try { set sc = ##class(Ens.Util.LookupTable).%Import(file, "", .count) } catch e { set sc = e.AsStatus() }
    }
    do ##class(%File).Delete(file)
    quit:$$$ISERR(sc) {}
    quit {"imported": (+$GET(count))}
}

}
