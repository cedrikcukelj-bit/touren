param([Parameter(Mandatory)][string]$Eingabe)
# Löst einen Zwischenstopp (Google-Maps-Link, Kurzlink oder Ortsname) in Name + Koordinaten auf.
# Ausgabe: JSON {"name":..,"lat":..,"lon":..} oder {"error":..}
$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$UA = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) TourNavigator'

function Get-Coords([string]$t) {
  try { $t = [Uri]::UnescapeDataString($t.Replace('+', ' ')) } catch {}
  foreach ($re in '!3d(-?\d{1,2}\.\d+)!4d(-?\d{1,3}\.\d+)', '[?&](?:q|query|ll|destination|daddr|center)=(-?\d{1,2}\.\d+)\s*,\s*(-?\d{1,3}\.\d+)', '@(-?\d{1,2}\.\d+),(-?\d{1,3}\.\d+)', '^\s*(-?\d{1,2}\.\d+)\s*[,;]\s*(-?\d{1,3}\.\d+)\s*$') {
    $m = [regex]::Match($t, $re); if ($m.Success) { return @([double]$m.Groups[1].Value, [double]$m.Groups[2].Value) } }
  return $null }
function Get-PlaceName([string]$t) {
  try { $t = [Uri]::UnescapeDataString($t.Replace('+', ' ')) } catch {}
  $m = [regex]::Match($t, '/place/([^/@?]+)'); if ($m.Success) { return $m.Groups[1].Value.Trim() }
  $m = [regex]::Match($t, '[?&](?:q|query)=([^&]+)'); if ($m.Success -and -not (Get-Coords $m.Value)) { return $m.Groups[1].Value.Trim() }
  return '' }
function Out-Result($name, $c) { [ordered]@{ name = $name; lat = [math]::Round($c[0], 5); lon = [math]::Round($c[1], 5) } | ConvertTo-Json -Compress; exit 0 }

$in = $Eingabe.Trim()
$c = Get-Coords $in
if ($c) { Out-Result (Get-PlaceName $in) $c }

if ($in -match '^https?://') {
  # Weiterleitungen einzeln verfolgen (Kurzlinks wie maps.app.goo.gl), Koordinaten aus jeder Zieladresse lesen
  $url = $in; $name = ''
  for ($i = 0; $i -lt 8; $i++) {
    $req = [Net.HttpWebRequest]::Create($url); $req.AllowAutoRedirect = $false; $req.UserAgent = $UA
    $req.Headers.Add('Accept-Language', 'de'); $req.CookieContainer = New-Object Net.CookieContainer
    try { $res = $req.GetResponse() } catch [Net.WebException] { $res = $_.Exception.Response }
    $loc = $res.Headers['Location']
    if (-not $loc) {
      $body = (New-Object IO.StreamReader($res.GetResponseStream())).ReadToEnd(); $res.Close()
      $n = Get-PlaceName $url; if ($n) { $name = $n }
      $c = Get-Coords $body
      if (-not $c) { $m = [regex]::Match($body, '\[\[\[[\d.]+,(-?\d{1,3}\.\d+),(-?\d{1,2}\.\d+)\]'); if ($m.Success) { $c = @([double]$m.Groups[2].Value, [double]$m.Groups[1].Value) } }
      if ($c) { Out-Result $name $c }
      break }
    $res.Close()
    if ($loc -notmatch '^https?://') { $loc = (New-Object Uri((New-Object Uri $url), $loc)).AbsoluteUri }
    $cm = [regex]::Match($loc, '[?&]continue=([^&]+)'); if ($loc -match 'consent\.google' -and $cm.Success) { $loc = [Uri]::UnescapeDataString($cm.Groups[1].Value) }
    $n = Get-PlaceName $loc; if ($n) { $name = $n }
    $c = Get-Coords $loc; if ($c) { Out-Result $name $c }
    $url = $loc }
  if ($name) { $in = $name } else { @{ error = 'Link enthält keinen Ort.' } | ConvertTo-Json -Compress; exit 1 }
}

# Ortsname: über OpenStreetMap (Nominatim) suchen
$q = [Uri]::EscapeDataString($in)
$r = Invoke-RestMethod -Uri "https://nominatim.openstreetmap.org/search?format=json&limit=1&countrycodes=de,pl,cz,at,ch,nl,dk&q=$q" -UserAgent 'TourNavigator/1.0'
if ($r -and $r.Count -gt 0) { Out-Result ($in) @([double]$r[0].lat, [double]$r[0].lon) }
@{ error = 'Ort nicht gefunden.' } | ConvertTo-Json -Compress; exit 1
