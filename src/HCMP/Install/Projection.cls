/// Makes loading the single-XML installer the whole install: IRIS calls CreateProjection when this class is
/// compiled (after the classes it DependsOn), which runs HCMP.Install.Setup. It does not fire for other classes'
/// compiles. DependsOn guarantees Setup's own dependencies are compiled first, whatever the load order.
Class HCMP.Install.Projection Extends %Projection.AbstractProjection [ DependsOn = (HCMP.Install, HCMP.Data.Settings, HCMP.Data.Node, HCMP.Data.AuditLog, HCMP.Util.Secrets) ]
{

Projection Setup As HCMP.Install.Projection;

ClassMethod CreateProjection(cls As %String, ByRef params) As %Status
{
    quit ##class(HCMP.Install).Setup(1)
}

}
