---
name: hnust-webvpn
description: 在 Windows 上通过湖南科技大学 WebVPN 转换校内链接、检查登录、访问本人获授权的 HTTP/HTTPS 页面或接口、下载文件及注销。当用户在校外需要访问湖南科技大学校内资源、转换 WebVPN 地址或配置此技能时使用。
---

# 湖南科技大学 WebVPN

在项目根目录用 Windows PowerShell 5.1 执行 `.\.agents\skills\hnust-webvpn\scripts\webvpn.ps1`。若技能安装在其他位置，以此文件所在目录为基准定位 `scripts\webvpn.ps1`。

## 首次使用

- 仅转换链接时直接使用 `Encode` 或 `Decode`，无需登录。
- 当用户要求安装或首次配置联网功能，且同目录存在 `INSTALL.md` 时，按该引导操作。让用户在自己的交互式 Windows PowerShell 窗口中完成凭据输入。不要在聊天中索取、复述或记录学号和密码。
- 本地配置成功后引导会自动移除。若凭据丢失，请参照[更新凭据](https://github.com/Yzcer626/hnust-webvpn#更新凭据)。不要把引导文件缺失当成技能损坏。

## 操作选择

```powershell
$vpn = '.\.agents\skills\hnust-webvpn\scripts\webvpn.ps1'
$site = 'https://www.hnust.edu.cn/'
$link = & $vpn Encode -Url $site
& $vpn Decode -Url $link
```

| 用户意图 | 命令 |
| --- | --- |
| 在浏览器交互访问 | 用 `Encode` 取得链接，交由用户在浏览器中打开 |
| 检查登录，必要时重新认证 | `& $vpn Status` |
| 明确要求重新登录 | `& $vpn Login` |
| 读取页面正文 | `& $vpn Fetch -Url $site -Raw` |
| 获取响应状态、地址、类型和正文 | `& $vpn Fetch -Url $site` |
| 下载用户指定的文件 | `& $vpn Download -Url $fileUrl -OutputPath $destination` |
| 注销并清理本地会话 | `& $vpn Logout` |

`Fetch` 默认使用 GET，可传入 `-Method`、`-Headers`、`-Body`、`-ContentType`。仅在用户明确授权具体操作后发送有写入效果的请求或用 `-Force` 覆盖文件。对下载使用明确的目标路径。

## 使用边界

- 仅访问用户有权使用的地址。遇到权限不足、验证码或多因素认证时停止自动操作，引导用户在[学校门户](https://webvpn.hnust.edu.cn/)手动完成访问。浏览器与脚本分别管理登录状态。
- 凭据与会话位于当前用户的 `%LOCALAPPDATA%\HNUSTWebVPN\`。不要读取并展示这些文件，不要输出敏感查询参数、Cookie、令牌或含个人信息的完整响应。
- 仅支持 HTTP/HTTPS。更多说明见 [工作原理](references/mechanism.md)。
