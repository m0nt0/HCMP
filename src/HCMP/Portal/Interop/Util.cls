/// Interoperability (Ensemble engine) helpers shared by HCMP.Portal.Interop.*, doc/interop-inventory.md (M18 phase 1).
/// Every Interop method runs IN the selected namespace: the caller does `new $NAMESPACE` and then calls Enter, which checks the
/// licence (feature `interoperability`, %LMF bit 1) and that the namespace exists and is interoperability-enabled.
/// Errors that mean "no such namespace/production/message" contain the words "not found" (Dispatch turns them into 404),
/// the licence refusal contains "not licensed" (403).
Class HCMP.Portal.Interop.Util Extends %RegisteredObject
{

/// Same bit as HCMP.Portal.Licensing:Features "interoperability".
ClassMethod Licensed() As %Boolean
{
    quit ($SYSTEM.License.GetFeature(1) = 1)
}

/// Switches this process to namespace ns when it is a usable interoperability namespace. The CALLER must have done NEW $NAMESPACE.
ClassMethod Enter(ns As %String, Output sc As %Status) As %Boolean
{
    set sc = $$$OK
    if '..Licensed() {
        set sc = $$$ERROR($$$GeneralError, "Interoperability is not licensed on this instance (license feature: interoperability)")
        quit 0
    }
    if (ns = "") || '##class(%SYS.Namespace).Exists(ns) || '##class(%Library.EnsembleMgr).IsEnsembleNamespace(ns) {
        set sc = $$$ERROR($$$GeneralError, "Interoperability namespace not found: " _ ns)
        quit 0
    }
    set sc = ..EnsureMapped(ns)
    quit:$$$ISERR(sc) 0
    set $NAMESPACE = ns
    quit 1
}

/// The HCMP code lives in %SYS (IRISSYS); the Interop classes run IN the interoperability namespace and call each other there, so
/// the HCMP package and routines are mapped into that namespace (idempotent, done on first use; same kind of mapping that
/// EnableNamespace itself creates for ENSLIB). Must run while still in the caller's namespace.
ClassMethod EnsureMapped(ns As %String) As %Status
{
    new $NAMESPACE
    set $NAMESPACE = "%SYS", sc = $$$OK
    if '##class(Config.MapPackages).Exists(ns, "HCMP") {
        kill p
        set p("Database") = "IRISSYS"
        set sc = ##class(Config.MapPackages).Create(ns, "HCMP", .p)
    }
    if $$$ISOK(sc) && '##class(Config.MapRoutines).Exists(ns, "HCMP.*") {
        kill p
        set p("Database") = "IRISSYS"
        set sc = ##class(Config.MapRoutines).Create(ns, "HCMP.*", .p)
    }
    quit sc
}

/// Production class exists in the current namespace.
ClassMethod CheckProduction(name As %String, Output sc As %Status) As %Boolean
{
    set sc = $$$OK
    if (name = "") || '##class(%Dictionary.CompiledClass).%ExistsId(name) || '$CLASSMETHOD(name, "%IsA", "Ens.Production") {
        set sc = $$$ERROR($$$GeneralError, "Production not found: " _ name)
        quit 0
    }
    quit 1
}

/// Ensemble timestamps (UTC, "YYYY-MM-DD HH:MM:SS.fff") -> ISO 8601 with Z, which JS parses as UTC.
ClassMethod Iso(ts As %String) As %String
{
    quit:(ts = "") ""
    quit $TRANSLATE(ts, " ", "T") _ "Z"
}

/// ISO / datetime-local input -> the stored timestamp form; "" when it is not a timestamp (so it cannot reach the SQL).
ClassMethod Ts(in As %String) As %String
{
    set in = $TRANSLATE($ZSTRIP(in, "<>W"), "T", " ")
    if $EXTRACT(in, *) = "Z" set in = $EXTRACT(in, 1, *-1)
    quit:'$MATCH(in, "\d{4}-\d{2}-\d{2}( \d{2}:\d{2}(:\d{2}(\.\d+)?)?)?") ""
    quit in
}

/// Positive integer from user input, clamped.
ClassMethod Num(v, default As %Integer, min As %Integer, max As %Integer) As %Integer
{
    set v = $SELECT(v ? 1.N: +v, 1: default)
    quit $SELECT(v < min: min, v > max: max, 1: v)
}

/// Interoperability-enabled namespaces with their current production and its state.
ClassMethod Namespaces(Output sc As %Status) As %DynamicArray
{
    set sc = $$$OK, result = []
    if '..Licensed() {
        set sc = $$$ERROR($$$GeneralError, "Interoperability is not licensed on this instance (license feature: interoperability)")
        quit result
    }
    do ##class(%SYS.Namespace).ListAll(.list)
    set ns = ""
    for {
        set ns = $ORDER(list(ns))
        quit:(ns = "")
        continue:($EXTRACT(ns) = "^")
        continue:'##class(%Library.EnsembleMgr).IsEnsembleNamespace(ns)
        do result.%Push({"name": (ns), "production": (..CurrentProduction(ns, .state)), "state": (state)})
    }
    quit result
}

/// Namespaces that can still be enabled for interoperability (exist, local, not %SYS, not enabled yet).
ClassMethod Enableable() As %DynamicArray
{
    set result = []
    do ##class(%SYS.Namespace).ListAll(.list)
    set ns = ""
    for {
        set ns = $ORDER(list(ns)) quit:(ns = "")
        continue:(($EXTRACT(ns) = "^") || (ns = "%SYS") || ##class(%Library.EnsembleMgr).IsEnsembleNamespace(ns))
        do result.%Push(ns)
    }
    quit result
}

/// Enables interoperability in an existing namespace (%Library.EnsembleMgr:EnableNamespace, as the installer / Management
/// Portal do). %SYS can never be enabled: IRIS does not run productions there.
ClassMethod Enable(ns As %String, Output sc As %Status) As %DynamicObject
{
    set sc = $$$OK
    if '..Licensed() { set sc = $$$ERROR($$$GeneralError, "Interoperability is not licensed on this instance (license feature: interoperability)") quit {} }
    if (ns = "") || '##class(%SYS.Namespace).Exists(ns) { set sc = $$$ERROR($$$GeneralError, "Namespace not found: " _ ns) quit {} }
    set ns = $ZCONVERT(ns, "U")
    if ns = "%SYS" { set sc = $$$ERROR($$$GeneralError, "%SYS cannot be enabled for interoperability: IRIS does not run productions in %SYS") quit {} }
    quit:##class(%Library.EnsembleMgr).IsEnsembleNamespace(ns) {"namespace": (ns), "enabled": true, "already": true}
    // it writes progress to the current device even with pVerbose=0, which would corrupt the JSON reply
    set io = $IO, null = "/dev/null"
    open null:"WNS":1
    use null
    try { set sc = ##class(%Library.EnsembleMgr).EnableNamespace(ns, 0) } catch ex { set sc = ex.AsStatus() }
    use io
    close null
    quit:$$$ISERR(sc) {}
    do ##class(HCMP.Data.AuditLog).Record($USERNAME, "interop", "interoperability enabled in namespace " _ ns, ns)
    quit {"namespace": (ns), "enabled": true, "already": false}
}

/// The production the namespace is on (running one, else the last one) and its state text.
ClassMethod CurrentProduction(ns As %String, Output state As %String) As %String
{
    new $NAMESPACE
    set state = ""
    try {
        set $NAMESPACE = ns
        set sc = ##class(Ens.Director).GetProductionStatus(.name, .code, 1, 1)
        set state = $SELECT($$$ISOK(sc): ##class(Ens.Config.Production).ProductionStateToText(code, 0), 1: "")
    } catch e {
        set name = ""
    }
    quit $GET(name)
}

}
