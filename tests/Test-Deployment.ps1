<#
.SYNOPSIS
  用一个有效的 AutoCAD 引用目录构建两版插件，测试安装、升级、回滚、卸载和路径冲突，无需启动 CAD。
  生成工程位于独立临时目录。只向随机 HKCU 测试根写入模拟产品。
.EXAMPLE
  .\tests\Test-Deployment.ps1 -AcadDir 'C:\Program Files\Autodesk\AutoCAD 2020'
#>
param([Parameter(Mandatory)][string]$AcadDir, [switch]$R25Net10)
$ErrorActionPreference = 'Stop'
$skill = (Get-Item -LiteralPath (Join-Path $PSScriptRoot '..\cad-plugin')).FullName
. "$skill\templates\dotnet\tools\acad-common.ps1"
$ref = Get-AcadRefInfo $AcadDir
$token = 'CadPluginTest-' + [guid]::NewGuid().ToString('N')
$temp = [IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')
$work = Join-Path $temp $token
$tree = "HKCU:\Software\$token"
$machine = "$tree\Machine"
$user = "$tree\User"
$project = "$work\case[2]\SampleTool"
$package = "$work\zip"
$upgrade = "$work\upgrade"
$dest = "$work\installed\SampleTool"
$pending = "$work\installed\.SampleTool.cad-pending"
$dll = "$dest\$($ref.Band)\SampleTool.dll"
$receipt = "$dest\.cad-install.json"
$product = "$($ref.Release)\ACAD-3001:804"
$second = "$($ref.Release)\ACAD-4001:409"
$key = "$user\$product\Applications\SampleTool"
$secondKey = "$user\$second\Applications\SampleTool"
$exe = if ($PSVersionTable.PSEdition -eq 'Desktop') { "$PSHOME\powershell.exe" } else { "$PSHOME\pwsh.exe" }

function Assert-Case($Condition, [string]$Message) {
    if (-not $Condition) { throw $Message }
}
function Invoke-PackageTest([string]$From, [int]$Expected, [switch]$Uninstall) {
    $scriptName = 'install.ps1'
    $opts = @('-InstallDir',$dest,'-RegistryRoot',$user,'-MachineRoot',$machine)
    if ($Uninstall) { $scriptName = 'uninstall.ps1' }
    $ErrorActionPreference = 'Continue'
    $out = & $exe -NoProfile -NonInteractive -File "$From\$scriptName" @opts 2>&1
    $code = $LASTEXITCODE
    $ErrorActionPreference = 'Stop'
    Assert-Case ($code -eq $Expected) "$scriptName 返回 $code，预期 $Expected。$out"
}
function New-TestPackage([string]$OutputDir, [string]$Version) {
    & "$project\build.ps1" -AcadDir $ref.Dir -R25Net10:$R25Net10 | Out-Host
    $zip = @(Get-ChildItem -LiteralPath "$project\artifacts" -File -Filter "SampleTool-$Version*.zip")
    Assert-Case ($zip.Count -eq 1) "需要恰好一个版本 $Version 的 ZIP"
    [IO.Compression.ZipFile]::ExtractToDirectory($zip[0].FullName,$OutputDir)
    Assert-Case (!(Test-Path -LiteralPath "$OutputDir\private-test-note.txt")) '工具目录的额外文件进入发布包'
    $raw = [IO.File]::ReadAllText("$OutputDir\manifest.json")
    Assert-Case (!$raw.Contains($ref.Dir.Replace('\','\\'))) '清单泄露引用路径'
    $manifest = $raw | ConvertFrom-Json
    Assert-Case ($manifest.version -eq $Version -and @($manifest.bands).Count -eq 1) '发布版本或档位不符'
    foreach ($item in $manifest.files) {
        Assert-Case ((Get-FileHash -LiteralPath "$OutputDir\$($item.path)").Hash -eq $item.sha256) "文件校验失败 $($item.path)"
    }
    Assert-Case (([guid][IO.File]::ReadAllLines("$OutputDir\$($ref.Band)\build-id.txt")[0]) -eq
        [guid]$manifest.bands[0].mvid) '引导标识与清单不一致'
    & "$OutputDir\Verify.ps1" | Out-Host
    return $manifest
}
function Add-TestProduct([string]$Id) {
    $null = New-Item -Path "$machine\$Id" -Force
    $null = New-ItemProperty -LiteralPath "$machine\$Id" -Name AcadLocation -Value $ref.Dir
    $null = New-Item -Path "$user\$Id" -Force
}

function Remove-TestProduct([string]$Side, [string]$Id) {
    if ($Side -notin 'User','Machine' -or $Id -notin $product,$second) { throw '只允许移除测试产品' }
    $path = "$tree\$Side\$Id"
    if ((Get-Item -LiteralPath $path).Name -ne "HKEY_CURRENT_USER\Software\$token\$Side\$Id") { throw '测试键异常' }
    Remove-Item -LiteralPath $path -Recurse -Force
}

# 同时覆盖安装目录、隐藏文件、空目录、同级暂存目录以及私有树中所有键和原始值。
function Get-TestSnapshot {
    $items = @(
        foreach ($file in Get-ChildItem -LiteralPath "$work\installed" -Force -Recurse | Sort-Object FullName) {
            $hash = if ($file.PSIsContainer) { 'directory' } else { (Get-FileHash -LiteralPath $file.FullName).Hash }
            [ordered]@{ path = $file.FullName; hash = $hash }
        }
        foreach ($k in Get-ChildItem -LiteralPath $tree -Recurse | Sort-Object Name) {
            [ordered]@{ key = $k.Name }
            foreach ($v in $k.GetValueNames() | Sort-Object) {
                [ordered]@{ name = $v; type = $k.GetValueKind($v).ToString()
                    value = $k.GetValue($v,$null,[Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames) }
            }
        }
    )
    ConvertTo-Json -InputObject $items -Depth 6 -Compress
}
function Assert-Unchanged([string]$Before, [string]$Stage) {
    Assert-Case ($Before -ceq (Get-TestSnapshot)) "$Stage 文件、目录或登记与操作前不一致"
}
function Test-Rollback([string]$Fault) {
    $before = Get-TestSnapshot
    $expected = if ($Fault -eq 'Throw') { 81 } else { 82 }
    $ErrorActionPreference = 'Continue'
    $out = & $exe -NoProfile -NonInteractive -File "$PSScriptRoot\Invoke-DeploymentFault.ps1" -Token $token -Fault $Fault 2>&1
    $code = $LASTEXITCODE
    $ErrorActionPreference = 'Stop'
    Assert-Case ($code -eq $expected) "未触发 $Fault，退出码 $code。$out"
    if ($Fault -ne 'Throw') {
        Assert-Case (Test-Path -LiteralPath "$pending\journal.json") "$Fault 未保留恢复日志"
        Assert-Case ($before -cne (Get-TestSnapshot)) "$Fault 未切换文件或登记"
        # 进程意外退出后，下一次调用只负责恢复，返回非零。
        Invoke-PackageTest $upgrade 1 -Uninstall:($Fault -like 'Uninstall*')
    }
    Assert-Unchanged $before $Fault
    Write-Host "PASS $Fault 已还原全部文件、目录和登记"
}

if ((Test-Path -LiteralPath $work) -or (Test-Path -LiteralPath $tree)) { throw '测试位置已存在' }
$null = New-Item -ItemType Directory -Path $work
try {
    $null = New-Item -Path $tree
    $null = [IO.Directory]::CreateDirectory("$work\case2\SampleTool\obj\package")
    $neighbor = "$work\case2\SampleTool\obj\package\keep.txt"
    [IO.File]::WriteAllText($neighbor,'keep')
    & "$skill\scripts\New-CadPlugin.ps1" -Name SampleTool -Prefix ST -OutDir "$work\case[2]"
    [IO.File]::WriteAllText("$project\tools\private-test-note.txt",'excluded')
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $csproj = "$project\SampleTool.csproj"
    [xml]$xml = [IO.File]::ReadAllText($csproj)
    $version = $xml.SelectSingleNode('//Version')
    $old = New-TestPackage $package $version.InnerText
    $baseVersion = [version]$old.version
    $version.InnerText = "$($baseVersion.Major).$($baseVersion.Minor + 1).0"
    $xml.Save($csproj)
    $new = New-TestPackage $upgrade $version.InnerText
    $oldId = [guid]$old.bands[0].mvid
    $newId = [guid]$new.bands[0].mvid
    Assert-Case ($old.version -ne $new.version -and $oldId -ne [guid]::Empty -and
        $newId -ne [guid]::Empty -and $oldId -ne $newId) '两版测试包须具有不同的版本和 MVID'
    Write-Host "升级 $($old.version) ($oldId) -> $($new.version) ($newId)"
    # 保留版本文件和构建标识，仅换入不同版本的 DLL，验证预检能发现混包。
    $probe = "$upgrade\$($ref.Band)\SampleTool.dll"
    $bytes = [IO.File]::ReadAllBytes($probe)
    [IO.File]::Copy("$package\$($ref.Band)\SampleTool.dll",$probe,$true)
    $rejected = $false
    try { & "$upgrade\Verify.ps1" } catch { $rejected = $_.Exception.Message.Contains('SampleTool.dll') }
    Assert-Case $rejected '预检未准确报告被替换的 DLL'
    [IO.File]::WriteAllBytes($probe,$bytes)
    & "$upgrade\Verify.ps1"
    Assert-Case ([IO.File]::ReadAllText($neighbor) -eq 'keep') '相邻目录被改动'

    foreach ($id in $product, "$($ref.Release)-Backup\ACAD-3001:804", "$($ref.Release)\OtherProduct",
            "$($ref.Release)\ACAD-3001-Backup:804", "$($ref.Release)\ACAD-___:409") { Add-TestProduct $id }
    $null = New-Item -Path $key -Force
    $null = New-ItemProperty -LiteralPath $key -Name Existing -Value 'keep'
    Invoke-PackageTest $package 1
    Assert-Case ((Get-ItemProperty -LiteralPath $key).Existing -eq 'keep' -and !(Test-Path -LiteralPath $dest)) '接管未知键'
    Remove-Item -LiteralPath $key

    # 新旧包的源文件都只读。初装、升级、回滚和卸载不能修改源，也不能留下只读副本。
    foreach ($source in $package, $upgrade) { (Get-Item -LiteralPath "$source\version.txt").IsReadOnly = $true }
    # 初装失败必须保留预先存在的空目录。
    $null = [IO.Directory]::CreateDirectory($dest)
    Test-Rollback Throw
    Invoke-PackageTest $package 0
    Assert-Case (!(Get-Item -LiteralPath "$dest\version.txt").IsReadOnly -and
        (Get-Item -LiteralPath "$package\version.txt").IsReadOnly) '只读源文件被改动或安装副本仍只读'
    Assert-Case ((Get-ItemProperty -LiteralPath $key).LOADER -eq $dll -and [IO.File]::Exists($dll)) '未正确登记'
    Assert-Case (@(Get-ChildItem -LiteralPath $user -Recurse | Where-Object PSChildName -eq 'SampleTool').Count -eq 1) '登记到无效产品'
    Invoke-PackageTest $dest 0

    $null = [IO.Directory]::CreateDirectory("$dest\other")
    $hidden = "$dest\other\keep.txt"
    [IO.File]::WriteAllText($hidden,'keep')
    [IO.File]::SetAttributes($hidden, [IO.FileAttributes]::Hidden)
    $null = New-ItemProperty -LiteralPath $key -Name LocalNote -Value 'keep'
    $null = New-Item -Path "$key\Other"
    $null = New-ItemProperty -LiteralPath "$key\Other" -Name Count -Value 8 -PropertyType DWord
    Remove-ItemProperty -LiteralPath "$machine\$product" -Name AcadLocation
    $before = Get-TestSnapshot
    Invoke-PackageTest $upgrade 2
    Assert-Unchanged $before '无目标'
    $null = New-ItemProperty -LiteralPath "$machine\$product" -Name AcadLocation -Value $ref.Dir
    $before = Get-TestSnapshot
    foreach ($file in "$dest\version.txt",$dll) {
        $lock = [IO.File]::OpenRead($file)
        try {
            Invoke-PackageTest $upgrade 1
            Invoke-PackageTest $package 1 -Uninstall
        } finally { $lock.Dispose() }
        Assert-Unchanged $before "占用 $file"
    }

    # 第二个产品在升级时才需要写入 LOADER。故障发生时新文件已落地。
    $savedReceipt = [IO.File]::ReadAllBytes($receipt)
    Add-TestProduct $second
    Test-Rollback Throw
    Test-Rollback InstallFile
    Test-Rollback InstallRegistry

    Invoke-PackageTest $dest 0
    Assert-Case ((Get-ItemProperty -LiteralPath $secondKey).LOADER -eq $dll) '未补登记第二个产品'
    [IO.File]::WriteAllBytes($receipt,$savedReceipt)
    $before = Get-TestSnapshot
    Invoke-PackageTest $package 1 -Uninstall
    Assert-Unchanged $before '过期记录卸载'
    Invoke-PackageTest $dest 0
    Assert-Case ($second -in ([IO.File]::ReadAllText($receipt) | ConvertFrom-Json).products) '没有修复过期记录'

    Set-ItemProperty -LiteralPath "$machine\$product" -Name AcadLocation -Value "$work\unavailable"
    $before = Get-TestSnapshot
    Invoke-PackageTest $dest 1
    Assert-Unchanged $before '部分探测失败时原地修复'
    Invoke-PackageTest $upgrade 1
    Assert-Unchanged $before '部分探测失败时升级'
    Set-ItemProperty -LiteralPath "$machine\$product" -Name AcadLocation -Value $ref.Dir

    # 仅用户端消失时不应静默跳过登记。两端消失后允许修复、升级并正确更新收据。
    Remove-TestProduct User $second
    $before = Get-TestSnapshot
    Invoke-PackageTest $upgrade 1 -Uninstall
    Invoke-PackageTest $dest 1
    Assert-Unchanged $before '仅用户端产品消失'
    Remove-TestProduct Machine $second
    Invoke-PackageTest $dest 0
    $after = [IO.File]::ReadAllText($receipt) | ConvertFrom-Json
    Assert-Case ($after.products.Count -eq 1 -and $after.products[0] -eq $product -and
        (Get-ItemProperty -LiteralPath $key).LOADER -eq $dll) '原地修复未正确处理已移除的产品'
    Add-TestProduct $second
    Invoke-PackageTest $dest 0
    Remove-TestProduct User $second
    Remove-TestProduct Machine $second

    Invoke-PackageTest $upgrade 0
    Assert-Case ((Get-FileHash -LiteralPath $dll).Hash -eq
        (Get-FileHash -LiteralPath "$upgrade\$($ref.Band)\SampleTool.dll").Hash) '重试未切换到新 DLL'
    Assert-Case (!(Get-Item -LiteralPath "$dest\version.txt").IsReadOnly -and
        (Get-Item -LiteralPath "$upgrade\version.txt").IsReadOnly) '升级改变了源属性或留下只读副本'
    Assert-Case ($second -notin ([IO.File]::ReadAllText($receipt) | ConvertFrom-Json).products) '升级未清理过期收据'
    Add-TestProduct $second
    Invoke-PackageTest $dest 0
    Test-Rollback UninstallFile
    Test-Rollback UninstallRegistry
    Invoke-PackageTest $upgrade 0 -Uninstall
    Assert-Case (!(Test-Path -LiteralPath $secondKey) -and ![IO.File]::Exists($dll) -and
        [IO.File]::ReadAllText($hidden) -eq 'keep') '卸载残留或误删'
    Assert-Case (!(Get-ItemProperty -LiteralPath $key).LOADER -and
        (Get-ItemProperty -LiteralPath $key).LocalNote -eq 'keep' -and
        (Get-Item -LiteralPath "$key\Other").GetValue('Count') -eq 8) '未移除加载值或误删第三方登记'
    Remove-Item -LiteralPath $hidden -Force
    [IO.Directory]::Delete("$dest\other",$false)
    Invoke-PackageTest $upgrade 0
    Assert-Case ((Get-ItemProperty -LiteralPath $key).LOADER -eq $dll -and
        (Get-ItemProperty -LiteralPath $key).LocalNote -eq 'keep' -and
        (Get-Item -LiteralPath "$key\Other").GetValue('Count') -eq 8) '有第三方登记时重装不正确'
    Invoke-PackageTest $upgrade 0 -Uninstall
    # 即使最后一个产品也被完整移除，仍能通过卸载脚本清理残留的插件文件。
    Remove-TestProduct User $second
    Remove-TestProduct Machine $second
    Invoke-PackageTest $upgrade 0
    Remove-TestProduct User $product
    Remove-TestProduct Machine $product
    Invoke-PackageTest $upgrade 0 -Uninstall
    Assert-Case (!(Test-Path -LiteralPath $dll) -and !(Test-Path -LiteralPath $receipt)) '已移除全部产品后无法卸载'
    Write-Host 'PASS 确认双端已移除的产品、只读源、产品筛选、冲突、原地修复、收据、升级、卸载和重装'

    # 用已解压的部署函数验证拒绝条件，不需要再编两份工程。
    . "$upgrade\deploy-common.ps1"
    $before = Get-TestSnapshot
    $leaf = "$($ref.Band)\samples\pattern"
    foreach ($pair in @($leaf,"$leaf\f.json"), @("$leaf\f.json",$leaf)) {
        $failure = ''
        try { Invoke-CadSwitch $dest $user $pending $upgrade @{ $pair[0] = 'old' } @{ $pair[1] = 'new' } @() $null }
        catch { $failure = $_.Exception.Message }
        Assert-Case ($failure -like '*文件与目录冲突*') "未提前拒绝文件与目录互换。$failure"
        Assert-Unchanged $before '文件与目录冲突'
    }
    $accent = "$($ref.Band)\Caf$([char]0xE9).json"
    $new.files = @(foreach ($rel in $accent,$accent.Normalize([Text.NormalizationForm]::FormD)) {
        [IO.File]::WriteAllText("$upgrade\$rel",'sample')
        @{ path = $rel; sha256 = (Get-FileHash -LiteralPath "$upgrade\$rel").Hash }
    })
    [IO.File]::WriteAllText("$upgrade\manifest.json",($new | ConvertTo-Json -Depth 5))
    $failure = ''
    try { $null = Read-CadPackage $upgrade } catch { $failure = $_.Exception.Message }
    Assert-Case ($failure -like '*规范化后重名*') "未提前拒绝 Unicode 重名。$failure"
    Write-Host 'PASS 文件与目录互换和 Unicode 等价重名均在切换前被拒绝'
} finally {
    if ((Test-Path -LiteralPath $tree) -and (Get-Item -LiteralPath $tree).Name -eq "HKEY_CURRENT_USER\Software\$token") {
        Remove-Item -LiteralPath $tree -Recurse -Force
    }
    $actual = (Resolve-Path -LiteralPath $work).ProviderPath
    if ($actual -ne $work -or [IO.Path]::GetDirectoryName($actual) -ne $temp -or
        [IO.Path]::GetFileName($actual) -notmatch '^CadPluginTest-[a-f0-9]{32}$' -or
        ((Get-Item -LiteralPath $actual -Force).Attributes -band [IO.FileAttributes]::ReparsePoint) -or
        (Get-ChildItem -LiteralPath $actual -Recurse -Force -Attributes ReparsePoint)) { throw '测试目录异常，请检查' }
    Remove-Item -LiteralPath $actual -Recurse -Force
}
