function Get-EnglishSource([string]$source) {
    $code=[IO.File]::ReadAllText($source).Replace('$script:englishUI = $false','$script:englishUI = $true')
    foreach($file in 'poe2-well.ps1','poe2-well-ui.ps1') {
        $include=". (Join-Path `$script:toolsDirData '$file')"
        if (!$code.Contains($include)) {throw "Missing include $file"}
        $code=$code.Replace($include,[IO.File]::ReadAllText((Join-Path $PSScriptRoot $file)))
    }
    $map=[Collections.Generic.Dictionary[string,string]]::new([StringComparer]::Ordinal)
    $catalog=Get-Content (Join-Path $PSScriptRoot ui-en.json) -Raw -Encoding UTF8 | ConvertFrom-Json
    foreach ($p in $catalog.PSObject.Properties) {$map.Add($p.Name,$p.Value)}
    $tokens=$errors=$null
    $null=[Management.Automation.Language.Parser]::ParseInput($code,[ref]$tokens,[ref]$errors)
    if ($errors) {throw $errors[0]}
    $result=[Text.StringBuilder]::new($code)
    [array]::Reverse($tokens)
    foreach ($t in $tokens) {
        if ($t.Kind -notin 'StringLiteral','StringExpandable' -or $t.Text -notmatch '[\p{IsCJKUnifiedIdeographs}]') {continue}
        $key=$t.Text.Substring(1,$t.Text.Length-2)
        if ($map.ContainsKey($key)) {
            $i=$t.Extent.StartOffset+1
            [void]$result.Remove($i,$key.Length).Insert($i,$map[$key])
        }
    }
    $code=$result.ToString()
    $null=[Management.Automation.Language.Parser]::ParseInput($code,[ref]$null,[ref]$errors)
    if ($errors) {throw $errors[0]}
    return $code
}
