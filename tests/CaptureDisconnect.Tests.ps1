param([string]$Source=(Join-Path (Split-Path $PSScriptRoot -Parent) 'DS213-UiWorker.ps1'))
$ErrorActionPreference='Stop';. $Source
$script:readCount=0;$script:openCount=0;$script:closeCount=0;$script:failRead=$false;$script:captureMode='valid';$script:connected=$true
function Open-Ds213{if(!$script:connected){throw 'fixture detach'};$script:openCount++;[pscustomobject]@{Instance=$script:openCount}}
function Close-Ds213($Device){$script:closeCount++}
function Read-Ds213Frame($Device){if($script:failRead){$script:connected=$false;throw 'fixture frame disconnect'};[pscustomobject]@{State='Ready';Instance=$Device.Instance}}
function Read-Ds213Capture($Device){$script:readCount++;if($script:captureMode -eq 'partial'){throw 'fixture partial block'};if($script:captureMode -eq 'null'){return $null};[pscustomobject]@{Format='ds213.raw-mixed.v1';Origin='synthetic';Count=16;Publication=42;A=[byte[]](1..16);B=[byte[]](16..1);C=[byte[]](@(0)*16);D=[byte[]](@(1)*16)}}
$script:failed=[Collections.Generic.List[string]]::new();$script:checks=0
function Check([bool]$ok,[string]$name){$script:checks++;if(!$ok){$script:failed.Add($name)}}
$d=Open-Ds213;$req=[pscustomobject]@{Kind='Capture'};$script:failRead=$true
$r=Invoke-Ds213UiCycle ([ref]$d) $req $null
Check ($r.Frame.State -eq 'Error' -and !$d -and $script:closeCount -eq 1) 'disconnect closes transport and reports frame error'
Check ($r.CommandOk -and $r.Capture.Count -eq 16 -and $r.Capture.Publication -eq 42 -and $r.Capture.C.Count -eq 16 -and $r.Capture.D.Count -eq 16) 'verified capture stays available after later frame disconnect'
Check ($r.CommandMessage -match 'Messblock|Aufnahme') 'message distinguishes capture result from transport loss'
$script:failRead=$false;$script:connected=$true;$r=Invoke-Ds213UiCycle ([ref]$d) $null $null
Check ($r.Frame.State -eq 'Ready' -and $script:readCount -eq 1 -and $script:openCount -eq 2) 'reconnect no replay of completed acquisition'
$r=Invoke-Ds213UiCycle ([ref]$d) $req ([pscustomobject]@{Active=$false})
Check (!$r.CommandOk -and !$r.Capture -and $script:readCount -eq 1) 'expired request reports failure without read'
$script:captureMode='partial';$r=Invoke-Ds213UiCycle ([ref]$d) $req $null
Check (!$r.CommandOk -and !$r.Capture) 'partial block rejected'
$script:captureMode='null';$r=Invoke-Ds213UiCycle ([ref]$d) $req $null
Check (!$r.CommandOk -and !$r.Capture) 'null block rejected not reported success'
$script:captureMode='valid';$r=Invoke-Ds213UiCycle ([ref]$d) $req ([pscustomobject]@{Active=$true})
Check ($r.CommandOk -and $r.Capture.Publication -eq 42 -and $r.Frame.State -eq 'Ready') 'normal valid captured block unchanged'
[pscustomobject]@{checks=$script:checks;failed=$script:failed.Count;errors=@($script:failed);capture_origin='synthetic';physical_device_used=$false}|ConvertTo-Json -Depth 3
if($script:failed.Count){exit 1}

if($script:failed.Count -eq 0){'DS213_CAPTURE_DISCONNECT_8_CHECKS_OK'}
