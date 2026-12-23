# browser-cdp

在 Windows 上让 Codex 直接操作本机的 **Microsoft Edge** 与 **Google Chrome**。通过本机 CDP 连接真实可见的窗口，读取页面、填写表单、点击控件或截图。两款浏览器可以同时运行，各自保存专用配置和登录状态。

| 浏览器 | 选择参数 | 默认调试地址 | 专用配置目录 |
| --- | --- | --- | --- |
| Microsoft Edge | `--browser edge` | `127.0.0.1:9222` | `%LOCALAPPDATA%\EdgeAIProfile` |
| Google Chrome | `--browser chrome` | `127.0.0.1:9223` | `%LOCALAPPDATA%\ChromeAIProfile` |

未指定浏览器时默认使用 Edge。已经在使用旧版 `edge-cdp` 的用户可以继续连接原来的 Edge 窗口。

## 在另一台电脑安装

准备 Windows 10/11、Codex、[Git](https://git-scm.com/download/win)、[Node.js](https://nodejs.org/) 20 或更高版本，以及至少一款上表中的浏览器。在 PowerShell 中运行以下命令。

```powershell
$base = if ($env:CODEX_HOME) { $env:CODEX_HOME } else { Join-Path $env:USERPROFILE '.codex' }
$dest = Join-Path $base 'skills\browser-cdp'
git clone https://github.com/ZhangsCode/browser-cdp.git "$dest"
if ($LASTEXITCODE -ne 0) { throw 'Clone failed. Check the network or existing directory.' }
Set-Location -LiteralPath $dest
npm.cmd ci --ignore-scripts
if ($LASTEXITCODE -ne 0) { throw 'Dependency installation failed.' }
node .\scripts\browser.js doctor --all
```

安装只需获取锁定版本的 `playwright-core`，无需下载其他浏览器或安装扩展。`doctor --all` 分别报告两款浏览器的状态，只安装其中一款时检查你要用的那一项。若没有 Git，也可[下载 ZIP](https://github.com/ZhangsCode/browser-cdp/archive/refs/heads/main.zip)，将包含 `SKILL.md` 的目录命名为 `browser-cdp` 并放入 Codex 的 `skills` 目录，再进入该目录执行上面的依赖安装和检查命令。

在 Codex 中开启新对话。如技能暂未出现，重新打开 Codex。下面是两条例子。

> 用 $browser-cdp 连接当前的 Edge，列出已打开的标签页。
>
> 用 $browser-cdp 在 Chrome 打开 https://example.org/ 并读取页面标题。

## 更新已安装的 Git 副本

在技能目录运行以下命令。

```powershell
git pull --ff-only
if ($LASTEXITCODE -eq 0) { npm.cmd ci --ignore-scripts }
```

## 命令行示例

在技能目录打开 PowerShell。启动命令会保持运行，接下来的操作可以在另一个 PowerShell 窗口执行。

```powershell
node .\scripts\browser.js --browser chrome serve 'https://example.org/'
```

如果调试端口已经有匹配的浏览器，`serve` 只报告当前连接，保留已有标签页。先根据 `status` 的结果选择页面。

```powershell
node .\scripts\browser.js status --all
$env:PAGE_KEYWORD = 'example.org'
node .\scripts\browser.js --browser chrome snapshot
node .\scripts\browser.js --browser chrome text 1200
node .\scripts\browser.js --browser chrome shot "$env:TEMP\browser-cdp.png"
```

用 `node .\scripts\browser.js help` 查看全部命令。自定义 Playwright 操作示例见 [SKILL.md](SKILL.md)。运行 `npm.cmd test` 验证配置、端口和页面选择逻辑，测试不会启动浏览器。

## 配置与隐私

- 浏览器安装在其他位置时，设置 `EDGE_EXE` 或 `CHROME_EXE` 为可执行文件路径。`EDGE_AI_PROFILE` 和 `CHROME_AI_PROFILE` 可指定不同的专用配置目录。
- `EDGE_CDP_PORT` 和 `CHROME_CDP_PORT` 分别设置端口。单浏览器命令兼容 `CDP_PORT`，浏览器专用变量优先。`--all` 忽略公共端口变量。`CDP_BROWSER` 可设为 `edge` 或 `chrome`，命令行选择优先。
- 调试地址固定为本机回环地址。能访问该端口的本机程序可以控制浏览器。请只在可信电脑上使用，避免转发端口。请勿把日常浏览器数据目录用作调试配置。
- 首次使用时在专用窗口登录。换电脑后重新登录，仓库不包含浏览器配置和登录信息。仅在可信的本地脚本上使用 `run`。
- 需要让桌面应用的 HTTP/HTTPS 链接进入专用 Edge 时，可选用 [EdgeCDP 桌面链接启动器](references/desktop-links.md)。安装技能本身不改变系统默认应用。
