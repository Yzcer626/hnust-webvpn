# HNUST WebVPN Skill

在校外使用 Windows PowerShell 或支持 `SKILL.md` 的智能助手，通过[湖南科技大学 WebVPN](https://webvpn.hnust.edu.cn/) 打开校内链接、读取授权页面和下载文件。也可以只用它离线转换网址，无需配置账号。

这是非官方工具，适用于 **Windows PowerShell 5.1**。只支持 HTTP 和 HTTPS，不支持 SSH 或其他裸 TCP 服务。请使用本人账号，遵守[学校 WebVPN 使用手册](https://nic.hnust.edu.cn/ztlj/qywx/83884f81e2254e8dbeaad6f05f947de4.htm)及目标系统的访问和下载规定。

## 快速安装

### 让 AI 帮你安装

把下面这句话发给能操作当前工作区的 AI 助手即可。

> 请按 https://github.com/Yzcer626/hnust-webvpn 的 README 快速安装到当前工作区，自动清理临时源码。学号和密码由我在本机输入。

### 手动安装

在目标项目根目录打开 Windows PowerShell 5.1，确认已安装 Git，运行以下命令。

```powershell
if (Test-Path -LiteralPath '.\.agents\skills\hnust-webvpn') {
    Write-Host '技能目录已存在，已跳过下载。如果目录中仍有 install.ps1，可运行它继续安装。'
} else {
    $src = Join-Path ([IO.Path]::GetTempPath()) ('hnust-webvpn-' + [guid]::NewGuid().ToString('N'))
    git clone --depth 1 https://github.com/Yzcer626/hnust-webvpn.git $src
    if ($LASTEXITCODE -eq 0) {
        & (Join-Path $src '.agents\skills\hnust-webvpn\install.ps1') -ProjectRoot . -RemoveSource
    }
}
```

没有 Git 时可下载 [ZIP](https://github.com/Yzcer626/hnust-webvpn/archive/refs/heads/main.zip)，将压缩包中的 `.agents/skills/hnust-webvpn/` 整个文件夹复制到项目的 `.agents/skills/` 下，然后按[首次安装引导](.agents/skills/hnust-webvpn/INSTALL.md)操作。

- 在本机的 Windows 凭据提示中填写学号或工号以及统一认证密码。**不要在聊天、命令行参数或 GitHub 中填写凭据。**
- 安装器不会覆盖已有技能目录。若中途取消，从项目根目录运行 `.\.agents\skills\hnust-webvpn\install.ps1` 即可继续。已有凭据会保留。
- 快速安装会在 Windows 临时目录下载源码。技能复制完成后，退出引导时会自动清理本次下载的源码目录。若源码有改动或新增文件，安装器会保留它并提示。已有仓库和手动下载的 ZIP 不受影响。
- 安装器只做离线转换和本地凭据读回检查。检查通过后自动删除安装副本里的 `INSTALL.md` 与 `install.ps1`，项目中仅留下 `.agents/skills/hnust-webvpn/` 下的技能文件。
- 重新打开项目或启动新的助手会话，即可让支持项目技能的工具发现它。仅需离线转换时可直接复制技能目录，跳过安装脚本。

## 如何使用

可以向助手提出这样的请求。

> 用 $hnust-webvpn 把这个学校网址转换成浏览器可打开的 WebVPN 链接。

> 用 $hnust-webvpn 检查登录状态，只告诉我是否成功。

也可以在项目根目录直接运行 PowerShell 命令。以下示例用学校主页演示网址转换。

```powershell
$vpn = '.\.agents\skills\hnust-webvpn\scripts\webvpn.ps1'
$site = 'https://www.hnust.edu.cn/'
$link = & $vpn Encode -Url $site
$link
& $vpn Decode -Url $link
```

首次联网使用时执行 `& $vpn Status`。返回 `LoggedIn = True` 表示脚本已登录。具体页面是否可访问取决于账号权限。

| 操作 | 示例 | 说明 |
| --- | --- | --- |
| Encode | `& $vpn Encode -Url $site` | 生成 WebVPN 链接 |
| Decode | `& $vpn Decode -Url $link` | 还原原始链接 |
| Status | `& $vpn Status` | 检查会话，必要时登录 |
| Login | `& $vpn Login` | 重新登录 |
| Fetch | `& $vpn Fetch -Url $site -Raw` | 读取正文，去掉 `-Raw` 可查看响应信息 |
| Download | `& $vpn Download -Url $site -OutputPath '.\downloads\home.html'` | 保存网页或附件，默认拒绝覆盖 |
| Logout | `& $vpn Logout` | 尝试注销并清除本地会话，保留凭据 |

遇到验证码、多因素认证或依赖页面交互的操作，请在[学校门户](https://webvpn.hnust.edu.cn/)中手动完成。脚本与浏览器的登录状态相互独立。

## 目录结构

```text
.
├── README.md
├── .gitignore
└── .agents/
    └── skills/
        └── hnust-webvpn/
            ├── SKILL.md                助手使用说明
            ├── INSTALL.md              首次安装引导，安装后移除
            ├── install.ps1             本地安装脚本，安装后移除
            ├── scripts/
            │   └── webvpn.ps1          命令入口
            └── references/
                └── mechanism.md        链接转换与会话说明
```

## 更新凭据

本机配置保存在 `%LOCALAPPDATA%\HNUSTWebVPN\`，同一 Windows 用户下的项目共用该配置。**账号在 `webvpn.xml` 中可读**，密码和 `session.json` 中的会话票据由 Windows DPAPI 加密。请勿上传这两个文件，也不要分享包含个人数据的链接、响应或截图。

密码变更或切换账号时，在项目根目录运行以下命令。只有输入完整凭据后才会替换原配置。

```powershell
$vpn = '.\.agents\skills\hnust-webvpn\scripts\webvpn.ps1'
$dir = Join-Path $env:LOCALAPPDATA 'HNUSTWebVPN'
$cred = Get-Credential -Message '请输入学号或工号和统一认证密码'
if ($cred -and $cred.UserName.Trim() -and $cred.Password.Length) {
    & $vpn Logout
    New-Item -ItemType Directory -Path $dir -Force | Out-Null
    $cred | Export-Clixml -LiteralPath (Join-Path $dir 'webvpn.xml')
}
Remove-Variable cred -ErrorAction SilentlyContinue
```

卸载时先执行 `& $vpn Logout`，再移除项目中的技能目录。若其他项目也不再使用此账号，可一并删除上述本地配置文件。

更多细节见[技能说明](.agents/skills/hnust-webvpn/SKILL.md)和[工作原理](.agents/skills/hnust-webvpn/references/mechanism.md)。
