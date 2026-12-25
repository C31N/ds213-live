$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'CanDlc.Tests.ps1')
$dir=Join-Path ([IO.Path]::GetTempPath()) ('ds213-echo-csv-'+[Guid]::NewGuid().ToString('N'));$null=New-Item -ItemType Directory -Path $dir
try{
 $wave=Samples (Wrap (WireCan 0x123 @(0x12,0x34,0xFF,0x00))) 8
 $uartBits=@(1,1,1,1,1,1,1,1,1,1,1,1,0,1,0,1,0,0,1,0,1,1,1,1,1)
 $uart=Samples $uartBits 8
 $builder=[Text.StringBuilder]::new()
 $null=$builder.Append("CH_A!!DC 1V ,CH_B!!DC 1V ,CH_C,CH_D,T_BASE 10uS "+[char]13+[char]10)
 for($i=0;$i -lt 4096;$i++){
  $v=if($i -lt $wave.Count){$wave[$i]}else{1}
  $dv=if($i -lt $uart.Count){$uart[$i]}else{1}
  $null=$builder.Append(("000,255,{0:000},{1:000}," -f $v,$dv)+[char]13+[char]10)
 }
 $null=$builder.Append([string][char]13+[char]10)
 [byte[]]$bytes=[Text.Encoding]::ASCII.GetBytes($builder.ToString())
 $len=[int]([Math]::Ceiling($bytes.Length/4096.0)*4096);$all=[byte[]]::new($len);[Array]::Copy($bytes,$all,$bytes.Length)
 $csv=Join-Path $dir 'SGNAL000.csv';[IO.File]::WriteAllBytes($csv,$all)
 $w=Import-Ds213SignalWindow $csv
 if($w.Count -ne 4096 -or $w.Format -ne 'echo-csv-v1' -or $w.A[0] -ne 0 -or $w.B[0] -ne 255 -or $w.D[4095] -ne 1){throw 'ECHO export raw lanes were not imported.'}
 if(!$w.Source.FirmwareCsvHeader -or $w.Source.Sha256 -ne (Get-FileHash -LiteralPath $csv -Algorithm SHA256).Hash.ToLowerInvariant()){throw 'ECHO provenance missing'}
 $cmd=Join-Path $PSScriptRoot '../DS213-Decode.ps1'
 $result=(& pwsh -NoLogo -NoProfile -File $cmd -Path $csv -Protocol Can -SamplesPerBit 8)|ConvertFrom-Json
 if($LASTEXITCODE -ne 0 -or $result.Events.Count -ne 1 -or $result.Events[0].DataHex -ne '12 34 FF 00' -or $null -ne $result.SampleRateHz -or $null -ne $result.Events[0].TimeSeconds){throw 'ECHO CLI lost data or invented time'}
 $u=(& pwsh -NoLogo -NoProfile -File $cmd -Path $csv -Protocol Uart -Channel D -SamplesPerBit 8)|ConvertFrom-Json
 if($LASTEXITCODE -ne 0 -or $u.Events.Count -ne 1 -or $u.Events[0].DataHex -ne 'A5' -or $null -ne $u.Events[0].TimeSeconds){throw 'ECHO UART D lane failed'}
 $gui=Join-Path $PSScriptRoot '../DS213-Signalstudio.ps1'
 $result=@(& pwsh -NoLogo -NoProfile -STA -File $gui -Path $csv -CanSelfTest)
 if($LASTEXITCODE -ne 0 -or $result -notcontains 'DS213_SIGNALSTUDIO_CAN_UI_OK'){throw 'ECHO GUI failed'}
 # Strictly reject contradictory/truncated firmware-format samples; do not
 # treat a partial export as one complete acquisition window.
 $text=$builder.ToString()
 $crlf=[string][char]13+[char]10
 $lines=$text.Split([string[]]@($crlf),[StringSplitOptions]::None)
 $bad=[Collections.Generic.List[byte[]]]::new()
 $bad.Add([Text.Encoding]::ASCII.GetBytes(($lines[0..4095] -join $crlf)+$crlf))
 $bad.Add([Text.Encoding]::ASCII.GetBytes($text.Replace('T_BASE 10uS ','T_BASE 99uS ')))
 $bad.Add([Text.Encoding]::ASCII.GetBytes($text.Replace('CH_A!!DC 1V ','CH_A??DC 1V ')))
 $bad.Add([Text.Encoding]::ASCII.GetBytes($text.Replace('000,255,','256,255,')))
 $bad.Add([Text.Encoding]::ASCII.GetBytes(($lines[0]+$crlf+'000,255,002,001,'+$crlf+($lines[2..($lines.Length-1)] -join $crlf))))
 $bad.Add([Text.Encoding]::ASCII.GetBytes(($lines[0]+$crlf+'000,255,001,001'+$crlf+($lines[2..($lines.Length-1)] -join $crlf))))
 [byte[]]$interior=$all.Clone();$interior[100]=0;$bad.Add($interior)
 [byte[]]$trailing=$all.Clone();$trailing[$trailing.Length-1]=65;$bad.Add($trailing)
 [byte[]]$nonAscii=$all.Clone();$nonAscii[100]=255;$bad.Add($nonAscii)
 $bad.Add([Text.Encoding]::ASCII.GetBytes(($lines[0..4096] -join $crlf)+$crlf+$lines[1]+$crlf))
 $i=0
 foreach($sample in $bad){
  $badFile=Join-Path $dir ("bad-{0}.csv" -f $i);$i++
  [IO.File]::WriteAllBytes($badFile,$sample)
  $rejected=$false;try{Import-Ds213SignalWindow $badFile|Out-Null}catch{$rejected=$true}
  if(!$rejected){throw "Malformed ECHO fixture accepted: $i"}
 }
 if((Get-FileHash -LiteralPath $csv -Algorithm SHA256).Hash.ToLowerInvariant() -ne $w.Source.Sha256){throw 'Original fixture altered'}
 'DS213_ECHO_CSV_IMPORT_OK'
 'DS213_ECHO_CSV_10_BAD_CASES_REJECTED'
}finally{
 $actual=Get-Item -LiteralPath $dir;$temp=Get-Item -LiteralPath ([IO.Path]::GetTempPath())
 if($actual.Parent.FullName -eq $temp.FullName -and $actual.Name -match '^ds213-echo-csv-[0-9a-f]{32}$'){Remove-Item -LiteralPath $actual.FullName -Recurse -Force}
}
