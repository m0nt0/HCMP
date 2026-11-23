/// Conversion between %DynamicObject (REST payloads) and the legacy arrays the Security.*/
/// Config.* CreateOne/ModifyOne/Get APIs use. Confirmed live in Phase 2 that CreateOne's array
/// keys match each class's Create() formal parameter names exactly (e.g. Properties("Name"),
/// Properties("Password"), Properties("Roles") for Security.Users).
Class %ZHCMP.Util.Json Extends %RegisteredObject
{

ClassMethod ObjectToArray(payload As %DynamicObject, Output props) As %Status
{
    kill props
    set iter = payload.%GetIterator()
    while iter.%GetNext(.key, .value) {
        set props(key) = value
    }
    quit $$$OK
}

ClassMethod ArrayToObject(ByRef props) As %DynamicObject
{
    set obj = {}
    set key = ""
    for {
        set key = $ORDER(props(key))
        quit:key=""
        do obj.%Set(key, props(key))
    }
    quit obj
}

}
