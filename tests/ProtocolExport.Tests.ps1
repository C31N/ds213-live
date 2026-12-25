$ErrorActionPreference='Stop'
$repo=Split-Path -Parent $PSScriptRoot
. (Join-Path $repo 'DS213-Recording.ps1')
$ast=[System.Management.Automation.Language.Parser]::ParseFile((Join-Path $repo 'DS213-Signalstudio.ps1'),[ref]$null,[ref]$null)
$fn=$ast.Find({param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq 'Save-Frames'},$true)
. ([scriptblock]::Create($fn.Extent.Text))
$dir=Join-Path ([IO.Path]::GetTempPath()) ('DS213-export-test-'+[guid]::NewGuid().ToString('N'))
[IO.Directory]::CreateDirectory($dir)|Out-Null
$script:events=@([pscustomobject]@{DataHex='AA';Text='a,b'},[pscustomobject]@{DataHex='55';Text='"x"'})
$script:report=[pscustomobject]@{Events=$script:events;Source='Synthetic'}
try {
 $j=Join-Path $dir 'report.json';$c=Join-Path $dir 'report.csv';Save-Frames $j $true;Save-Frames $c $false
 if((Get-Content -LiteralPath $j -Raw|ConvertFrom-Json).Events.Count -ne 2){throw 'bad json'}
 $rows=@(Import-Csv -LiteralPath $c); if($rows.Count -ne 2 -or $rows[0].Text -ne 'a,b' -or $rows[1].Text -ne '"x"'){throw 'bad csv'}
 foreach($path in $j,$c){$sha=(Get-FileHash -LiteralPath $path).Hash;$failed=$false;try{Save-Frames $path ($path -eq $j)}catch{$failed=$true};if(!$failed -or (Get-FileHash -LiteralPath $path).Hash -ne $sha){throw 'clobber'}}
 $fault=Join-Path $dir 'fault.json';& {function ConvertTo-Json{[CmdletBinding()]param([Parameter(ValueFromPipeline)]$InputObject,[int]$Depth) process{throw 'Serialization fault'}}; $failed=$false;try{Save-Frames $fault $true}catch{$failed=$true};if(!$failed -or [IO.File]::Exists($fault)){throw 'partial json'}}
 $fault=Join-Path $dir 'fault.csv';& {function ConvertTo-Csv{[CmdletBinding()]param([Parameter(ValueFromPipeline)]$InputObject,[switch]$NoTypeInformation) process{if($InputObject.DataHex -eq '55'){throw 'Serialization fault'}; 'partial row'}}; $failed=$false;try{Save-Frames $fault $false}catch{$failed=$true};if(!$failed -or [IO.File]::Exists($fault)){throw 'partial csv'}}
 $conflict=Join-Path $dir 'occupied-directory';[IO.Directory]::CreateDirectory($conflict)|Out-Null; $failed=$false;try{Write-Ds213AtomicText $conflict 'never published'}catch{$failed=$true};if(!$failed -or ![IO.Directory]::Exists($conflict)){throw 'publish failure mishandled'}
 if(@(Get-ChildItem -LiteralPath $dir -Force -Filter '.ds213-*.tmp').Count){throw 'orphan temporary file'}
 'DS213_ATOMIC_PROTOCOL_EXPORT_8_CHECKS_OK'
}finally{ # Only remove files we created, from the exact self-owned GUID directory.
 foreach($n in 'report.json','report.csv','fault.json','fault.csv'){$f=Join-Path $dir $n;if([IO.File]::Exists($f)){[IO.File]::Delete($f)}}
 if([IO.Directory]::Exists((Join-Path $dir 'occupied-directory'))){[IO.Directory]::Delete((Join-Path $dir 'occupied-directory'))}
 [IO.Directory]::Delete($dir)
}
