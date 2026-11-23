/// BPL fixture for the HCMP BPL editor tests (not part of the production): receive, if on Seq, call FileOut, assign context.
Class HCMPDemo.BP Extends Ens.BusinessProcessBPL
{

/// BPL Definition
XData BPL [ XMLNamespace = "http://www.intersystems.com/bpl" ]
{
<process language='objectscript' request='HCMPDemo.Msg.Request' response='Ens.Response' height='2000' width='2000' >
<context>
<property name='Seen' type='%Integer' instantiate='0' />
<property name='Note' type='%String' initialexpression='"none"' instantiate='0' >
<parameters>
<parameter name='MAXLEN'  value='100' />
</parameters>
</property>
</context>
<sequence xend='200' yend='650' >
<if name='Seq big' condition='request.Seq&gt;1' xpos='200' ypos='250' xend='200' yend='500' >
<true>
<call name='To file' target='FileOut' async='1' xpos='200' ypos='400' >
<request type='HCMPDemo.Msg.Request' >
<assign property='callrequest.Text' value='request.Text' action='set' />
</request>
</call>
</true>
<false>
<assign name='Mark' property='context.Note' value='"small"' action='set' xpos='400' ypos='400' />
</false>
</if>
<assign name='Count' property='context.Seen' value='request.Seq' action='set' xpos='200' ypos='550' />
</sequence>
</process>
}

}
