param(
  [Parameter(Mandatory=$true)][string]$SourceIni = "D:\\_Progs\\02Business\\DeepSync\\langs\\zh-CN.ini",
  [string[]]$Targets = @('ar-SA','de-DE','es-ES','fr-FR','hi-IN','id-ID','it-IT','ja-JP','ko-KR','nl-NL','pl-PL','pt-BR','ru-RU','sv-SE','th-TH','tr-TR','vi-VN','zh-TW'),
  [ValidateSet('none','azure','deepl','google')] [string]$Provider = 'none'
)

$ErrorActionPreference = 'Stop'
$src = Get-Content -Path $SourceIni -Raw

function Protect-Placeholders {
  param([string]$text)
  # 保护 %s %d %.1f %% 与 {n} {name} 等占位符
  $map = @{}
  $i = 0
  $pattern = '%{1,2}|%\d*(?:\.\d+)?[sdif]|\{[^}]+\}'
  $text = [System.Text.RegularExpressions.Regex]::Replace($text, $pattern, {
    param($m)
    $key = "__PH_" + ($i++) + "__"
    $map[$key] = $m.Value
    return $key
  })
  return @{ Text = $text; Map = $map }
}

function Restore-Placeholders {
  param([string]$text, [hashtable]$map)
  foreach($k in $map.Keys){ $text = $text.Replace($k, $map[$k]) }
  return $text
}

function Translate-Text {
  param([string]$text,[string]$to)
  if ($Provider -eq 'none') { return $text }
  if ([string]::IsNullOrWhiteSpace($text)) { return $text }
  $pt = Protect-Placeholders $text
  $body = $pt.Text

  switch ($Provider) {
    'azure' {
      $key = $env:AZURE_TRANSLATOR_KEY
      $region = $env:AZURE_TRANSLATOR_REGION
      if (-not $key -or -not $region) { throw 'AZURE_TRANSLATOR_KEY/REGION not set' }
      $uri = "https://api.cognitive.microsofttranslator.com/translate?api-version=3.0&to=$to"
      $headers = @{ 'Ocp-Apim-Subscription-Key'=$key; 'Ocp-Apim-Subscription-Region'=$region; 'Content-Type'='application/json' }
      $payload = @(@{ 'Text' = $body }) | ConvertTo-Json
      $resp = Invoke-RestMethod -Method Post -Uri $uri -Headers $headers -Body $payload
      $out = $resp[0].translations[0].text
    }
    'deepl' {
      $key = $env:DEEPL_API_KEY
      if (-not $key) { throw 'DEEPL_API_KEY not set' }
      $uri = 'https://api-free.deepl.com/v2/translate'
      $resp = Invoke-RestMethod -Method Post -Uri $uri -Body @{ auth_key=$key; text=$body; target_lang=$to } 
      $out = $resp.translations[0].text
    }
    'google' {
      $key = $env:GOOGLE_API_KEY
      if (-not $key) { throw 'GOOGLE_API_KEY not set' }
      $uri = "https://translation.googleapis.com/language/translate/v2?key=$key"
      $payload = @{ q=$body; target=$to; format='text' } | ConvertTo-Json
      $resp = Invoke-RestMethod -Method Post -Uri $uri -ContentType 'application/json' -Body $payload
      $out = $resp.data.translations[0].translatedText
    }
  }
  return (Restore-Placeholders -text $out -map $pt.Map)
}

function Convert-Ini {
  param([string]$content,[string]$to)
  $lines = $content -split "\r?\n"
  $sb = New-Object System.Text.StringBuilder
  $date = Get-Date -Format 'yyyy-MM-dd HH:mm:ss'
  [void]$sb.AppendLine("; DeepSync MT Draft Language File")
  [void]$sb.AppendLine("; Target: $to")
  [void]$sb.AppendLine("; Encoding: UTF-8")
  [void]$sb.AppendLine("; Generated: $date")
  [void]$sb.AppendLine("; NOTE: Machine-translated draft, Needs Review")
  
  foreach($ln in $lines){
    if ($ln -match '^\s*;') { [void]$sb.AppendLine($ln); continue }
    if ($ln -match '^\s*\[') { [void]$sb.AppendLine($ln); continue }
    if ($ln -notmatch '=') { [void]$sb.AppendLine($ln); continue }
    $parts = $ln.Split('=')
    $k = $parts[0]
    $v = $parts[1..($parts.Length-1)] -join '='
    $tv = Translate-Text -text $v -to $to
    [void]$sb.AppendLine("$k=$tv")
  }
  return $sb.ToString()
}

$targetDir = Split-Path -Parent $SourceIni
foreach($t in $Targets){
  $outFile = Join-Path $targetDir ($t + '.ini')
  $newContent = Convert-Ini -content $src -to $t
  [System.IO.File]::WriteAllText($outFile, $newContent, [System.Text.Encoding]::UTF8)
  Write-Host "Translated -> $outFile (provider=$Provider)"
}
