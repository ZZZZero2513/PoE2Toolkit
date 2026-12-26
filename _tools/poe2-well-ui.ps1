$pageWell=New-Object Windows.Forms.TabPage
$pageWell.Text='灵魂之井'
$pageWell.BackColor=$C_BG
$script:tabs.TabPages.Add($pageWell)
$null=New-UiLabel $pageWell '显示三项词缀时自动识别。F7 重新扫描，F9 清除。' 14 16 590 25 $C_FG
$script:wellPicker=New-Object Windows.Forms.ComboBox
$script:wellPicker.DropDownStyle='DropDownList'
$script:wellPicker.SetBounds(14,56,295,28)
$script:wellPicker.BackColor=$C_PANEL
$script:wellPicker.ForeColor=$C_FG
$pageWell.Controls.Add($script:wellPicker)
$script:wellKeys=@($script:wellData.Keys|Sort-Object)
[void]$script:wellPicker.Items.Add('自动识别 / Auto')
foreach($key in $script:wellKeys) {
    $title=$key.Replace('_',' ').Replace(' dex',' DEX').Replace(' str',' STR').Replace(' int',' INT')
    [void]$script:wellPicker.Items.Add($title)
}
$script:wellPicker.SelectedIndex=0
$wellScan=New-UiButton $pageWell '扫描 (F7)' 324 53 110 31
$wellClear=New-UiButton $pageWell '清除 (F9)' 448 53 110 31
$null=New-UiLabel $pageWell 'T1 最高 · 固定 无数值词缀 · - 无法确认 · PoE2DB' 14 102 580 28 $C_DIM
$script:wellInfo=New-UiLabel $pageWell '' 14 149 580 420 $C_FG
$script:wellOverlay=New-Object Windows.Forms.Form
$script:wellOverlay.FormBorderStyle='None'
$script:wellOverlay.StartPosition='Manual'
$script:wellOverlay.ShowInTaskbar=$false
$script:wellOverlay.TopMost=$true
$script:wellOverlay.BackColor=[Drawing.Color]::Fuchsia
$script:wellOverlay.TransparencyKey=$script:wellOverlay.BackColor
$script:wellOverlay.Add_Load({
    $h=$script:wellOverlay.Handle
    [void][RW.U]::SetWindowLong($h,-20,([RW.U]::GetWindowLong($h,-20) -bor 0x080000A0))
})
$script:wellLabels=@(foreach($i in 0..2) {
    $badge=New-Object Windows.Forms.Label
    $badge.TextAlign='MiddleCenter'
    $badge.BackColor=$C_BG
    $badge.Font=[Drawing.Font]::new('Segoe UI',13,[Drawing.FontStyle]::Bold)
    $script:wellOverlay.Controls.Add($badge)
    $badge
})
$script:wellPicker.Add_SelectedIndexChanged({
    $script:wellBase=if ($script:wellPicker.SelectedIndex -gt 0) {$script:wellKeys[$script:wellPicker.SelectedIndex-1]} else {'Auto'}
    Clear-Well
    Save-ToolkitSettings
})
$wellScan.Add_Click({Invoke-WellScan})
$wellClear.Add_Click({Clear-Well})
