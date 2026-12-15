#requires -Version 5.1
[CmdletBinding()]
param(
    [string]$ProjectRoot,
    [switch]$RemoveSource
)

$ErrorActionPreference = 'Stop'
if ($PSVersionTable.PSEdition -ne 'Desktop') {
    throw '请在 Windows PowerShell 5.1 中运行安装引导。'
}
if ($RemoveSource -and -not $ProjectRoot) {
    throw '使用 -RemoveSource 时需要指定 -ProjectRoot。'
}

function Test-TemporarySource {
    param([string]$Source)

    $folder = Get-Item -LiteralPath $Source -Force
    $temp = Get-Item -LiteralPath ([IO.Path]::GetTempPath()) -Force
    if ($folder.Parent.FullName -ne $temp.FullName.TrimEnd('\') -or
        $folder.Name -cnotmatch '^hnust-webvpn-[a-f0-9]{32}$' -or
        ($folder.Attributes -band [IO.FileAttributes]::ReparsePoint) -or
        -not (Test-Path -LiteralPath (Join-Path $Source '.git') -PathType Container)) {
        return $false
    }
    $origin = git -C $Source remote get-url origin
    if ($LASTEXITCODE -ne 0 -or $origin -ne 'https://github.com/Yzcer626/hnust-webvpn.git') {
        return $false
    }
    $changes = git -C $Source status --porcelain --untracked-files=all --ignored
    return ($LASTEXITCODE -eq 0 -and -not $changes)
}

# 仅复制发布清单中的文件。已安装的目录可能含有用户修改，不能覆盖。
$files = @('SKILL.md', 'references\mechanism.md', 'scripts\webvpn.ps1', 'INSTALL.md', 'install.ps1')
foreach ($file in $files) {
    if (-not (Test-Path -LiteralPath (Join-Path $PSScriptRoot $file) -PathType Leaf)) {
        throw "缺少 $file。请重新获取完整的技能目录。"
    }
}
if ($PSBoundParameters.ContainsKey('ProjectRoot')) {
    $project = Get-Item -LiteralPath $ProjectRoot
    if (-not $project.PSIsContainer -or $project.PSProvider.Name -ne 'FileSystem') {
        throw '请指定已存在的项目文件夹。'
    }
    $target = Join-Path $project.FullName '.agents\skills\hnust-webvpn'
    if (Test-Path -LiteralPath $target) {
        throw '目标技能目录已存在。如之前中断，请直接运行目标目录内的 install.ps1。'
    }
    if ($RemoveSource) {
        $source = (Get-Item -LiteralPath (Join-Path $PSScriptRoot '..\..\..') -Force).FullName
        if ($target.StartsWith($source + '\', [StringComparison]::OrdinalIgnoreCase) -or
            -not (Test-TemporarySource -Source $source)) {
            throw '仅可清理快速安装命令创建的干净临时仓库。从已有仓库安装时请省略 -RemoveSource。'
        }
    }
    [void](New-Item -ItemType Directory -Path $target)
    foreach ($file in $files) {
        $dest = Join-Path $target $file
        [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($dest))
        [IO.File]::Copy((Join-Path $PSScriptRoot $file), $dest, $false)
    }
    # 完整副本已就位。即使用户取消凭据输入，也能从项目内继续安装。
    try {
        & (Join-Path $target 'install.ps1')
    } finally {
        if ($RemoveSource) {
            if (Test-TemporarySource -Source $source) {
                Remove-Item -LiteralPath $source -Recurse -Force
                Write-Host '已清理本次下载的临时源码目录。'
            } else {
                Write-Warning '临时仓库发生变化，已保留源码目录。'
            }
        }
    }
    return
}

Write-Host '正在离线检查技能文件。安装过程不会连接学校服务器。'
$scriptPath = Join-Path $PSScriptRoot 'scripts\webvpn.ps1'
$sample = 'https://www.hnust.edu.cn/'
$converted = & $scriptPath Encode -Url $sample
if ((& $scriptPath Decode -Url $converted) -cne $sample) {
    throw '离线地址转换检查未通过。请检查技能文件。'
}

$state = Join-Path $env:LOCALAPPDATA 'HNUSTWebVPN'
$path = Join-Path $state 'webvpn.xml'
if (Test-Path -LiteralPath $path) {
    Write-Host '检测到当前 Windows 用户的已有配置。将检查并保留它。'
} else {
    Write-Host '请在系统凭据窗口输入本人学号或工号和统一认证密码。'
    Write-Host '账号在本机 XML 中可读，密码由 Windows DPAPI 保护。请勿分享该文件。'
    $credential = Get-Credential -Message '湖南科技大学 WebVPN | 用户名填学号或工号，密码填统一认证密码'
    if (-not $credential -or [string]::IsNullOrWhiteSpace($credential.UserName) -or
        $credential.Password.Length -eq 0) {
        throw '已取消或凭据为空。安装引导已保留。'
    }
    [void][IO.Directory]::CreateDirectory($state)
    $credential | Export-Clixml -LiteralPath $path -NoClobber
}

$saved = Import-Clixml -LiteralPath $path
if ($saved -isnot [PSCredential] -or [string]::IsNullOrWhiteSpace($saved.UserName) -or
    $saved.Password.Length -eq 0) {
    throw '本地凭据无效，请按 README 的说明更新后重试。'
}

# 仅在本地配置检查通过后清理此目录下的两个引导文件。
Remove-Item -LiteralPath (Join-Path $PSScriptRoot 'INSTALL.md')
Remove-Item -LiteralPath $PSCommandPath
Write-Host '本地安装完成，引导文件已删除。尚未联网验证账号，可用 Status 检查登录。'
