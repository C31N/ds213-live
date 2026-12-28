[CmdletBinding()]
param([string]$Source=(Join-Path $PSScriptRoot '../DS213-Analyse.ps1'))
$ErrorActionPreference='Stop'
$tokens=$null;$errors=$null;$ast=[System.Management.Automation.Language.Parser]::ParseFile($Source,[ref]$tokens,[ref]$errors);if($errors.Count){throw 'Source syntax'}
$fn=@($ast.FindAll({param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq 'Present'},$true));if($fn.Count -ne 1){throw 'Present missing'}
# Exact actual presentation function, no WPF: UI controls and normalizer are inert test doubles.
. ([scriptblock]::Create($fn[0].Extent.Text))
function ConvertTo-Ds213Recording {param($Data) $Data}
function Set-Reference {param($ref)}
$ui=@{};foreach($n in 'DecodeResults','DecodePanel','CursorA','CursorB','SaveCsv','ZoomIn','ZoomOut','OpenRef','Metadata','Status'){$ui[$n]=[pscustomobject]@{Text='';IsExpanded=$false;Maximum=0;Value=0;IsEnabled=$false}}
foreach($count in 16,23,239,240,353,357,359){
 $data=[pscustomobject]@{Count=$count;Origin='device-window';Publication=123;TimebaseIndex=12};Present $data
 if($ui.Metadata.Text -notmatch 'veroeffentlichter Messblock' -or $ui.Metadata.Text -notmatch "$count Samples je Kanal" -or $ui.Metadata.Text -notmatch 'Block 123'){throw "Missing accurate published label for $count; actual: $($ui.Metadata.Text)"}
 if($ui.Metadata.Text -match 'vollst.ndig|ganzes Fenster'){throw "Misleading completeness claim $count"}
 if($count -lt 240){if($ui.Status.Text -notmatch 'Kurzer Block' -or $ui.Status.Text -notmatch 'kein Nachweis'){throw "Missing short-window explanation $count"}}else{if($ui.Status.Text -match 'Kurzer Block'){throw "False short-window warning $count"}}
 if($script:rec.Count -ne $count -or $ui.CursorB.Maximum -ne $count-1 -or $script:last -ne $count-1){throw "Source/sample bounds altered $count"}
}
Present ([pscustomobject]@{Count=23;Origin='demo';Publication=1;TimebaseIndex=12});if($ui.Metadata.Text -notmatch 'DEMO' -or $ui.Status.Text -match 'Kurzer Block'){throw 'Demo provenance altered'}
'DS213_PUBLISHED_WINDOW_LABEL_AND_SHORT_NOTICE_8_FIXTURES_OK'
