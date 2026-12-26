$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot '../DS213-Protocol.ps1')
$dir=Join-Path ([IO.Path]::GetTempPath()) ('ds213-mixed-csv-'+[guid]::NewGuid().ToString('N'));[IO.Directory]::CreateDirectory($dir)|Out-Null
$file=Join-Path $dir 'mixed.csv';$digital=Join-Path $dir 'digital.csv';$bad=Join-Path $dir 'bad.csv'
try {
 $rows=[Collections.Generic.List[string]]::new();$rows.Add('sample_index,a_adc_count,b_adc_count,c_logic,d_logic');$digitalRows=[Collections.Generic.List[string]]::new();$digitalRows.Add('sample_index,c_logic,d_logic');$c=@(1,1,0,1,0,1,0,0,1,0,1,1,1);$d=@(1,1,0,0,1,0,1,1,0,1,0,1,1);$i=0
 for($bit=0;$bit -lt $c.Count;$bit++){for($k=0;$k -lt 8;$k++){$rows.Add("$i,$($i%256),$(255-($i%256)),$($c[$bit]),$($d[$bit])");$digitalRows.Add("$i,$($c[$bit]),$($d[$bit])");$i++}}
 [IO.File]::WriteAllLines($file,$rows);[IO.File]::WriteAllLines($digital,$digitalRows);$hash=(Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash.ToLowerInvariant()
 $raw=[Ds213.Protocol.Decoder]::ImportCsv($file);$w=Import-Ds213SignalWindow $file
 if($raw.A.Count -ne $i -or $raw.B.Count -ne $i -or $raw.A[37] -ne 37 -or $raw.B[37] -ne 218){throw 'Mixed CSV parser discarded validated A/B raw samples'}
 if($w.Format -ne 'mixed-csv' -or $w.A.Count -ne $i -or $w.B[37] -ne 218 -or $w.Source.Sha256 -ne $hash -or $w.Source.Format -ne 'mixed-csv'){throw 'Mixed CSV import lost lanes or provenance'}
 $events=@(Read-Ds213SignalWindow -Window $w -Protocol Uart -Channel Both -SamplesPerBit 8)
 if($events.Count -ne 2 -or ($events.DataHex -join ',') -ne 'A5,5A' -or @($events | Where-Object {!$_.Valid}).Count){throw 'Digital lanes changed'}
 $cli=(& (Join-Path $PSHOME 'pwsh.exe') -NoLogo -NoProfile -File (Join-Path $PSScriptRoot '../DS213-Decode.ps1') -Path $file -Protocol Uart -Channel Both -SamplesPerBit 8)|ConvertFrom-Json
 if($LASTEXITCODE -ne 0 -or $cli.Source.Format -ne 'mixed-csv' -or ($cli.Events.DataHex -join ',') -ne 'A5,5A' -or $null -ne $cli.NativeSettings -or $null -ne $cli.SampleRateHz){throw 'CLI report lost raw source provenance or invented timing'}
 $rejected=$false;try {Convert-Ds213AnalogLogic $w A 40 60|Out-Null}catch{$rejected=$true};if(!$rejected){throw 'Unverified CSV must not enable analog decoding'}
 $v=Import-Ds213SignalWindow $digital;if($v.Format -ne 'digital-csv' -or $null -ne $v.A -or $null -ne $v.B){throw 'Digital-only CSV gained invented analog lanes'}
 [IO.File]::WriteAllLines($bad,@('sample_index,a_adc_count,b_adc_count,c_logic,d_logic','0,256,7,0,1','1,3,7,1,0'));$rejected=$false;try{Import-Ds213SignalWindow $bad|Out-Null}catch{$rejected=$true};if(!$rejected){throw 'Bad ADC count accepted'}
 if((Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash.ToLowerInvariant() -ne $hash){throw 'Original CSV altered'}
 'DS213_MIXED_CSV_PRESERVATION_OK'
}finally{foreach($p in $file,$digital,$bad){if([IO.File]::Exists($p)){[IO.File]::Delete($p)}};[IO.Directory]::Delete($dir)}
