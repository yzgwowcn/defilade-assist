# Defilade Assist

这是 Windows 版 Steam Defilade Demo 的非官方补丁。它提供简体中文、单人修改器、四席位局域网联机和混战。V3.1 增加通过公网 IPv4 或域名加入 UDP 映射房间的功能。当前兼容表见 `payload/builds.txt`。

## 公网 UDP 转发

房主在修改器的「局域网联机/混战」开房，默认端口是 UDP 24650。转发平台的内网端口应与开房端口一致。同一台电脑运行房主和转发客户端时，内网地址可用 `127.0.0.1`。客机在地址栏填平台给出的公网 IPv4 或域名，在端口栏填平台给出的公网 UDP 端口。域名需要有 IPv4 解析记录。局域网玩家仍可填写房主的局域网 IPv4 和开房端口。

## 源码与打包

- `launcher/` 是 .NET Framework Windows Forms 启动器源码。
- `payload/common/Defilade-zh-CN/` 是补丁脚本及手工维护的配置。
- 完整安装包需要适配过的启动配置、脚本缓存和汉化资源，游戏本体通过 Steam 安装。这些文件未纳入源码仓库。

在 Windows PowerShell 中编译启动器，将生成的 EXE 与对应版本安装包的 `payload/` 放在一起。开发补丁时，可将仓库中的同路径源码覆盖到已有安装包的 `payload/`。

```powershell
$compiler = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
& $compiler /nologo /target:winexe /out:Defilade-Assist.exe /reference:System.Windows.Forms.dll /reference:System.Drawing.dll launcher/PortableLauncher.cs launcher/PortableInstall.cs launcher/LaunchLog.cs
```

## 许可

原创补丁源码采用 [PolyForm Noncommercial License 1.0.0](LICENSE.md)，允许按条款进行非商业使用、修改和分发。Defilade Demo 由 RBGames 开发，游戏及其他第三方内容适用各自的许可。
