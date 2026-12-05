# Defilade Assist

这是 Windows 版 Steam Defilade Demo 的非官方补丁，提供简体中文、自定义地图、单人修改器、局域网联机和混战。V3.5 适配 Defilade Demo v0.1.212，Steam 构建号为 27136715。下载安装包请访问 [GitHub Releases](https://github.com/yzgwowcn/defilade-assist/releases)。

Mod by 沙沙沙沙糖桔，Made with GPT

## 检查支持文件更新

点击启动器的「检查支持文件更新」。启动器读取项目的 GitHub Release，核对 ZIP 的 SHA-256，再保存支持文件。游戏已退出且 Steam 构建吻合时会立即应用。在运行游戏时下载的支持文件可在下次启动时应用。更新失败时可查看维护者的 B 站主页。 [沙沙沙沙糖桔](https://space.bilibili.com/351754479)

后续发布请使用数字版本标签，上传以 `Defilade-Assist-V` 开头、使用 ASCII 文件名的完整 ZIP。更新包须包含 `payload/update-format.txt`，现有格式编号为 `1`。启动器本身的更新请通过完整安装包分发。

安装好当前补丁后，下次使用启动器会显示「启动简体中文版」。启动器会复核补丁文件，Steam 更新或文件变更时再应用补丁。

## 联机 ID 与按钮位置

建房或加入前可填写联机 ID，限 1–24 位英文字母或数字。留空使用游戏默认名称。房间及战斗名单会显示该 ID。在主菜单或战斗中按住修改器按钮可拖动，位置分别保存。单击按钮或按 F8 打开面板。

房主可以设置每队 50–3000 张起始票，默认 150。组队和混战共用可用的遭遇战预置地图。每队步兵上限可输入 120–1200；单人和联机倍速滑块范围为 0.5×–5×，联机滑块由房主操作。

「扩展组队」须在建房前选定，最多两队各四席。房主席位表会标出各玩家席位对应的 ID。各端请使用同一版补丁。常规组队和混战最多四席。

单人「自定义遭遇战」和「自定义地图」可以开启 1–300 秒准备时间。倒计时内敌方 AI 暂停行动，玩家仍可建造和调兵。

房主可将友军 AI 的开局补给和补给车收入设为 50%–300%。混编阵营由原版 AI 统一安排电脑席位的抢点、扩张、生产和进攻。真人席位保留对本席单位、设施和补给的控制。

## 公网 UDP 转发

房主在修改器的「局域网联机/混战」开房，默认端口是 UDP 24650。转发平台的内网端口应与开房端口一致。同一台电脑运行房主和转发客户端时，内网地址可用 `127.0.0.1`。客机在地址栏填平台给出的公网 IPv4 或域名，在端口栏填平台给出的公网 UDP 端口。域名需要有 IPv4 解析记录。局域网玩家仍可填写房主的局域网 IPv4 和开房端口。

## 源码与打包

- `launcher/` 是 .NET Framework Windows Forms 启动器源码。
- `payload/common/Defilade-zh-CN/` 是补丁脚本及手工维护的配置。
- 完整安装包需配合对应版本的启动配置、脚本缓存和汉化资源。请通过 Steam 安装游戏本体。

在 Windows PowerShell 中编译启动器，将生成的 EXE 与对应版本安装包的 `payload/` 放在一起。开发补丁时，可将仓库中的同路径源码覆盖到已有安装包的 `payload/`。

```powershell
$compiler = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
$sources = (Get-ChildItem -LiteralPath launcher -Filter '*.cs').FullName
& $compiler /nologo /target:winexe /out:Defilade-Assist.exe /reference:System.Windows.Forms.dll /reference:System.Drawing.dll /reference:System.IO.Compression.dll /reference:System.Web.Extensions.dll $sources
```

## 许可

原创补丁源码采用 [PolyForm Noncommercial License 1.0.0](LICENSE.md)，允许按条款进行非商业使用、修改和分发。Defilade Demo 由 RBGames 开发，游戏及其他第三方内容适用各自的许可。

模组免费提供，源码公开。若付费下载，请联系交易方退款，并向平台举报。
