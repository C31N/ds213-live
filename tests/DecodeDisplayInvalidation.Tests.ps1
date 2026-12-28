$ErrorActionPreference='Stop'
# Exercise the exact registered callbacks with fake UI controls: no WPF,
# protocol decoder compilation, source data, USB, or external commands.
class DecodeTestControl {
 [string]$Text=''
 [string]$Visibility='Visible'
 [int]$SelectedIndex=0
 [hashtable]$Handlers=@{}
 [void] Add_TextChanged([scriptblock]$h){$this.Handlers.TextChanged=$h}
 [void] Add_SelectionChanged([scriptblock]$h){$this.Handlers.SelectionChanged=$h}
 [void] Add_Checked([scriptblock]$h){$this.Handlers.Checked=$h}
 [void] Add_Unchecked([scriptblock]$h){$this.Handlers.Unchecked=$h}
 [void] Raise([string]$event){if($this.Handlers.ContainsKey($event)){$null=$this.Handlers[$event].Invoke()}}
}
$tokens=$null;$errors=$null
$source=Join-Path $PSScriptRoot '../DS213-Analyse.ps1'
$ast=[System.Management.Automation.Language.Parser]::ParseFile($source,[ref]$tokens,[ref]$errors)
if($errors.Count){throw 'Analysis script syntax invalid'}
$ui=@{}
foreach($n in 'DecodeResults','DecodeKind','BitLabel','BitStep','SpiOptions','SpiMode','SpiSelect','SpiLow','SpiHigh','SpiActiveHigh','SpiLsb'){$ui[$n]=[DecodeTestControl]::new()}
foreach($node in $ast.EndBlock.Statements){
 if($node.Extent.Text -match '^\$invalidateDecode=' -or $node.Extent.Text -match '^\$ui\.(DecodeKind|BitStep|SpiMode|SpiSelect|SpiLow|SpiHigh|SpiActiveHigh|SpiLsb)\.Add_'){
  . ([scriptblock]::Create($node.Extent.Text))
 }
}
# Kind selector is the pre-existing working control.
$ui.DecodeResults.Text='old decoded synthetic result';$ui.DecodeKind.SelectedIndex=4;$ui.DecodeKind.Raise('SelectionChanged')
if($ui.DecodeResults.Text -or $ui.SpiOptions.Visibility -ne 'Visible' -or $ui.BitStep.Visibility -ne 'Collapsed'){throw 'Protocol selector positive control failed'}
$failed=@()
foreach($case in @(
 @('BitStep','TextChanged'),@('SpiMode','SelectionChanged'),@('SpiSelect','SelectionChanged'),
 @('SpiLow','TextChanged'),@('SpiHigh','TextChanged'),@('SpiActiveHigh','Checked'),@('SpiActiveHigh','Unchecked'),
 @('SpiLsb','Checked'),@('SpiLsb','Unchecked')
)){
 $ui.DecodeResults.Text='old decoded synthetic result'
 $ui[$case[0]].Raise($case[1])
 if($ui.DecodeResults.Text -ne 'Einstellungen geaendert. Bitte erneut auswerten.'){$failed+=($case -join '.')}
 # No fake result or warning on a new, empty view.
 $ui.DecodeResults.Text='';$ui[$case[0]].Raise($case[1])
 if($ui.DecodeResults.Text){throw 'Blank result must remain blank.'}
}
if($failed.Count){throw ('STALE_DECODE_DISPLAY: '+($failed -join ', '))}
'DS213_DECODE_INPUT_INVALIDATION_19_CALLBACK_CHECKS_OK'
