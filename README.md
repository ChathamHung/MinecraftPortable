# Minecraft Portable

[简体中文](#简体中文) · [English](#english)

Unofficial, no-install portable builds of **Minecraft Java Edition** for Windows x64.
免安装、免管理员权限的 **Minecraft Java 版** 便携整合包（Windows x64）。

![Minecraft](https://img.shields.io/badge/Minecraft-26.4-3C8527?style=flat-square)
![Fabric](https://img.shields.io/badge/Fabric-0.20.1-DBB69C?style=flat-square)
![Java](https://img.shields.io/badge/Java-25%20bundled-E76F00?style=flat-square)
![Platform](https://img.shields.io/badge/Platform-Windows%20x64-0078D6?style=flat-square)
![License](https://img.shields.io/badge/License-MIT-blue?style=flat-square)

---

## 简体中文

### 简介

本仓库提供 **Minecraft 26.4 便携版**：免安装、免管理员权限，解压后双击即可游玩。
已集成适配该版本的 **Fabric Loader 0.20.1**，内置 **Java 25** 运行时，采用离线登录，默认不预装任何模组。

![启动器（中文）](docs/launcher-zh.png)

### 特点

- **免安装**：解压即玩，不写注册表，不污染系统。
- **免管理员权限**：可放在 U 盘或移动硬盘，换电脑直接运行。
- **内置 Java 25**：电脑上没装 Java 也能玩。
- **已集成 Fabric 0.20.1**：可直接安装适配 26.4 的 Fabric 模组。
- **中英双语启动器**：自动检测系统语言，也可随时手动切换。
- **原版体验**：不预装任何优化或功能模组，按需自行添加。
- **离线登录**：支持单人游戏与局域网联机。

### 下载

前往 [Releases](https://github.com/ChathamHung/MinecraftPortable/releases) 下载 `Minecraft 26.4.zip`（约 612 MB），解压到任意目录。

> 仓库本身只保存文档与许可证，游戏文件通过 Releases 发布；单文件超过 GitHub 的 100 MB 限制，因此不使用普通提交。

### 快速开始

1. 双击 `Minecraft.exe`
2. 输入玩家名称（英文字母、数字、下划线，1–16 位）
3. 选择内存（默认 4 GB，可按物理内存调整）
4. 点击“开始游戏”

首次启动需要生成资源索引，约 10–60 秒；之后启动会快很多。

### 自动构建

仓库自带一键构建脚本，双击后自动完成「下载最新 Minecraft 与 Fabric → 组装便携包 → 打包」：

```text
build\Build-Portable.cmd
```

- 环境：Windows 10 / 11 x64、PowerShell 5.1、.NET Framework 4.x
- 首次构建需下载约 600–800 MB，产物输出到 `dist\`
- 常用参数：`-Minecraft <版本>`、`-Fabric <版本>`、`-NoZip`
- 发布到 GitHub Releases 是可选的，需要时加 `-Upload`（使用 `GITHUB_TOKEN` 或本机 Git 凭据），详见 [build/README.md](build/README.md)

### 版本信息

| 组件 | 版本 |
| --- | --- |
| Minecraft | 26.4（2026-12-08 正式版） |
| Fabric Loader | 0.20.1（适配 26.4 的最新稳定版） |
| Java 运行时 | Eclipse Temurin 25.0.5.1 LTS（内置，x64） |
| 启动器 | 2.0（中英双语，自动检测系统语言，版本信息读取自 `portable.json`） |
| 资源索引 | assets index 36 |
| 预装模组 | 无 |

### 目录结构

```text
Minecraft 26.4/
├─ Minecraft.exe         图形启动器
├─ Run.bat               备用 / 调试启动脚本
├─ ReadMe!.txt           中文说明
├─ ReadMe (English).txt  英文说明
├─ portable.json        版本信息（启动器读取）
├─ launcher.ini          名称、内存、语言设置（首次运行后生成）
├─ game/                 游戏目录
│  ├─ saves/             存档
│  ├─ mods/              Fabric 模组
│  ├─ resourcepacks/     资源包
│  └─ options.txt        画面与按键设置
├─ assets/               游戏资源
├─ libraries/            游戏与 Fabric 依赖库
├─ versions/26.4/        客户端 jar 与版本信息
├─ runtime/jre/          内置 Java 25
├─ natives/              Windows 原生库
└─ logs/latest.log       最近一次运行日志
```

### 语言

启动器会自动检测系统语言：中文系统显示中文界面，其他系统显示英文界面。
点击窗口右下角的 **“中文 / English”** 可随时切换，选择会保存到 `launcher.ini`。
游戏语言在首次启动时跟随启动器语言（之后可在 选项 → 语言 中修改）。

### 联机说明

- 单人游戏、局域网（“对局域网开放”）正常。
- 可加入离线模式（不做正版验证）的服务器。
- 正版验证（`online-mode=true`）的服务器与官方 Realms 无法登录，这是离线登录的固有限制。

### 常见问题

- **双击没反应**：确认整个文件夹已完整解压，并查看 `logs/latest.log`。
- **渲染报错**：更新显卡驱动；或在 选项 → 视频设置 中把图形 API 切换为 OpenGL。
- **杀毒软件误报**：启动器为无签名的小程序，可加入信任或改用 `Run.bat`。
- **想装模组**：把适配 26.4 的 Fabric 模组（多数需要 Fabric API）放入 `game/mods/`。

### 免责声明

本项目为非官方整合包，与 Mojang Studios 及 Microsoft 无任何关联。
Minecraft 游戏本体、资源文件与相关商标归 Mojang Studios 所有，请支持正版（<https://www.minecraft.net>）。
离线登录仅供个人单机游玩及与朋友联机使用，请勿用于商业用途。

### 许可证

本项目原创的启动器、脚本与文档采用 [MIT License](LICENSE)。
Minecraft 游戏资源不适用该许可证，其版权归 Mojang Studios 所有。

---

## English

### About

This repository provides a **portable Minecraft 26.4** build for Windows x64: no installation,
no administrator rights — extract and play. It bundles **Fabric Loader 0.20.1** and a **Java 25**
runtime, uses offline login, and ships with **no pre-installed mods**.

![Launcher (English)](docs/launcher-en.png)

### Features

- **No installation** — extract and run; nothing is written to the registry.
- **No admin rights** — works from a USB stick or external drive.
- **Bundled Java 25** — plays even when Java is not installed.
- **Fabric 0.20.1 included** — install Fabric mods built for 26.4.
- **Bilingual launcher** — detects the system language and can be switched at any time.
- **Vanilla experience** — no optimisation or feature mods pre-installed.
- **Offline login** — single-player and LAN play are supported.

### Download

Get `Minecraft 26.4.zip` (about 612 MB) from
[Releases](https://github.com/ChathamHung/MinecraftPortable/releases) and extract it anywhere.

> This repository only stores documentation and the license. Game files are published through
> Releases because a single file exceeds GitHub's 100 MB limit.

### Quick start

1. Double-click `Minecraft.exe`
2. Enter a player name (letters, digits, underscore; 1–16 characters)
3. Choose the memory size (4 GB by default)
4. Click **Play**

The first launch builds the asset index and takes roughly 10–60 seconds; later launches are faster.

### Building from source

The repository ships a one-click build script that downloads the latest Minecraft and Fabric,
assembles the portable package and zips it:

```text
build\Build-Portable.cmd
```

- Requires Windows 10 / 11 x64, PowerShell 5.1 and .NET Framework 4.x
- The first build downloads roughly 600–800 MB; output goes to `dist\`
- Useful options: `-Minecraft <version>`, `-Fabric <version>`, `-NoZip`
- Publishing to GitHub Releases is optional: add `-Upload` (uses `GITHUB_TOKEN` or the local Git credential); see [build/README.md](build/README.md)

### Versions

| Component | Version |
| --- | --- |
| Minecraft | 26.4 (release, 2026-12-08) |
| Fabric Loader | 0.20.1 (latest stable for 26.4) |
| Java runtime | Eclipse Temurin 25.0.5.1 LTS (bundled, x64) |
| Launcher | 2.0 (bilingual, system language detection, reads `portable.json`) |
| Asset index | 36 |
| Mods | none pre-installed |

### Folder layout

```text
Minecraft 26.4/
├─ Minecraft.exe         GUI launcher
├─ Run.bat               fallback / debug launcher
├─ ReadMe!.txt           Chinese readme
├─ ReadMe (English).txt  English readme
├─ portable.json         version metadata read by the launcher
├─ launcher.ini          name, memory, language (created on first run)
├─ game/                 game directory
│  ├─ saves/             worlds
│  ├─ mods/              Fabric mods
│  ├─ resourcepacks/     resource packs
│  └─ options.txt        video and controls settings
├─ assets/               game assets
├─ libraries/            game and Fabric dependencies
├─ versions/26.4/        client jar and version metadata
├─ runtime/jre/          bundled Java 25
├─ natives/              Windows native libraries
└─ logs/latest.log       log of the most recent run
```

### Language

The launcher follows the system UI language: Chinese systems get the Chinese interface,
everything else gets English. Use the **“中文 / English”** link in the bottom-right corner
to switch at any time; the choice is stored in `launcher.ini`.
On first launch the in-game language follows the launcher (change it later in
Options → Language).

### Multiplayer

- Single-player and LAN worlds work.
- Offline-mode servers (no Mojang authentication) can be joined.
- Servers with `online-mode=true` and Minecraft Realms are not available — an inherent
  limitation of offline login.

### FAQ

- **Nothing happens on double-click** — make sure the whole folder was extracted, then check `logs/latest.log`.
- **Graphics error** — update the GPU driver, or switch the graphics API to OpenGL in Options → Video Settings.
- **Antivirus warning** — the launcher is an unsigned local build; trust the folder or use `Run.bat`.
- **Installing mods** — drop Fabric mods for 26.4 (most need Fabric API) into `game/mods/`.

### Disclaimer

This is an unofficial package and is not affiliated with Mojang Studios or Microsoft.
Minecraft, its assets and trademarks belong to Mojang Studios — please buy the game
(<https://www.minecraft.net>).
Offline login is intended for personal single-player and playing with friends, not for commercial use.

### License

The original launcher, scripts and documentation in this project are released under the
[MIT License](LICENSE).
Minecraft game assets are **not** covered by this license and remain the property of Mojang Studios.

---

## Links

- GitHub: <https://github.com/ChathamHung/MinecraftPortable>
- Minecraft official site: <https://www.minecraft.net>
- Fabric: <https://fabricmc.net>
