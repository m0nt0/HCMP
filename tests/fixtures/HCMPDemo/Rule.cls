Class HCMPDemo.Rule Extends Ens.Rule.Definition
{

Parameter RuleAssistClass = "EnsLib.MsgRouter.RuleAssist";

XData RuleDefinition [ XMLNamespace = "http://www.intersystems.com/rules/1" ]
{
<ruleDefinition alias="" context="EnsLib.MsgRouter.RoutingEngine" production="HCMPDemo.Production">
<ruleSet name="" effectiveBegin="" effectiveEnd="">
<rule name="all" disabled="false">
<when condition="1">
<send transform="" target="FileOut"></send>
<return></return>
</when>
</rule>
</ruleSet>
</ruleDefinition>
}

}
