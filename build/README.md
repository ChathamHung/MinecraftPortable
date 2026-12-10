# 自动构建器 / Portable builder

双击 `Build-Portable.cmd` 即可自动完成整个流程；也可以在命令行运行 PowerShell 脚本。

Double-click `Build-Portable.cmd` to run everything automatically, or call the PowerShell script directly.

---

## 简体中文

### 它能做什么

1. 从 Mojang 官方清单解析**最新正式版** Minecraft（也可指定版本 / 快照）。
2. 从 Fabric Meta 解析该版本**最新的稳定版 Fabric Loader**。
3. 下载客户端、依赖库、全部资源文件，以及对应主版本的 **Temurin JRE**。
4. 生成便携包：图形启动器（中英双语）、`portable.json`、说明文件、`Run.bat`、原生库。
5. 打成 zip。
6. （可选）加 `-Upload` 时把 zip 发布到 GitHub Releases；默认只构建，不上传。

### 环境要求

- Windows 10 / 11 x64
- PowerShell 5.1（系统自带）与 .NET Framework 4.x（用于编译启动器）
- 首次构建约需下载 600–800 MB，请保持网络畅通

### 使用

```text
双击 build\Build-Portable.cmd                 # 构建最新版（默认不上传）
Build-Portable.cmd -Minecraft 26.4            # 指定版本
Build-Portable.cmd -Upload                    # 构建并发布到 GitHub Releases
powershell -File build\Build-Portable.ps1     # 直接运行脚本
```

产物默认在 `dist\Minecraft <版本>\` 与 `dist\Minecraft <版本>.zip`。

### 参数

| 参数 | 说明 |
| --- | --- |
| `-Minecraft <id>` | 指定 Minecraft 版本，默认 `latest` |
| `-Fabric <ver>` | 指定 Fabric Loader，默认 `latest` |
| `-Channel release\|snapshot` | `latest` 时使用的通道，默认 `release` |
| `-Upload` | 构建后发布到 GitHub Releases（默认关闭） |
| `-NoUpload` | 强制不发布（优先级高于配置） |
| `-NoZip` | 只生成文件夹，不打包 |
| `-Draft` | 以草稿形式创建 Release |
| `-OutputDir <path>` | 输出目录，默认 `dist` |
| `-ConfigPath <path>` | 使用指定配置文件 |

### 配置与令牌

复制 `config.example.json` 为 `config.json`（已被 `.gitignore` 忽略）后可修改仓库、输出目录、并发数、Release 标签等。

只有使用 `-Upload`（或配置 `"upload": true`）时才需要令牌。令牌按以下顺序解析：

1. 环境变量 `GITHUB_TOKEN`（或 `config.json` 中的 `tokenEnv` 指定的变量）
2. `config.json` 中的 `token` 字段（不推荐，注意不要提交）
3. 自动从 Git 凭据管理器读取（执行过 `git push` 的机器通常可用）

令牌需要 `repo`（经典令牌）或 `Contents: write`（细粒度令牌）权限。

### 说明

- 资源文件与依赖库会缓存到 `build/.cache`，重复构建更快；可随时删除。
- 构建过程不需要管理员权限，也不会修改注册表。
- 若目标 Release 已存在，脚本会复用并替换同名附件。
- GitHub 单文件建议不超过 2 GB；本构建约 600 MB，可直接作为 Release 附件。

---

## English

### What it does

1. Resolves the latest Minecraft release (or a specific version / snapshot) from Mojang's manifest.
2. Resolves the newest stable Fabric Loader for that version from Fabric Meta.
3. Downloads the client, libraries, all assets and a matching Temurin JRE.
4. Assembles the portable package: bilingual GUI launcher, `portable.json`, readmes, `Run.bat`, natives.
5. Packs it into a zip.
6. Optionally publishes the zip to GitHub Releases when `-Upload` is given (build-only by default).

### Requirements

- Windows 10 / 11 x64
- PowerShell 5.1 (built in) and .NET Framework 4.x (used to compile the launcher)
- About 600–800 MB of downloads for the first build

### Usage

```text
build\Build-Portable.cmd                  # build the latest version (no upload)
build\Build-Portable.cmd -Minecraft 26.4   # specific version
build\Build-Portable.cmd -Upload           # build and publish to GitHub Releases
powershell -File build\Build-Portable.ps1  # run the script directly
```

Output goes to `dist\Minecraft <version>\` and `dist\Minecraft <version>.zip`.

### Options

| Option | Description |
| --- | --- |
| `-Minecraft <id>` | Minecraft version, default `latest` |
| `-Fabric <ver>` | Fabric Loader version, default `latest` |
| `-Channel release\|snapshot` | Channel used with `latest`, default `release` |
| `-Upload` | Publish to GitHub Releases after building (off by default) |
| `-NoUpload` | Force no upload (overrides the config) |
| `-NoZip` | Build the folder only |
| `-Draft` | Create the release as a draft |
| `-OutputDir <path>` | Output directory, default `dist` |
| `-ConfigPath <path>` | Use a specific config file |

### Configuration and token

Copy `config.example.json` to `config.json` (git-ignored) to change the repository,
output directory, concurrency or release tag.

A token is only needed when uploading (`-Upload` or `"upload": true` in the config). It is resolved in this order:

1. `GITHUB_TOKEN` environment variable (or the variable named by `tokenEnv`)
2. the `token` field in `config.json` (not recommended; never commit it)
3. the Git credential manager (works on machines that have pushed before)

The token needs `repo` (classic) or `Contents: write` (fine-grained) permission.

### Notes

- Assets and libraries are cached in `build/.cache` and reused across builds; delete it any time.
- The builder needs no administrator rights and does not touch the registry.
- If the target release already exists it is reused and the same-named asset is replaced.
- GitHub recommends assets below 2 GB; a build is about 600 MB.
