# Defilade Assist

这是 Windows 版 Steam Defilade Demo 的非官方补丁。它提供简体中文、自定义地图、单人修改器、四席位局域网联机和混战。V3.2 适配 v0.1.212（Steam 构建 27130819），新增联机 ID 和可拖动的修改器按钮。预编译安装包见 [GitHub Releases](https://github.com/yzgwowcn/defilade-assist/releases)。

## 联机 ID 与按钮位置

建房或加入前可填写联机 ID，限 1–24 位英文字母或数字。留空使用游戏默认名称。房间及战斗名单会显示该 ID。在主菜单或战斗中按住修改器按钮可拖动，位置分别保存。单击按钮或按 F8 打开面板。

## 公网 UDP 转发

房主在修改器的「局域网联机/混战」开房，默认端口是 UDP 24650。转发平台的内网端口应与开房端口一致。同一台电脑运行房主和转发客户端时，内网地址可用 `127.0.0.1`。客机在地址栏填平台给出的公网 IPv4 或域名，在端口栏填平台给出的公网 UDP 端口。域名需要有 IPv4 解析记录。局域网玩家仍可填写房主的局域网 IPv4 和开房端口。

## 源码与打包

- `launcher/` 是 .NET Framework Windows Forms 启动器源码。
- `payload/common/Defilade-zh-CN/` 是补丁脚本及手工维护的配置。
- 完整安装包需配合对应版本的启动配置、脚本缓存和汉化资源。请通过 Steam 安装游戏本体。

在 Windows PowerShell 中编译启动器，将生成的 EXE 与对应版本安装包的 `payload/` 放在一起。开发补丁时，可将仓库中的同路径源码覆盖到已有安装包的 `payload/`。

```powershell
$compiler = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
& $compiler /nologo /target:winexe /out:Defilade-Assist.exe /reference:System.Windows.Forms.dll /reference:System.Drawing.dll launcher/PortableLauncher.cs launcher/PortableInstall.cs launcher/LaunchLog.cs
```

## 许可

原创补丁源码采用 [PolyForm Noncommercial License 1.0.0](LICENSE.md)，允许按条款进行非商业使用、修改和分发。Defilade Demo 由 RBGames 开发，游戏及其他第三方内容适用各自的许可。
