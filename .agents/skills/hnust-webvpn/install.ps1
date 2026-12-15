#requires -Version 5.1
[CmdletBinding()]
param([string]$ProjectRoot)

$ErrorActionPreference = 'Stop'
if ($PSVersionTable.PSEdition -ne 'Desktop') {
    throw '请在 Windows PowerShell 5.1 中运行安装引导。'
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
    [void](New-Item -ItemType Directory -Path $target)
    foreach ($file in $files) {
        $dest = Join-Path $target $file
        [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($dest))
        [IO.File]::Copy((Join-Path $PSScriptRoot $file), $dest, $false)
    }
    & (Join-Path $target 'install.ps1')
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
