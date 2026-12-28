$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
. (Join-Path $root 'DS213-Recording.ps1')
. (Join-Path $root 'DS213-Protocol.ps1')
$dir=Join-Path ([IO.Path]::GetTempPath()) ('ds213-analog-csv-'+[guid]::NewGuid().ToString('N'));$null=[IO.Directory]::CreateDirectory($dir)
$count=0;$owned=[Collections.Generic.List[string]]::new()
function Check([bool]$ok,[string]$name){if(!$ok){throw $name};$script:count++}
function NewPath([string]$name){$f=Join-Path $dir $name;$owned.Add($f);return $f}
function Refuse([scriptblock]$body,[string]$name){$failed=$false;try{& $body|Out-Null}catch{$failed=$true};Check $failed $name}
try{
 $rec=New-Ds213DemoRecording;$csv=NewPath 'analog.csv';Export-Ds213RecordingCsv $rec $csv
 $hash=(Get-FileHash $csv -Algorithm SHA256).Hash.ToLowerInvariant()
 $raw=[Ds213.Protocol.Decoder]::ImportCsv($csv)
 Check ($raw.Count -eq $rec.Count -and $null -eq $raw.C -and $null -eq $raw.D) 'native A/B export has exactly two lanes'
 Check (($raw.A -join ',') -ceq ($rec.A -join ',') -and ($raw.B -join ',') -ceq ($rec.B -join ',')) 'all original ADC counts preserved'
 $w=Import-Ds213SignalWindow $csv
 Check ($w.Format -ceq 'analog-csv' -and $w.Count -eq $rec.Count -and $w.Source.Sha256 -ceq $hash -and $null -eq $w.C -and $null -eq $w.D -and $null -eq $w.RangeA) 'no fabricated native settings or channels'
 $lanes=@([Ds213.Protocol.Decoder]::Overview($w.A,$w.B,$w.C,$w.D,139,140,1));Check (($lanes.Channel -join ',') -ceq 'A,B' -and $lanes[0].Buckets[0].Max -eq 255) 'raw overview preserves short peak'
 Refuse {Read-Ds213SignalWindow $w Uart C 12} 'no invented digital lane'
 Refuse {Read-Ds213SignalWindow $w Uart A 12 -AnalogLow 74 -AnalogHigh 158} 'no invented native ADC settings'
 $vcd=NewPath 'analog.vcd';$shell=Join-Path $PSHOME 'pwsh.exe';$output=@(& $shell -NoLogo -NoProfile -File (Join-Path $root 'DS213-ExportVcd.ps1') -Path $csv -VcdPath $vcd -SampleRateHz 1000)
 Check ($LASTEXITCODE -eq 0) 'actual raw VCD CLI success';$info=$output|ConvertFrom-Json;$lines=[IO.File]::ReadAllLines($vcd)
 Check ($info.LastTick -eq (1000000000L*($rec.Count-1)) -and $info.SourceSha256 -ceq $hash -and (@($lines|Where-Object {$_ -match '^\$var'}) -join ',') -ceq '$var wire 8 A a_adc_count $end,$var wire 8 B b_adc_count $end') 'VCD exact supplied timing, only original channels'
 $bad=NewPath 'bad.csv';$header='sample_index,a_adc_count,b_adc_count'
 foreach($rows in @(@('0,0,255'),@('0,0,255','2,1,1'),@('0,256,1','1,0,0'),@('0,0,-1','1,0,0'),@('0,1.5,0','1,0,0'),@('0,0,0,1','1,0,0'))){[IO.File]::WriteAllLines($bad,(@($header)+$rows));Refuse {Import-Ds213SignalWindow $bad} 'malformed analog-only CSV'}
 Check ((Get-FileHash $csv -Algorithm SHA256).Hash.ToLowerInvariant() -ceq $hash) 'original export unchanged'
 if($count -ne 15){throw "unexpected $count"};'DS213_ANALOG_CSV_15_CHECKS_OK'
 $output=@(& $shell -NoLogo -NoProfile -NonInteractive -STA -File (Join-Path $root 'DS213-Signalstudio.ps1') -OverviewSelfTest)
 if($LASTEXITCODE -ne 0 -or $output -cnotcontains 'DS213_ANALOG_CSV_GUI_ROUNDTRIP_OK' -or $output -cnotcontains 'DS213_SIGNAL_OVERVIEW_GUI_OK'){throw 'Actual WPF overview failed'};$output
}finally{foreach($p in $owned){if([IO.File]::Exists($p)){[IO.File]::Delete($p)}};[IO.Directory]::Delete($dir)}
