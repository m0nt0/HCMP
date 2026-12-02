/// System Administration → Configurations → Machine Learning Configurations (portal ML.Configurations /
/// ML.Configuration). Same calls as those pages (confirmed live): list = %SQL.Manager.Catalog:
/// MLConfigurationsFull, create = <Type>.Configuration:%Create, edit = %SQLAlter, delete = %Remove,
/// system default = %GetSystemDefault/%SetSystemDefault. The DataRobot apiToken is write-only (never
/// returned; blank on edit keeps the stored one). Confirmed live: the Using clause must be empty or
/// valid provider JSON ("Parsing error" otherwise), and the default config cannot be removed.
Class %ZHCMP.Portal.MLConfigs Extends %RegisteredObject
{

ClassMethod List() As %DynamicArray
{
    set result = []
    set stmt = ##class(%SQL.Statement).%New()
    quit:$$$ISERR(stmt.%PrepareClassQuery("%SQL.Manager.Catalog", "MLConfigurationsFull")) result
    set rs = stmt.%Execute("")
    set default = ##class(%SYS.ML.Configuration).%GetSystemDefault()
    while rs.%Next() {
        do result.%Push({"name": (rs.%Get("NAME")), "type": (rs.%Get("TYPE")), "description": (rs.%Get("DESCRIPTION")),
            "owner": (rs.%Get("OWNER")), "using": (rs.%Get("USING")), "isDefault": (rs.%Get("NAME") = default)})
    }
    quit result
}

ClassMethod Get(name As %String, Output sc As %Status) As %DynamicObject
{
    set o = ##class(%SYS.ML.Configuration).NameIndexOpen(name, , .sc)
    quit:'$ISOBJECT(o) {}
    set result = {"name": (o.Name), "type": ($CASE(o.Type, 0: "AutoML", 1: "H2O", 2: "DataRobot", 3: "PMML", : o.Type)),
        "description": (o.Description), "using": (o.Using), "owner": (o.Owner)}
    if o.Type = 1 do result.%Set("javaTlsConfigFile", ##class(%ZHCMP.Util.Compat).Prop(o, "javaTlsConfigFile"))
    if o.Type = 2 {
        do result.%Set("url", o.url)
        do result.%Set("apiTokenSet", o.apiToken '= "", "boolean")
    }
    quit result
}

/// payload: name, type (AutoML|H2O|DataRobot|PMML), description, using, owner, javaTlsConfigFile (H2O),
/// url + apiToken (DataRobot).
ClassMethod Create(payload As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    set name = payload.name
    set type = payload.type
    if $LISTFIND($LISTFROMSTRING("AutoML,H2O,DataRobot,PMML"), type) = 0 {
        set sc = $$$ERROR($$$GeneralError, "type must be AutoML, H2O, DataRobot or PMML")
        quit {"name": (name), "ok": 0}
    }
    set class = "%SYS.ML." _ type _ ".Configuration"
    if (type = "H2O") && ..HasJavaTls() {
        set sc = $CLASSMETHOD(class, "%Create", name, payload.description, payload.using, payload.owner, payload.javaTlsConfigFile)
    } elseif type = "DataRobot" {
        set sc = $CLASSMETHOD(class, "%Create", name, payload.description, payload.using, payload.owner, payload.url, payload.apiToken)
    } else {
        set sc = $CLASSMETHOD(class, "%Create", name, payload.description, payload.using, payload.owner)
    }
    quit {"name": (name), "ok": ($$$ISOK(sc))}
}

/// The H2O javaTlsConfigFile argument exists from 2025.1 (2024.1's %Create/%SQLAlter have no such parameter).
ClassMethod HasJavaTls() As %Boolean [ Private ]
{
    quit ##class(%Dictionary.CompiledMethod).%OpenId("%SYS.ML.Configuration||%SQLAlter").FormalSpec [ "javaTlsConfigFile"
}

/// The type is taken from the stored configuration (it cannot change here).
ClassMethod Modify(name As %String, payload As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    set o = ##class(%SYS.ML.Configuration).NameIndexOpen(name, , .sc)
    quit:'$ISOBJECT(o) {"name": (name), "ok": 0}
    set type = $CASE(o.Type, 0: "AutoML", 1: "H2O", 2: "DataRobot", : "PMML")
    set description = $S(payload.description '= "": payload.description, 1: o.Description)
    set using = $S(payload.using '= "": payload.using, 1: o.Using)
    if type = "H2O" set javaTlsConfigFile = $S(payload.%IsDefined("javaTlsConfigFile"): payload.javaTlsConfigFile, 1: ##class(%ZHCMP.Util.Compat).Prop(o, "javaTlsConfigFile"))
    if type = "DataRobot" {
        set url = $S(payload.url '= "": payload.url, 1: o.url)
        set apiToken = $S(payload.apiToken '= "": payload.apiToken, 1: o.apiToken)
    }
    if payload.owner '= "" set owner = payload.owner
    kill o
    if ..HasJavaTls() {
        set SQLCODE = ##class(%SYS.ML.Configuration).%SQLAlter(name, type, description, using, .javaTlsConfigFile, .url, .apiToken, .owner, .%msg)
    } else {
        set SQLCODE = ##class(%SYS.ML.Configuration).%SQLAlter(name, type, description, using, .url, .apiToken, .owner, .%msg)
    }
    set sc = $$$OK
    if SQLCODE < 0 { set sc = $$$ERROR($$$SQLError, SQLCODE, $GET(%msg)) }
    quit {"name": (name), "ok": (SQLCODE >= 0)}
}

ClassMethod Delete(name As %String, Output sc As %Status) As %DynamicObject
{
    set sc = ##class(%SYS.ML.Configuration).%Remove(name)
    quit {"name": (name), "ok": ($$$ISOK(sc))}
}

ClassMethod SetDefault(name As %String, Output sc As %Status) As %DynamicObject
{
    set sc = ##class(%SYS.ML.Configuration).%SetSystemDefault(name)
    quit {"name": (name), "ok": ($$$ISOK(sc))}
}

}
