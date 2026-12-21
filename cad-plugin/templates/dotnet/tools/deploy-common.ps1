# install 和 uninstall 共用。先验证所有权、文件、登记，再做同卷暂存和可逆切换。
# 仅操作清单内的普通文件。安装记录和恢复日志均为本机状态，不随发布包分发。
$script:PluginId = '__NAME__'
$script:Receipt = '.cad-install.json'
$script:PackageFiles = @('install.ps1','uninstall.ps1','acad-common.ps1','deploy-common.ps1','Install.bat','Uninstall.bat',
                         'DragIntoCAD-__NAME__.lsp','version.txt','使用说明.txt','Verify.ps1','Verify.bat')
$script:AppValues = @{ DESCRIPTION = 'String'; LOADER = 'String'; MANAGED = 'DWord'; LOADCTRLS = 'DWord'; CadPluginOwner = 'String' }

function Assert-PlainPath([string]$Path) {
    # 检查每一层，避免目录链接把文件操作引出预定位置。
    for ($p = $Path; $p; $p = [IO.Path]::GetDirectoryName($p)) {
        try { $attributes = [IO.File]::GetAttributes($p) }
        catch [IO.FileNotFoundException] { continue }
        catch [IO.DirectoryNotFoundException] { continue }
        if ($attributes -band [IO.FileAttributes]::ReparsePoint) {
            throw "路径包含重解析点，停止操作：$p"
        }
    }
}

function Get-ManagedPath([string]$Root, [string]$Relative) {
    $parts = $Relative.Split('\')
    foreach ($part in $parts) {
        if (-not $part -or $part -match '[<>:"/|?*\x00-\x1f]|[ .]$|~[0-9]+(?:\.|$)|^(CON|PRN|NUL|AUX|COM\d|LPT\d)(\.|$)') {
            throw "清单路径无效：$Relative"
        }
    }
    if ($parts.Count -eq 1) {
        $known = $script:PackageFiles + @('manifest.json', $script:Receipt)
        if ($Relative -notin $known) { throw "无法确认根目录文件的归属：$Relative" }
    } elseif ($parts[0] -notin @($script:AcadFamilies.Values | ForEach-Object { $_.Band })) {
        throw "清单路径不在已知档位内：$Relative"
    }
    $full = [IO.Path]::GetFullPath([IO.Path]::Combine($Root, $Relative))
    if (-not (Test-UnderDir $full $Root)) { throw "清单路径超出目录：$Relative" }
    Assert-PlainPath $full
    return $full
}

function Get-CadFileHash([string]$Path) {
    if (-not [IO.File]::Exists($Path)) { throw "文件缺失：$Path" }
    return (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash
}

# 档位内容标识只覆盖运行文件，排除记录标识本身的 build-id.txt。
# 路径不含控制字符。固定序号排序、行尾和 UTF-8，避免系统区域和 PowerShell 版本影响结果。
function Get-CadBandDigest([string]$Band, [hashtable]$Files) {
    $prefix = "$Band\"
    [string[]]$rows = @(
        foreach ($rel in $Files.Keys) {
            if (!$rel.StartsWith($prefix,[StringComparison]::OrdinalIgnoreCase) -or
                $rel -eq "$Band\build-id.txt") { continue }
            $Files[$rel].ToLowerInvariant() + '  ' + $rel.Substring($prefix.Length).Replace('\','/')
        }
    )
    if (!$rows.Count) { throw "档位缺少运行文件：$Band" }
    [Array]::Sort($rows, [StringComparer]::Ordinal)
    $sha = [Security.Cryptography.SHA256]::Create()
    try {
        $hash = $sha.ComputeHash([Text.Encoding]::UTF8.GetBytes(($rows -join "`n") + "`n"))
        return [BitConverter]::ToString($hash).Replace('-','').ToLowerInvariant()
    } finally { $sha.Dispose() }
}

function Read-CadPackage([string]$Root, [switch]$Installed) {
    $path = Get-ManagedPath $Root 'manifest.json'
    $files = [hashtable]::new([StringComparer]::OrdinalIgnoreCase)
    $files['manifest.json'] = Get-CadFileHash $path
    $names = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $m = [IO.File]::ReadAllText($path) | ConvertFrom-Json
    if ($m.name -ne $script:PluginId -or -not $m.version -or -not $m.bands -or -not $m.files) {
        throw "清单不完整或不是本插件：$path"
    }
    $bands = @{}
    foreach ($b in $m.bands) {
        $v = ConvertTo-AcadVersion $b.release
        if (-not $v -or $b.band -ne (Get-AcadFamily $v.Major).Band -or $bands.ContainsKey($b.band)) {
            throw "清单档位重复或无效：$($b.band)"
        }
        $bands[$b.band] = $b
    }
    foreach ($f in $m.files) {
        $rel = $f.path
        if ($rel -isnot [string] -or $rel -eq $script:Receipt -or $files.ContainsKey($rel) -or
            $f.sha256 -notmatch '^[a-f0-9]{64}$' -or ($rel.Contains('\') -and -not $bands.ContainsKey($rel.Split('\')[0]))) {
            throw "清单文件重复或无效：$rel"
        }
        # 不同 PowerShell 版本对 Unicode 等价拼写的去重规则不同。仅比较时统一为 NFC。
        if (!$names.Add($rel.Normalize())) { throw "清单路径规范化后重名：$rel。请重命名资源并重新打包。" }
        $file = Get-ManagedPath $Root $rel
        if ((Get-CadFileHash $file) -ne $f.sha256) { throw "文件与清单不符，请先备份和核对：$rel" }
        $files[$rel] = $f.sha256
    }
    $legacy = $Installed -and -not $files['deploy-common.ps1'] -and -not ($m.bands | Where-Object { $_.mvid })
    foreach ($required in $script:PackageFiles) {
        if ($legacy -and $required -eq 'deploy-common.ps1') { continue }
        # 升级旧安装时，两个预检入口都不存在才按旧格式接受。
        if ($Installed -and $required -in 'Verify.ps1','Verify.bat' -and
            -not $files['Verify.ps1'] -and -not $files['Verify.bat']) { continue }
        if (-not $files[$required]) { throw "清单缺少必需文件：$required" }
    }
    if (-not $files['version.txt'] -or [IO.File]::ReadAllText((Join-Path $Root 'version.txt')).Trim() -ne $m.version) {
        throw '版本文件与清单不符。'
    }
    foreach ($band in $bands.Keys) {
        if (-not $files["$band\__NAME__.dll"]) { throw "清单缺少主 DLL：$band" }
        # 仅旧版已安装目录允许没有构建标识。
        if (-not $legacy) {
            $id = $bands[$band].mvid
            if (-not $files["$band\build-id.txt"]) { throw "清单缺少构建标识：$band" }
            $marker = [IO.File]::ReadAllLines((Join-Path $Root "$band\build-id.txt"))
            if ($id -notmatch '^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}\z' -or $marker[0] -ne $id) {
                throw "构建标识与清单不符：$band"
            }
            # 旧安装的标识只有一行 MVID 或两行 MVID / TFM。新包必须有完整三行。
            if (($marker.Count -gt 1 -or $files['Verify.ps1']) -and
                (-not $marker[1] -or $marker[1] -ne $bands[$band].targetFramework)) {
                throw "目标框架与清单不符：$band"
            }
            if ($Installed -and !$bands[$band].contentId -and $marker.Count -in 1,2) { continue }
            $contentId = Get-CadBandDigest $band $files
            if ($marker.Count -ne 3 -or $marker[2] -cne $contentId -or $bands[$band].contentId -cne $contentId) {
                throw "档位内容标识与运行文件不符：$band"
            }
        }
    }
    return @{ Files = $files; Bands = $bands; Legacy = $legacy }
}

function Read-InstalledPackage([string]$Root, [string]$Registry, [switch]$InPlace) {
    $package = Read-CadPackage $Root -Installed
    $receiptPath = Get-ManagedPath $Root $script:Receipt
    if (Test-Path -LiteralPath $receiptPath) {
        $receipt = [IO.File]::ReadAllText($receiptPath) | ConvertFrom-Json
        if ($receipt.manifest -ne $package.Files['manifest.json'] -or $receipt.registry -ne $Registry -or
            $receipt.owner -isnot [string] -or $receipt.owner -notmatch '^[a-f0-9]{32}\z' -or -not $receipt.products) {
            throw '本地安装记录与清单或登记位置不一致，请先核对。'
        }
        $package.Files[$script:Receipt] = Get-CadFileHash $receiptPath
        $package.Owner = $receipt.owner
        $package.Machine = $receipt.machine
        $package.Products = @($receipt.products)
    } elseif (-not $package.Legacy -and -not $InPlace) {
        throw '缺少本地安装记录，无法确认登记归属。请先恢复 .cad-install.json。'
    }
    foreach ($rel in $package.Files.Keys) {
        $path = Join-Path $Root $rel
        if ([IO.File]::GetAttributes($path) -band [IO.FileAttributes]::ReadOnly) {
            throw "已安装文件为只读：$path。请先核对来源和权限，仅在获准后清除该文件的只读属性再重试。"
        }
        if (Test-FileLocked $path) { throw "文件被占用或不可写，请关闭占用它的程序后再试：$path" }
    }
    return $package
}

# 从产品 ID 推导唯一允许的键和 DLL 路径，不接受日志里的任意绝对目标。
function Get-CadRegistration([string]$Root, [string]$Registry, [string]$ProductId) {
    $parts = $ProductId.Split('\')
    if ($parts.Count -ne 2 -or -not (Test-AcadProductKey $parts[0] $parts[1])) {
        throw "产品键无效：$ProductId。若是旧版登记，请先备份并核对旧记录、完整键名与 LOADER，用对应旧包处理后再重试。"
    }
    $major = (ConvertTo-AcadVersion $parts[0]).Major
    $band = (Get-AcadFamily $major).Band
    return @{
        Key = "$Registry\$ProductId\Applications\__NAME__"
        Band = $band
        Dll = (Join-Path $Root "$band\__NAME__.dll")
    }
}

# 不凭探测失败认定产品已卸载。只读枚举到第一个明确缺失的路径段才认定不存在。
# 父键列出但不能打开子键（权限异常、并发变更）时保留原安装。
function Test-CadProductAbsent([string]$Base, [string]$Id) {
    $parent = if ($Base.StartsWith('HKLM:', [StringComparison]::OrdinalIgnoreCase)) {
        [Microsoft.Win32.Registry]::LocalMachine
    } else { [Microsoft.Win32.Registry]::CurrentUser }
    $opened = $null
    try {
        foreach ($part in ("$($Base.Substring(6))\$Id").Split('\')) {
            if ($part -notin $parent.GetSubKeyNames()) { return $true }
            $child = $parent.OpenSubKey($part, $false)
            if (!$child) { throw "无法确认产品键：$Base\$Id。请核对读取权限和产品状态。" }
            if ($opened) { $opened.Dispose() }
            $opened = $child
            $parent = $child
        }
        return $false
    } finally { if ($opened) { $opened.Dispose() } }
}

function Find-CadRegistrations([string]$Root, [string]$Registry, $Old, [string]$Machine, [switch]$Repair) {
    if (-not $Old) { return }
    # 逐产品查找，不能只信安装记录。恢复同一发行包的早期记录也会漏掉后来新增的产品。
    $actual = @()
    if (Test-Path -LiteralPath $Registry) {
        foreach ($r in Get-ChildItem -LiteralPath $Registry) {
            foreach ($p in Get-ChildItem -LiteralPath $r.PSPath) {
                $id = "$($r.PSChildName)\$($p.PSChildName)"
                $key = "$Registry\$id\Applications\__NAME__"
                if (-not (Test-Path -LiteralPath $key)) { continue }
                $props = Get-ItemProperty -LiteralPath $key
                $ours = $Old.Owner -and $props.CadPluginOwner -eq $Old.Owner
                if (-not $ours -and -not ($props.LOADER -and (Test-UnderDir $props.LOADER $Root))) { continue }
                if (-not $Old.Owner -and -not $Old.Legacy) { throw "已有指向此处的登记但缺少本地安装记录：$key" }
                $reg = Get-CadRegistration $Root $Registry $id
                if ($props.LOADER -ne $reg.Dll -or $props.CadPluginOwner -ne $Old.Owner) {
                    throw "登记归属或 DLL 与原安装不符：$key"
                }
                $actual += $id
            }
        }
    }
    if (-not $Old.Owner) { return $actual }
    $remaining = @(
        foreach ($id in $Old.Products) {
            $null = Get-CadRegistration $Root $Registry $id
            if ($id -notin $actual -and (Test-CadProductAbsent $Registry $id)) {
                # 旧收据没有 machine 时仍使用调用方配对的根。不得把收据中的路径直接拿去查注册表。
                if (!$Machine -or ($Old.Machine -and $Old.Machine -ne $Machine)) {
                    throw "无法核实已移除产品 $id。请提供与安装时配对的 -MachineRoot。"
                }
                if (Test-CadProductAbsent $Machine $id) {
                    Write-Warning "用户端、机器端产品键均已移除，无插件登记。本次跳过旧记录：$id"
                    continue
                }
            }
            $id
        }
    )
    $missing = @($remaining | Where-Object { $_ -notin $actual })
    $extra = @($actual | Where-Object { $_ -notin $Old.Products })
    if ($missing -or $extra) {
        $diff = "安装记录与登记不一致。缺失：$($missing -join ', ')。未记入：$($extra -join ', ')。"
        if (-not $Repair) { throw "$diff 请先核实差异，备份后从安装目录运行安装脚本修复登记，再重试。" }
        Write-Warning "$diff 将在核对各项归属和产品后重建记录。"
    }
    return @(($remaining + $actual) | Sort-Object -Unique)
}

# 保留第三方数据时，仅留下绑定原注册表路径和原 DLL 的退役标识。不能接管任意缺 LOADER 的键。
function Test-CadRetired($Reg, $Values) {
    if ($Values.CadPluginOwner -isnot [string] -or
        $Values.CadPluginOwner -notmatch '^retired-v1\|([a-f0-9]{32})\|') { return $false }
    if ($Values.CadPluginOwner -ne "retired-v1|$($Matches[1])|$($Reg.Key)|$($Reg.Dll)") { return $false }
    foreach ($field in 'DESCRIPTION','LOADER','MANAGED','LOADCTRLS') {
        if ($null -ne $Values.$field) { return $false }
    }
    return $true
}

function Get-CadEntryPlan([string]$Root, [string]$Registry, $Old, [string[]]$Selected, [string]$Owner,
                          $Package, [string[]]$Incompatible, [string]$Machine, [switch]$Repair) {
    $previous = @(Find-CadRegistrations $Root $Registry $Old $Machine -Repair:$Repair)
    if ($Old.Legacy -and -not $previous) { throw '旧包没有可核实的登记，无法确认归属。' }
    $ids = @(($previous + @($Selected)) | Where-Object { $_ } | Sort-Object -Unique)
    foreach ($id in $ids) {
        $reg = Get-CadRegistration $Root $Registry $id
        # 仅允许确定不再覆盖的产品退役。已登记产品探测失败时，即使其他产品可用也停止。
        if ($Package -and $id -notin $Selected -and $id -notin $Incompatible -and $Package.Bands[$reg.Band]) {
            $release = ConvertTo-AcadVersion $id.Split('\')[0]
            if ($release -ge (ConvertTo-AcadVersion $Package.Bands[$reg.Band].release)) {
                throw "无法确认原产品 $id 的安装目录、引用或用户配置，已停止。请恢复该产品的探测条件后重试。"
            }
        }
        $key = $reg.Key
        $before = $null
        $after = $null
        $hasExtras = $false
        if (Test-Path -LiteralPath $key) {
            $props = Get-ItemProperty -LiteralPath $key
            $item = Get-Item -LiteralPath $key
            if (Test-CadRetired $reg $props) {
                if ($item.GetValueKind('CadPluginOwner').ToString() -ne 'String') { throw "退役标识类型异常：$key" }
                $before = [pscustomobject]@{ CadPluginOwner = $props.CadPluginOwner }
                if ($id -notin $Selected) { continue }
            } else {
                if ($id -notin $previous -or $props.LOADER -ne $reg.Dll -or -not $Old.Bands[$reg.Band] -or
                    $props.DESCRIPTION -ne $script:PluginId -or $props.MANAGED -ne 1 -or $props.LOADCTRLS -ne 2 -or
                    $props.CadPluginOwner -ne $Old.Owner) {
                    throw "同名登记归属不明或已修改，停止操作：$key"
                }
                # 仅快照并改动自有标准值，第三方添加的属性和子键在原处保留。
                $before = [ordered]@{}
                foreach ($field in $script:AppValues.Keys) {
                    if ($field -eq 'CadPluginOwner' -and -not $Old.Owner) { continue }
                    if ($item.GetValueKind($field).ToString() -ne $script:AppValues[$field]) {
                        throw "登记值类型已改变：$key\$field"
                    }
                    $before[$field] = $props.$field
                }
                $hasExtras = $item.ValueCount -gt $before.Count -or $item.SubKeyCount -gt 0
                $before = [pscustomobject]$before
            }
        }
        if ($id -in $Selected) {
            $after = [pscustomobject]@{ DESCRIPTION = $script:PluginId; LOADER = $reg.Dll; LOADCTRLS = 2; MANAGED = 1; CadPluginOwner = $Owner }
        } elseif ($before) {
            Write-Warning "将撤销此次未覆盖的旧登记：$id"
            if ($hasExtras) {
                $after = [pscustomobject]@{ CadPluginOwner = "retired-v1|$Owner|$key|$($reg.Dll)" }
                Write-Warning "将保留 $key 的第三方数据及退役标识。重新安装需使用原目录。"
            }
        } else { continue }
        [pscustomobject]@{ Id = $id; Before = $before; After = $after; ParentExisted = (Test-Path -LiteralPath (Split-Path $key)) }
    }
}

function Remove-EmptyRegistryKey([string]$Key) {
    if (-not (Test-Path -LiteralPath $Key)) { return }
    $k = Get-Item -LiteralPath $Key
    if ($k.ValueCount -eq 0 -and $k.SubKeyCount -eq 0) {
        Remove-Item -LiteralPath $Key
    }
}

function Set-CadRegistration([string]$Root, [string]$Registry, $Entry, [switch]$Restore) {
    $reg = Get-CadRegistration $Root $Registry $Entry.Id
    $key = $reg.Key
    $target = $Entry.After
    if ($Restore) { $target = $Entry.Before }
    if ($target -and -not (Test-CadRetired $reg $target) -and ($target.LOADER -ne $reg.Dll -or $target.DESCRIPTION -ne $script:PluginId -or
        $target.LOADCTRLS -ne 2 -or $target.MANAGED -ne 1)) { throw "登记快照异常：$key" }

    if (-not (Test-Path -LiteralPath $key)) {
        if (-not $Restore -and $Entry.Before) { throw "原登记消失：$key" }
        if ($target) {
            if (-not (Test-Path -LiteralPath "$Registry\$($Entry.Id)")) { throw "产品键已消失：$($Entry.Id)" }
            $null = New-Item -Path $key -Force
        }
    } else {
        $current = Get-ItemProperty -LiteralPath $key
        if (-not $Restore -and -not $Entry.Before) { throw "出现同名登记：$key" }
        foreach ($field in $script:AppValues.Keys) {
            # 中断后可能只写了前几项。只接收快照中的原值或本次准备写入的值。
            if ($current.$field -ceq $Entry.Before.$field) { continue }
            if ($Restore -and $current.$field -ceq $Entry.After.$field) { continue }
            throw "登记在操作期间发生了变化：$key\$field"
        }
    }
    if (Test-Path -LiteralPath $key) {
        foreach ($field in 'DESCRIPTION','LOADER','MANAGED','LOADCTRLS','CadPluginOwner') {
            $existing = (Get-ItemProperty -LiteralPath $key).$field
            if ($existing -ceq $target.$field) { continue }
            if ($null -eq $target.$field) {
                Remove-ItemProperty -LiteralPath $key -Name $field
            } else {
                $null = New-ItemProperty -LiteralPath $key -Name $field -Value $target.$field -PropertyType $script:AppValues[$field] -Force
            }
            if ((Get-ItemProperty -LiteralPath $key).$field -cne $target.$field) {
                throw "登记值未生效：$key\$field"
            }
        }
        if (-not $target) { Remove-EmptyRegistryKey $key }
    }
    if ($Restore -and -not $Entry.ParentExisted) { Remove-EmptyRegistryKey (Split-Path $key) }
}

# 用同卷移动实现可重入的文件切换。旧文件进入 old 后才搬入 new。
# 撤销时先把新文件放回 new，再还原 old。哪一步中断都可从两个目录继续。
function Move-CadFile([string]$From, [string]$To, [string]$Hash) {
    if ((Get-CadFileHash $From) -ne $Hash) { throw "切换期间文件已变化：$From" }
    $null = [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($To))
    [IO.File]::Move($From, $To)
}

function Switch-CadFiles([string]$Root, [string]$Pending, $Files, [switch]$Restore) {
    foreach ($f in $Files) {
        $live = Get-ManagedPath $Root $f.Path
        $old = Get-ManagedPath "$Pending\old" $f.Path
        $new = Get-ManagedPath "$Pending\new" $f.Path
        if ($Restore) {
            if ($f.After -and -not [IO.File]::Exists($new)) { Move-CadFile $live $new $f.After }
            if ($f.Before -and [IO.File]::Exists($old)) { Move-CadFile $old $live $f.Before }
        } else {
            if ($f.Before) { Move-CadFile $live $old $f.Before }
            if ($f.After) { Move-CadFile $new $live $f.After }
        }
    }
}

function Get-CadManagedDirectories([string]$Root, $Files) {
    # 不枚举或递归删除安装目录。仅尝试清理本次涉及、现在确实为空的目录。
    $dirs = [hashtable]::new([StringComparer]::OrdinalIgnoreCase)
    foreach ($f in $Files) {
        $p = [IO.Path]::GetDirectoryName((Get-ManagedPath $Root $f.Path))
        while (Test-UnderDir $p $Root) {
            $dirs[$p] = $true
            $p = [IO.Path]::GetDirectoryName($p)
        }
    }
    return @($dirs.Keys | Sort-Object Length -Descending) + @($Root)
}

function Remove-CadEmptyDirectories([string]$Root, $Files, [switch]$Rollback, [string[]]$Created) {
    foreach ($dir in Get-CadManagedDirectories $Root $Files) {
        # 恢复旧日志时没有目录创建记录，宁可保留空目录。绝不直接按日志里的路径删除。
        if ($Rollback -and $dir -notin $Created) { continue }
        if ([IO.Directory]::Exists($dir)) {
            try { [IO.Directory]::Delete($dir, $false) }
            catch [IO.IOException] { } # 非空或被使用时保留
            catch { Write-Warning "目录未清理，已保留：$dir" }
        }
    }
}

function Remove-CadScratch([string]$Root, [string]$Scratch, $Files) {
    # 仅清理日志中已核验的文件。未知文件留在原处，不递归删除暂存树。
    try {
        if ([IO.Path]::GetDirectoryName($Root) -ne [IO.Path]::GetDirectoryName($Scratch) -or
            [IO.Path]::GetFileName($Scratch) -notmatch '^\.__NAME__\.cad-[a-f0-9]{32}$') { throw '暂存路径异常' }
        Assert-PlainPath "$Scratch\journal.json"
        foreach ($side in 'old','new') {
            foreach ($f in $Files) {
                $path = Get-ManagedPath "$Scratch\$side" $f.Path
                if (-not [IO.File]::Exists($path)) { continue }
                $hash = if ($side -eq 'old') { $f.Before } else { $f.After }
                if ($hash -and (Get-CadFileHash $path) -eq $hash) { [IO.File]::Delete($path) }
            }
            Remove-CadEmptyDirectories "$Scratch\$side" $Files
        }
        [IO.File]::Delete("$Scratch\journal.json")
        [IO.Directory]::Delete($Scratch, $false)
    } catch { Write-Warning "请核对未清理的暂存目录 $Scratch。$_" }
}

function Restore-CadDeployment([string]$Root, [string]$Registry, [string]$Pending) {
    Assert-PlainPath "$Pending\journal.json"
    if (Get-ChildItem -LiteralPath $Pending -Recurse -Force -Attributes ReparsePoint) { throw '恢复目录包含重解析点。' }
    $state = [IO.File]::ReadAllText("$Pending\journal.json") | ConvertFrom-Json
    if ($state.Root -ne $Root -or $state.Registry -ne $Registry -or $state.Plugin -ne $script:PluginId -or -not $state.Files) {
        throw "恢复记录不匹配，请保留现场并核对：$Pending"
    }
    # 核实所有备份和暂存文件，不能用缺损备份覆盖一半的新安装。
    $seen = [hashtable]::new([StringComparer]::OrdinalIgnoreCase)
    foreach ($f in $state.Files) {
        if (-not $f.Path -or $seen[$f.Path] -or (-not $f.Before -and -not $f.After)) { throw "恢复清单不完整：$Pending" }
        $seen[$f.Path] = $true
        $old = Get-ManagedPath "$Pending\old" $f.Path
        $new = Get-ManagedPath "$Pending\new" $f.Path
        $live = Get-ManagedPath $Root $f.Path
        if ($f.Before -and $f.After -and -not [IO.File]::Exists($old) -and -not [IO.File]::Exists($new)) {
            throw "旧文件与新文件均不存在于恢复目录：$($f.Path)"
        }
        if ([IO.File]::Exists($old)) {
            if ((Get-CadFileHash $old) -ne $f.Before) { throw "备份损坏：$old" }
        } elseif ($f.Before -and (Get-CadFileHash $live) -ne $f.Before) { throw "缺少原文件：$live" }
        if ([IO.File]::Exists($new)) {
            if ((Get-CadFileHash $new) -ne $f.After) { throw "暂存文件损坏：$new" }
        } elseif ($f.After -and (Get-CadFileHash $live) -ne $f.After) { throw "无法确认新文件：$live" }
    }
    foreach ($file in Get-ChildItem -LiteralPath $Pending -File -Recurse -Force) {
        $rel = $file.FullName.Substring($Pending.Length + 1)
        if ($rel -ne 'journal.json' -and ($rel -notmatch '^(old|new)\\(.+)$' -or -not $seen[$Matches[2]])) {
            throw "恢复目录包含未知文件，请先核对：$rel"
        }
    }
    Switch-CadFiles $Root $Pending $state.Files -Restore
    foreach ($entry in $state.Entries) { Set-CadRegistration $Root $Registry $entry -Restore }
    $retired = "$([IO.Path]::GetDirectoryName($Root))\.__NAME__.cad-$([guid]::NewGuid().ToString('N'))"
    [IO.Directory]::Move($Pending, $retired)
    Remove-CadScratch $Root $retired $state.Files
    Remove-CadEmptyDirectories $Root $state.Files -Rollback -Created $state.Created
}

function Invoke-CadSwitch([string]$Root, [string]$Registry, [string]$Pending,
                          [string]$Source, $Previous, $Next, $Entries, $ReceiptText) {
    $scratch = "$([IO.Path]::GetDirectoryName($Root))\.__NAME__.cad-$([guid]::NewGuid().ToString('N'))"
    if (Test-Path -LiteralPath $scratch) { throw "暂存目录已存在：$scratch" }
    # 同一路径在新旧两版间由文件变为目录（或反过来）时，原地回滚不安全。
    # 按文件名序号合并，不让区域排序吞掉清单中的文件。
    $paths = [Collections.Generic.SortedSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    foreach ($rel in @($Previous.Keys) + @($Next.Keys)) { $null = $paths.Add($rel) }
    foreach ($rel in $paths) {
        for ($dir = [IO.Path]::GetDirectoryName($rel); $dir; $dir = [IO.Path]::GetDirectoryName($dir)) {
            if ($paths.Contains($dir)) { throw "文件与目录冲突：$dir。请备份后先卸载旧版，再安装新版。" }
        }
    }
    $files = @()
    foreach ($rel in $Next.Keys) {
        $live = Get-ManagedPath $Root $rel
        if (-not $Previous[$rel] -and (Test-Path -LiteralPath $live)) { throw "拒绝覆盖无关文件：$live" }
    }
    $null = [IO.Directory]::CreateDirectory("$scratch\new")
    try {
        if ($ReceiptText) {
            $receiptPath = Join-Path "$scratch\new" $script:Receipt
            [IO.File]::WriteAllText($receiptPath, $ReceiptText)
            $Next[$script:Receipt] = Get-CadFileHash $receiptPath
            $null = $paths.Add($script:Receipt)
        }
        $files = @(
            foreach ($rel in $paths) {
                [pscustomobject]@{ Path = $rel; Before = $Previous[$rel]; After = $Next[$rel] }
            }
        )
        foreach ($f in $files) {
            if (-not $f.After -or $f.Path -eq $script:Receipt) { continue }
            $copy = Get-ManagedPath "$scratch\new" $f.Path
            $null = [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($copy))
            [IO.File]::Copy((Get-ManagedPath $Source $f.Path), $copy)
            # File.Copy 会继承只读属性。只修改本次创建的暂存副本，不碰解压包或旧安装。
            $attrs = [IO.File]::GetAttributes($copy)
            if ($attrs -band [IO.FileAttributes]::ReadOnly) {
                [IO.File]::SetAttributes($copy, ($attrs -band (-bnot [IO.FileAttributes]::ReadOnly)))
            }
            if ((Get-CadFileHash $copy) -ne $f.After) { throw "暂存校验失败：$($f.Path)" }
        }
        $created = @(Get-CadManagedDirectories $Root $files | Where-Object { -not [IO.Directory]::Exists($_) })
        $state = @{ Plugin = $script:PluginId; Root = $Root; Registry = $Registry
                    Files = $files; Entries = $Entries; Created = $created }
        [IO.File]::WriteAllText("$scratch\journal.json", ($state | ConvertTo-Json -Depth 8))
        # 固定名字只在活动事务期间存在。提交点是将它原子改名回独占的暂存目录。
        [IO.Directory]::Move($scratch, $Pending)
        try {
            Switch-CadFiles $Root $Pending $files
            foreach ($entry in $Entries) { Set-CadRegistration $Root $Registry $entry }
            [IO.Directory]::Move($Pending, $scratch)
        } catch {
            $reason = $_
            try { Restore-CadDeployment $Root $Registry $Pending }
            catch { throw "操作失败：$reason。恢复未完成：$_。保留 $Pending 后重试。" }
            throw "操作失败，已回滚：$reason"
        }
    } finally {
        if (Test-Path -LiteralPath $scratch) { Remove-CadScratch $Root $scratch $files }
    }
    Remove-CadEmptyDirectories $Root $files
}

function Invoke-CadDeployment([string]$Directory, [string]$Registry, [string]$Machine, [string]$Source) {
    $root = Resolve-FullPath $Directory
    if ([IO.Path]::GetFileName($root) -ne $script:PluginId) { throw "安装目录必须以 \__NAME__ 结尾：$root" }
    Assert-PlainPath $root
    $registry = $Registry.TrimEnd('\')
    if ($registry -notmatch '^HKCU:\\[^*?\[\]]+$' -or $registry -match '(^|\\)\.{1,2}(\\|$)') {
        throw '请给 -RegistryRoot 提供 HKCU 下的明确路径。'
    }
    $machine = $Machine.TrimEnd('\')
    $realUser = 'HKCU:\Software\Autodesk\AutoCAD'
    $realMachine = 'HKLM:\SOFTWARE\Autodesk\AutoCAD'
    if ($registry -eq $realUser -and !$machine) { $machine = $realMachine }
    if ($machine -and ($machine -notmatch '^HK(CU|LM):\\[^*?\[\]]+\z' -or
        $machine -match '\\(\\|\.{1,2}(\\|$))' -or ($registry -eq $realUser) -ne ($machine -eq $realMachine))) {
        throw '请使用配对的 -RegistryRoot 和 -MachineRoot，测试时两端都应为专用根。'
    }
    $parent = [IO.Path]::GetDirectoryName($root)
    $pending = "$parent\.__NAME__.cad-pending"
    $mutex = New-Object Threading.Mutex($false, 'Local\CadPlugin-__NAME__')
    try {
        try { $held = $mutex.WaitOne(0) }
        catch [Threading.AbandonedMutexException] { $held = $true }
        if (-not $held) { throw '已有安装或卸载操作正在进行。' }
        if (Test-Path -LiteralPath $pending) {
            Restore-CadDeployment $root $registry $pending
            throw '上次中断的操作已回滚。请从完整发布包重新运行。'
        }

        if ($Source) { $source = Resolve-FullPath $Source }
        $old = $null
        $previous = @{}
        if (Test-Path -LiteralPath (Join-Path $root 'manifest.json')) {
            $old = Read-InstalledPackage $root $registry -InPlace:($source -eq $root)
            $previous = $old.Files
        } elseif (-not $Source) {
            throw '缺少已安装清单，无法安全卸载。请先核对安装目录和原清单。'
        } elseif ((Test-Path -LiteralPath $root) -and
                  (Get-ChildItem -LiteralPath $root -Force | Where-Object Name -ne 'logs')) {
            throw "目标目录已有未确认的文件：$root"
        }

        $owner = $old.Owner
        if (-not $owner) { $owner = [guid]::NewGuid().ToString('N') }
        $selected = @()
        $incompatible = @()
        $pkg = $null
        $next = @{}
        $receiptText = $null
        if ($Source) {
            if ((Test-UnderDir $root $source) -or (Test-UnderDir $source $root) -or
                $source -eq $pending -or (Test-UnderDir $source $pending)) { throw '源包和安装目录不能互相嵌套。' }
            $pkg = Read-CadPackage $source
            foreach ($p in Get-InstalledAcad $Machine) {
                $id = "$($p.Release)\$($p.Product)"
                if (-not $p.Band -or -not $pkg.Bands[$p.Band]) { Write-Warning "本包未覆盖 $id"; continue }
                if (-not (Test-AcadBandSupport $p $pkg.Bands[$p.Band])) {
                    $incompatible += $id
                    Write-Warning "宿主不满足此构建的最低要求：$id"
                    continue
                }
                if (-not (Test-Path -LiteralPath "$registry\$id")) { Write-Warning "请先启动一次此产品，关闭后再安装：$id"; continue }
                $selected += $id
            }
            if (-not $selected) { Write-Warning '没有符合条件的产品，未更改安装和登记。'; return 2 }
            $receiptText = @{ manifest = $pkg.Files['manifest.json']; registry = $registry; machine = $machine; owner = $owner; products = $selected } |
                ConvertTo-Json -Depth 4
            if ($source -eq $root) {
                # 原地修复不复制包，但前面的完整性、归属和占用检查都不能省略。
                $previous = @{}
                if ($old.Files[$script:Receipt]) { $previous[$script:Receipt] = $old.Files[$script:Receipt] }
            } else { $next = $pkg.Files }
        }
        $entries = @(Get-CadEntryPlan $root $registry $old $selected $owner $pkg $incompatible $machine -Repair:($source -eq $root))
        Invoke-CadSwitch $root $registry $pending $source $previous $next $entries $receiptText
        foreach ($id in $selected) { Write-Host "已登记：$id" -ForegroundColor Green }
    } finally {
        if ($held) { $mutex.ReleaseMutex() }
        $mutex.Dispose()
    }
}
