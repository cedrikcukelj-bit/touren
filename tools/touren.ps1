# Pflege von tours.json für die Motorradtouren-Seite.
#   .\tools\touren.ps1 -Tour  'https://calimoto.com/de/calimotour/...-tt-XXXX'     # Calimoto-Tour importieren/aktualisieren
#   .\tools\touren.ps1 -Stopp 'https://maps.app.goo.gl/...' -TourId XXXX [-Name 'Tanken']  # Zwischenstopp einbauen
#   .\tools\touren.ps1 -Loeschen XXXX                                              # Tour entfernen
#   .\tools\touren.ps1 -Liste
param([string]$Tour, [string]$Stopp, [string]$TourId, [string]$Name, [string]$Loeschen, [switch]$Liste)
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
$file = Join-Path $root 'tours.json'
$enc = New-Object Text.UTF8Encoding $false
$tours = @(); $script:keep = @()
if (Test-Path $file) { $tours = @(([IO.File]::ReadAllText($file, [Text.Encoding]::UTF8) | ConvertFrom-Json) | ForEach-Object { $_ }) }
function Save-Tours($list) {
  $json = ConvertTo-Json -InputObject @($list) -Depth 8 -Compress
  [IO.File]::WriteAllText($file, $json, $enc) }
function Get-Dist($a1, $o1, $a2, $o2) {
  $r = [math]::PI / 180; $dA = ($a2 - $a1) * $r; $dO = ($o2 - $o1) * $r
  $h = [math]::Sin($dA / 2) * [math]::Sin($dA / 2) + [math]::Cos($a1 * $r) * [math]::Cos($a2 * $r) * [math]::Sin($dO / 2) * [math]::Sin($dO / 2)
  return 12742000 * [math]::Asin([math]::Sqrt($h)) }

if ($Liste) { $tours | ForEach-Object { "{0} | {1} | {2} km | {3} Wegpunkte" -f $_.id, $_.name, $_.km, @($_.stops).Count }; return }

if ($Tour) {
  $tmp = Join-Path ([IO.Path]::GetTempPath()) 'tournav'
  $out = & (Join-Path $PSScriptRoot 'import-calimoto.ps1') -Url $Tour -OutDir $tmp
  $id = ([regex]'^OK (\S+)').Match(($out | Select-Object -Last 1)).Groups[1].Value
  if (-not $id) { throw "Import fehlgeschlagen: $out" }
  $t = [IO.File]::ReadAllText((Join-Path $tmp "$id.json"), [Text.Encoding]::UTF8).Trim([char]0xFEFF) | ConvertFrom-Json
  $t.PSObject.Properties.Remove('originalPunkte'); $t.PSObject.Properties.Remove('trackPunkte')
  $old = $tours | Where-Object { $_.id -eq $id }
  if ($old) { $t.name = $old.name  # Namen und vorhandene Zwischenstopps behalten
    foreach ($s in @($old.stops | Where-Object { $_.extra })) { $script:keep += , $s } }
  $tours = @($t) + @($tours | Where-Object { $_.id -ne $id })
  Save-Tours $tours
  "TOUR $id | $($t.name) | $($t.km) km"
  if ($script:keep) { foreach ($s in $script:keep) { & $PSCommandPath -Stopp "$($s.lat), $($s.lon)" -TourId $id -Name $s.name | Out-Null }; "  $($script:keep.Count) Zwischenstopp(s) übernommen" }
  return
}

if ($Stopp) {
  $t = $tours | Where-Object { $_.id -eq $TourId }
  if (-not $t) { throw "Tour '$TourId' nicht gefunden. Vorhanden: $(($tours | ForEach-Object id) -join ', ')" }
  $res = & (Join-Path $PSScriptRoot 'resolve-stop.ps1') -Eingabe $Stopp | Select-Object -Last 1 | ConvertFrom-Json
  if ($res.error) { throw "Stopp nicht gefunden: $($res.error)" }
  $nm = if ($Name) { $Name } elseif ($res.name) { $res.name } else { 'Zwischenstopp' }
  $s = @($t.stops); $best = [double]::MaxValue; $at = [math]::Max(1, $s.Count - 1)
  for ($i = 0; $i -lt $s.Count - 1; $i++) {
    $c = (Get-Dist $s[$i].lat $s[$i].lon $res.lat $res.lon) + (Get-Dist $res.lat $res.lon $s[$i + 1].lat $s[$i + 1].lon) - (Get-Dist $s[$i].lat $s[$i].lon $s[$i + 1].lat $s[$i + 1].lon)
    if ($c -lt $best) { $best = $c; $at = $i + 1 } }
  $prev = $s[$at - 1]
  $km = if ($null -ne $prev.km) { [math]::Round($prev.km + (Get-Dist $prev.lat $prev.lon $res.lat $res.lon) / 1000, 1) } else { $null }
  $new = [pscustomobject][ordered]@{ name = $nm; lat = $res.lat; lon = $res.lon; km = $km; exact = $true; extra = $true }
  $list = New-Object System.Collections.ArrayList; foreach ($x in $s) { [void]$list.Add($x) }; $list.Insert($at, $new)
  $t.stops = @($list)
  Save-Tours $tours
  "STOPP '$nm' ($($res.lat), $($res.lon)) in '$($t.name)' nach '$($prev.name)' bei km $km, Umweg ca. $([math]::Round($best/1000,1)) km"
  return
}

if ($Loeschen) {
  $n = @($tours).Count; $tours = @($tours | Where-Object { $_.id -ne $Loeschen })
  if (@($tours).Count -eq $n) { throw "Tour '$Loeschen' nicht gefunden." }
  Save-Tours $tours; "GELÖSCHT $Loeschen"; return
}
Get-Help $PSCommandPath
