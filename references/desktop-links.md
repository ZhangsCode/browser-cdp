# 可选的 Windows 桌面链接入口

原有的 EdgeCDP 启动器可将桌面应用交给 Windows 的 HTTP 和 HTTPS 链接转交给专用 Edge。日常使用 `browser-cdp` 控制 Edge 和 Chrome 均无需登记。此可选功能只适用于 Edge，使用固定的 `EdgeAIProfile` 和 `127.0.0.1:9222`，独立于命令行的环境变量。

## 在技能根目录构建和检查

需要 Windows 自带的 .NET Framework 4.x C# 编译器。仓库只分发启动器源码。先确认当前用户是否已经安装过 EdgeCDP，保留仍在使用的原入口。

```powershell
.\scripts\Build-Launcher.ps1
.\scripts\Get-EdgeCDP-Registration.ps1
```

需要登记新入口时，在确认 Windows 应允许其他应用将链接发送到调试浏览器后执行下列命令。先用 `-WhatIf` 预览。

```powershell
.\scripts\Register-Edge-CDP.ps1 -WhatIf
.\scripts\Register-Edge-CDP.ps1
```

仅在确认已有登记属于这个启动器且有意更新时使用 `-UpdateExisting`。注册脚本添加当前用户的浏览器候选项和开始菜单快捷方式。Windows 的默认应用保持原样。需要更改时，由用户在“设置 → 应用 → 默认应用”中为 HTTP、HTTPS 选择 EdgeCDP。恢复时改回原来的默认浏览器。登记后应保留启动器的安装路径。

## 验证

在 Windows 设置中确认实际选择，从原应用打开预期的链接，运行 `node .\scripts\browser.js --browser edge status` 并核实目标页面。保持原始链接的跳转流程，避免记录完整登录链接。指定其他浏览器或使用内嵌 WebView 的软件可能忽略系统默认应用。

如果当前命令环境与 Windows 设置的登记结果不一致，先在普通 Windows PowerShell 中检查。两个登记脚本也支持 `-IndependentProcess`，它使用同一用户下的独立 Windows PowerShell 进程核对注册表视图。先执行只读检查，只有确认缺失且用户要求登记时才执行写入脚本。请遵循本机执行策略。
