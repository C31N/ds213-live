$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'CanDlc.Tests.ps1')
$failure=[Collections.Generic.List[string]]::new()
function Require($condition,[string]$name){if(!$condition){$failure.Add($name)}}
$data=@(0xC4,9,0xE8,3,0xE2,0x14,0x32,0x3C)
foreach($n in 8..15){
 $e=@(Read-Ds213Can (Samples (Wrap (WireCan 0x02F83201 $data -Extended -Dlc $n)) 8) 8)
 $r=Get-Ds213BafangCanTelemetry $e
 Require ($e.Count -eq 1 -and $e[0].Valid -and $e[0].PayloadLength -eq 8) "Valid wire DLC $n"
 if($n -eq 8){
  Require ($r.DecodedCount -eq 1 -and $r.CandidateCount -eq 0 -and $r.Rows[0].Dlc -eq $n -and $r.Rows[0].PayloadLength -eq 8 -and $r.Rows[0].Telemetry.VoltageV -eq 53.46) "Canonical Bafang DLC $n"
 }else{
  Require ($r.DecodedCount -eq 0 -and $r.CandidateCount -eq 1 -and $r.CandidateRows[0].Dlc -eq $n -and $r.CandidateRows[0].PayloadLength -eq 8 -and $r.CandidateRows[0].HypotheticalTelemetry.VoltageV -eq 53.46 -and $null -eq $r.CandidateRows[0].Telemetry) "Separate hypothesis for DLC $n"
 }
}
$g=@(Read-Ds213Can (Samples (Wrap (WireCan 0x02F83201 $data -Extended -Dlc 15)) 8) 8)[0]
foreach($length in 0,7,9){
 $copy=$g|Select-Object *
 $copy.PayloadLength=$length
 Require ((Get-Ds213BafangCanTelemetry @($copy)).CandidateCount -eq 0) "inconsistent payload length $length"
}
foreach($n in -1,7,16){
 $copy=$g|Select-Object *
 $copy.Dlc=$n
 Require ((Get-Ds213BafangCanTelemetry @($copy)).CandidateCount -eq 0) "inconsistent DLC $n"
}
$dir=Join-Path ([IO.Path]::GetTempPath()) ('ds213-bafang-dlc-'+[Guid]::NewGuid().ToString('N'))
$null=New-Item -ItemType Directory -Path $dir
try{
 $csv=Join-Path $dir 'input.csv'
 $wave=Samples (Wrap (WireCan 0x02F83201 $data -Extended -Dlc 15)) 8
 $writer=[IO.StreamWriter]::new($csv,$false,[Text.UTF8Encoding]::new($false))
 try{$writer.WriteLine('sample_index,c_logic,d_logic');for($i=0;$i -lt $wave.Count;$i++){$writer.WriteLine("$i,$($wave[$i]),1")}}finally{$writer.Dispose()}
 $raw=Join-Path $dir 'raw.csv'
 $cli=Join-Path $PSScriptRoot '../DS213-Decode.ps1'
 $report=(& pwsh -NoLogo -NoProfile -File $cli -Path $csv -Protocol Can -SamplesPerBit 8 -BafangCan -CsvPath $raw)|ConvertFrom-Json
 Require ($LASTEXITCODE -eq 0 -and $report.Events[0].Dlc -eq 15 -and $report.Application.DecodedCount -eq 0 -and $report.Application.CandidateCount -eq 1) 'CLI DLC 15 application'
 if($report.Application.CandidateCount -eq 1){Require ($report.Application.CandidateRows[0].Dlc -eq 15 -and $report.Application.CandidateRows[0].PayloadLength -eq 8) 'CLI raw field preservation'}
 $r=Import-Csv $raw
 Require ($r.Dlc -eq 15 -and $r.PayloadLength -eq 8) 'CSV original wire DLC and length'
 $gui=Join-Path $PSScriptRoot '../DS213-Signalstudio.ps1'
 $r=@(& pwsh -NoLogo -NoProfile -STA -File $gui -Path $csv -BafangCanSelfTest 2>&1)
 Require ($LASTEXITCODE -eq 0 -and $r -contains 'DS213_BAFANG_GUI_OK') 'WPF DLC 15 application'
}finally{
 $actual=Get-Item -LiteralPath $dir;$temp=Get-Item -LiteralPath ([IO.Path]::GetTempPath())
 if($actual.Parent.FullName -eq $temp.FullName -and $actual.Name -match '^ds213-bafang-dlc-[0-9a-f]{32}$'){Remove-Item -LiteralPath $actual.FullName -Recurse -Force}
}
if($failure.Count){$failure|ForEach-Object {"FAIL: $_"};throw "$($failure.Count) cases failed"}
'DS213_BAFANG_CLASSIC_DLC_PROFILE_OK'
