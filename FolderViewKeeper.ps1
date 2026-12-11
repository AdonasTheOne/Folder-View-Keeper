param(
    [switch]$Tray,
    [switch]$ApplyOnce,
    [switch]$SelfTest,
    [string]$SettingsPath
)

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

[System.Windows.Forms.Application]::EnableVisualStyles()

$script:AppName = 'Folder View Keeper'
$script:AppVersion = '0.1.0'
$script:ScriptPath = $MyInvocation.MyCommand.Path
$script:AppDirectory = Split-Path -Parent $script:ScriptPath

if ([string]::IsNullOrWhiteSpace($SettingsPath)) {
    $localData = [Environment]::GetFolderPath('LocalApplicationData')
    $script:DataDirectory = Join-Path $localData 'FolderViewKeeper'
    $script:SettingsPath = Join-Path $script:DataDirectory 'settings.json'
} else {
    $script:SettingsPath = [System.IO.Path]::GetFullPath($SettingsPath)
    $script:DataDirectory = Split-Path -Parent $script:SettingsPath
}

$script:ViewModes = [ordered]@{
    'Details'           = @{ Mode = 4; Size = 16 }
    'List'              = @{ Mode = 3; Size = 16 }
    'Small icons'       = @{ Mode = 2; Size = 16 }
    'Medium icons'      = @{ Mode = 1; Size = 48 }
    'Large icons'       = @{ Mode = 1; Size = 96 }
    'Extra large icons' = @{ Mode = 1; Size = 256 }
    'Tiles'             = @{ Mode = 6; Size = 48 }
    'Content'           = @{ Mode = 8; Size = 32 }
    'Leave unchanged'   = @{ Mode = 0; Size = 0 }
}

$script:Columns = [ordered]@{
    'Name'          = 'System.ItemNameDisplay'
    'Date modified' = 'System.DateModified'
    'Type'          = 'System.ItemTypeText'
    'Size'          = 'System.Size'
    'Date created'  = 'System.DateCreated'
    'Extension'     = 'System.FileExtension'
    'Leave unchanged' = ''
}

$script:GroupColumns = [ordered]@{
    'None'          = 'System.Null'
    'Name'          = 'System.ItemNameDisplay'
    'Date modified' = 'System.DateModified'
    'Type'          = 'System.ItemTypeText'
    'Size'          = 'System.Size'
    'Date created'  = 'System.DateCreated'
    'Leave unchanged' = ''
}

function New-DefaultProfile {
    [pscustomobject]@{
        ViewMode      = 'Details'
        SortBy        = 'Name'
        SortDirection = 'Ascending'
        GroupBy       = 'None'
    }
}

function New-DefaultSettings {
    [pscustomobject]@{
        Version          = 1
        Enabled          = $true
        EnforceGlobally  = $true
        PollMilliseconds = 800
        StartWithWindows = $false
        DefaultProfile   = New-DefaultProfile
        Rules            = @()
    }
}

function Add-MissingProperty {
    param($Object, [string]$Name, $Value)
    if ($null -eq $Object.PSObject.Properties[$Name]) {
        $Object | Add-Member -NotePropertyName $Name -NotePropertyValue $Value
    }
}

function Repair-Profile {
    param($Profile)
    if ($null -eq $Profile) { return New-DefaultProfile }
    Add-MissingProperty $Profile 'ViewMode' 'Details'
    Add-MissingProperty $Profile 'SortBy' 'Name'
    Add-MissingProperty $Profile 'SortDirection' 'Ascending'
    Add-MissingProperty $Profile 'GroupBy' 'None'
    if (-not $script:ViewModes.Contains($Profile.ViewMode)) { $Profile.ViewMode = 'Details' }
    if (-not $script:Columns.Contains($Profile.SortBy)) { $Profile.SortBy = 'Name' }
    if ($Profile.SortDirection -notin @('Ascending', 'Descending')) { $Profile.SortDirection = 'Ascending' }
    if (-not $script:GroupColumns.Contains($Profile.GroupBy)) { $Profile.GroupBy = 'None' }
    return $Profile
}

function Repair-Settings {
    param($Settings)
    if ($null -eq $Settings) { return New-DefaultSettings }
    Add-MissingProperty $Settings 'Version' 1
    Add-MissingProperty $Settings 'Enabled' $true
    Add-MissingProperty $Settings 'EnforceGlobally' $true
    Add-MissingProperty $Settings 'PollMilliseconds' 800
    Add-MissingProperty $Settings 'StartWithWindows' $false
    Add-MissingProperty $Settings 'DefaultProfile' (New-DefaultProfile)
    Add-MissingProperty $Settings 'Rules' @()
    $Settings.DefaultProfile = Repair-Profile $Settings.DefaultProfile
    if ($Settings.PollMilliseconds -lt 300) { $Settings.PollMilliseconds = 300 }
    if ($Settings.PollMilliseconds -gt 10000) { $Settings.PollMilliseconds = 10000 }
    $repairedRules = @()
    foreach ($rule in @($Settings.Rules)) {
        Add-MissingProperty $rule 'Enabled' $true
        Add-MissingProperty $rule 'Path' ''
        Add-MissingProperty $rule 'IncludeSubfolders' $true
        Add-MissingProperty $rule 'ViewMode' 'Details'
        Add-MissingProperty $rule 'SortBy' 'Name'
        Add-MissingProperty $rule 'SortDirection' 'Ascending'
        Add-MissingProperty $rule 'GroupBy' 'None'
        $repairedRules += Repair-Profile $rule
    }
    $Settings.Rules = @($repairedRules)
    return $Settings
}

function Load-Settings {
    if (-not (Test-Path -LiteralPath $script:SettingsPath)) {
        return New-DefaultSettings
    }
    try {
        $raw = Get-Content -LiteralPath $script:SettingsPath -Raw -Encoding UTF8
        return Repair-Settings ($raw | ConvertFrom-Json)
    } catch {
        $backup = "$($script:SettingsPath).invalid-$(Get-Date -Format 'yyyyMMdd-HHmmss')"
        Copy-Item -LiteralPath $script:SettingsPath -Destination $backup -Force
        return New-DefaultSettings
    }
}

function Save-Settings {
    param($Settings)
    if (-not (Test-Path -LiteralPath $script:DataDirectory)) {
        New-Item -ItemType Directory -Path $script:DataDirectory -Force | Out-Null
    }
    $json = $Settings | ConvertTo-Json -Depth 8
    [System.IO.File]::WriteAllText($script:SettingsPath, $json, [System.Text.UTF8Encoding]::new($false))
}

function Normalize-RulePath {
    param([string]$Path)
    if ([string]::IsNullOrWhiteSpace($Path)) { return '' }
    $expanded = [Environment]::ExpandEnvironmentVariables($Path.Trim())
    try {
        $full = [System.IO.Path]::GetFullPath($expanded)
    } catch {
        $full = $expanded
    }
    if ($full.Length -gt 3) { $full = $full.TrimEnd('\') }
    return $full
}

function Test-PathMatchesRule {
    param([string]$ExplorerPath, $Rule)
    if (-not $Rule.Enabled) { return $false }
    $rulePath = Normalize-RulePath $Rule.Path
    $actualPath = Normalize-RulePath $ExplorerPath
    if ([string]::IsNullOrWhiteSpace($rulePath) -or [string]::IsNullOrWhiteSpace($actualPath)) { return $false }
    if ($actualPath.Equals($rulePath, [StringComparison]::OrdinalIgnoreCase)) { return $true }
    if (-not $Rule.IncludeSubfolders) { return $false }
    $prefix = $rulePath
    if (-not $prefix.EndsWith('\')) { $prefix += '\' }
    return $actualPath.StartsWith($prefix, [StringComparison]::OrdinalIgnoreCase)
}

function Get-EffectiveProfile {
    param([string]$ExplorerPath)
    $matching = @()
    foreach ($rule in @($script:Settings.Rules)) {
        if (Test-PathMatchesRule $ExplorerPath $rule) { $matching += $rule }
    }
    if ($matching.Count -gt 0) {
        return $matching | Sort-Object { (Normalize-RulePath $_.Path).Length } -Descending | Select-Object -First 1
    }
    if ($script:Settings.EnforceGlobally) { return $script:Settings.DefaultProfile }
    return $null
}

function Get-SortExpression {
    param($Profile)
    $property = $script:Columns[$Profile.SortBy]
    if ([string]::IsNullOrWhiteSpace($property)) { return '' }
    if ($Profile.SortDirection -eq 'Descending') { return "prop:-$property;" }
    return "prop:$property;"
}

function Get-GroupExpression {
    param($Profile)
    return $script:GroupColumns[$Profile.GroupBy]
}

function Get-ExplorerWindows {
    $shell = New-Object -ComObject Shell.Application
    $items = @()
    foreach ($window in @($shell.Windows())) {
        try {
            $document = $window.Document
            $folderPath = [string]$document.Folder.Self.Path
            if ([string]::IsNullOrWhiteSpace($folderPath)) { continue }
            if (-not [System.IO.Path]::IsPathRooted($folderPath)) { continue }
            $items += [pscustomobject]@{
                Window   = $window
                Document = $document
                Path     = $folderPath
            }
        } catch {
            # Explorer can destroy a tab while the COM collection is being read.
        }
    }
    return @($items)
}

function Set-ExplorerView {
    param($ExplorerWindow, $Profile)
    $document = $ExplorerWindow.Document
    $changed = $false
    $view = $script:ViewModes[$Profile.ViewMode]
    if ($view.Mode -ne 0) {
        if ([int]$document.CurrentViewMode -ne [int]$view.Mode) {
            $document.CurrentViewMode = [int]$view.Mode
            $changed = $true
        }
        if ([int]$view.Size -gt 0 -and [int]$document.IconSize -ne [int]$view.Size) {
            $document.IconSize = [int]$view.Size
            $changed = $true
        }
    }
    $sort = Get-SortExpression $Profile
    if (-not [string]::IsNullOrWhiteSpace($sort) -and [string]$document.SortColumns -ne $sort) {
        $document.SortColumns = $sort
        $changed = $true
    }
    $group = Get-GroupExpression $Profile
    if (-not [string]::IsNullOrWhiteSpace($group) -and [string]$document.GroupBy -ne $group) {
        $document.GroupBy = $group
        $changed = $true
    }
    return $changed
}

function Invoke-Enforcement {
    $checked = 0
    $matched = 0
    $changed = 0
    $errors = 0
    if (-not $script:Settings.Enabled) {
        return [pscustomobject]@{ Checked = 0; Matched = 0; Changed = 0; Errors = 0 }
    }
    foreach ($explorer in @(Get-ExplorerWindows)) {
        $checked++
        $profile = Get-EffectiveProfile $explorer.Path
        if ($null -eq $profile) { continue }
        $matched++
        try {
            if (Set-ExplorerView $explorer $profile) { $changed++ }
        } catch {
            $errors++
        }
    }
    return [pscustomobject]@{ Checked = $checked; Matched = $matched; Changed = $changed; Errors = $errors }
}

function Set-StartupRegistration {
    param([bool]$Enabled)
    $runKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
    $name = 'FolderViewKeeper'
    if ($Enabled) {
        $command = "powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$script:ScriptPath`" -Tray"
        New-Item -Path $runKey -Force | Out-Null
        Set-ItemProperty -Path $runKey -Name $name -Value $command
    } else {
        Remove-ItemProperty -Path $runKey -Name $name -ErrorAction SilentlyContinue
    }
}

function New-Label {
    param([string]$Text, [int]$X, [int]$Y, [int]$Width = 130)
    $control = New-Object System.Windows.Forms.Label
    $control.Text = $Text
    $control.Location = New-Object System.Drawing.Point($X, $Y)
    $control.Size = New-Object System.Drawing.Size($Width, 22)
    return $control
}

function New-ComboBox {
    param([int]$X, [int]$Y, [int]$Width, [object[]]$Items)
    $control = New-Object System.Windows.Forms.ComboBox
    $control.Location = New-Object System.Drawing.Point($X, $Y)
    $control.Size = New-Object System.Drawing.Size($Width, 24)
    $control.DropDownStyle = [System.Windows.Forms.ComboBoxStyle]::DropDownList
    [void]$control.Items.AddRange($Items)
    return $control
}

function Select-ComboValue {
    param($ComboBox, [string]$Value)
    $index = $ComboBox.Items.IndexOf($Value)
    if ($index -lt 0) { $index = 0 }
    $ComboBox.SelectedIndex = $index
}

function Show-RuleDialog {
    param($ExistingRule)
    $dialog = New-Object System.Windows.Forms.Form
    $dialog.Text = if ($null -eq $ExistingRule) { 'Add path rule' } else { 'Edit path rule' }
    $dialog.StartPosition = 'CenterParent'
    $dialog.FormBorderStyle = 'FixedDialog'
    $dialog.MaximizeBox = $false
    $dialog.MinimizeBox = $false
    $dialog.ClientSize = New-Object System.Drawing.Size(560, 350)
    $dialog.Font = New-Object System.Drawing.Font('Segoe UI', 9)

    $dialog.Controls.Add((New-Label 'Folder path' 18 22 110))
    $pathBox = New-Object System.Windows.Forms.TextBox
    $pathBox.Location = New-Object System.Drawing.Point(130, 19)
    $pathBox.Size = New-Object System.Drawing.Size(330, 25)
    $dialog.Controls.Add($pathBox)
    $browse = New-Object System.Windows.Forms.Button
    $browse.Text = 'Browse...'
    $browse.Location = New-Object System.Drawing.Point(470, 17)
    $browse.Size = New-Object System.Drawing.Size(75, 28)
    $dialog.Controls.Add($browse)

    $include = New-Object System.Windows.Forms.CheckBox
    $include.Text = 'Include every subfolder beneath this path'
    $include.Location = New-Object System.Drawing.Point(130, 54)
    $include.Size = New-Object System.Drawing.Size(300, 24)
    $dialog.Controls.Add($include)

    $enabled = New-Object System.Windows.Forms.CheckBox
    $enabled.Text = 'Rule enabled'
    $enabled.Location = New-Object System.Drawing.Point(130, 81)
    $enabled.Size = New-Object System.Drawing.Size(150, 24)
    $dialog.Controls.Add($enabled)

    $dialog.Controls.Add((New-Label 'View' 18 121 110))
    $viewCombo = New-ComboBox 130 118 220 @($script:ViewModes.Keys)
    $dialog.Controls.Add($viewCombo)
    $dialog.Controls.Add((New-Label 'Sort by' 18 159 110))
    $sortCombo = New-ComboBox 130 156 220 @($script:Columns.Keys)
    $dialog.Controls.Add($sortCombo)
    $dialog.Controls.Add((New-Label 'Direction' 18 197 110))
    $directionCombo = New-ComboBox 130 194 220 @('Ascending', 'Descending')
    $dialog.Controls.Add($directionCombo)
    $dialog.Controls.Add((New-Label 'Group by' 18 235 110))
    $groupCombo = New-ComboBox 130 232 220 @($script:GroupColumns.Keys)
    $dialog.Controls.Add($groupCombo)

    $ok = New-Object System.Windows.Forms.Button
    $ok.Text = 'Save rule'
    $ok.Location = New-Object System.Drawing.Point(365, 299)
    $ok.Size = New-Object System.Drawing.Size(88, 32)
    $dialog.Controls.Add($ok)
    $cancel = New-Object System.Windows.Forms.Button
    $cancel.Text = 'Cancel'
    $cancel.Location = New-Object System.Drawing.Point(462, 299)
    $cancel.Size = New-Object System.Drawing.Size(83, 32)
    $cancel.DialogResult = [System.Windows.Forms.DialogResult]::Cancel
    $dialog.Controls.Add($cancel)
    $dialog.CancelButton = $cancel

    if ($null -eq $ExistingRule) {
        $enabled.Checked = $true
        $include.Checked = $true
        Select-ComboValue $viewCombo 'Details'
        Select-ComboValue $sortCombo 'Name'
        Select-ComboValue $directionCombo 'Ascending'
        Select-ComboValue $groupCombo 'None'
    } else {
        $pathBox.Text = [string]$ExistingRule.Path
        $enabled.Checked = [bool]$ExistingRule.Enabled
        $include.Checked = [bool]$ExistingRule.IncludeSubfolders
        Select-ComboValue $viewCombo $ExistingRule.ViewMode
        Select-ComboValue $sortCombo $ExistingRule.SortBy
        Select-ComboValue $directionCombo $ExistingRule.SortDirection
        Select-ComboValue $groupCombo $ExistingRule.GroupBy
    }

    $browse.Add_Click({
        $picker = New-Object System.Windows.Forms.FolderBrowserDialog
        $picker.Description = 'Choose the folder this rule should control'
        $picker.ShowNewFolderButton = $false
        if (Test-Path -LiteralPath $pathBox.Text -PathType Container) { $picker.SelectedPath = $pathBox.Text }
        if ($picker.ShowDialog($dialog) -eq [System.Windows.Forms.DialogResult]::OK) { $pathBox.Text = $picker.SelectedPath }
        $picker.Dispose()
    })

    $ok.Add_Click({
        if ([string]::IsNullOrWhiteSpace($pathBox.Text)) {
            [System.Windows.Forms.MessageBox]::Show($dialog, 'Choose a folder path first.', $script:AppName, 'OK', 'Information') | Out-Null
            return
        }
        $dialog.Tag = [pscustomobject]@{
            Enabled           = $enabled.Checked
            Path              = Normalize-RulePath $pathBox.Text
            IncludeSubfolders = $include.Checked
            ViewMode          = [string]$viewCombo.SelectedItem
            SortBy            = [string]$sortCombo.SelectedItem
            SortDirection     = [string]$directionCombo.SelectedItem
            GroupBy           = [string]$groupCombo.SelectedItem
        }
        $dialog.DialogResult = [System.Windows.Forms.DialogResult]::OK
        $dialog.Close()
    })

    $result = $dialog.ShowDialog()
    $rule = if ($result -eq [System.Windows.Forms.DialogResult]::OK) { $dialog.Tag } else { $null }
    $dialog.Dispose()
    return $rule
}

function Invoke-SelfTest {
    $failures = @()
    $testRule = [pscustomobject]@{
        Enabled = $true; Path = 'C:\Example\Pictures'; IncludeSubfolders = $true
        ViewMode = 'Details'; SortBy = 'Name'; SortDirection = 'Ascending'; GroupBy = 'None'
    }
    if (-not (Test-PathMatchesRule 'C:\Example\Pictures\Reference' $testRule)) { $failures += 'Subfolder matching failed.' }
    if (Test-PathMatchesRule 'C:\Example\Documents' $testRule) { $failures += 'Unrelated path matched.' }
    if ((Get-SortExpression $testRule) -ne 'prop:System.ItemNameDisplay;') { $failures += 'Ascending sort expression failed.' }
    $testRule.SortDirection = 'Descending'
    if ((Get-SortExpression $testRule) -ne 'prop:-System.ItemNameDisplay;') { $failures += 'Descending sort expression failed.' }
    if ($failures.Count -gt 0) {
        throw ($failures -join [Environment]::NewLine)
    }
    Write-Output "Folder View Keeper $script:AppVersion self-test passed."
    Write-Output "Settings: $script:SettingsPath"
    try {
        foreach ($window in @(Get-ExplorerWindows)) {
            Write-Output ("Explorer: {0} | mode={1} size={2} sort={3} group={4}" -f $window.Path, $window.Document.CurrentViewMode, $window.Document.IconSize, $window.Document.SortColumns, $window.Document.GroupBy)
        }
    } catch {
        Write-Output "Explorer inspection unavailable in this process: $($_.Exception.Message)"
    }
}

$script:Settings = Repair-Settings (Load-Settings)

if ($SelfTest) {
    Invoke-SelfTest
    exit 0
}

if ($ApplyOnce) {
    $result = Invoke-Enforcement
    Write-Output ("Checked {0}; matched {1}; changed {2}; errors {3}." -f $result.Checked, $result.Matched, $result.Changed, $result.Errors)
    exit $(if ($result.Errors -gt 0) { 1 } else { 0 })
}

$createdNew = $false
$script:Mutex = New-Object System.Threading.Mutex($true, 'Local\FolderViewKeeper.SingleInstance', [ref]$createdNew)
if (-not $createdNew) {
    [System.Windows.Forms.MessageBox]::Show('Folder View Keeper is already running in the notification area.', $script:AppName, 'OK', 'Information') | Out-Null
    exit 0
}

$form = New-Object System.Windows.Forms.Form
$form.Text = "$script:AppName  $script:AppVersion"
$form.StartPosition = 'CenterScreen'
$form.ClientSize = New-Object System.Drawing.Size(760, 590)
$form.MinimumSize = New-Object System.Drawing.Size(776, 629)
$form.Font = New-Object System.Drawing.Font('Segoe UI', 9)
$form.Icon = [System.Drawing.SystemIcons]::Application

$title = New-Object System.Windows.Forms.Label
$title.Text = 'Make File Explorer obey one view policy.'
$title.Font = New-Object System.Drawing.Font('Segoe UI Semibold', 16)
$title.Location = New-Object System.Drawing.Point(20, 16)
$title.Size = New-Object System.Drawing.Size(700, 34)
$form.Controls.Add($title)

$subtitle = New-Object System.Windows.Forms.Label
$subtitle.Text = 'The global profile controls every ordinary filesystem folder. A path rule overrides it for one branch.'
$subtitle.ForeColor = [System.Drawing.Color]::DimGray
$subtitle.Location = New-Object System.Drawing.Point(22, 52)
$subtitle.Size = New-Object System.Drawing.Size(700, 36)
$form.Controls.Add($subtitle)

$enabledCheck = New-Object System.Windows.Forms.CheckBox
$enabledCheck.Text = 'Enforcement running'
$enabledCheck.Location = New-Object System.Drawing.Point(24, 90)
$enabledCheck.Size = New-Object System.Drawing.Size(170, 24)
$form.Controls.Add($enabledCheck)

$globalCheck = New-Object System.Windows.Forms.CheckBox
$globalCheck.Text = 'Use this profile globally'
$globalCheck.Location = New-Object System.Drawing.Point(215, 90)
$globalCheck.Size = New-Object System.Drawing.Size(190, 24)
$form.Controls.Add($globalCheck)

$startupCheck = New-Object System.Windows.Forms.CheckBox
$startupCheck.Text = 'Start with Windows'
$startupCheck.Location = New-Object System.Drawing.Point(430, 90)
$startupCheck.Size = New-Object System.Drawing.Size(170, 24)
$form.Controls.Add($startupCheck)

$globalBox = New-Object System.Windows.Forms.GroupBox
$globalBox.Text = 'Global profile'
$globalBox.Location = New-Object System.Drawing.Point(20, 122)
$globalBox.Size = New-Object System.Drawing.Size(720, 112)
$form.Controls.Add($globalBox)

$globalBox.Controls.Add((New-Label 'View' 18 31 75))
$viewCombo = New-ComboBox 92 28 190 @($script:ViewModes.Keys)
$globalBox.Controls.Add($viewCombo)
$globalBox.Controls.Add((New-Label 'Sort by' 305 31 75))
$sortCombo = New-ComboBox 378 28 160 @($script:Columns.Keys)
$globalBox.Controls.Add($sortCombo)
$directionCombo = New-ComboBox 548 28 150 @('Ascending', 'Descending')
$globalBox.Controls.Add($directionCombo)
$globalBox.Controls.Add((New-Label 'Group by' 18 72 75))
$groupCombo = New-ComboBox 92 69 190 @($script:GroupColumns.Keys)
$globalBox.Controls.Add($groupCombo)

$rulesBox = New-Object System.Windows.Forms.GroupBox
$rulesBox.Text = 'Path overrides (the most specific matching path wins)'
$rulesBox.Location = New-Object System.Drawing.Point(20, 246)
$rulesBox.Size = New-Object System.Drawing.Size(720, 245)
$form.Controls.Add($rulesBox)

$rulesList = New-Object System.Windows.Forms.ListView
$rulesList.Location = New-Object System.Drawing.Point(14, 26)
$rulesList.Size = New-Object System.Drawing.Size(692, 165)
$rulesList.View = [System.Windows.Forms.View]::Details
$rulesList.FullRowSelect = $true
$rulesList.GridLines = $true
$rulesList.HideSelection = $false
[void]$rulesList.Columns.Add('On', 42)
[void]$rulesList.Columns.Add('Path', 290)
[void]$rulesList.Columns.Add('Subfolders', 76)
[void]$rulesList.Columns.Add('View', 105)
[void]$rulesList.Columns.Add('Sort', 90)
[void]$rulesList.Columns.Add('Group', 80)
$rulesBox.Controls.Add($rulesList)

$addRule = New-Object System.Windows.Forms.Button
$addRule.Text = 'Add rule...'
$addRule.Location = New-Object System.Drawing.Point(14, 201)
$addRule.Size = New-Object System.Drawing.Size(92, 30)
$rulesBox.Controls.Add($addRule)
$editRule = New-Object System.Windows.Forms.Button
$editRule.Text = 'Edit'
$editRule.Location = New-Object System.Drawing.Point(113, 201)
$editRule.Size = New-Object System.Drawing.Size(78, 30)
$rulesBox.Controls.Add($editRule)
$removeRule = New-Object System.Windows.Forms.Button
$removeRule.Text = 'Remove'
$removeRule.Location = New-Object System.Drawing.Point(198, 201)
$removeRule.Size = New-Object System.Drawing.Size(82, 30)
$rulesBox.Controls.Add($removeRule)

$statusLabel = New-Object System.Windows.Forms.Label
$statusLabel.Location = New-Object System.Drawing.Point(23, 506)
$statusLabel.Size = New-Object System.Drawing.Size(480, 44)
$statusLabel.Text = 'Ready.'
$form.Controls.Add($statusLabel)

$applyButton = New-Object System.Windows.Forms.Button
$applyButton.Text = 'Apply now'
$applyButton.Location = New-Object System.Drawing.Point(510, 506)
$applyButton.Size = New-Object System.Drawing.Size(100, 34)
$form.Controls.Add($applyButton)

$saveButton = New-Object System.Windows.Forms.Button
$saveButton.Text = 'Save settings'
$saveButton.Location = New-Object System.Drawing.Point(620, 506)
$saveButton.Size = New-Object System.Drawing.Size(120, 34)
$form.Controls.Add($saveButton)

$hint = New-Object System.Windows.Forms.Label
$hint.Text = 'Closing this window keeps the app running in the notification area. Exit from the tray menu to stop it completely.'
$hint.ForeColor = [System.Drawing.Color]::DimGray
$hint.Location = New-Object System.Drawing.Point(23, 554)
$hint.Size = New-Object System.Drawing.Size(700, 26)
$form.Controls.Add($hint)

function Refresh-RulesList {
    $rulesList.Items.Clear()
    foreach ($rule in @($script:Settings.Rules)) {
        $item = New-Object System.Windows.Forms.ListViewItem($(if ($rule.Enabled) { 'Yes' } else { 'No' }))
        [void]$item.SubItems.Add([string]$rule.Path)
        [void]$item.SubItems.Add($(if ($rule.IncludeSubfolders) { 'Yes' } else { 'No' }))
        [void]$item.SubItems.Add([string]$rule.ViewMode)
        [void]$item.SubItems.Add("$($rule.SortBy) $($rule.SortDirection.Substring(0,1))")
        [void]$item.SubItems.Add([string]$rule.GroupBy)
        $item.Tag = $rule
        [void]$rulesList.Items.Add($item)
    }
}

function Load-ControlsFromSettings {
    $enabledCheck.Checked = [bool]$script:Settings.Enabled
    $globalCheck.Checked = [bool]$script:Settings.EnforceGlobally
    $startupCheck.Checked = [bool]$script:Settings.StartWithWindows
    Select-ComboValue $viewCombo $script:Settings.DefaultProfile.ViewMode
    Select-ComboValue $sortCombo $script:Settings.DefaultProfile.SortBy
    Select-ComboValue $directionCombo $script:Settings.DefaultProfile.SortDirection
    Select-ComboValue $groupCombo $script:Settings.DefaultProfile.GroupBy
    Refresh-RulesList
}

function Save-ControlsToSettings {
    $script:Settings.Enabled = $enabledCheck.Checked
    $script:Settings.EnforceGlobally = $globalCheck.Checked
    $script:Settings.StartWithWindows = $startupCheck.Checked
    $script:Settings.DefaultProfile.ViewMode = [string]$viewCombo.SelectedItem
    $script:Settings.DefaultProfile.SortBy = [string]$sortCombo.SelectedItem
    $script:Settings.DefaultProfile.SortDirection = [string]$directionCombo.SelectedItem
    $script:Settings.DefaultProfile.GroupBy = [string]$groupCombo.SelectedItem
    Save-Settings $script:Settings
    Set-StartupRegistration $script:Settings.StartWithWindows
}

function Update-Status {
    param($Result, [string]$Prefix = '')
    if (-not $script:Settings.Enabled) {
        $statusLabel.Text = 'Paused. Explorer is free to use its own saved views.'
        $trayPause.Text = 'Resume enforcement'
        $notify.Text = 'Folder View Keeper (paused)'
        return
    }
    $trayPause.Text = 'Pause enforcement'
    $notify.Text = 'Folder View Keeper (running)'
    if ($null -ne $Result) {
        $stamp = Get-Date -Format 'h:mm:ss tt'
        $statusLabel.Text = "$Prefix$stamp - checked $($Result.Checked), controlled $($Result.Matched), corrected $($Result.Changed), errors $($Result.Errors)."
    }
}

$notify = New-Object System.Windows.Forms.NotifyIcon
$notify.Icon = [System.Drawing.SystemIcons]::Application
$notify.Text = 'Folder View Keeper'
$notify.Visible = $true
$trayMenu = New-Object System.Windows.Forms.ContextMenuStrip
$trayOpen = $trayMenu.Items.Add('Open settings')
$trayApply = $trayMenu.Items.Add('Apply now')
$trayPause = $trayMenu.Items.Add('Pause enforcement')
[void]$trayMenu.Items.Add('-')
$trayExit = $trayMenu.Items.Add('Exit')
$notify.ContextMenuStrip = $trayMenu

$timer = New-Object System.Windows.Forms.Timer
$timer.Interval = [int]$script:Settings.PollMilliseconds
$timer.Add_Tick({
    try { Update-Status (Invoke-Enforcement) } catch { $statusLabel.Text = "Explorer check failed: $($_.Exception.Message)" }
})

$addRule.Add_Click({
    $rule = Show-RuleDialog $null
    if ($null -ne $rule) {
        $script:Settings.Rules = @($script:Settings.Rules) + @($rule)
        Refresh-RulesList
    }
})

$editRule.Add_Click({
    if ($rulesList.SelectedItems.Count -ne 1) { return }
    $index = $rulesList.SelectedItems[0].Index
    $rule = Show-RuleDialog $script:Settings.Rules[$index]
    if ($null -ne $rule) {
        $rules = @($script:Settings.Rules)
        $rules[$index] = $rule
        $script:Settings.Rules = $rules
        Refresh-RulesList
    }
})

$rulesList.Add_DoubleClick({ $editRule.PerformClick() })

$removeRule.Add_Click({
    if ($rulesList.SelectedItems.Count -ne 1) { return }
    $index = $rulesList.SelectedItems[0].Index
    $answer = [System.Windows.Forms.MessageBox]::Show($form, "Remove the rule for`n$($script:Settings.Rules[$index].Path)?", $script:AppName, 'YesNo', 'Question')
    if ($answer -eq [System.Windows.Forms.DialogResult]::Yes) {
        $remaining = New-Object System.Collections.ArrayList
        for ($i = 0; $i -lt $script:Settings.Rules.Count; $i++) {
            if ($i -ne $index) { [void]$remaining.Add($script:Settings.Rules[$i]) }
        }
        $script:Settings.Rules = @($remaining)
        Refresh-RulesList
    }
})

$saveButton.Add_Click({
    try {
        Save-ControlsToSettings
        $timer.Interval = [int]$script:Settings.PollMilliseconds
        Update-Status (Invoke-Enforcement) 'Saved. '
    } catch {
        [System.Windows.Forms.MessageBox]::Show($form, $_.Exception.Message, $script:AppName, 'OK', 'Error') | Out-Null
    }
})

$applyButton.Add_Click({
    try {
        Save-ControlsToSettings
        Update-Status (Invoke-Enforcement) 'Applied. '
    } catch {
        [System.Windows.Forms.MessageBox]::Show($form, $_.Exception.Message, $script:AppName, 'OK', 'Error') | Out-Null
    }
})

$trayOpen.Add_Click({ $form.Show(); $form.WindowState = 'Normal'; $form.Activate() })
$notify.Add_DoubleClick({ $form.Show(); $form.WindowState = 'Normal'; $form.Activate() })
$trayApply.Add_Click({ try { Update-Status (Invoke-Enforcement) 'Applied. ' } catch {} })
$trayPause.Add_Click({
    $script:Settings.Enabled = -not [bool]$script:Settings.Enabled
    $enabledCheck.Checked = $script:Settings.Enabled
    Save-Settings $script:Settings
    Update-Status $null
})

$script:AllowExit = $false
$trayExit.Add_Click({
    $script:AllowExit = $true
    $timer.Stop()
    $notify.Visible = $false
    $form.Close()
})

$form.Add_FormClosing({
    param($sender, $eventArgs)
    if (-not $script:AllowExit -and $eventArgs.CloseReason -eq [System.Windows.Forms.CloseReason]::UserClosing) {
        $eventArgs.Cancel = $true
        $form.Hide()
        $notify.ShowBalloonTip(1500, $script:AppName, 'Still running here. Right-click the icon to pause or exit.', 'Info')
    }
})

$form.Add_Shown({ if ($Tray) { $form.Hide() } })
$form.Add_FormClosed({
    $notify.Dispose()
    $timer.Dispose()
    if ($null -ne $script:Mutex) { $script:Mutex.ReleaseMutex(); $script:Mutex.Dispose() }
})

Load-ControlsFromSettings
Update-Status $null
$timer.Start()
[void](Invoke-Enforcement)
[System.Windows.Forms.Application]::Run($form)
