# 首次安装引导

此引导适用于已复制到目标项目中的技能。若从下载的源码仓库安装，先按仓库 README 使用 `-ProjectRoot`，以便保留源码中的安装模板。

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
