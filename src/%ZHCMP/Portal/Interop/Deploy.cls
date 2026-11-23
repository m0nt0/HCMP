/// Interoperability -> Deployment (M18 phase 4; EnsPortal.Deployment*). Export builds a deployment package with
/// Ens.Deployment.Utils:CreateExportPackageFromProjectList (the production's classes you choose, optionally the production class and
/// a settings document) and hands the XML back as text. Preview reads a pasted package (Ens.Deployment.Deploy:GetProjectContents) and says
/// what it would add / replace / change, without touching anything. Apply runs Ens.Deployment.Deploy:DeployCode with a rollback package and
/// returns the log and the ROLLBACK PACKAGE (deploy it again to undo). All files are temporary and deleted before the call returns, so nothing
/// persists beyond what the product itself records (Ens.Deployment.Invocations).
/// Errors that mean "no such production" contain "not found" (Dispatch -> 404).
Class %ZHCMP.Portal.Interop.Deploy Extends %RegisteredObject
{

/// Temp file with the given text, or "" on failure.
ClassMethod Put(text As %String) As %String [ Private ]
{
    set file = ##class(%File).TempFilename("xml")
    set s = ##class(%Stream.FileCharacter).%New()
    set s.Filename = file
    do s.Write(text)
    set sc = s.%Save()
    quit $SELECT($$$ISOK(sc): file, 1: "")
}

/// Whole text of a file; the file is deleted.
ClassMethod Take(file As %String) As %String [ Private ]
{
    quit:'##class(%File).Exists(file) ""
    set s = ##class(%Stream.FileCharacter).%New()
    set s.Filename = file
    set text = ""
    while 's.AtEnd { set text = text _ s.Read(32000) }
    kill s
    do ##class(%File).Delete(file)
    quit text
}

/// {xml, project, items:[...]} for the production and the chosen classes. body: production, classes[], productionClass (0/1),
/// settings (0/1), project, comments.
ClassMethod Export(ns As %String, body As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    new $NAMESPACE
    quit:'##class(%ZHCMP.Portal.Interop.Util).Enter(ns, .sc) {}
    set production = body.%Get("production")
    quit:'##class(%ZHCMP.Portal.Interop.Util).CheckProduction(production, .sc) {}
    set project = body.%Get("project")
    if project = "" set project = "HCMPDeploy"
    // the product builds a temporary project "EnsExportAPI_<name>_<timestamp>" whose name is limited to 64 characters
    if '$MATCH(project, "[A-Za-z0-9_.-]{1,30}") {
        set sc = $$$ERROR($$$GeneralError, "Invalid project name (1 to 30 letters, digits, _ . -)")
        quit {}
    }
    set items = []
    if body.%Get("productionClass") { set list(production _ ".CLS") = "" do items.%Push(production _ ".CLS") }
    if $ISOBJECT(body.classes) {
        set it = body.classes.%GetIterator()
        while it.%GetNext(, .c) {
            if $ISOBJECT(c) || '##class(%ZHCMP.Portal.Interop.Defs).ValidName(c) || '##class(%Dictionary.CompiledClass).%ExistsId(c) || ##class(%ZHCMP.Portal.Interop.Monitor).IsProduct(c) {
                set sc = $$$ERROR($$$GeneralError, "Class not found (or a product class): " _ $SELECT($ISOBJECT(c): "", 1: c))
                quit
            }
            set list(c _ ".CLS") = ""
            do items.%Push(c _ ".CLS")
        }
    }
    quit:$$$ISERR(sc) {}
    set ptd = ""
    if body.%Get("settings") {
        set prod = ##class(Ens.Config.Production).%OpenId(production)
        if $ISOBJECT(prod) {
            set sc = ##class(Ens.Deployment.Utils).CreatePTDFromProduction(prod, .ptd)
            quit:$$$ISERR(sc) {}
            set list(ptd _ ".PTD") = ""
            do items.%Push(ptd _ ".PTD")
        }
    }
    if '$DATA(list) {
        set sc = $$$ERROR($$$GeneralError, "Nothing to export: choose classes, the production class or the settings")
        quit {}
    }
    set file = ##class(%File).TempFilename("xml")
    set comments = body.%Get("comments")
    if $ISOBJECT(comments) set comments = ""
    set sc = ##class(Ens.Deployment.Utils).CreateExportPackageFromProjectList(project, .list, file, production, comments, +body.%Get("productionClass"))
    if ptd '= "" do ##class(Ens.Util.ProjectTextDocument).Delete(ptd _ ".PTD")
    set text = ..Take(file)
    quit:$$$ISERR(sc) {}
    quit {"xml": (text), "project": (project), "production": (production), "items": (items), "size": ($LENGTH(text))}
}

/// What a package contains and what deploying it here would do: {project, source:{...}, target:{...}, sameNamespace, production,
/// running, items:[{name, type, exists, action}]}. Nothing is changed.
ClassMethod Preview(ns As %String, body As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    new $NAMESPACE
    quit:'##class(%ZHCMP.Portal.Interop.Util).Enter(ns, .sc) {}
    set text = body.%Get("xml")
    if $ISOBJECT(text) || (text = "") {
        set sc = $$$ERROR($$$GeneralError, "Give the deployment package (XML text)")
        quit {}
    }
    set file = ..Put(text)
    if file = "" {
        set sc = $$$ERROR($$$GeneralError, "Cannot write the temporary package file")
        quit {}
    }
    set result = {}
    try {
        // the read-only first half of PreDeploymentTokenChecks (which itself insists on a rollback file)
        set sc = ##class(Ens.Deployment.Deploy).GeneratePackageXMLVDOC(file, .vd)
        if $$$ISOK(sc) set sc = ##class(Ens.Deployment.Deploy).GeneratePTDXMLVDOC(file, vd, "EnsExportNotes", .nv)
        if $$$ISOK(sc) && (nv.GetValueAt("/1/name()") = "Error") set sc = $$$ERROR($$$GeneralError, "Not a deployment package (the EnsExportNotes document is missing)")
        if $$$ISOK(sc) set sc = ##class(Ens.Deployment.Deploy).GetSourceInfo(nv, .si)
        if $$$ISOK(sc) set sc = ##class(Ens.Deployment.Deploy).GetTargetInfo(.ti)
        quit:$$$ISERR(sc)
        set tp = body.%Get("production")
        set sc = ##class(Ens.Deployment.Deploy).GetProjectContents(file, vd, .tp, .dd)
        quit:$$$ISERR(sc)
        set sc = ##class(Ens.Deployment.Deploy).RecordContentsInfoRelativeToTarget(file, vd, tp, .dd)
        quit:$$$ISERR(sc)
        set items = [], n = ""
        for {
            set n = $ORDER(dd("Items", n))
            quit:(n = "")
            set type = $GET(dd("Items", n, "Type"))
            continue:((type = "PRJ") || ($GET(dd("Items", n, "GeneralPTD")) = 1))
            set exists = ($GET(dd("Items", n, "ExistDate"), -1) '= -1)
            do items.%Push({"name": ($GET(dd("Items", n, "ExportName"), n)), "type": (type), "exists": (+exists),
                            "settings": (+$GET(dd("Items", n, "ItemIsSettings"))), "productionClass": (+$GET(dd("Items", n, "ItemIsProductionClass"))),
                            "action": ($SELECT(type = "PTD": "settings", exists: "replace", 1: "add"))})
        }
        set src = {}, tgt = {}, k = ""
        for {
            set k = $ORDER(si(k))
            quit:(k = "")
            do src.%Set(k, si(k))
        }
        for {
            set k = $ORDER(ti(k))
            quit:(k = "")
            do tgt.%Set(k, ti(k))
        }
        set running = 0
        try { set running = +##class(Ens.Director).IsProductionRunning(tp) } catch { }
        set result = {"source": (src), "target": (tgt), "production": (tp), "running": (running), "items": (items),
                      "sameNamespace": (+##class(Ens.Deployment.Deploy).CheckSourceAndTargetSame(.si, .ti))}
    } catch e {
        set sc = e.AsStatus()
    }
    do ##class(%File).Delete(file)
    quit result
}

/// Deploy the package (DeployCode with a rollback package). body: xml, production (target; default = the package's), allowSame (deploying into
/// the namespace the package came from, normally refused). Result {ok, error, log, rollbackXml}.
ClassMethod Apply(ns As %String, body As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    new $NAMESPACE
    quit:'##class(%ZHCMP.Portal.Interop.Util).Enter(ns, .sc) {}
    set text = body.%Get("xml"), tp = body.%Get("production")
    if $ISOBJECT(text) || (text = "") {
        set sc = $$$ERROR($$$GeneralError, "Give the deployment package (XML text)")
        quit {}
    }
    if (tp '= "") && '##class(%ZHCMP.Portal.Interop.Util).CheckProduction(tp, .sc) quit {}
    set file = ..Put(text)
    if file = "" {
        set sc = $$$ERROR($$$GeneralError, "Cannot write the temporary package file")
        quit {}
    }
    set sc = ##class(Ens.Deployment.Utils).GenerateFileNames(file, .rollback, .logFile, .report)
    set ok = 0, err = "", log = "", rtext = ""
    if $$$ISOK(sc) {
        // the deployment (class deletes, compiles) writes to the current device: send it to the null device, the log file has the story
        set old = $IO, null = $SELECT($ZVERSION [ "Windows": "NUL", 1: "/dev/null")
        open null:"NW"
        use null
        try {
            set dsc = ##class(Ens.Deployment.Deploy).DeployCode(file, tp, 1, rollback, "L", logFile, +body.%Get("allowSame"), 1)
            set ok = $$$ISOK(dsc)
            if 'ok set err = $SYSTEM.Status.GetErrorText(dsc)
        } catch e {
            set err = $SYSTEM.Status.GetErrorText(e.AsStatus())
        }
        use old
        close null
        set log = ..Take(logFile)
        set rtext = ..Take(rollback)
        do ##class(%File).Delete(report)
        // GenerateFileNames made <tmp>/<ns>/rollbacks and /logs next to the temp file; remove them again when empty
        for d = ##class(%File).GetDirectory(rollback), ##class(%File).GetDirectory(logFile) { do ##class(%File).RemoveDirectory(d) }
        do ##class(%File).RemoveDirectory(##class(%File).ParentDirectoryName(##class(%File).GetDirectory(rollback)))
    } else {
        set err = $SYSTEM.Status.GetErrorText(sc)
    }
    do ##class(%File).Delete(file)
    set sc = $$$OK
    quit {"ok": (+ok), "error": (err), "log": (log), "rollbackXml": (rtext)}
}

}
