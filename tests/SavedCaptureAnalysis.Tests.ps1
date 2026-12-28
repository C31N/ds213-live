[CmdletBinding()]
param([string]$Source=(Join-Path $PSScriptRoot '../DS213-Dashboard.ps1'))
$ErrorActionPreference='Stop'
$tokens=$null;$errors=$null;$ast=[System.Management.Automation.Language.Parser]::ParseFile($Source,[ref]$tokens,[ref]$errors);if($errors.Count){throw 'Source syntax'}
$function=@($ast.FindAll({param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq 'Save-Capture'},$true));if($function.Count -ne 1){throw 'Save-Capture missing'}
$caller="if(`$o.Capture){try{Save-Capture `$o.Capture}catch{`$script:message='Aufnahme konnte nicht gespeichert werden.'}}";if(-not ([IO.File]::ReadAllText($Source)).Contains($caller)){throw 'Actual live caller changed; update fixture explicitly'}
# Replace exactly the external GUI dialog constructor with a local inert test double. All actual save/analysis control flow untouched.
$text=$function[0].Extent.Text;$needle='[Microsoft.Win32.SaveFileDialog]::new()';if(([regex]::Matches($text,[regex]::Escape($needle))).Count -ne 1){throw 'Dialog constructor changed'}
. ([scriptblock]::Create($text.Replace($needle,'$script:fakeDialog')))
$script:fakeDialog=[pscustomobject]@{Filter='';DefaultExt='';AddExtension=$false;FileName='';Confirmed=$true};$script:fakeDialog|Add-Member -MemberType ScriptMethod -Name ShowDialog -Value {param($owner) return $this.Confirmed};$window=$null
$script:written=$false;$script:start=$false;$script:failExport=$false;$script:failAnalysis=$true
function Export-Ds213Recording {param($Data,$Path,[switch]$Overwrite);if($script:failExport){throw 'synthetic disk failure'};$script:written=$true}
function Start-Analysis {param($Path);$script:start=$true;if($script:failAnalysis){throw 'synthetic process start failure'}}
function Invoke-CaptureLikeActualCaller {try{Save-Capture @{'Origin'='demo'}}catch{$script:message='Aufnahme konnte nicht gespeichert werden.'}}
Invoke-CaptureLikeActualCaller
[pscustomobject]@{saved=$script:written;analysisAttempted=$script:start;reported=$script:message}|ConvertTo-Json -Compress
if(!$script:written -or !$script:start -or $script:message -notmatch 'gespeichert\.' -or $script:message -match 'nicht gespeichert'){throw 'Actual saved recording is falsely reported as not saved after analysis failure'}
$script:written=$false;$script:start=$false;$script:failExport=$true;Invoke-CaptureLikeActualCaller
if($script:written -or $script:start -or $script:message -notmatch 'nicht gespeichert'){throw 'Actual write failure not reported'}
$script:written=$false;$script:start=$false;$script:failExport=$false;$script:failAnalysis=$false;Invoke-CaptureLikeActualCaller
if(!$script:written -or !$script:start -or $script:message -ne 'Messblock gespeichert.'){throw 'Normal success changed'}
$script:written=$false;$script:start=$false;$script:fakeDialog.Confirmed=$false;Invoke-CaptureLikeActualCaller
if($script:written -or $script:start -or $script:message -ne 'Messblock nicht gespeichert.'){throw 'Cancel changed'}
'DS213_SAVED_CAPTURE_ANALYSIS_FAILURE_DISTINCTION_4_CHECKS_OK'
