param([ValidateSet('main','options','roles')][string]$Mode = 'main')
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
$root = Split-Path -Parent $PSScriptRoot
Push-Location $root
try {
    $json = (& npx --yes --package fengari-node-cli fengari tools/preview_raidmana.lua $Mode) -join "`n"
    if ($json -notmatch '^\[') { throw "Preview Lua did not produce JSON: $json" }
    $nodes = $json | ConvertFrom-Json
    New-Item -ItemType Directory -Force output | Out-Null
    $json | Set-Content -Encoding UTF8 "output/raidmana-preview-$Mode.json"
    $bitmap = New-Object System.Drawing.Bitmap 1100,820
    $g = [System.Drawing.Graphics]::FromImage($bitmap)
    $g.Clear([System.Drawing.Color]::FromArgb(255,23,27,31))
    $g.TextRenderingHint = [System.Drawing.Text.TextRenderingHint]::AntiAliasGridFit
    $g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
    function Color($value, $fallback) {
        if ($null -eq $value) { return $fallback }
        $alpha = if ($value.Count -gt 3) { [int]([double]$value[3] * 255) } else { 255 }
        return [System.Drawing.Color]::FromArgb($alpha, [int]([double]$value[0]*255), [int]([double]$value[1]*255), [int]([double]$value[2]*255))
    }
    function Fill($color, $x, $y, $w, $h) {
        if ($w -le 0 -or $h -le 0) { return }
        $brush = New-Object System.Drawing.SolidBrush $color
        $g.FillRectangle($brush,[single]$x,[single]$y,[single]$w,[single]$h); $brush.Dispose()
    }
    $art = $null
    $artPath = Join-Path $root 'RaidManaForever.png'
    if (Test-Path $artPath) { $art = [System.Drawing.Image]::FromFile($artPath) }
    $layerOrder = @{ BACKGROUND = 0; BORDER = 1; ARTWORK = 2; OVERLAY = 3 }
    foreach ($node in ($nodes | Sort-Object @{Expression={ if ($_.kind -eq 'Texture' -or $_.kind -eq 'FontString') { $_.level - 1 } else { $_.level } }}, @{Expression={ if ($_.kind -eq 'Texture' -or $_.kind -eq 'FontString') { $layerOrder[$_.layer] + 1 } else { 0 } }}, id)) {
        $x, $y, $w, $h = [single]$node.x,[single]$node.y,[single]$node.width,[single]$node.height
        if ($node.kind -eq 'Button' -and -not $node.background) { Fill ([System.Drawing.Color]::FromArgb(255,44,48,56)) $x $y $w $h; $node | Add-Member -NotePropertyName border -NotePropertyValue @(0.3,0.35,0.42,1) -Force }
        if ($node.background) { Fill (Color $node.background ([System.Drawing.Color]::Transparent)) $x $y $w $h }
        if ($node.border -and $w -gt 0 -and $h -gt 0) {
            $pen = New-Object System.Drawing.Pen (Color $node.border ([System.Drawing.Color]::Transparent))
            $g.DrawRectangle($pen,$x,$y,($w-1),($h-1)); $pen.Dispose()
        }
        if ($node.kind -eq 'Texture') {
            if ($node.color) { Fill (Color $node.color ([System.Drawing.Color]::Transparent)) $x $y $w $h }
            elseif ($art -and $node.texture -match 'RaidManaForever\.png$') { $g.DrawImage($art,$x,$y,$w,$h) }
        }
        if ($node.text) {
            $text = [regex]::Replace([string]$node.text,'\|c[0-9a-fA-F]{8}|\|r','')
            $text = [regex]::Replace($text,'\|T.*?\|t','* ')
            $size = if ($node.font -match 'Large') { 18 } elseif ($node.font -match 'Small') { 11 } else { 12 }
            $font = New-Object System.Drawing.Font 'Segoe UI',$size,([System.Drawing.FontStyle]::Regular),([System.Drawing.GraphicsUnit]::Pixel)
            $color = Color $node.textColor ([System.Drawing.Color]::FromArgb(230,231,235))
            if (-not $node.enabled) { $color = [System.Drawing.Color]::FromArgb(107,113,122) }
            $brush = New-Object System.Drawing.SolidBrush $color
            $format = New-Object System.Drawing.StringFormat
            $format.Trimming = [System.Drawing.StringTrimming]::EllipsisCharacter
            if ($node.kind -eq 'Button') {
                $format.Alignment = [System.Drawing.StringAlignment]::Center
                $format.LineAlignment = [System.Drawing.StringAlignment]::Center
                $format.FormatFlags = [System.Drawing.StringFormatFlags]::NoWrap
            } elseif ($node.justify -eq 'RIGHT') { $format.Alignment = [System.Drawing.StringAlignment]::Far; $format.FormatFlags = [System.Drawing.StringFormatFlags]::NoWrap } elseif ($node.wordWrap -eq $false) { $format.FormatFlags = [System.Drawing.StringFormatFlags]::NoWrap }
            if ($node.insets) { $x += $node.insets[0]; $y += $node.insets[2]; $w -= $node.insets[0]+$node.insets[1] }
            if ($w -le 0) { $w = [single]($g.MeasureString($text,$font).Width + 4) }
            if ($h -le 0) { $h = [single]($g.MeasureString($text,$font,[int]$w).Height + 3) }
            $rectangle = New-Object System.Drawing.RectangleF $x,$y,$w,$h
            $g.DrawString($text,$font,$brush,$rectangle,$format)
            $format.Dispose(); $brush.Dispose(); $font.Dispose()
        }
    }
    $captionFont = New-Object System.Drawing.Font 'Segoe UI',11
    $captionBrush = New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb(142,153,167))
    $g.DrawString('DEVELOPMENT PREVIEW - generated from Lua frame geometry; not an in-game screenshot.',$captionFont,$captionBrush,70,790)
    $captionBrush.Dispose(); $captionFont.Dispose()
    $bitmap.Save((Join-Path $root "output/raidmana-preview-$Mode.png"),[System.Drawing.Imaging.ImageFormat]::Png)
    if ($art) { $art.Dispose() }; $g.Dispose(); $bitmap.Dispose()
    Write-Output "output/raidmana-preview-$Mode.png"
} finally { Pop-Location }
