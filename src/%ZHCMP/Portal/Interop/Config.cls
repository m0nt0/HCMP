/// Interoperability -> production configuration EDITING (M18 phase 2): add / clone / remove items, edit item and production settings.
/// Same path as EnsPortal.ProductionConfig (Template.prodConfigSCPage:CallProductionUpdateAndSaveToClass): change the
/// Ens.Config.Production / Ens.Config.Item objects, %Save, then Production.SaveToClass() which rewrites the ProductionDefinition XData of
/// the production class, so the class and the engine's configuration stay consistent. Applying to a running production is a separate
/// "update" (Productions:Action). Not done: source-control hooks and the Management Portal's audit event (shortcut: no audit line).
Class %ZHCMP.Portal.Interop.Config Extends %RegisteredObject
{

/// Setting values that are overridable, per ValueList etc.: the editor metadata of one setting.
Parameter Bases = "service:Ens.BusinessService,process:Ens.BusinessProcess,operation:Ens.BusinessOperation";

/// Host classes that can be added as an item of the given type (service|process|operation). system=1 includes the product's own classes.
ClassMethod Classes(ns As %String, type As %String, system As %Boolean = 1, Output sc As %Status) As %DynamicArray
{
    new $NAMESPACE
    set result = []
    quit:'##class(%ZHCMP.Portal.Interop.Util).Enter(ns, .sc) result
    set super = ""
    for i = 1:1:3 { if $PIECE($PIECE(..#Bases, ",", i), ":") = type set super = $PIECE($PIECE(..#Bases, ",", i), ":", 2) }
    if super = "" {
        set sc = $$$ERROR($$$GeneralError, "Unknown item type (service, process or operation): " _ type)
        quit result
    }
    set statement = ##class(%SQL.Statement).%New()
    set sc = statement.%PrepareClassQuery("%Dictionary.ClassDefinition", "SubclassOf")
    quit:$$$ISERR(sc) result
    set rs = statement.%Execute(super)
    while rs.%Next() {
        set name = rs.%Get("Name")
        continue:('system && ##class(%ZHCMP.Portal.Interop.Monitor).IsProduct(name))
        set d = ##class(%Dictionary.CompiledClass).%OpenId(name)
        continue:('$ISOBJECT(d) || d.Abstract)
        do result.%Push({"name": (name), "description": (..Plain(d.Description, 160)), "adapter": (..Adapter(name))})
    }
    quit result
}

ClassMethod Adapter(class As %String) As %String
{
    set a = ""
    try { set a = $PARAMETER(class, "ADAPTER") } catch { }
    quit a
}

/// Description text (the class dictionary holds HTML) as one plain line.
ClassMethod Plain(text As %String, max As %Integer = 600) As %String
{
    quit:(text = "") ""
    set text = ##class(%Regex.Matcher).%New("<[^>]*>", $TRANSLATE(text, $CHAR(13, 10), "  ")).ReplaceAll(" ")
    quit $EXTRACT($ZSTRIP(text, "<=>W"), 1, max)
}

/// The item object by its name (exact) in the production; "" when there is none.
ClassMethod FindItem(prod, item As %String)
{
    for i = 1:1:prod.Items.Count() {
        set it = prod.Items.GetAt(i)
        quit:(it.Name = item)
        set it = ""
    }
    quit $GET(it)
}

/// Open the production (config object) after the namespace/production checks. The caller did NEW $NAMESPACE.
ClassMethod OpenProd(ns As %String, name As %String, Output sc As %Status)
{
    quit:'##class(%ZHCMP.Portal.Interop.Util).Enter(ns, .sc) ""
    quit:'##class(%ZHCMP.Portal.Interop.Util).CheckProduction(name, .sc) ""
    set prod = ##class(Ens.Config.Production).%OpenId(name, , .sc)
    quit prod
}

/// The save sequence of the portal. kind = InsertItem | RemoveItem | SaveItem | SaveProduction.
ClassMethod Persist(prod, item, kind As %String) As %Status
{
    if kind = "RemoveItem" {
        do prod.RemoveItem(item)
        set sc = prod.%Save()
    } elseif kind = "InsertItem" {
        do prod.Items.Insert(item)
        set sc = prod.%Save()
    } elseif kind = "SaveItem" {
        set sc = item.%Save()
    } else {
        set sc = prod.%Save()
    }
    quit:$$$ISERR(sc) sc
    quit prod.SaveToClass(item)
}

/// Settings of one host or adapter class (Ens EnumerateSettings) as editor metadata. target = Host | Adapter.
ClassMethod Meta(class As %String, target As %String, overrides As %DynamicObject, ByRef out As %DynamicArray)
{
    quit:(class = "")
    set rs = ##class(%ResultSet).%New()
    set rs.ClassName = class, rs.QueryName = "EnumerateSettings"
    quit:'rs.QueryIsValid()
    quit:$$$ISERR(rs.Execute())
    while rs.Next() {
        set n = rs.Data("Name")
        set has = overrides.%IsDefined(target _ "." _ n)
        do out.%Push({
            "target": (target), "name": (n), "label": (rs.Data("LocalizedName")), "category": (rs.Data("LocalizedCategory")),
            "description": (..Plain(rs.Data("Description"))), "type": (rs.Data("Type")), "default": (rs.Data("Default")),
            "min": (rs.Data("MINVAL")), "max": (rs.Data("MAXVAL")), "maxLen": (rs.Data("MAXLEN")),
            "valueList": (rs.Data("VALUELIST")), "displayList": (rs.Data("DISPLAYLIST")), "required": (+rs.Data("IsRequired")),
            "selector": (rs.Data("EditorContext")),
            "overridden": (has), "value": ($SELECT(has: overrides.%Get(target _ "." _ n), 1: rs.Data("Default")))
        })
    }
}

/// One item with everything the editor needs: core fields and the host/adapter settings with their metadata and current values.
ClassMethod Item(ns As %String, name As %String, item As %String, Output sc As %Status) As %DynamicObject
{
    new $NAMESPACE
    set prod = ..OpenProd(ns, name, .sc)
    quit:$$$ISERR(sc) {}
    set it = ..FindItem(prod, item)
    if '$ISOBJECT(it) {
        set sc = $$$ERROR($$$GeneralError, "Production item not found: " _ item)
        quit {}
    }
    set ov = {}
    for s = 1:1:it.Settings.Count() { set o = it.Settings.GetAt(s) do ov.%Set(o.Target _ "." _ o.Name, o.Value) }
    set settings = []
    do ..Meta(it.ClassName, "Host", ov, .settings)
    do ..Meta(it.AdapterClassName(), "Adapter", ov, .settings)
    quit {
        "name": (it.Name), "className": (it.ClassName), "adapterClass": (it.AdapterClassName()),
        "type": ($CASE(it.BusinessType(), 1: "service", 2: "process", 3: "operation", : "other")),
        "description": (..Plain(##class(%Dictionary.CompiledClass).%OpenId(it.ClassName).Description)),
        "enabled": (''it.Enabled), "poolSize": (it.PoolSize), "comment": (it.Comment), "category": (it.Category),
        "schedule": (it.Schedule), "logTraceEvents": (''it.LogTraceEvents), "foreground": (''it.Foreground),
        "settings": (settings)
    }
}

/// body: name, className, category, comment, enabled (default off), poolSize.
ClassMethod AddItem(ns As %String, name As %String, body As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    new $NAMESPACE
    set prod = ..OpenProd(ns, name, .sc)
    quit:$$$ISERR(sc) {}
    set iname = $ZSTRIP(body.%Get("name"), "<>W"), class = body.%Get("className")
    if iname = "" { set sc = $$$ERROR($$$GeneralError, "An item name is required") quit {} }
    if $ISOBJECT(..FindItem(prod, iname)) { set sc = $$$ERROR($$$GeneralError, "An item named " _ iname _ " already exists in " _ name) quit {} }
    if (class = "") || '##class(%Dictionary.CompiledClass).%ExistsId(class) || '$LISTFIND($LISTBUILD(1, 2, 3), +##class(Ens.Config.Item).GetBusinessType(class)) {
        set sc = $$$ERROR($$$GeneralError, "The class must be a business service, process or operation: " _ class)
        quit {}
    }
    set it = ##class(Ens.Config.Item).%New()
    set sc = it.CheckForIllegalCharacters(iname)
    quit:$$$ISERR(sc) {}
    set it.Name = iname, it.ClassName = class, it.Category = body.%Get("category"), it.Comment = body.%Get("comment")
    set it.Enabled = +body.%Get("enabled")
    if body.%IsDefined("poolSize") set it.PoolSize = +body.%Get("poolSize")
    set sc = ..Persist(prod, it, "InsertItem")
    quit {"name": (iname), "className": (class)}
}

/// New item named newName with the settings of item; it starts disabled (as in the portal).
ClassMethod Clone(ns As %String, name As %String, item As %String, newName As %String, Output sc As %Status) As %DynamicObject
{
    new $NAMESPACE
    set prod = ..OpenProd(ns, name, .sc)
    quit:$$$ISERR(sc) {}
    set it = ..FindItem(prod, item)
    if '$ISOBJECT(it) { set sc = $$$ERROR($$$GeneralError, "Production item not found: " _ item) quit {} }
    set newName = $ZSTRIP(newName, "<>W")
    if newName = "" { set sc = $$$ERROR($$$GeneralError, "A name for the copy is required") quit {} }
    if $ISOBJECT(..FindItem(prod, newName)) { set sc = $$$ERROR($$$GeneralError, "An item named " _ newName _ " already exists in " _ name) quit {} }
    set copy = it.%ConstructClone(1)
    if '$ISOBJECT(copy) { set sc = $$$ERROR($$$GeneralError, "Could not copy " _ item) quit {} }
    set sc = copy.CheckForIllegalCharacters(newName)
    quit:$$$ISERR(sc) {}
    set copy.Name = newName, copy.Enabled = 0
    if (copy.BusinessType() = 2) && (copy.PoolSize = 0) set copy.PoolSize = 1
    set sc = ..Persist(prod, copy, "InsertItem")
    quit {"name": (newName), "clonedFrom": (item)}
}

ClassMethod Remove(ns As %String, name As %String, item As %String, Output sc As %Status) As %DynamicObject
{
    new $NAMESPACE
    set prod = ..OpenProd(ns, name, .sc)
    quit:$$$ISERR(sc) {}
    set it = ..FindItem(prod, item)
    if '$ISOBJECT(it) { set sc = $$$ERROR($$$GeneralError, "Production item not found: " _ item) quit {} }
    set sc = ..Persist(prod, it, "RemoveItem")
    quit {"removed": (item)}
}

/// Validates one setting value against its metadata row; "" when fine, else the reason.
ClassMethod CheckValue(m As %DynamicObject, v As %String) As %String
{
    quit:(v = "") ""
    set t = m.type
    if (t [ "Boolean") && ((v '= 0) && (v '= 1)) quit "must be 0 or 1"
    if ((t [ "Numeric") || (t [ "Integer") || (t [ "Float")) {
        quit:'$ISVALIDNUM(v) "must be a number"
        quit:((m.min '= "") && (v < m.min)) "must be at least " _ m.min
        quit:((m.max '= "") && (v > m.max)) "must be at most " _ m.max
    }
    if (m.valueList '= "") && '$LISTFIND($LISTFROMSTRING(m.valueList, $EXTRACT(m.valueList)), v) quit "must be one of " _ m.valueList
    if (m.maxLen '= "") && ($LENGTH(v) > m.maxLen) quit "is longer than " _ m.maxLen _ " characters"
    quit ""
}

/// body: any of enabled, poolSize, comment, category, schedule, logTraceEvents, foreground; settings = [{target, name, value}]
/// (a setting with value "" drops the override: the class default applies again).
ClassMethod UpdateItem(ns As %String, name As %String, item As %String, body As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    new $NAMESPACE
    set prod = ..OpenProd(ns, name, .sc)
    quit:$$$ISERR(sc) {}
    set it = ..FindItem(prod, item)
    if '$ISOBJECT(it) { set sc = $$$ERROR($$$GeneralError, "Production item not found: " _ item) quit {} }
    // validate everything before touching the object
    set meta = [], ov = {}
    do ..Meta(it.ClassName, "Host", ov, .meta)
    do ..Meta(it.AdapterClassName(), "Adapter", ov, .meta)
    kill known
    set it2 = meta.%GetIterator()
    while it2.%GetNext(, .m) { set known(m.target, m.name) = m.%ToJSON() }
    set list = body.%Get("settings")
    if $ISOBJECT(list) {
        set i2 = list.%GetIterator()
        while i2.%GetNext(, .s) {
            if '$DATA(known(s.target, s.name)) {
                set sc = $$$ERROR($$$GeneralError, "Unknown " _ s.target _ " setting for " _ it.ClassName _ ": " _ s.name)
                quit
            }
            set why = ..CheckValue({}.%FromJSON(known(s.target, s.name)), s.value)
            if why '= "" { set sc = $$$ERROR($$$GeneralError, "Setting " _ s.name _ " " _ why) quit }
        }
    }
    quit:$$$ISERR(sc) {}
    if body.%IsDefined("poolSize") {
        if (body.%Get("poolSize") '? 1.N) { set sc = $$$ERROR($$$GeneralError, "Pool size must be a whole number") quit {} }
        set it.PoolSize = body.%Get("poolSize")
    }
    if body.%IsDefined("enabled") set it.Enabled = +body.%Get("enabled")
    if body.%IsDefined("logTraceEvents") set it.LogTraceEvents = +body.%Get("logTraceEvents")
    if body.%IsDefined("foreground") set it.Foreground = +body.%Get("foreground")
    if body.%IsDefined("comment") set it.Comment = body.%Get("comment")
    if body.%IsDefined("category") set it.Category = body.%Get("category")
    if body.%IsDefined("schedule") set it.Schedule = body.%Get("schedule")
    if $ISOBJECT(list) {
        set i2 = list.%GetIterator()
        while i2.%GetNext(, .s) {
            set at = 0
            for k = 1:1:it.Settings.Count() {
                set o = it.Settings.GetAt(k)
                if (o.Target = s.target) && (o.Name = s.name) set at = k quit
            }
            if s.value = "" {
                do:at it.Settings.RemoveAt(at)
            } elseif at {
                set o = it.Settings.GetAt(at), o.Value = s.value
            } else {
                set o = ##class(Ens.Config.Setting).%New()
                set o.Target = s.target, o.Name = s.name, o.Value = s.value
                do it.Settings.Insert(o)
            }
        }
    }
    set sc = ..Persist(prod, it, "SaveItem")
    quit {"name": (item), "saved": 1}
}

/// Production-level settings: core fields + the production class' own settings (Target "Production").
ClassMethod ProductionSettings(ns As %String, name As %String, Output sc As %Status) As %DynamicObject
{
    new $NAMESPACE
    set prod = ..OpenProd(ns, name, .sc)
    quit:$$$ISERR(sc) {}
    set ov = {}
    for s = 1:1:prod.Settings.Count() { set o = prod.Settings.GetAt(s) do ov.%Set(o.Target _ "." _ o.Name, o.Value) }
    set settings = []
    do ..Meta(name, "Production", ov, .settings)
    quit {
        "name": (name), "description": (prod.Description), "actorPoolSize": (prod.ActorPoolSize),
        "testingEnabled": (''prod.TestingEnabled), "logGeneralTraceEvents": (''prod.LogGeneralTraceEvents), "settings": (settings)
    }
}

/// body: description, actorPoolSize, testingEnabled, logGeneralTraceEvents, settings = [{name, value}] (target Production).
ClassMethod UpdateProductionSettings(ns As %String, name As %String, body As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    new $NAMESPACE
    set prod = ..OpenProd(ns, name, .sc)
    quit:$$$ISERR(sc) {}
    set meta = [], ov = {}
    do ..Meta(name, "Production", ov, .meta)
    kill known
    set it2 = meta.%GetIterator()
    while it2.%GetNext(, .m) { set known(m.name) = m.%ToJSON() }
    set list = body.%Get("settings")
    if $ISOBJECT(list) {
        set i2 = list.%GetIterator()
        while i2.%GetNext(, .s) {
            if '$DATA(known(s.name)) { set sc = $$$ERROR($$$GeneralError, "Unknown production setting: " _ s.name) quit }
            set why = ..CheckValue({}.%FromJSON(known(s.name)), s.value)
            if why '= "" { set sc = $$$ERROR($$$GeneralError, "Setting " _ s.name _ " " _ why) quit }
        }
    }
    quit:$$$ISERR(sc) {}
    if body.%IsDefined("actorPoolSize") {
        if (body.%Get("actorPoolSize") '? 1.N) { set sc = $$$ERROR($$$GeneralError, "Actor pool size must be a whole number") quit {} }
        set prod.ActorPoolSize = body.%Get("actorPoolSize")
    }
    if body.%IsDefined("description") set prod.Description = body.%Get("description")
    if body.%IsDefined("testingEnabled") set prod.TestingEnabled = +body.%Get("testingEnabled")
    if body.%IsDefined("logGeneralTraceEvents") set prod.LogGeneralTraceEvents = +body.%Get("logGeneralTraceEvents")
    if $ISOBJECT(list) {
        set i2 = list.%GetIterator()
        while i2.%GetNext(, .s) {
            set at = 0
            for k = 1:1:prod.Settings.Count() {
                set o = prod.Settings.GetAt(k)
                if (o.Target = "Production") && (o.Name = s.name) set at = k quit
            }
            if s.value = "" {
                do:at prod.Settings.RemoveAt(at)
            } elseif at {
                set o = prod.Settings.GetAt(at), o.Value = s.value
            } else {
                set o = ##class(Ens.Config.Setting).%New()
                set o.Target = "Production", o.Name = s.name, o.Value = s.value
                do prod.Settings.Insert(o)
            }
        }
    }
    set sc = ..Persist(prod, "", "SaveProduction")
    quit {"name": (name), "saved": 1}
}

}
