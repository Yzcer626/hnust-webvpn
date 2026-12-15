# 首次安装引导

可以让 AI 助手按[快速安装](https://github.com/Yzcer626/hnust-webvpn#快速安装)将技能装到当前工作区。快速安装会自动清理本次下载的临时源码目录。

> **给 AI 助手**　请按 README 使用临时目录和 `-RemoveSource`，不要手动删除已有仓库。凭据只由用户在本机输入。无法显示交互窗口时，请提供下面的续装命令。

若技能已复制到项目中，按以下步骤完成配置。

1. 在自己的电脑上打开 **Windows PowerShell 5.1**，进入目标项目根目录。若只需离线转换网址，可以跳过凭据配置。
2. 检查脚本来源和内容，运行以下命令。

   ```powershell
   .\.agents\skills\hnust-webvpn\install.ps1
   ```

3. 在 Windows 凭据提示中，用户名填**本人学号或工号**，密码填**统一身份认证密码**。不要把这些信息发送给 AI、写入命令行或提交到 Git。若已有本地配置，引导会直接检查并保留它。
4. 安装器先测试离线地址转换，再检查本地凭据能否读回。账号在 XML 中可读，密码由 Windows DPAPI 加密。取消输入或检查失败时保留引导，解决问题后可重新运行。
5. 看到安装完成提示后，本目录下的 `INSTALL.md` 和 `install.ps1` 会自动删除。安装过程不验证学校密码。要联网检查登录，请执行以下命令。

   ```powershell
   .\.agents\skills\hnust-webvpn\scripts\webvpn.ps1 Status
   ```

如遇验证码或多因素认证，请前往[官方门户](https://webvpn.hnust.edu.cn/)手动访问。若要更换账号或更新密码，请参阅[仓库 README](https://github.com/Yzcer626/hnust-webvpn#更新凭据)。
