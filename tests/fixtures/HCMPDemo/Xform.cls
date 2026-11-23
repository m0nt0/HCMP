Class HCMPDemo.Xform Extends Ens.DataTransformDTL [ DependsOn = HCMPDemo.Msg.Request ]
{

Parameter IGNOREMISSINGSOURCE = 1;

Parameter REPORTERRORS = 1;

Parameter TREATEMPTYREPEATINGFIELDASNULL = 0;

XData DTL [ XMLNamespace = "http://www.intersystems.com/dtl" ]
{
<transform sourceClass='HCMPDemo.Msg.Request' targetClass='HCMPDemo.Msg.Request' create='new' language='objectscript' >
<assign value='source.Text' property='target.Text' action='set' />
<assign value='source.Seq' property='target.Seq' action='set' />
</transform>
}

}
