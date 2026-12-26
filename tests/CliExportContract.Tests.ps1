$ErrorActionPreference='Stop'
$repo=Split-Path -Parent $PSScriptRoot
$dir=Join-Path ([IO.Path]::GetTempPath()) ('DS213-cli-export-contract-'+[guid]::NewGuid().ToString('N'))
[IO.Directory]::CreateDirectory($dir)|Out-Null
$in=Join-Path $dir 'input.csv';$out=Join-Path $dir 'result.csv'
$bits=@(foreach($symbol in @(1,1,0,1,0,1,0,1,0,1,0,1,1)){for($i=0;$i -lt 8;$i++){[byte]$symbol}})
try{
 [IO.File]::WriteAllLines($in,@('sample_index,c_logic,d_logic')+@(for($i=0;$i -lt $bits.Count;$i++){"$i,$($bits[$i]),1"}))
 $cli=Join-Path $repo 'DS213-Decode.ps1'
 $base=@('-NoLogo','-NoProfile','-File',$cli,'-Path',$in,'-Protocol','Uart','-SamplesPerBit','8','-CsvPath',$out)
 $null=& pwsh @base -GapBits -1 2>&1
 if($LASTEXITCODE -eq 0 -or [IO.File]::Exists($out)){throw 'Invalid UART grouping exported CSV'}
 $null=& pwsh @base -SampleRateHz '5e-324' 2>&1
 if($LASTEXITCODE -eq 0 -or [IO.File]::Exists($out)){throw 'Overflowing sample rate exported CSV'}
 $json=(& pwsh @base -SampleRateHz 8000 | Out-String)
 if($LASTEXITCODE -ne 0 -or ![IO.File]::Exists($out)){throw 'Valid result failed'}
 $report=$json|ConvertFrom-Json
 $rows=@(Import-Csv -LiteralPath $out)
 if($report.Events.Count -ne 1 -or $rows.Count -ne 1 -or $report.Events[0].DataHex -ne $rows[0].DataHex){throw 'JSON and CSV mismatch'}
 $hash=(Get-FileHash -LiteralPath $out).Hash
 $null=& pwsh @base -SampleRateHz 8000 2>&1
 if($LASTEXITCODE -eq 0 -or (Get-FileHash -LiteralPath $out).Hash -ne $hash){throw 'Existing CSV clobbered'}
 'DS213_CLI_EXPORT_CONTRACT_4_CHECKS_OK'
}finally{
 foreach($p in $in,$out){if([IO.File]::Exists($p)){[IO.File]::Delete($p)}}
 [IO.Directory]::Delete($dir)
}
