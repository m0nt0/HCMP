/// Bootstrap of HCMP, the ONLY class in dist/HCMP.xml (scripts/build-installer.sh). HCMP itself lives in package %ZHCMP, stored in the
/// database HCMP and visible from every namespace through three mappings in the pseudo-namespace %ALL. Loading a %ZHCMP class before
/// those mappings exist would write it into IRISSYS, so this class (package HCMPBoot is NOT mapped, its routines do not match %ZHCMP*)
/// creates them first. It may be loaded in any namespace (%SYS or e.g. USER): it works there and switches to %SYS itself. Compiling it (do $SYSTEM.OBJ.Load("HCMP.xml","ck"), or Atelier action/compile) runs CreateProjection:
///   1. EnsureInfra: database HCMP (mgr/hcmp, resource %DB_HCMP), namespace HCMP, %ALL + its 3 mappings (idempotent)
///   2. keeps the text of this class (without the payload) in ^%ZHCMP.Boot for HCMP's remote install
///   3. a helper process (a compile cannot be nested) loads + compiles the %ZHCMP export carried in XData Payload (base64 lines; it
///      lands in the database HCMP) and runs %ZHCMP.Install:Setup; this compile waits for it
///   4. a background job deletes this class again, so IRISSYS holds nothing of HCMP.
/// With an empty payload (the repo copy, scripts/load.sh) only steps 1, 2 and 4 happen.
/// Under IPM (module.xml) this class is also the module's InstallerClass: it is compiled from preload/ before %ZHCMP is loaded,
/// stays (step 4 is skipped) and IPM calls OnConfigureComponent (install, upgrade: Setup) and OnUnconfigureComponent (uninstall).
Class HCMPBoot.Install Extends %Projection.AbstractProjection
{

Projection Boot As HCMPBoot.Install;

/// Database/namespace name, and the resource guarding the database.
Parameter Name = "HCMP";

Parameter Resource = "%DB_HCMP";

ClassMethod CreateProjection(cls As %String, ByRef params) As %Status
{
    quit ..Run()
}

ClassMethod Run() As %Status
{
    // the namespace this class was loaded into: %SYS, or any other (USER...) when the XML or zpm is run from there
    set ns = $namespace
    set sc = ..EnsureInfra()
    quit:$$$ISERR(sc) sc
    // (the class definition is not visible to another process while this load is uncommitted: decode the payload here)
    set sc = ..DecodePayload(.tmp)
    quit:$$$ISERR(sc) sc
    do ..StoreTemplate(ns)
    if tmp '= "" {
        // The rest runs in a separate process: classes cannot be compiled from inside this compile (they would only be queued).
        // We wait for it, so the load/compile reports its result. Started from ns, where this class exists.
        kill ^IRIS.Temp.HCMPBoot
        job ..Phase2(tmp)::10
        if '$test quit $$$ERROR($$$GeneralError, "Could not start the HCMP installation job")
        for i = 1:1:3600 { quit:$data(^IRIS.Temp.HCMPBoot("sc"))  hang 0.5 }
        if '$data(^IRIS.Temp.HCMPBoot("sc")) quit $$$ERROR($$$GeneralError, "The HCMP installation job did not finish in 30 minutes")
        set sc = ^IRIS.Temp.HCMPBoot("sc")
        kill ^IRIS.Temp.HCMPBoot
    }
    // this compile is still in progress: another job waits for it to end, then deletes this class
    // under IPM this class is the module's InstallerClass and must stay: IPM deletes it on uninstall
    if $$$ISOK(sc), '..UnderIPM() { job ..Cleanup(ns)::5 }
    quit sc
}

/// The installation proper, in its own process: load + compile the payload (lands in the database HCMP), Setup, keep the template.
ClassMethod Phase2(tmp As %String)
{
    set $namespace = "%SYS"
    try {
        set sc = $$$OK
        if tmp '= "" {
            set sc = $SYSTEM.OBJ.Load(tmp, "ck")
            do ##class(%File).Delete(tmp)
            if $$$ISOK(sc) { set sc = $classmethod("%ZHCMP.Install", "Setup", 0) }
        }
    } catch ex {
        set sc = ex.AsStatus()
    }
    set ^IRIS.Temp.HCMPBoot("sc") = sc
}

/// Database HCMP, namespace HCMP, %ALL with global %ZHCMP*, package %ZHCMP, routines %ZHCMP* -> HCMP. Never touches anything else.
ClassMethod EnsureInfra() As %Status
{
    new $namespace
    set $namespace = "%SYS"
    set sc = $$$OK, name = ..#Name, res = ..#Resource
    try {
        set dir = ##class(%File).NormalizeDirectory("hcmp", $SYSTEM.Util.ManagerDirectory())
        if '##class(Config.Databases).Exists(name) {
            if '##class(Security.Resources).Exists(res) { set sc = ##class(Security.Resources).Create(res, "HCMP database", "") }
            if $$$ISOK(sc), '##class(%File).DirectoryExists(dir), '##class(%File).CreateDirectoryChain(dir) { set sc = $$$ERROR($$$GeneralError, "Cannot create " _ dir) }
            if $$$ISOK(sc), '##class(%File).Exists(dir _ "IRIS.DAT") { set sc = ##class(SYS.Database).CreateDatabase(dir, , , , res) }
            if $$$ISOK(sc) {
                kill p
                set p("Directory") = dir, p("ResourceName") = res
                set sc = ##class(Config.Databases).Create(name, .p)
            }
        }
        if $$$ISOK(sc), '##class(Config.Namespaces).Exists(name) {
            kill p
            set p("Globals") = name, p("Routines") = name
            set sc = ##class(Config.Namespaces).Create(name, .p)
        }
        set created = 0
        if $$$ISOK(sc), '##class(Config.Namespaces).Exists("%ALL") {
            kill p
            set p("Globals") = name, p("Routines") = name
            set sc = ##class(Config.Namespaces).Create("%ALL", .p)
            set created = 1
        }
        kill p
        set p("Database") = name
        if $$$ISOK(sc), '##class(Config.MapGlobals).Exists("%ALL", "%ZHCMP*") { set sc = ##class(Config.MapGlobals).Create("%ALL", "%ZHCMP*", .p) }
        if $$$ISOK(sc), '##class(Config.MapPackages).Exists("%ALL", "%ZHCMP") { set sc = ##class(Config.MapPackages).Create("%ALL", "%ZHCMP", .p) }
        if $$$ISOK(sc), '##class(Config.MapRoutines).Exists("%ALL", "%ZHCMP*") { set sc = ##class(Config.MapRoutines).Create("%ALL", "%ZHCMP*", .p) }
        // record that HCMP made %ALL (Uninstall then removes it again); extended reference: this process may not see the new mappings yet
        if $$$ISOK(sc), created { set @("^|""^^" _ dir _ """|%ZHCMP.Install(""allCreated"")") = 1 }
    } catch ex {
        set sc = ex.AsStatus()
    }
    quit sc
}

/// Decodes XData Payload into a temp file (tmp = "" when the payload is empty).
ClassMethod DecodePayload(Output tmp As %String) As %Status
{
    set tmp = "", sc = $$$OK
    set xd = ##class(%Dictionary.XDataDefinition).%OpenId($classname() _ "||Payload")
    quit:'$isobject(xd) sc
    set file = ##class(%File).TempFilename("xml"), out = ##class(%Stream.FileBinary).%New()
    set sc = out.LinkToFile(file)
    set data = xd.Data, had = 0
    do data.Rewind()
    while $$$ISOK(sc) && 'data.AtEnd {
        set line = $zstrip(data.ReadLine(), "<>W")
        if line '= "" { set had = 1, sc = out.Write($SYSTEM.Encryption.Base64Decode(line)) }
    }
    if $$$ISOK(sc) { set sc = out.%Save() }
    kill out
    if $$$ISOK(sc), had { set tmp = file } else { do ##class(%File).Delete(file) }
    quit sc
}

/// Text of this class up to XData Payload -> ^%ZHCMP.Boot; %ZHCMP.Install.Boot rebuilds the full class from it for the remote install.
ClassMethod StoreTemplate(ns As %String)
{
    set sc = ##class(%Compiler.UDL.TextServices).GetTextAsStream(ns, $classname(), .stream)
    new $namespace
    set $namespace = "%SYS"
    quit:$$$ISERR(sc)
    kill ^%ZHCMP.Boot
    do stream.Rewind()
    while 'stream.AtEnd {
        set line = stream.ReadLine()
        quit:($extract(line, 1, 13) = "XData Payload")
        set ^%ZHCMP.Boot($increment(^%ZHCMP.Boot)) = line
    }
}

/// 1 when this code runs inside an IPM (zpm) lifecycle phase.
ClassMethod UnderIPM() As %Boolean
{
    for i = $stack(-1):-1:1 { return:($stack(i, "PLACE") [ "%IPM.") 1 }
    quit 0
}

/// IPM hook (Activate phase, install and upgrade): web applications, roles, resources, files.
ClassMethod OnConfigureComponent(pNamespace As %String, pVerbose As %Boolean = 0, ByRef pVars) As %Status
{
    quit $classmethod("%ZHCMP.Install", "Setup", pVerbose)
}

/// IPM hook (zpm "uninstall hcmp"): removes what Setup and EnsureInfra created; with -purge also mgr/hcmp/ and the node key.
ClassMethod OnUnconfigureComponent(pNamespace As %String, pVerbose As %Boolean = 0, pPurge As %Boolean = 0, ByRef pVars) As %Status
{
    quit:'##class(%Dictionary.CompiledClass).%ExistsId("%ZHCMP.Install") $$$OK
    // zpm "uninstall hcmp -purge" sets pVars("Purge"); IPM itself only passes pParams("Configure","Purge") as pPurge
    quit $classmethod("%ZHCMP.Install", "Uninstall", ''pPurge || ''$get(pVars("Purge")))
}

ClassMethod OnInstallComponent(args...) As %Status
{
    quit $$$OK
}

ClassMethod OnUnInstallComponent(args...) As %Status
{
    quit $$$OK
}

/// Background job: deletes this class (and its routines) once the compile that started it is over.
ClassMethod Cleanup(ns As %String)
{
    set $namespace = ns
    for i = 1:1:60 {
        hang 3
        set sc = $SYSTEM.OBJ.Delete($classname() _ ".CLS", "-d")
        quit:'##class(%Dictionary.ClassDefinition).%ExistsId($classname())
    }
}

XData Payload [ MimeType = text/plain ]
{
}

}
