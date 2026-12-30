$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
. (Join-Path $root 'DS213-Recording.ps1')
. (Join-Path $root 'DS213-Protocol.ps1')
$dir=Join-Path ([IO.Path]::GetTempPath()) ('ds213-vcd-tests-'+[Guid]::NewGuid().ToString('N'));$null=[IO.Directory]::CreateDirectory($dir)
$count=0;$owned=[Collections.Generic.List[string]]::new()
function Check([bool]$ok,[string]$name){if(!$ok){throw $name};$script:count++}
function NewPath([string]$name){$f=Join-Path $dir $name;$owned.Add($f);return $f}
function Refuse([scriptblock]$body,[string]$name){$failed=$false;try{& $body|Out-Null}catch{$failed=$true};Check $failed $name}
try{
 $csv=NewPath 'mixed.csv';[IO.File]::WriteAllLines($csv,@('sample_index,a_adc_count,b_adc_count,c_logic,d_logic','0,0,255,1,0','1,0,255,1,0','2,128,255,0,0','3,128,0,0,1','4,128,0,0,1'))
 $before=(Get-FileHash $csv -Algorithm SHA256).Hash.ToLowerInvariant();$r=Import-Ds213SignalWindow $csv;$v=NewPath 'mixed.vcd';$info=Export-Ds213SignalVcd $r $v 8000;$lines=[IO.File]::ReadAllLines($v);Check ($info.SampleCount -eq 5 -and $info.LastTick -eq 500000000 -and $info.SourceSha256 -eq $before) 'metadata';
 Check (($lines -ccontains '$timescale 1 ps $end') -and ($lines -ccontains '$var wire 8 A a_adc_count $end') -and ($lines -ccontains '$var wire 8 B b_adc_count $end') -and ($lines -ccontains '$var wire 1 C c_logic $end') -and ($lines -ccontains '$var wire 1 D d_logic $end')) 'declared real lanes';
 Check ((@($lines|Where-Object {$_ -match '^#'}) -join ',') -ceq '#0,#250000000,#375000000,#500000000') 'sparse exact timestamps and constant last sample';
 Check ((($lines[($lines.IndexOf('#250000000')+1)..($lines.IndexOf('#375000000')-1)]) -join ',') -ceq 'b10000000 A,0C') 'actual mixed transitions';
 Check ((Get-FileHash $csv -Algorithm SHA256).Hash.ToLowerInvariant() -eq $before) 'source unchanged';
 $frac=NewPath 'fractional.vcd';$null=[Ds213.Protocol.Decoder]::ExportVcd($frac,$null,$null,[byte[]]@(1,0,1,0),$null,4,3,$before);$f=[IO.File]::ReadAllLines($frac);Check ((@($f|Where-Object {$_ -match '^#'}) -join ',') -ceq '#0,#333333333333,#666666666667,#1000000000000') 'fractional rate times';
 Check ((@($f|Where-Object {$_ -match '^\$var'}) -join ',') -ceq '$var wire 1 C c_logic $end') 'digital-only no fabricated lanes';
 $precise=NewPath 'precise.vcd';[double]$preciseRate=1.234567890123456;$preciseValues=[byte[]]::new(1001);$actualTick=[Ds213.Protocol.Decoder]::ExportVcd($precise,$null,$null,$preciseValues,$null,1001,$preciseRate,$before);$decRate=[decimal]::Parse($preciseRate.ToString('R',[Globalization.CultureInfo]::InvariantCulture),[Globalization.NumberStyles]::Float,[Globalization.CultureInfo]::InvariantCulture);$expectedTick=[long][decimal]::Round(1000000000000000d/$decRate,0,[MidpointRounding]::ToEven);Check ($actualTick -eq $expectedTick) 'rate precision from round-trip text';
 $raw=NewPath 'analog.vcd';$null=[Ds213.Protocol.Decoder]::ExportVcd($raw,[byte[]]@(0,255),[byte[]]@(128,128),$null,$null,2,1e12,$before);$a=[IO.File]::ReadAllLines($raw);Check ((@($a|Where-Object {$_ -match '^\$var'}) -join ',') -ceq '$var wire 8 A a_adc_count $end,$var wire 8 B b_adc_count $end') 'raw analog counts without fake logic';Check ($a -ccontains '#1') 'one ps tick at maximum rate';
 foreach($rate in 0,([double]::NaN),([double]::PositiveInfinity),1.01e12,1e-20){$x=NewPath ('bad-rate-'+$count+'.vcd');Refuse {Export-Ds213SignalVcd $r $x $rate} ('bad rate '+$rate);if(Test-Path $x){throw 'bad rate left partial file'}}
 $x=NewPath 'bad-digital.vcd';Refuse {[Ds213.Protocol.Decoder]::ExportVcd($x,$null,$null,[byte[]]@(0,2),$null,2,1e6,$before)} 'invalid digital';
 $x=NewPath 'bad-length.vcd';Refuse {[Ds213.Protocol.Decoder]::ExportVcd($x,[byte[]]@(0,1),[byte[]]@(0),$null,$null,2,1e6,$before)} 'mismatched length';
 $x=NewPath 'sentinel.vcd';[IO.File]::WriteAllText($x,'DO NOT OVERWRITE');Refuse {Export-Ds213SignalVcd $r $x 8000} 'existing destination';if([IO.File]::ReadAllText($x) -ne 'DO NOT OVERWRITE'){throw 'overwrite'}
 Check (@(Get-ChildItem -LiteralPath $dir -Filter '.ds213-vcd-*.tmp' -Force).Count -eq 0) 'no temporary file left';
 # The shared timing preflight must agree with the real exporter at the same
 # rate/count, including near the signed 64-bit time boundary.
 foreach($rate in 8000,3,1e12,0.000001,0.0000005){
  $edge=NewPath ('preflight-rate-'+$count+'.vcd');$estimate=[Ds213.Protocol.Decoder]::VcdLastTick($r.Count,$rate)
  $actual=Export-Ds213SignalVcd $r $edge $rate
  Check ($actual.LastTick -eq $estimate) 'preflight equals actual last tick'
 }
 foreach($rate in 0,([double]::NaN),([double]::PositiveInfinity),1.01e12,1e-20,0.0000001){
  Refuse {[Ds213.Protocol.Decoder]::VcdLastTick($r.Count,$rate)} 'preflight bad rate rejected'
 }
 Refuse {[Ds213.Protocol.Decoder]::VcdLastTick(0,8000)} 'preflight count zero rejected'
 Refuse {[Ds213.Protocol.Decoder]::VcdLastTick(2000001,8000)} 'preflight count overflow rejected'
 Refuse {[Ds213.Protocol.Decoder]::VcdLastTick(16,0.0000005)} 'preflight depends on window duration'
 if($count -ne 33){throw "unexpected $count"};Write-Output 'DS213_RAW_VCD_33_CHECKS_OK';
 $shell=Join-Path $PSHOME 'pwsh.exe';$output=@(& $shell -NoLogo -NoProfile -NonInteractive -STA -File (Join-Path $root 'DS213-Signalstudio.ps1') -Path $csv -VcdSelfTest);if($LASTEXITCODE -ne 0 -or $output -cnotcontains 'DS213_VCD_GUI_RAW_EXPORT_AND_SOURCE_SWITCH_OK'){throw 'GUI VCD selftest failed'};$output
}finally{foreach($f in $owned){if([IO.File]::Exists($f)){[IO.File]::Delete($f)}};[IO.Directory]::Delete($dir,$false)}