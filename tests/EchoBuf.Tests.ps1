$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'CanDlc.Tests.ps1')
$dir=Join-Path ([IO.Path]::GetTempPath()) ('ds213-echo-buf-'+[Guid]::NewGuid().ToString('N'));$null=New-Item -ItemType Directory -Path $dir
try{
 $wave=Samples (Wrap (WireCan 0x123 @(0x12,0x34,0xFF,0x00))) 8
 $uart=Samples @(1,1,1,1,1,1,1,1,1,1,1,1,0,1,0,1,0,0,1,0,1,1,1,1,1) 8
 [byte[]]$all=[byte[]]::new(0x4200)
 for($i=0;$i -lt 4096;$i++){
  $j=$i*4
  $all[$j]=[byte]($i%256);$all[$j+1]=[byte](255-$i%256)
  $all[$j+2]=if($i -lt $wave.Count){$wave[$i]}else{1}
  $all[$j+3]=if($i -lt $uart.Count){$uart[$i]}else{1}
 }
 for($i=0;$i -lt 28;$i++){$all[0x4000+$i]=[byte](1+$i)}
 $expected=[Convert]::ToHexString([byte[]]$all[0x4000..0x401b]).ToLowerInvariant()
 $buf=Join-Path $dir 'SGNAL000.BUF';[IO.File]::WriteAllBytes($buf,$all)
 $w=Import-Ds213SignalWindow $buf
 if($w.Count -ne 4096 -or $w.Format -ne 'echo-buf-v1' -or $w.A[0] -ne 0 -or $w.A[4095] -ne 255 -or $w.B[4095] -ne 0 -or $w.D[4095] -ne 1){throw 'BUF raw lanes lost'}
 for($i=0;$i -lt 4096;$i++){
  if($w.A[$i] -ne $all[4*$i] -or $w.B[$i] -ne $all[4*$i+1] -or $w.C[$i] -ne $all[4*$i+2] -or $w.D[$i] -ne $all[4*$i+3]){throw 'Sample mismatch'}
 }
 if($w.Source.FirmwareBufSettingsHex -ne $expected -or $w.Source.FirmwareFormatVerified -ne $false -or $w.Source.Sha256 -ne (Get-FileHash -LiteralPath $buf -Algorithm SHA256).Hash.ToLowerInvariant()){throw 'BUF provenance failure'}
 $cmd=Join-Path $PSScriptRoot '../DS213-Decode.ps1'
 $result=(& pwsh -NoLogo -NoProfile -File $cmd -Path $buf -Protocol Can -SamplesPerBit 8)|ConvertFrom-Json
 if($LASTEXITCODE -ne 0 -or $result.Events.Count -ne 1 -or $result.Events[0].DataHex -ne '12 34 FF 00' -or $null -ne $result.SampleRateHz -or $null -ne $result.Events[0].TimeSeconds -or $result.Source.FirmwareBufSettingsHex -ne $expected -or $null -ne $result.NativeSettings){throw 'BUF CAN CLI lost data or invented time'}
 $u=(& pwsh -NoLogo -NoProfile -File $cmd -Path $buf -Protocol Uart -Channel D -SamplesPerBit 8)|ConvertFrom-Json
 if($LASTEXITCODE -ne 0 -or $u.Events.Count -ne 1 -or $u.Events[0].DataHex -ne 'A5' -or $null -ne $u.Events[0].TimeSeconds){throw 'BUF UART D lane failed'}
 $gui=Join-Path $PSScriptRoot '../DS213-Signalstudio.ps1'
 $result=@(& pwsh -NoLogo -NoProfile -STA -File $gui -Path $buf -CanSelfTest)
 if($LASTEXITCODE -ne 0 -or $result -notcontains 'DS213_SIGNALSTUDIO_CAN_UI_OK'){throw 'BUF GUI failed'}
 $bad=[Collections.Generic.List[byte[]]]::new()
 $bad.Add([byte[]]$all[0..(0x41fe)])
 $bad.Add([byte[]]($all+0))
 $bad.Add([byte[]]$all[0..(0x3fff)])
 [byte[]]$badC=$all.Clone();$badC[2]=2;$bad.Add($badC)
 [byte[]]$badD=$all.Clone();$badD[0x3fff]=255;$bad.Add($badD)
 [byte[]]$badPad=$all.Clone();$badPad[0x401c]=1;$bad.Add($badPad)
 [byte[]]$badTail=$all.Clone();$badTail[0x41ff]=17;$bad.Add($badTail)
 $i=0
 foreach($sample in $bad){
  $file=Join-Path $dir ("bad-{0}.buf" -f $i);$i++
  [IO.File]::WriteAllBytes($file,$sample)
  $rejected=$false;try{Import-Ds213SignalWindow $file|Out-Null}catch{$rejected=$true}
  if(!$rejected){throw "Malformed BUF accepted: $i"}
 }
 $analogRejected=$false;try{Read-Ds213SignalWindow -Window $w -Protocol Uart -Channel A -SamplesPerBit 8 -AnalogLow 80 -AnalogHigh 160 | Out-Null}catch{$analogRejected=$true}
 if(!$analogRejected){throw 'Calibration metadata not established; analog must be rejected'}
 if((Get-FileHash -LiteralPath $buf -Algorithm SHA256).Hash.ToLowerInvariant() -ne $w.Source.Sha256){throw 'Original fixture altered'}
 'DS213_ECHO_BUF_IMPORT_OK'
 'DS213_ECHO_BUF_7_BAD_CASES_REJECTED'
 'DS213_ECHO_BUF_ANALOG_NOT_INFERRED'
}finally{
 $actual=Get-Item -LiteralPath $dir;$temp=Get-Item -LiteralPath ([IO.Path]::GetTempPath())
 if($actual.Parent.FullName -eq $temp.FullName -and $actual.Name -match '^ds213-echo-buf-[0-9a-f]{32}$'){Remove-Item -LiteralPath $actual.FullName -Recurse -Force}
}
