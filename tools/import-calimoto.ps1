param(
  [Parameter(Mandatory)][string]$Url,
  [double]$SpacingKm = 10,      # Abstand der Google-Maps-Wegpunkte entlang der Spur
  [double]$ToleranceM = 25,     # Vereinfachung der gespeicherten Spur
  [string]$OutDir = "$PSScriptRoot\tours"
)
# Liest eine öffentlich geteilte Calimoto-Tour und baut daraus einen Tour-Datensatz für den Tour-Navigator.
$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

Add-Type -TypeDefinition @"
using System; using System.Collections.Generic; using System.Text;
public static class Trk {
  public static double Hav(double a1,double o1,double a2,double o2){
    double R=6371000, r=Math.PI/180, da=(a2-a1)*r, dO=(o2-o1)*r;
    double h=Math.Sin(da/2)*Math.Sin(da/2)+Math.Cos(a1*r)*Math.Cos(a2*r)*Math.Sin(dO/2)*Math.Sin(dO/2);
    return 2*R*Math.Asin(Math.Sqrt(h)); }
  // Douglas-Peucker in lokaler Meter-Projektion
  public static List<int> Simplify(double[] la,double[] lo,double tol){
    int n=la.Length; var keep=new bool[n]; keep[0]=keep[n-1]=true;
    double k=Math.Cos(la[0]*Math.PI/180)*111320, m=110540;
    var st=new Stack<int[]>(); st.Push(new[]{0,n-1});
    while(st.Count>0){ var s=st.Pop(); int a=s[0], b=s[1]; if(b<=a+1) continue;
      double ax=lo[a]*k, ay=la[a]*m, bx=lo[b]*k, by=la[b]*m, dx=bx-ax, dy=by-ay, L=dx*dx+dy*dy; double best=-1; int bi=-1;
      for(int i=a+1;i<b;i++){ double px=lo[i]*k-ax, py=la[i]*m-ay, d;
        if(L==0) d=Math.Sqrt(px*px+py*py); else { double t=Math.Max(0,Math.Min(1,(px*dx+py*dy)/L)); double qx=px-t*dx, qy=py-t*dy; d=Math.Sqrt(qx*qx+qy*qy);}
        if(d>best){best=d;bi=i;} }
      if(best>tol){ keep[bi]=true; st.Push(new[]{a,bi}); st.Push(new[]{bi,b}); } }
    var r=new List<int>(); for(int i=0;i<n;i++) if(keep[i]) r.Add(i); return r; }
  // Google Encoded Polyline (5 Nachkommastellen)
  public static string Encode(double[] la,double[] lo,List<int> idx){
    var sb=new StringBuilder(); long pa=0, po=0;
    foreach(int i in idx){ long a=(long)Math.Round(la[i]*1e5), o=(long)Math.Round(lo[i]*1e5); Enc(a-pa,sb); Enc(o-po,sb); pa=a; po=o; }
    return sb.ToString(); }
  static void Enc(long v,StringBuilder sb){ v = v<0 ? ~(v<<1) : (v<<1); while(v>=0x20){ sb.Append((char)((0x20|(v&0x1f))+63)); v>>=5; } sb.Append((char)(v+63)); }
}
"@

$html = (Invoke-WebRequest -UseBasicParsing -Uri $Url -UserAgent 'Mozilla/5.0 TourNavigator').Content
$pointsUrl = ([regex]'https://parse-file-storage\.s3\.amazonaws\.com/parse-files/[A-Za-z0-9_]+_points[A-Za-z_]*\.json').Match($html).Value
if (-not $pointsUrl) { throw 'Keine Routenpunkte auf der Seite gefunden. Ist es ein öffentlicher Tour-Link (…/calimotour/…)?' }
$title = [Net.WebUtility]::HtmlDecode(([regex]'<title>([^<]*)</title>').Match($html).Groups[1].Value).Trim()
$desc  = [Net.WebUtility]::HtmlDecode(([regex]'og:description" content="([^"]*)"').Match($html).Groups[1].Value).Trim()
$dur   = ([regex]'\\"duration\\":(\d+)').Match($html).Groups[1].Value

$raw = (Invoke-WebRequest -UseBasicParsing -Uri $pointsUrl).Content
if ($raw -is [byte[]]) { $raw = [Text.Encoding]::UTF8.GetString($raw) }   # manche Dateien kommen als application/octet-stream
$pts = ($raw | ConvertFrom-Json).points
$n = $pts.Count
$la = New-Object double[] $n; $lo = New-Object double[] $n
for ($i = 0; $i -lt $n; $i++) { $la[$i] = [double]$pts[$i][0]; $lo[$i] = [double]$pts[$i][1] }

# Distanz entlang der Spur und Wegpunkte alle $SpacingKm
$stops = New-Object System.Collections.ArrayList
[void]$stops.Add([ordered]@{ name = 'Start'; lat = [math]::Round($la[0],5); lon = [math]::Round($lo[0],5); km = 0; exact = $true })
$cum = 0.0; $next = $SpacingKm * 1000
for ($i = 1; $i -lt $n; $i++) {
  $cum += [Trk]::Hav($la[$i-1],$lo[$i-1],$la[$i],$lo[$i])
  if ($cum -ge $next -and $i -lt $n - 1) {
    [void]$stops.Add([ordered]@{ name = "km $([math]::Round($cum/1000))"; lat = [math]::Round($la[$i],5); lon = [math]::Round($lo[$i],5); km = [math]::Round($cum/1000,1); exact = $true })
    $next += $SpacingKm * 1000
  }
}
$round = [Trk]::Hav($la[0],$lo[0],$la[$n-1],$lo[$n-1]) -lt 800
$km = [math]::Round($cum/1000)
# letzter Zwischenpunkt zu nah am Ziel? weglassen
if ($stops.Count -gt 1 -and ($km - $stops[$stops.Count-1].km) -lt $SpacingKm/3) { $stops.RemoveAt($stops.Count-1) }
[void]$stops.Add([ordered]@{ name = $(if ($round) { 'Ziel (= Start)' } else { 'Ziel' }); lat = [math]::Round($la[$n-1],5); lon = [math]::Round($lo[$n-1],5); km = $km; exact = $true })

# gespeicherte Spur vereinfachen, höchstens ~2500 Punkte
$tol = $ToleranceM
do { $idx = [Trk]::Simplify($la,$lo,$tol); $tol *= 1.5 } while ($idx.Count -gt 2500)
$poly = [Trk]::Encode($la,$lo,$idx)

$id = ([regex]'tt-([A-Za-z0-9]+)').Match($Url).Groups[1].Value
if (-not $id) { $id = [string][DateTimeOffset]::UtcNow.ToUnixTimeSeconds() }
$dauer = ''
if ($dur) { $s = [int]$dur; $dauer = '{0} h {1:00} min' -f [math]::Floor($s/3600), [math]::Floor(($s%3600)/60) }

$tour = [ordered]@{
  id = $id; name = $title; beschreibung = $desc; km = $km; dauer = $dauer; rundtour = $round
  quelle = $Url; importiert = (Get-Date).ToString('yyyy-MM-dd HH:mm')
  stops = @($stops); track = $poly; trackPunkte = $idx.Count; originalPunkte = $n
}
New-Item -ItemType Directory -Force $OutDir | Out-Null
$out = Join-Path $OutDir "$id.json"
$tour | ConvertTo-Json -Depth 6 -Compress | Out-File -Encoding utf8 $out
"OK $id | $title | $km km | $dauer | Rundtour: $round | $($stops.Count) Wegpunkte | Spur $($idx.Count)/$n Punkte | $out"
