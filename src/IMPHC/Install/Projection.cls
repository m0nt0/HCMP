/// Makes loading the single-XML installer the whole install: IRIS calls CreateProjection when this class is
/// compiled (after the classes it DependsOn), which runs IMPHC.Install.Setup. It does not fire for other classes'
/// compiles. DependsOn guarantees Setup's own dependencies are compiled first, whatever the load order.
Class IMPHC.Install.Projection Extends %Projection.AbstractProjection [ DependsOn = (IMPHC.Install, IMPHC.Data.Settings, IMPHC.Data.Node, IMPHC.Data.AuditLog, IMPHC.Util.Secrets) ]
{

Projection Setup As IMPHC.Install.Projection;

ClassMethod CreateProjection(cls As %String, ByRef params) As %Status
{
    quit ##class(IMPHC.Install).Setup(1)
}

}
