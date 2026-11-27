# VIctory-iSKi-Nvidia launcher window (Windows Forms, built into Windows).
# Settings: game folder, Series S / X, update before Play. Buttons run
# scripts\play.ps1 (update / build / play) and show its output live.
# Start it with Launcher.cmd, or: powershell -STA -File scripts\launcher.ps1
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()

$Home_    = Join-Path $env:LOCALAPPDATA 'VIctory-iSKi-Nvidia'
$Settings = Join-Path $Home_ 'settings.json'
$RepoUrl  = 'https://github.com/theiski/VIctory-iSKi-Nvidia'
New-Item -ItemType Directory -Force $Home_ | Out-Null

function Get-PlayScript {
    foreach ($p in (Join-Path $PSScriptRoot 'play.ps1'), (Join-Path $Home_ 'repo\scripts\play.ps1')) {
        if (Test-Path $p) { return $p }
    }
    return $null
}
function Read-Settings {
    $s = @{ Game = ''; SeriesX = $false; UpdateBeforePlay = $true }
    if (Test-Path $Settings) {
        $j = Get-Content $Settings -Raw | ConvertFrom-Json
        foreach ($k in @($s.Keys)) { if ($null -ne $j.$k) { $s[$k] = $j.$k } }
    }
    return $s
}
function Save-Settings {
    @{ Game = $gameBox.Text.Trim(); SeriesX = ($consoleBox.SelectedIndex -eq 1); UpdateBeforePlay = $updateCheck.Checked } |
        ConvertTo-Json | Set-Content $Settings
}

# --- window ------------------------------------------------------------------
$form = New-Object Windows.Forms.Form
$form.Text = 'VIctory-iSKi-Nvidia'
$form.Size = New-Object Drawing.Size(820, 560)
$form.MinimumSize = New-Object Drawing.Size(640, 420)
$form.StartPosition = 'CenterScreen'
$form.Font = New-Object Drawing.Font('Segoe UI', 9)

function New-Control($type, $text, $x, $y, $w, $h) {
    $c = New-Object "Windows.Forms.$type"
    $c.Text = $text; $c.Location = New-Object Drawing.Point($x, $y); $c.Size = New-Object Drawing.Size($w, $h)
    $form.Controls.Add($c); return $c
}

$null = New-Control Label 'Game folder (your own copy, with game_scarlett_master.exe):' 12 12 500 20
$gameBox = New-Control TextBox '' 12 34 680 24
$gameBox.Anchor = 'Top, Left, Right'
$browse = New-Control Button 'Browse...' 700 32 92 28
$browse.Anchor = 'Top, Right'

$null = New-Control Label 'Console profile:' 12 72 100 20
$consoleBox = New-Control ComboBox '' 115 69 150 24
$consoleBox.DropDownStyle = 'DropDownList'
[void]$consoleBox.Items.AddRange(@('Series S (faster)', 'Series X'))
$updateCheck = New-Control CheckBox 'Update from GitHub before Play' 290 70 260 24

$playBtn   = New-Control Button 'Play'        12  106 110 34
$playBtn.Font = New-Object Drawing.Font('Segoe UI', 10, [Drawing.FontStyle]::Bold)
$updateBtn = New-Control Button 'Update'      130 106 100 34
$buildBtn  = New-Control Button 'Build'       238 106 100 34
$stopBtn   = New-Control Button 'Stop'        346 106 80  34
$logsBtn   = New-Control Button 'Open logs'   434 106 100 34
$gitBtn    = New-Control Button 'GitHub page' 542 106 100 34
$stopBtn.Enabled = $false

$status = New-Control Label 'Ready.' 12 148 780 20
$status.Anchor = 'Top, Left, Right'
$out = New-Control TextBox '' 12 170 780 340
$out.Multiline = $true; $out.ReadOnly = $true; $out.ScrollBars = 'Both'; $out.WordWrap = $false
$out.Font = New-Object Drawing.Font('Consolas', 9)
$out.Anchor = 'Top, Bottom, Left, Right'

$s = Read-Settings
$gameBox.Text = $s.Game
$consoleBox.SelectedIndex = [int][bool]$s.SeriesX
$updateCheck.Checked = [bool]$s.UpdateBeforePlay

# --- running play.ps1 ----------------------------------------------------------
# The child writes to a file and a timer reads it: .NET output events would run
# PowerShell code off the UI thread, which Windows PowerShell 5.1 cannot do.
$script:proc = $null; $script:outFile = $null; $script:pos = 0
$timer = New-Object Windows.Forms.Timer
$timer.Interval = 300

function Read-NewOutput {
    if (-not $script:outFile -or -not (Test-Path $script:outFile)) { return }
    $fs = [IO.File]::Open($script:outFile, 'Open', 'Read', 'ReadWrite')
    try {
        if ($fs.Length -le $script:pos) { return }
        $fs.Position = $script:pos
        $reader = New-Object IO.StreamReader($fs)
        $text = $reader.ReadToEnd(); $script:pos = $fs.Length
    } finally { $fs.Dispose() }
    $text = $text -replace "$([char]27)\[[0-9;]*m", '' -replace "(?<!`r)`n", "`r`n"
    $out.AppendText($text)
}
function Set-Busy([bool]$busy) {
    foreach ($b in $playBtn, $updateBtn, $buildBtn, $browse) { $b.Enabled = -not $busy }
    $stopBtn.Enabled = $busy
}
function Start-Job_([string]$label, [string[]]$playArgs) {
    $script_ = Get-PlayScript
    if (-not $script_) {
        if (-not (Get-Command git -ErrorAction SilentlyContinue)) {
            [Windows.Forms.MessageBox]::Show('Git is missing. Install it with: winget install Git.Git', 'VIctory-iSKi-Nvidia') | Out-Null; return
        }
        $label = 'Downloading the fork (first time)'
        $cmd = "git clone --progress $RepoUrl.git `"$(Join-Path $Home_ 'repo')`""
    } else {
        $cmd = "powershell -NoProfile -ExecutionPolicy Bypass -File `"$script_`" " + ($playArgs -join ' ')
    }
    Save-Settings
    $out.Clear(); $status.Text = "$label..."
    $script:outFile = Join-Path $Home_ 'launcher-output.txt'
    Set-Content $script:outFile '' ; $script:pos = 0
    $script:proc = Start-Process cmd.exe -ArgumentList "/c $cmd > `"$script:outFile`" 2>&1" -WindowStyle Hidden -PassThru
    $script:label = $label
    Set-Busy $true; $timer.Start()
}
$timer.Add_Tick({
    Read-NewOutput
    if ($script:proc -and $script:proc.HasExited) {
        $timer.Stop(); Read-NewOutput
        $code = $script:proc.ExitCode
        $status.Text = if ($code -eq 0) { "$($script:label): done." } else { "$($script:label): stopped (exit $code). See the output below." }
        $script:proc = $null; Set-Busy $false
    }
})
function Get-GameArgs {
    $g = $gameBox.Text.Trim()
    if (-not $g -or -not (Test-Path (Join-Path $g 'game_scarlett_master.exe'))) {
        [Windows.Forms.MessageBox]::Show('Choose your game folder first (the one with game_scarlett_master.exe).', 'VIctory-iSKi-Nvidia') | Out-Null
        return $null
    }
    $a = @('-Game', "`"$g`"")
    if ($consoleBox.SelectedIndex -eq 1) { $a += '-SeriesX' }
    if (-not $updateCheck.Checked) { $a += '-NoUpdate' }
    return , $a
}

# --- buttons ---------------------------------------------------------------------
$browse.Add_Click({
    $d = New-Object Windows.Forms.FolderBrowserDialog
    $d.Description = 'Your game folder (with game_scarlett_master.exe)'
    if ($gameBox.Text) { $d.SelectedPath = $gameBox.Text }
    if ($d.ShowDialog() -eq 'OK') { $gameBox.Text = $d.SelectedPath; Save-Settings }
})
$playBtn.Add_Click({ $a = Get-GameArgs; if ($a) { Start-Job_ 'Play' $a } })
$updateBtn.Add_Click({ Start-Job_ 'Update' @('-Only', 'update') })
$buildBtn.Add_Click({ Start-Job_ 'Build' @('-Only', 'build', '-NoUpdate') })
$stopBtn.Add_Click({
    if ($script:proc -and -not $script:proc.HasExited) {
        & taskkill.exe /PID $script:proc.Id /T /F | Out-Null
        $status.Text = "$($script:label): stopped by you."
    }
})
$logsBtn.Add_Click({ $l = New-Item -ItemType Directory -Force (Join-Path $Home_ 'logs'); Start-Process explorer.exe $l.FullName })
$gitBtn.Add_Click({ Start-Process $RepoUrl })
$form.Add_FormClosing({ Save-Settings })

if (-not (Get-PlayScript)) { $status.Text = 'First time: press Update to download the fork, then Play.' }
[void]$form.ShowDialog()
