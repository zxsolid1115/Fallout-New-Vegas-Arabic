#requires -version 5
# لانشر تعريب Fallout: New Vegas
# نافذة وحدة: كشف تلقائي للعبة (Steam / GOG / Epic)، تثبيت / إصلاح، إزالة، فحص الحالة، تشغيل اللعبة.
# التثبيت: ينسخ ملفات التعريب داخل مجلد Data (ويحفظ نسخة من أي ملف يستبدله)، يفعّل ملفات Arabic_*.esp
# في plugins.txt، ويتأكد إن bInvalidateOlderFiles=1 وإن الخطوط تشير لخطوط التعريب.
# للتجربة بدون واجهة: launcher.ps1 -NoGui -Action install|uninstall|status
#   ARABIC_TEST_GAME = مجلد لعبة وهمي، ARABIC_TEST_HOME = بدل Documents، ARABIC_TEST_LOCAL = بدل AppData\Local
#   -SnapshotPath <png>: يفتح النافذة برا الشاشة، يحفظ صورتها، ويسكّر (للاختبار بس، ما يغيّر شي)
param([string]$Action = '', [switch]$NoGui, [string]$GamePath = '', [string]$DocsPath = '', [string]$LocalPath = '', [string]$SnapshotPath = '')

$ErrorActionPreference = 'Stop'
$Version = '1.4'
$Title = 'تعريب فولاوت: نيو فيغاس'
$SteamIds = @('22380', '22490')
$utf8 = New-Object System.Text.UTF8Encoding($false)
$ansi = [System.Text.Encoding]::Default
$Gui = -not $NoGui

$SelfPath = $PSCommandPath
$PkgRoot = Split-Path -Parent $PSScriptRoot
$Src = Join-Path $PkgRoot 'files'
$SrcData = Join-Path $Src 'Data'   # مسارات manifest.json نسبةً لمجلد Data
$script:GameDir = $null
$script:ViaSteam = $false

# مجلدات المستخدم (اللانشر لما يشتغل كمسؤول ياخذها من النسخة الأولى عشان ما يكتب في حساب ثاني)
$Docs = $DocsPath
if (-not $Docs) { if ($env:ARABIC_TEST_HOME) { $Docs = $env:ARABIC_TEST_HOME } else { $Docs = [Environment]::GetFolderPath('MyDocuments') } }
$Local = $LocalPath
if (-not $Local) { if ($env:ARABIC_TEST_LOCAL) { $Local = $env:ARABIC_TEST_LOCAL } else { $Local = [Environment]::GetFolderPath('LocalApplicationData') } }
$CfgDir = Join-Path $Docs 'My Games\FalloutNV'
$FalloutIni = Join-Path $CfgDir 'Fallout.ini'
$PrefsIni = Join-Path $CfgDir 'FalloutPrefs.ini'
$PluginsTxt = Join-Path $Local 'FalloutNV\plugins.txt'
$ModDir = Join-Path $CfgDir 'Arabic'
$BackupDir = Join-Path $ModDir 'backup'
$StateFile = Join-Path $ModDir 'state.txt'

$OfficialMasters = @('FalloutNV.esm', 'DeadMoney.esm', 'HonestHearts.esm', 'OldWorldBlues.esm', 'LonesomeRoad.esm',
    'GunRunnersArsenal.esm', 'ClassicPack.esm', 'MercenaryPack.esm', 'TribalPack.esm', 'CaravanPack.esm')
$IniFiles = @(@{ n = 'Fallout.ini'; p = $FalloutIni }, @{ n = 'FalloutPrefs.ini'; p = $PrefsIni })
$VanillaFonts = @('Glow_Monofonto_Large.fnt', 'Monofonto_Large.fnt', 'Glow_Monofonto_Medium.fnt', 'Monofonto_VeryLarge02_Dialogs2.fnt',
    'Fixedsys_Comp_uniform_width.fnt', 'Glow_Monofonto_VL_dialogs.fnt', 'Baked-in_Monofonto_Large.fnt', 'Glow_Futura_Caps_Large.fnt', 'NVFont_Test.fnt')

if ($Gui) {
    Add-Type -AssemblyName System.Windows.Forms
    Add-Type -AssemblyName System.Drawing
    [System.Windows.Forms.Application]::EnableVisualStyles()
}

# ---------------------------------------------------------------- رسائل وسجل
$script:LogBox = $null
$script:Bar = $null
function Log($m) {
    if ($script:LogBox) { $script:LogBox.AppendText($m + [Environment]::NewLine); [System.Windows.Forms.Application]::DoEvents() }
    else { Write-Host $m }
}
function Progress($p) {
    if ($script:Bar) { $script:Bar.Value = [math]::Max(0, [math]::Min(100, [int]$p)); [System.Windows.Forms.Application]::DoEvents() }
}
function Msg($text, $icon = 'Information') {
    if ($Gui) {
        [void][System.Windows.Forms.MessageBox]::Show($text, $Title, 'OK', $icon, 'Button1',
            ([System.Windows.Forms.MessageBoxOptions]::RightAlign -bor [System.Windows.Forms.MessageBoxOptions]::RtlReading))
    } else { Write-Host "MSG[$icon]: $text" }
}
function Ask($text) {
    if (-not $Gui) { Write-Host "ASK: $text"; return $true }
    $r = [System.Windows.Forms.MessageBox]::Show($text, $Title, 'YesNo', 'Question', 'Button2',
        ([System.Windows.Forms.MessageBoxOptions]::RightAlign -bor [System.Windows.Forms.MessageBoxOptions]::RtlReading))
    return $r -eq 'Yes'
}

# ---------------------------------------------------------------- ملفات نصية و ini
function ReadLines($p, $enc) {
    $l = New-Object 'System.Collections.Generic.List[string]'
    if (Test-Path -LiteralPath $p) { foreach ($x in [IO.File]::ReadAllLines($p, $enc)) { $l.Add($x) } }
    return , $l
}
function WriteLines($p, $lines, $enc) {
    if (Test-Path -LiteralPath $p) {
        $it = Get-Item -LiteralPath $p
        if ($it.IsReadOnly) { $it.IsReadOnly = $false; Log "شلت (للقراءة فقط) عن: $(Split-Path -Leaf $p)" }
    }
    [IO.File]::WriteAllLines($p, [string[]]$lines, $enc)
}
function IniGet($lines, $sec, $key) {
    $cur = ''
    foreach ($l in $lines) {
        if ($l -match '^\s*\[(.+)\]\s*$') { $cur = $matches[1].Trim(); continue }
        if ($cur -eq $sec -and $l -match ('^\s*' + [regex]::Escape($key) + '\s*=(.*)$')) { return $matches[1].Trim() }
    }
    return $null
}
function IniSet($lines, $sec, $key, $val) {
    $cur = ''; $secIdx = -1
    for ($i = 0; $i -lt $lines.Count; $i++) {
        $l = $lines[$i]
        if ($l -match '^\s*\[(.+)\]\s*$') { $cur = $matches[1].Trim(); if ($cur -eq $sec) { $secIdx = $i }; continue }
        if ($cur -eq $sec -and $l -match ('^\s*' + [regex]::Escape($key) + '\s*=')) { $lines[$i] = "$key=$val"; return }
    }
    if ($secIdx -lt 0) { $lines.Add(''); $lines.Add("[$sec]"); $lines.Add("$key=$val") }
    else { $lines.Insert($secIdx + 1, "$key=$val") }
}
function IniRemove($lines, $sec, $key) {
    $cur = ''
    $out = New-Object 'System.Collections.Generic.List[string]'
    foreach ($l in $lines) {
        if ($l -match '^\s*\[(.+)\]\s*$') { $cur = $matches[1].Trim() }
        elseif ($cur -eq $sec -and $l -match ('^\s*' + [regex]::Escape($key) + '\s*=')) { continue }
        $out.Add($l)
    }
    return , $out
}

# ---------------------------------------------------------------- كشف اللعبة
# Join-Path يطيح لو القرص مو موجود (مكتبة Steam على قرص انشال)، فنستخدم Combine في البحث
function PJ($a, $b) { return [IO.Path]::Combine($a, $b) }
function IsGameDir($d) {
    if (-not $d) { return $false }
    try { return (Test-Path -LiteralPath (PJ $d 'FalloutNV.exe')) -and (Test-Path -LiteralPath (PJ $d 'Data\FalloutNV.esm')) } catch { return $false }
}
function SteamRoots {
    $roots = @()
    foreach ($k in 'HKCU:\Software\Valve\Steam', 'HKLM:\SOFTWARE\WOW6432Node\Valve\Steam', 'HKLM:\SOFTWARE\Valve\Steam') {
        try {
            $p = Get-ItemProperty -Path $k -ErrorAction Stop
            foreach ($n in 'SteamPath', 'InstallPath') { if ($p.$n) { $roots += ($p.$n -replace '/', '\') } }
        } catch { }
    }
    return ($roots | Select-Object -Unique)
}
function SteamGame {
    $libs = @()
    foreach ($r in (SteamRoots)) {
        $libs += $r
        $vdf = PJ $r 'steamapps\libraryfolders.vdf'
        if (Test-Path -LiteralPath $vdf) {
            foreach ($m in [regex]::Matches([IO.File]::ReadAllText($vdf), '"path"\s+"([^"]+)"')) { $libs += ($m.Groups[1].Value -replace '\\\\', '\') }
        }
    }
    foreach ($lib in ($libs | Select-Object -Unique)) {
        foreach ($id in $SteamIds) {
            $acf = PJ $lib "steamapps\appmanifest_$id.acf"
            if (Test-Path -LiteralPath $acf) {
                $dirName = 'Fallout New Vegas'
                $m = [regex]::Match([IO.File]::ReadAllText($acf), '"installdir"\s+"([^"]+)"')
                if ($m.Success) { $dirName = $m.Groups[1].Value }
                $d = PJ $lib "steamapps\common\$dirName"
                if (IsGameDir $d) { return $d }
            }
        }
    }
    return $null
}
function GogGame {
    foreach ($k in 'HKLM:\SOFTWARE\WOW6432Node\GOG.com\Games', 'HKLM:\SOFTWARE\GOG.com\Games') {
        try {
            foreach ($g in Get-ChildItem -Path $k -ErrorAction Stop) {
                $p = Get-ItemProperty -Path $g.PSPath
                if ($p.gameName -like '*New Vegas*' -and $p.path -and (IsGameDir $p.path)) { return $p.path }
            }
        } catch { }
    }
    return $null
}
function EpicGame {
    try {
        if (-not $env:ProgramData) { return $null }
        $dir = PJ $env:ProgramData 'Epic\EpicGamesLauncher\Data\Manifests'
        if (Test-Path -LiteralPath $dir) {
            foreach ($f in Get-ChildItem -LiteralPath $dir -Filter '*.item' -File) {
                try {
                    $j = ConvertFrom-Json ([IO.File]::ReadAllText($f.FullName))
                    if ($j.DisplayName -like '*New Vegas*' -and $j.InstallLocation -and (IsGameDir $j.InstallLocation)) { return $j.InstallLocation }
                } catch { }
            }
        }
    } catch { }
    return $null
}
function RegistryGame {
    foreach ($k in 'HKLM:\SOFTWARE\WOW6432Node\Bethesda Softworks\FalloutNV', 'HKLM:\SOFTWARE\Bethesda Softworks\FalloutNV') {
        try { $p = Get-ItemProperty -Path $k -ErrorAction Stop; if ($p.'Installed Path' -and (IsGameDir $p.'Installed Path')) { return $p.'Installed Path' } } catch { }
    }
    foreach ($k in 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*', 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*', 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*') {
        try {
            foreach ($p in Get-ItemProperty -Path $k -ErrorAction Stop) {
                if ($p.DisplayName -like '*New Vegas*' -and $p.InstallLocation -and (IsGameDir $p.InstallLocation)) { return $p.InstallLocation }
            }
        } catch { }
    }
    return $null
}
function SavedPathFile { return (Join-Path $ModDir 'game_path.txt') }
function FindGame {
    $script:ViaSteam = $false
    if ($GamePath -and (IsGameDir $GamePath)) { return $GamePath.TrimEnd('\') }
    if ($env:ARABIC_TEST_GAME) { if (IsGameDir $env:ARABIC_TEST_GAME) { return $env:ARABIC_TEST_GAME } else { return $null } }
    # لو اللاعب فك الحزمة داخل مجلد اللعبة نفسه
    foreach ($d in (Split-Path -Parent $PkgRoot), $PkgRoot) { if (IsGameDir $d) { return $d } }
    try {
        $f = SavedPathFile
        if (Test-Path -LiteralPath $f) { $d = ([IO.File]::ReadAllText($f, $utf8)).Trim(); if (IsGameDir $d) { return $d } }
    } catch { }
    $d = SteamGame; if ($d) { $script:ViaSteam = $true; return $d }
    $d = GogGame; if ($d) { return $d }
    $d = EpicGame; if ($d) { return $d }
    $d = RegistryGame; if ($d) { return $d }
    foreach ($pf in $env:ProgramFiles, ${env:ProgramFiles(x86)}, 'C:\GOG Games', 'D:\GOG Games', 'C:\Games', 'D:\Games') {
        if ($pf) {
            foreach ($d in (PJ $pf 'Fallout New Vegas'), (PJ $pf 'GOG Galaxy\Games\Fallout New Vegas'), (PJ $pf 'Steam\steamapps\common\Fallout New Vegas')) {
                if (IsGameDir $d) { return $d }
            }
        }
    }
    return $null
}
function GameRunning {
    if ($env:ARABIC_TEST_NOPROC) { return $false }
    foreach ($n in 'FalloutNV', 'FalloutNVLauncher', 'GECK', 'nvse_loader') {
        if (Get-Process -Name $n -ErrorAction SilentlyContinue) { return $true }
    }
    return $false
}

# ---------------------------------------------------------------- ملفات التعريب
function DataDir { return (Join-Path $script:GameDir 'Data') }
function Manifest {
    $m = Join-Path $Src 'manifest.json'
    if (-not (Test-Path -LiteralPath $m)) { throw 'ملف manifest.json ناقص من الحزمة. حمّل الحزمة من جديد.' }
    $list = (ConvertFrom-Json ([IO.File]::ReadAllText($m, $utf8))).files
    $sep = [IO.Path]::DirectorySeparatorChar
    foreach ($f in $list) { $f.path = ($f.path -replace '[\\/]', $sep) }
    return $list
}
function Hash($p) { return (Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash.ToUpperInvariant() }
function SameFile($p, $f) {
    return ((Test-Path -LiteralPath $p) -and (Get-Item -LiteralPath $p).Length -eq [int64]$f.size -and (Hash $p) -eq $f.sha256.ToUpperInvariant())
}
function CheckPayload($files) {
    $bad = @()
    $i = 0
    foreach ($f in $files) {
        $i++; Progress (5 + 20 * $i / $files.Count)
        if (-not (SameFile (Join-Path $SrcData $f.path) $f)) { $bad += $f.path }
    }
    return $bad
}
function CanWrite($dir) {
    try {
        $t = Join-Path $dir ('.arabic_write_test_' + $PID)
        [IO.File]::WriteAllText($t, 'x')
        Remove-Item -LiteralPath $t -Force
        return $true
    } catch { return $false }
}
# ملف التعريب الأساسي ونسخه في الحزمة: Data\Arabic_<X>.esp يحتاج <X>.esm
function OurPlugins($files) {
    $r = @()
    foreach ($f in $files) {
        $n = Split-Path -Leaf $f.path
        if ($n -like 'Arabic_*.esp') { $r += $n }
    }
    return $r
}
function MasterOf($esp) { return (($esp -replace '^Arabic_', '') -replace '\.esp$', '.esm') }
function ActiveList {
    $a = @()
    foreach ($l in (ReadLines $PluginsTxt $ansi)) {
        $t = $l.Trim()
        if ($t -and -not $t.StartsWith('#')) { $a += $t.TrimStart('*') }
    }
    return $a
}
function InList($list, $name) { foreach ($x in $list) { if ($x -ieq $name) { return $true } }; return $false }
# أي ملفات تعريب لازم تتفعل: الإضافة لازم تكون موجودة ومفعّلة
function WantedPlugins($ours) {
    $active = ActiveList
    $noList = -not (Test-Path -LiteralPath $PluginsTxt)
    $want = @(); $skipped = @()
    foreach ($e in $ours) {
        $m = MasterOf $e
        $has = Test-Path -LiteralPath (Join-Path (DataDir) $m)
        if ($has -and (($m -ieq 'FalloutNV.esm') -or $noList -or (InList $active $m))) { $want += $e } else { $skipped += $e }
    }
    return @{ want = $want; skipped = $skipped }
}
function FontValueOk($v) {
    if (-not $v) { return $true }
    $leaf = Split-Path -Leaf $v
    foreach ($f in $VanillaFonts) { if ($leaf -ieq $f -or $leaf -ieq ('AR_' + $f)) { return $true } }
    return $false
}

# ---------------------------------------------------------------- الحالة
function GetStatus {
    $s = [ordered]@{ game = $null; installed = $false; foreign = $false; filesOk = 0; filesBad = @(); filesTotal = 0
        plugOn = @(); plugMissing = @(); plugSkipped = @(); iniOk = $false; fontsOk = $true; noIni = $false }
    $script:GameDir = FindGame
    $s.game = $script:GameDir
    if (-not $s.game) { return $s }
    $d = DataDir
    $s.installed = Test-Path -LiteralPath $StateFile
    if (-not $s.installed) {
        $s.foreign = [bool](Get-ChildItem -LiteralPath $d -Filter 'Arabic_*.esp' -File -ErrorAction SilentlyContinue)
    }
    try {
        $files = Manifest; $s.filesTotal = $files.Count
        if ($s.installed) {
            foreach ($f in $files) { if (SameFile (Join-Path $d $f.path) $f) { $s.filesOk++ } else { $s.filesBad += $f.path } }
            $w = WantedPlugins (OurPlugins $files)
            $active = ActiveList
            foreach ($e in $w.want) { if (InList $active $e) { $s.plugOn += $e } else { $s.plugMissing += $e } }
            $s.plugSkipped = $w.skipped
        }
    } catch { }
    $s.noIni = -not (Test-Path -LiteralPath $FalloutIni)
    $fi = ReadLines $FalloutIni $ansi; $pr = ReadLines $PrefsIni $ansi
    $inv = IniGet $pr 'Archive' 'bInvalidateOlderFiles'
    if ($null -eq $inv) { $inv = IniGet $fi 'Archive' 'bInvalidateOlderFiles' }
    $s.iniOk = ($inv -eq '1')
    for ($i = 1; $i -le 9; $i++) {
        foreach ($ini in $fi, $pr) { if (-not (FontValueOk (IniGet $ini 'Fonts' "sFontFile_$i"))) { $s.fontsOk = $false } }
    }
    return $s
}
function StatusText($s) {
    $ok = [char]0x2714; $no = [char]0x2716
    $t = New-Object System.Collections.Generic.List[string]
    if (-not $s.game) {
        $t.Add("$no ما لقيت اللعبة على الجهاز.")
        $t.Add('   اضغط "اختيار مجلد اللعبة" وحدد المجلد اللي فيه FalloutNV.exe')
        return ($t -join [Environment]::NewLine)
    }
    $t.Add("$ok اللعبة: $($s.game)")
    if ($s.foreign) {
        $t.Add("$no فيه تعريب مركّب قبل بطريقة ثانية (يدوي أو نسخة قديمة)، فاللانشر ما راح يلمسه.")
        $t.Add('   لو تبي اللانشر يركّبه: احذف ملفات Arabic_*.esp من مجلد Data، وبعدها اضغط تثبيت / إصلاح')
        return ($t -join [Environment]::NewLine)
    }
    if (-not $s.installed) { $t.Add("$no التعريب مو مركّب. اضغط تثبيت / إصلاح"); return ($t -join [Environment]::NewLine) }
    $need = $false
    if ($s.filesBad.Count -eq 0) { $t.Add("$ok ملفات التعريب سليمة ($($s.filesOk) ملف)") }
    else { $t.Add("$no ملفات تعريب ناقصة أو متغيرة: $($s.filesBad.Count)"); $need = $true }
    if ($s.plugMissing.Count -eq 0) { $t.Add("$ok ملفات التعريب مفعّلة ($($s.plugOn.Count))") }
    else { $t.Add("$no ملفات تعريب مو مفعّلة: " + ($s.plugMissing -join '، ')); $need = $true }
    if ($s.plugSkipped.Count -gt 0) { $t.Add('   (إضافات مو موجودة أو مو مفعّلة عندك، فتعريبها ما تفعّل: ' + (($s.plugSkipped | ForEach-Object { MasterOf $_ }) -join '، ') + ')') }
    if ($s.iniOk -and $s.fontsOk) { $t.Add("$ok إعدادات اللعبة مضبوطة") }
    else { $t.Add("$no إعدادات اللعبة تحتاج ضبط"); $need = $true }
    if ($need) { $t.Add('   اضغط تثبيت / إصلاح') }
    return ($t -join [Environment]::NewLine)
}

# ---------------------------------------------------------------- حالة التثبيت (state.txt)
function ReadState {
    $st = @{ ini = @(); files = @(); seen = @() }
    foreach ($l in (ReadLines $StateFile $utf8)) {
        if ($l -match '^ini=(.+)$') { $st.ini += $matches[1] }
        elseif ($l -match '^file=(.+)$') { $st.files += $matches[1] }
        elseif ($l -match '^seen=(.+)$') { $st.seen += $matches[1] }
        elseif ($l -match '^createdini=1') { $st.createdini = $true }
    }
    return $st
}
function WriteState($st) {
    $lines = @()
    $lines += "version=$Version"
    $lines += ('date=' + (Get-Date -Format 'yyyy-MM-dd HH:mm'))
    $lines += "game=$script:GameDir"
    if ($st.createdini) { $lines += 'createdini=1' }
    foreach ($x in $st.ini) { $lines += "ini=$x" }
    foreach ($x in ($st.files | Select-Object -Unique)) { $lines += "file=$x" }
    foreach ($x in ($st.seen | Select-Object -Unique)) { $lines += "seen=$x" }
    New-Item -ItemType Directory -Force -Path $ModDir | Out-Null
    [IO.File]::WriteAllLines($StateFile, [string[]]$lines, $utf8)
}
# نسجّل القيمة الأصلية مرة وحدة بس (أول تثبيت)
function Remember($st, $which, $sec, $key, $orig) {
    $id = "$which|$sec|$key|"
    foreach ($x in $st.ini) { if ($x.StartsWith($id, [StringComparison]::OrdinalIgnoreCase)) { return } }
    if ($null -eq $orig) { $orig = '<none>' }
    $st.ini += ($id + $orig)
}

# ---------------------------------------------------------------- الإعدادات
function ApplyConfigs($st) {
    $d = DataDir
    # Fallout.ini: لو مو موجود نسويه من Fallout_default.ini مثل ما يسوي لانشر اللعبة
    New-Item -ItemType Directory -Force -Path $CfgDir | Out-Null
    if (-not (Test-Path -LiteralPath $FalloutIni)) {
        $def = Join-Path $script:GameDir 'Fallout_default.ini'
        if (Test-Path -LiteralPath $def) { Copy-Item -LiteralPath $def -Destination $FalloutIni; $st.createdini = $true; Log 'سويت Fallout.ini من الإعدادات الافتراضية للعبة' }
    }
    foreach ($pair in $IniFiles) {
        $which = $pair.n; $p = $pair.p
        if (-not (Test-Path -LiteralPath $p)) { continue }
        $lines = ReadLines $p $ansi
        $changed = $false
        $v = IniGet $lines 'Archive' 'bInvalidateOlderFiles'
        if (($which -eq 'Fallout.ini' -and $v -ne '1') -or ($which -eq 'FalloutPrefs.ini' -and $null -ne $v -and $v -ne '1')) {
            Remember $st $which 'Archive' 'bInvalidateOlderFiles' $v
            IniSet $lines 'Archive' 'bInvalidateOlderFiles' '1'; $changed = $true
        }
        for ($i = 1; $i -le 9; $i++) {
            $k = "sFontFile_$i"
            $v = IniGet $lines 'Fonts' $k
            if (-not (FontValueOk $v)) {
                Remember $st $which 'Fonts' $k $v
                IniSet $lines 'Fonts' $k ('Textures\Fonts\AR_' + $VanillaFonts[$i - 1]); $changed = $true
            }
        }
        if ($changed) { WriteLines $p $lines $ansi; Log "ضبطت إعدادات $which" }
    }
    # plugins.txt
    $files = Manifest
    $ours = OurPlugins $files
    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $PluginsTxt) | Out-Null
    $lines = ReadLines $PluginsTxt $ansi
    if (-not (Test-Path -LiteralPath $PluginsTxt)) {
        $lines.Add('# This file is used by Fallout to keep track of your downloaded content.')
        $lines.Add('# Please do not modify this file.')
        foreach ($m in $OfficialMasters) { if (Test-Path -LiteralPath (Join-Path $d $m)) { $lines.Add($m) } }
        Log 'سويت plugins.txt فيه اللعبة والإضافات الموجودة'
    }
    $w = WantedPlugins $ours
    # نشيل ملفات التعريب اللي إضافتها مو مفعلة (عشان اللعبة ما تقفل)، ونضيف الناقص
    $out = New-Object 'System.Collections.Generic.List[string]'
    foreach ($l in $lines) {
        $t = $l.Trim().TrimStart('*')
        if ((InList $ours $t) -and -not (InList $w.want $t)) { Log "ما فعّلت $t لأن $(MasterOf $t) مو موجودة أو مو مفعّلة"; continue }
        $out.Add($l)
    }
    $active = @(); foreach ($l in $out) { $active += $l.Trim().TrimStart('*') }
    $added = 0
    foreach ($e in $w.want) { if (-not (InList $active $e)) { $out.Add($e); $added++ } }
    WriteLines $PluginsTxt $out $ansi
    Log "فعّلت ملفات التعريب ($($w.want.Count))"
}

# ---------------------------------------------------------------- تثبيت / إصلاح
function DoInstall {
    Progress 0
    Log '— بدء التثبيت / الإصلاح —'
    $s = GetStatus
    if (-not $s.game) { Msg 'ما لقيت اللعبة. اضغط "اختيار مجلد اللعبة" وحدد المجلد اللي فيه FalloutNV.exe.' 'Error'; return $false }
    if (GameRunning) { Msg 'اللعبة أو لانشر اللعبة مفتوح. سكّرهم وجرّب مرة ثانية.' 'Warning'; return $false }
    if ($s.foreign) {
        Msg "فيه تعريب مركّب قبل في مجلد Data (يدوي أو نسخة ثانية).`nعشان ما أخرب الموجود ما راح أكمّل.`n`nلو تبي اللانشر يركّبه: احذف ملفات Arabic_*.esp من مجلد Data، وارجع اضغط تثبيت / إصلاح." 'Warning'
        return $false
    }
    $d = DataDir
    if (-not (CanWrite $d)) { return 'elevate' }

    Log 'فحص ملفات الحزمة...'
    $files = Manifest
    $bad = CheckPayload $files
    if ($bad.Count -gt 0) { Msg ("ملفات في الحزمة ناقصة أو خربانة، حمّل الحزمة من جديد:`n" + (($bad | Select-Object -First 5) -join "`n")) 'Error'; return $false }
    Log "الحزمة سليمة ($($files.Count) ملف)"

    $need = 0; foreach ($f in $files) { $need += [int64]$f.size }
    try {
        $drive = [IO.Path]::GetPathRoot($d)
        if ($drive) { $free = (New-Object IO.DriveInfo($drive)).AvailableFreeSpace; if ($free -lt 3 * $need) { Msg ('المساحة ما تكفي. تحتاج تقريبا ' + [math]::Ceiling(3 * $need / 1MB) + ' ميجا.') 'Error'; return $false } }
    } catch { }

    New-Item -ItemType Directory -Force -Path $BackupDir | Out-Null
    # نسخة من الإعدادات الأصلية (أول مرة بس)، ونسخة لهذي العملية عشان نرجّع لو صار خطأ
    foreach ($p in $FalloutIni, $PrefsIni, $PluginsTxt) {
        if ((Test-Path -LiteralPath $p) -and -not (Test-Path -LiteralPath (Join-Path $BackupDir (Split-Path -Leaf $p)))) { Copy-Item -LiteralPath $p -Destination $BackupDir }
    }
    $undo = $null
    if ($env:TEMP) { $undo = Join-Path $env:TEMP ('arabic_fnv_' + [guid]::NewGuid().ToString('N')) } else { $undo = Join-Path $ModDir ('undo_' + [guid]::NewGuid().ToString('N')) }
    New-Item -ItemType Directory -Force -Path $undo | Out-Null
    $hadCfg = @{}
    foreach ($p in $FalloutIni, $PrefsIni, $PluginsTxt) {
        $hadCfg[$p] = Test-Path -LiteralPath $p
        if ($hadCfg[$p]) { Copy-Item -LiteralPath $p -Destination (Join-Path $undo (Split-Path -Leaf $p)) }
    }

    $st = ReadState
    try {
        foreach ($f in $files) { $st.files += $f.path }
        WriteState $st
        $i = 0; $copied = 0; $saved = 0
        foreach ($f in $files) {
            $i++; Progress (25 + 60 * $i / $files.Count)
            $dst = Join-Path $d $f.path
            if (SameFile $dst $f) { if (-not (InList $st.seen $f.path)) { $st.seen += $f.path }; continue }
            New-Item -ItemType Directory -Force -Path (Split-Path -Parent $dst) | Out-Null
            # ملف أصلي (من اللعبة أو مود ثاني) بيتبدّل: ناخذ منه نسخة أول مرة نلمسه بس
            if (-not (InList $st.seen $f.path)) {
                $bk = Join-Path $BackupDir (Join-Path 'Data' $f.path)
                if ((Test-Path -LiteralPath $dst) -and -not (Test-Path -LiteralPath $bk)) {
                    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $bk) | Out-Null
                    Copy-Item -LiteralPath $dst -Destination $bk
                    $saved++
                }
                $st.seen += $f.path
            }
            $tmp = "$dst.tmp_$PID"
            Copy-Item -LiteralPath (Join-Path $SrcData $f.path) -Destination $tmp -Force
            if ((Hash $tmp) -ne $f.sha256.ToUpperInvariant()) { Remove-Item -LiteralPath $tmp -Force; throw "فشل نسخ $($f.path)" }
            if (Test-Path -LiteralPath $dst) {
                $it = Get-Item -LiteralPath $dst
                if ($it.IsReadOnly) { $it.IsReadOnly = $false }
                Remove-Item -LiteralPath $dst -Force
            }
            Move-Item -LiteralPath $tmp -Destination $dst
            $copied++
        }
        Log "نسخت $copied ملف (والباقي كان سليم)"
        # ملفات من نسخة أقدم من التعريب ما عاد لها داعي
        $now = @(); foreach ($f in $files) { $now += $f.path }
        $keepFiles = @()
        foreach ($rel in ($st.files | Select-Object -Unique)) {
            if (InList $now $rel) { $keepFiles += $rel; continue }
            $p = Join-Path $d $rel
            if (Test-Path -LiteralPath $p) { Remove-Item -LiteralPath $p -Force; Log "شلت ملف قديم: $rel" }
            $bk = Join-Path $BackupDir (Join-Path 'Data' $rel)
            if (Test-Path -LiteralPath $bk) { Copy-Item -LiteralPath $bk -Destination $p -Force }
        }
        $st.files = $keepFiles
        if ($saved -gt 0) { Log "حفظت نسخة من $saved ملف أصلي تبدّل" }
        Progress 88
        ApplyConfigs $st
        WriteState $st
        try { [IO.File]::WriteAllText((SavedPathFile), $script:GameDir, $utf8) } catch { }
        Progress 95
        $s = GetStatus
        if (-not $s.installed -or $s.filesBad.Count -gt 0 -or $s.plugMissing.Count -gt 0) { throw 'الفحص بعد التثبيت ما نجح' }
        if (-not ($s.iniOk -and $s.fontsOk)) { throw 'إعدادات اللعبة ما انضبطت' }
        Progress 100
        Log '— تم التثبيت —'
        return $true
    } catch {
        try { WriteState $st } catch { }
        Log ('خطأ: ' + $_.Exception.Message + ' — أرجّع الإعدادات مثل ما كانت')
        foreach ($p in $FalloutIni, $PrefsIni, $PluginsTxt) {
            $u = Join-Path $undo (Split-Path -Leaf $p)
            try {
                if ($hadCfg[$p]) { Copy-Item -LiteralPath $u -Destination $p -Force }
                elseif (Test-Path -LiteralPath $p) { Remove-Item -LiteralPath $p -Force }
            } catch { }
        }
        Msg ("صار خطأ أثناء التثبيت، ورجّعت إعداداتك مثل ما كانت:`n" + $_.Exception.Message + "`n`nجرّب مرة ثانية. ولو تبي تشيل اللي انحط، اضغط إزالة التعريب.") 'Error'
        return $false
    } finally {
        Remove-Item -LiteralPath $undo -Recurse -Force -ErrorAction SilentlyContinue
    }
}

# ---------------------------------------------------------------- إزالة
function DoUninstall {
    $s = GetStatus
    if (-not $s.installed) {
        if ($s.foreign) { Msg 'التعريب الموجود ما ركّبه هذا اللانشر، فما راح أغيّر شي. احذفه يدوي من مجلد Data.' 'Warning' }
        else { Msg 'التعريب مو مركّب بهذا اللانشر، فما فيه شي أشيله.' }
        return $false
    }
    if (-not $s.game) { Msg 'ما لقيت اللعبة. اضغط "اختيار مجلد اللعبة" وحدد المجلد.' 'Warning'; return $false }
    if (GameRunning) { Msg 'اللعبة أو لانشر اللعبة مفتوح. سكّرهم وجرّب مرة ثانية.' 'Warning'; return $false }
    $d = DataDir
    if (-not (CanWrite $d)) { return 'elevate' }
    if (-not (Ask 'متأكد تبي تشيل التعريب وترجّع اللعبة إنجليزي؟')) { return $false }
    $st = ReadState
    $paths = @(); foreach ($x in $st.files) { $paths += $x }
    try { foreach ($f in (Manifest)) { $paths += $f.path } } catch { }
    $removed = 0; $restored = 0
    foreach ($rel in ($paths | Select-Object -Unique)) {
        $p = Join-Path $d $rel
        if (Test-Path -LiteralPath $p) {
            $it = Get-Item -LiteralPath $p
            if ($it.IsReadOnly) { $it.IsReadOnly = $false }
            Remove-Item -LiteralPath $p -Force; $removed++
        }
        $bk = Join-Path $BackupDir (Join-Path 'Data' $rel)
        if (Test-Path -LiteralPath $bk) { Copy-Item -LiteralPath $bk -Destination $p -Force; $restored++ }
    }
    Log "شلت $removed ملف، ورجّعت $restored ملف أصلي"
    # مجلدات فاضية سويناها
    foreach ($sub in 'menus\options', 'menus', 'Textures\Fonts', 'Textures') {
        $p = Join-Path $d $sub
        if ((Test-Path -LiteralPath $p) -and -not (Get-ChildItem -LiteralPath $p -Force)) { Remove-Item -LiteralPath $p -Force }
    }
    # plugins.txt
    if (Test-Path -LiteralPath $PluginsTxt) {
        $ours = @(); foreach ($x in $paths) { $n = Split-Path -Leaf $x; if ($n -like 'Arabic_*.esp') { $ours += $n } }
        $out = New-Object 'System.Collections.Generic.List[string]'
        foreach ($l in (ReadLines $PluginsTxt $ansi)) { if (-not (InList $ours $l.Trim().TrimStart('*'))) { $out.Add($l) } }
        WriteLines $PluginsTxt $out $ansi
        Log 'شلت ملفات التعريب من قائمة التفعيل'
    }
    # ini: نرجّع القيم الأصلية
    foreach ($pair in $IniFiles) {
        $which = $pair.n; $p = $pair.p
        if (-not (Test-Path -LiteralPath $p)) { continue }
        $lines = ReadLines $p $ansi; $changed = $false
        foreach ($x in $st.ini) {
            $parts = $x.Split('|')
            if ($parts.Count -lt 4 -or $parts[0] -ne $which) { continue }
            $orig = ($parts[3..($parts.Count - 1)] -join '|')
            if ($orig -eq '<none>') { $lines = IniRemove $lines $parts[1] $parts[2] } else { IniSet $lines $parts[1] $parts[2] $orig }
            $changed = $true
        }
        if ($changed) { WriteLines $p $lines $ansi; Log "رجّعت إعدادات $which" }
    }
    Remove-Item -LiteralPath $ModDir -Recurse -Force
    Log '— تمت الإزالة، واللعبة رجعت إنجليزي —'
    return $true
}

# ---------------------------------------------------------------- صلاحيات المسؤول
# مجلد اللعبة لو داخل Program Files يحتاج صلاحية مسؤول: نفتح اللانشر من جديد كمسؤول
function Elevate {
    if (-not $Gui) { Msg 'ما عندي صلاحية أكتب في مجلد اللعبة.' 'Error'; return $false }
    if (-not (Ask "مجلد اللعبة يحتاج صلاحيات المسؤول عشان أنسخ فيه:`n$script:GameDir`n`nأفتح اللانشر من جديد كمسؤول؟ (بيطلع لك سؤال من ويندوز، اضغط نعم)")) { return $false }
    $a = '-NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File "' + $SelfPath + '"'
    $a += ' -GamePath "' + $script:GameDir.TrimEnd('\') + '"'
    $a += ' -DocsPath "' + $Docs.TrimEnd('\') + '"'
    $a += ' -LocalPath "' + $Local.TrimEnd('\') + '"'
    try {
        Start-Process -FilePath 'powershell.exe' -ArgumentList $a -Verb RunAs | Out-Null
        return $true
    } catch {
        Msg "ما انفتح اللانشر كمسؤول.`nسكّره، واضغط على (لانشر التعريب.bat) بالزر اليمين واختر (تشغيل كمسؤول)." 'Warning'
        return $false
    }
}

function LaunchGame {
    if (GameRunning) { Msg 'اللعبة مفتوحة أصلا.'; return }
    $s = GetStatus
    if (-not $s.game) { Msg 'ما لقيت اللعبة.' 'Warning'; return }
    if ($script:ViaSteam) { Start-Process 'steam://rungameid/22380'; Log 'شغّلت اللعبة من Steam'; return }
    $exe = Join-Path $s.game 'FalloutNV.exe'
    $nvse = Join-Path $s.game 'nvse_loader.exe'
    $nvl = Join-Path $s.game 'FalloutNVLauncher.exe'
    if (Test-Path -LiteralPath $nvse) { $exe = $nvse }
    elseif (-not (Test-Path -LiteralPath $PrefsIni) -and (Test-Path -LiteralPath $nvl)) { $exe = $nvl }
    Start-Process -FilePath $exe -WorkingDirectory $s.game
    Log "شغّلت اللعبة: $(Split-Path -Leaf $exe)"
}

# ---------------------------------------------------------------- بدون واجهة (للتجربة)
if (-not $Gui) {
    switch ($Action) {
        'install' { $r = DoInstall; if (($r -is [bool]) -and $r) { Write-Host 'RESULT: installed' } elseif (($r -is [string]) -and $r -eq 'elevate') { Write-Host 'RESULT: needs admin' } else { Write-Host 'RESULT: not installed' } }
        'uninstall' { $r = DoUninstall; if (($r -is [bool]) -and $r) { Write-Host 'RESULT: removed' } else { Write-Host 'RESULT: unchanged' } }
        default { Write-Host (StatusText (GetStatus)) }
    }
    return
}

# ---------------------------------------------------------------- صورة اللعبة فوق النافذة
# الصورة تنقرى من نسخة اللعبة اللي عند اللاعب (صور Steam أو أيقونة اللعبة)، وإذا ما لقيناها نستخدم banner.png
function SteamArt {
    $c = @()
    foreach ($r in (SteamRoots)) {
        $lc = PJ $r 'appcache\librarycache'
        foreach ($id in $SteamIds) {
            $c += (PJ $lc "$id\library_hero.jpg")
            $c += (PJ $lc "${id}_library_hero.jpg")
            try {
                $sub = PJ $lc $id
                if (Test-Path -LiteralPath $sub) {
                    foreach ($f in (Get-ChildItem -LiteralPath $sub -Recurse -File -Filter 'library_hero*.jpg' -ErrorAction SilentlyContinue)) { $c += $f.FullName }
                }
            } catch { }
        }
    }
    foreach ($p in $c) { if (Test-Path -LiteralPath $p) { return $p } }
    return $null
}
function BuildHeader {
    $W = 860; $H = 240
    $bgc = [System.Drawing.Color]::FromArgb(24, 17, 10)
    $art = SteamArt
    $img = $null; $isIcon = $false
    if ($art) { $img = [System.Drawing.Image]::FromFile($art) }
    elseif ($script:GameDir) {
        $ico = Join-Path $script:GameDir 'FalloutNV.ico'
        if (Test-Path -LiteralPath $ico) { $ic = New-Object System.Drawing.Icon($ico, 256, 256); $img = $ic.ToBitmap(); $ic.Dispose(); $isIcon = $true }
    }
    if (-not $img) { return $null }
    $bmp = New-Object System.Drawing.Bitmap($W, $H)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
    $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
    $g.TextRenderingHint = [System.Drawing.Text.TextRenderingHint]::AntiAliasGridFit
    $g.Clear($bgc)
    if ($isIcon) {
        $glow = New-Object System.Drawing.Drawing2D.LinearGradientBrush((New-Object System.Drawing.Point(0, 0)), (New-Object System.Drawing.Point(520, 0)), [System.Drawing.Color]::FromArgb(90, 60, 25), $bgc)
        $g.FillRectangle($glow, 0, 0, 520, $H); $glow.Dispose()
        $g.DrawImage($img, (New-Object System.Drawing.Rectangle(70, 20, 200, 200)))
    } else {
        $dw = 520
        $srcW = $img.Width; $srcH = [int]($img.Width * $H / $dw)
        if ($srcH -gt $img.Height) { $srcH = $img.Height; $srcW = [int]($img.Height * $dw / $H) }
        $sx = [int](($img.Width - $srcW) / 2); $sy = [int](($img.Height - $srcH) / 2)
        $g.DrawImage($img, (New-Object System.Drawing.Rectangle(0, 0, $dw, $H)), (New-Object System.Drawing.Rectangle($sx, $sy, $srcW, $srcH)), [System.Drawing.GraphicsUnit]::Pixel)
        $fade = New-Object System.Drawing.Drawing2D.LinearGradientBrush((New-Object System.Drawing.Point(330, 0)), (New-Object System.Drawing.Point(521, 0)), [System.Drawing.Color]::FromArgb(0, 24, 17, 10), $bgc)
        $g.FillRectangle($fade, 330, 0, 191, $H); $fade.Dispose()
    }
    $img.Dispose()
    $fmt = New-Object System.Drawing.StringFormat
    $fmt.FormatFlags = [System.Drawing.StringFormatFlags]::DirectionRightToLeft
    $fmt.Alignment = [System.Drawing.StringAlignment]::Near
    $tf = New-Object System.Drawing.Font('Segoe UI', 36, [System.Drawing.FontStyle]::Bold, [System.Drawing.GraphicsUnit]::Pixel)
    $sf = New-Object System.Drawing.Font('Segoe UI', 18, [System.Drawing.FontStyle]::Regular, [System.Drawing.GraphicsUnit]::Pixel)
    $shadow = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::Black)
    $mainB = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(255, 196, 92))
    $subB = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(220, 200, 170))
    $r1 = New-Object System.Drawing.RectangleF(520, 50, 320, 110)
    $r1s = New-Object System.Drawing.RectangleF(522, 52, 320, 110)
    $g.DrawString($Title, $tf, $shadow, $r1s, $fmt)
    $g.DrawString($Title, $tf, $mainB, $r1, $fmt)
    $pen = New-Object System.Drawing.Pen([System.Drawing.Color]::FromArgb(200, 130, 40), 2)
    $g.DrawLine($pen, 600, 168, 830, 168)
    $r2 = New-Object System.Drawing.RectangleF(520, 178, 320, 30)
    $g.DrawString('Fallout: New Vegas', $sf, $subB, $r2, $fmt)
    foreach ($o in $pen, $shadow, $mainB, $subB, $tf, $sf, $fmt, $g) { $o.Dispose() }
    return $bmp
}

# ---------------------------------------------------------------- الواجهة
try {
    $bg = [System.Drawing.Color]::FromArgb(24, 17, 10)
    $panel = [System.Drawing.Color]::FromArgb(40, 30, 18)
    $accent = [System.Drawing.Color]::FromArgb(200, 130, 40)
    $text = [System.Drawing.Color]::FromArgb(240, 226, 200)
    $font = New-Object System.Drawing.Font('Segoe UI', 10)

    $form = New-Object System.Windows.Forms.Form
    $form.Text = "$Title — لانشر التعريب v$Version"
    $form.ClientSize = New-Object System.Drawing.Size(860, 640)
    $form.StartPosition = 'CenterScreen'
    $form.FormBorderStyle = 'FixedSingle'
    $form.MaximizeBox = $false
    $form.BackColor = $bg
    $form.ForeColor = $text
    $form.Font = $font
    $form.RightToLeft = 'Yes'
    if ($SnapshotPath) { $form.StartPosition = 'Manual'; $form.Location = New-Object System.Drawing.Point(-4000, -4000); $form.ShowInTaskbar = $false }

    $pic = New-Object System.Windows.Forms.PictureBox
    $pic.Location = New-Object System.Drawing.Point(0, 0)
    $pic.Size = New-Object System.Drawing.Size(860, 240)
    $pic.SizeMode = 'Normal'
    $form.Controls.Add($pic)
    function SetHeader {
        $hdr = $null
        try { $hdr = BuildHeader } catch { $hdr = $null }
        if ($hdr) { $pic.SizeMode = 'Normal'; $pic.Image = $hdr }
        else {
            $bannerPath = Join-Path $PSScriptRoot 'banner.png'
            if (Test-Path -LiteralPath $bannerPath) { $pic.SizeMode = 'StretchImage'; $pic.Image = [System.Drawing.Image]::FromFile($bannerPath) }
        }
    }

    $status = New-Object System.Windows.Forms.Label
    $status.Location = New-Object System.Drawing.Point(20, 252)
    $status.Size = New-Object System.Drawing.Size(820, 118)
    $status.BackColor = $panel
    $status.Padding = New-Object System.Windows.Forms.Padding(10)
    $status.Text = 'جارٍ الفحص...'
    $form.Controls.Add($status)

    # الأزرار من اليمين لليسار
    function NewButton($label, $x, $w, $primary) {
        $b = New-Object System.Windows.Forms.Button
        $b.Text = $label
        $b.Location = New-Object System.Drawing.Point($x, 380)
        $b.Size = New-Object System.Drawing.Size($w, 40)
        $b.FlatStyle = 'Flat'
        $b.FlatAppearance.BorderColor = $accent
        if ($primary) { $b.BackColor = [System.Drawing.Color]::FromArgb(130, 80, 20); $b.Font = New-Object System.Drawing.Font('Segoe UI', 10, [System.Drawing.FontStyle]::Bold) }
        else { $b.BackColor = $panel }
        $b.ForeColor = $text
        $form.Controls.Add($b)
        return $b
    }
    $bInstall = NewButton 'تثبيت / إصلاح التعريب' 650 190 $true
    $bPlay = NewButton 'تشغيل اللعبة' 510 130 $false
    $bCheck = NewButton 'فحص الحالة' 370 130 $false
    $bPick = NewButton 'اختيار مجلد اللعبة' 200 160 $false
    $bRemove = NewButton 'إزالة التعريب' 20 170 $false

    $script:Bar = New-Object System.Windows.Forms.ProgressBar
    $script:Bar.Location = New-Object System.Drawing.Point(20, 432)
    $script:Bar.Size = New-Object System.Drawing.Size(820, 14)
    $form.Controls.Add($script:Bar)

    $script:LogBox = New-Object System.Windows.Forms.TextBox
    $script:LogBox.Location = New-Object System.Drawing.Point(20, 456)
    $script:LogBox.Size = New-Object System.Drawing.Size(820, 140)
    $script:LogBox.Multiline = $true
    $script:LogBox.ReadOnly = $true
    $script:LogBox.ScrollBars = 'Vertical'
    $script:LogBox.BackColor = [System.Drawing.Color]::FromArgb(16, 11, 6)
    $script:LogBox.ForeColor = $text
    $form.Controls.Add($script:LogBox)

    $foot = New-Object System.Windows.Forms.Label
    $foot.Location = New-Object System.Drawing.Point(20, 606)
    $foot.Size = New-Object System.Drawing.Size(820, 26)
    $foot.ForeColor = [System.Drawing.Color]::FromArgb(220, 170, 110)
    $foot.Text = "اللعبة الأساسية وكل الإضافات: Dead Money، Honest Hearts، Old World Blues، Lonesome Road وغيرها        v$Version"
    $form.Controls.Add($foot)

    $all = @($bInstall, $bPlay, $bCheck, $bPick, $bRemove)
    function Busy($on) { foreach ($b in $all) { $b.Enabled = -not $on }; $form.UseWaitCursor = $on; [System.Windows.Forms.Application]::DoEvents() }
    function Refresh-Status {
        $s = GetStatus
        $status.Text = StatusText $s
        $bRemove.Enabled = [bool]$s.installed
        $bInstall.Enabled = ([bool]$s.game -and -not $s.foreign)
        $bPlay.Enabled = [bool]$s.game
    }
    function HandleElevate($r) {
        if (($r -is [string]) -and $r -eq 'elevate') { if (Elevate) { $form.Close() }; return $true }
        return $false
    }

    $bInstall.Add_Click({
        Busy $true
        try {
            $r = DoInstall
            if (-not (HandleElevate $r)) { if (($r -is [bool]) -and $r) { Msg "تم تثبيت التعريب!`n`nشغّل اللعبة وبتطلع بالعربي." } }
        }
        catch { Msg ("صار خطأ:`n" + $_.Exception.Message) 'Error' }
        finally { Busy $false; Refresh-Status }
    })
    $bRemove.Add_Click({
        Busy $true
        try {
            $r = DoUninstall
            if (-not (HandleElevate $r)) { if (($r -is [bool]) -and $r) { Msg 'تمت إزالة التعريب، واللعبة رجعت إنجليزي.' } }
        }
        catch { Msg ("صار خطأ:`n" + $_.Exception.Message) 'Error' }
        finally { Busy $false; Refresh-Status }
    })
    $bCheck.Add_Click({ Busy $true; try { Log 'تم الفحص' } finally { Busy $false; Refresh-Status } })
    $bPick.Add_Click({
        $dlg = New-Object System.Windows.Forms.FolderBrowserDialog
        $dlg.Description = 'اختر مجلد اللعبة (اللي فيه FalloutNV.exe)'
        if ($dlg.ShowDialog() -eq 'OK') {
            if (IsGameDir $dlg.SelectedPath) {
                Set-Variable -Name GamePath -Value $dlg.SelectedPath -Scope Script
                Log "اخترت مجلد اللعبة: $($dlg.SelectedPath)"
                Busy $true; Busy $false; Refresh-Status; SetHeader
            } else { Msg 'هذا مو مجلد اللعبة. اختر المجلد اللي فيه FalloutNV.exe ومجلد Data.' 'Warning' }
        }
    })
    $bPlay.Add_Click({ try { LaunchGame } catch { Msg ("ما قدرت أشغّل اللعبة:`n" + $_.Exception.Message) 'Error' } })

    $form.Add_Shown({
        Busy $true
        try { Refresh-Status; SetHeader; if ($script:GameDir) { Log "مجلد اللعبة: $script:GameDir" } } finally { Busy $false; Refresh-Status }
        if ($SnapshotPath) {
            try {
                [System.Windows.Forms.Application]::DoEvents()
                $snap = New-Object System.Drawing.Bitmap($form.Width, $form.Height)
                $form.DrawToBitmap($snap, (New-Object System.Drawing.Rectangle(0, 0, $form.Width, $form.Height)))
                $snap.Save($SnapshotPath, [System.Drawing.Imaging.ImageFormat]::Png)
                $snap.Dispose()
            } catch { [IO.File]::WriteAllText($SnapshotPath + '.error.txt', $_.Exception.ToString(), $utf8) }
            $form.Close()
        }
    })
    [void]$form.ShowDialog()
} catch {
    if ($SnapshotPath) { [IO.File]::WriteAllText($SnapshotPath + '.error.txt', $_.Exception.ToString(), $utf8) }
    else { Msg ("صار خطأ في اللانشر:`n" + $_.Exception.Message) 'Error' }
}
