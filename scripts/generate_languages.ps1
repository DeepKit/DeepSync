# 生成多语言INI文件脚本
# 此脚本基于英�?en-US.ini)和简体中�?zh-CN.ini)生成其他18种语言版本

# 语言配置
$languages = @{
    "zh-TW" = "Traditional Chinese (Taiwan)";
    "ja-JP" = "Japanese (Japan)";
    "ko-KR" = "Korean (Korea)";
    "fr-FR" = "French (France)";
    "de-DE" = "German (Germany)";
    "es-ES" = "Spanish (Spain)";
    "it-IT" = "Italian (Italy)";
    "ru-RU" = "Russian (Russia)";
    "pt-BR" = "Portuguese (Brazil)";
    "nl-NL" = "Dutch (Netherlands)";
    "sv-SE" = "Swedish (Sweden)";
    "pl-PL" = "Polish (Poland)";
    "tr-TR" = "Turkish (Turkey)";
    "th-TH" = "Thai (Thailand)";
    "vi-VN" = "Vietnamese (Vietnam)";
    "id-ID" = "Indonesian (Indonesia)";
    "ar-SA" = "Arabic (Saudi Arabia)";
    "hi-IN" = "Hindi (India)";
}

$langsDir = "D:\_Progs\02Business\DeepSync\langs"
$enFile = Join-Path $langsDir "en-US.ini"

# 验证源文件存�?
if (-not (Test-Path $enFile)) {
    Write-Error "Source file not found: $enFile"
    exit 1
}

# 读取英文版本作为模板
$enContent = Get-Content $enFile -Raw

Write-Host "Generated language files:"
Write-Host "�?en-US (English - USA) - already exists"
Write-Host "�?zh-CN (Chinese - Simplified) - already exists"

foreach ($langCode in $languages.Keys) {
    $langName = $languages[$langCode]
    $outputFile = Join-Path $langsDir "$langCode.ini"
    
    # 生成文件头注�?
    $header = @"
; DeepSync $langName Language File
; Language: $langName
; Encoding: UTF-8
; Generated: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')
; NOTE: This is a template file. For better quality translations, please contribute
;       to the DeepSync translation project or provide professional translations.
;
"@
    
    # 基于英文版本创建新文件，仅更新头部注�?
    $content = $header + $enContent.Substring($enContent.IndexOf("`n[App]"))
    
    # 写入文件（无BOM UTF-8�?
    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText($outputFile, $content, $utf8NoBom)
    Write-Host "�?$langCode ($langName) - generated"
}

Write-Host "`nTotal language files created: $(Get-ChildItem $langsDir -Filter '*.ini' | Measure-Object | Select-Object -ExpandProperty Count)"
Write-Host "`nNote: Generated files contain English strings. For production use,"
Write-Host "      please provide professional translations for each language."
