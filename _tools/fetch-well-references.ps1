param([string]$OutputDir)
New-Item -ItemType Directory -Force -Path $OutputDir|Out-Null
$bases=(Get-Content (Join-Path $PSScriptRoot 'poe2-well-ranges.json') -Raw -Encoding UTF8|ConvertFrom-Json).PSObject.Properties.Name
foreach($base in $bases){
 $h=(Invoke-WebRequest "https://poe2db.tw/us/$base").Content
 $urls=[regex]::Matches($h,'src="(https://cdn.poe2db.tw/image/Art/2DItems/[^"]+/[Bb]ase[Tt]ypes/[^"]+.webp)"')|ForEach-Object {$_.Groups[1].Value}|Sort-Object -Unique
 foreach($url in $urls){
  $path=Join-Path $OutputDir ($base+'-'+($url.Split('/')[-1]))
  if(!(Test-Path -LiteralPath $path)){Invoke-WebRequest $url -OutFile $path -TimeoutSec 12}
 }
}


