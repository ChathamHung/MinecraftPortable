#Requires -Version 5.0
<#
.SYNOPSIS
    Builds a portable Minecraft + Fabric package for Windows x64 and optionally
    publishes it as a GitHub release asset.

.DESCRIPTION
    One command does everything:
      1. resolves the latest (or requested) Minecraft release
      2. resolves the latest (or requested) Fabric Loader for it
      3. downloads the client, libraries, assets and a Java runtime
      4. assembles the portable folder (launcher, readmes, natives, ...)
      5. packs it into a zip
      6. optionally publishes the zip as a GitHub release asset (-Upload)

    Run Build-Portable.cmd by double-click, or call this script directly.

.PARAMETER Minecraft
    Minecraft version id, or "latest" (default) to use the current release.

.PARAMETER Fabric
    Fabric Loader version, or "latest" (default) to use the newest stable loader.

.PARAMETER Channel
    "release" (default) or "snapshot" when Minecraft is "latest".

.PARAMETER NoUpload
    Build only, do not publish to GitHub.

.PARAMETER NoZip
    Build the folder but skip the zip step.

.EXAMPLE
    .\Build-Portable.ps1
    .\Build-Portable.ps1 -Minecraft 26.4 -Fabric 0.20.1
    .\Build-Portable.ps1 -NoUpload
#>
[CmdletBinding()]
param(
    [string]$Minecraft = "latest",
    [string]$Fabric = "latest",
    [ValidateSet("release", "snapshot")]
    [string]$Channel = "release",
    [string]$OutputDir = "",
    [switch]$NoUpload,
    [switch]$Upload,
    [switch]$NoZip,
    [switch]$Draft,
    [int]$Workers = 0,
    [string]$ConfigPath = ""
)

$ErrorActionPreference = "Stop"
$ProgressPreference = "SilentlyContinue"
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

$script:BuildDir = $PSScriptRoot
$script:RepoRoot = Split-Path -Parent $script:BuildDir
$script:Templates = Join-Path $script:BuildDir "templates"
$script:LauncherDir = Join-Path $script:RepoRoot "launcher"
$script:CacheDir = Join-Path $script:BuildDir ".cache"
$script:UA = "MinecraftPortableBuilder/2.0"
$script:LauncherVersion = "2.0"
$script:StepNo = 0
$script:StepTotal = 9

function Write-Step([string]$Message) {
    $script:StepNo++
    Write-Host ""
    Write-Host ("[{0}/{1}] {2}" -f $script:StepNo, $script:StepTotal, $Message) -ForegroundColor Cyan
}

function Write-Info([string]$Message) {
    Write-Host ("      " + $Message) -ForegroundColor DarkGray
}

function Write-Ok([string]$Message) {
    Write-Host ("      " + $Message) -ForegroundColor Green
}

function Write-Warn([string]$Message) {
    Write-Host ("      " + $Message) -ForegroundColor Yellow
}

function Format-Size([double]$Bytes) {
    if ($Bytes -ge 1GB) { return ("{0:N2} GB" -f ($Bytes / 1GB)) }
    if ($Bytes -ge 1MB) { return ("{0:N1} MB" -f ($Bytes / 1MB)) }
    if ($Bytes -ge 1KB) { return ("{0:N0} KB" -f ($Bytes / 1KB)) }
    return ("{0:N0} B" -f $Bytes)
}

# --------------------------------------------------------------------------
# configuration
# --------------------------------------------------------------------------
function Get-BuilderConfig {
    $cfg = @{
        repo       = "ChathamHung/MinecraftPortable"
        upload     = $false
        draft      = $false
        outputDir  = "dist"
        tokenEnv   = "GITHUB_TOKEN"
        token      = ""
        javaSource = "adoptium"
        workers    = 24
        releaseTag = "v{0}"
    }
    $path = $ConfigPath
    if (-not $path) {
        $candidate = Join-Path $script:BuildDir "config.json"
        if (Test-Path $candidate) { $path = $candidate }
    }
    if ($path -and (Test-Path $path)) {
        $json = Get-Content $path -Raw -Encoding UTF8 | ConvertFrom-Json
        foreach ($p in $json.PSObject.Properties) {
            $cfg[$p.Name] = $p.Value
        }
        Write-Info "config: $path"
    }
    return $cfg
}

# --------------------------------------------------------------------------
# generic helpers
# --------------------------------------------------------------------------
function Get-Json {
    param([string]$Url, [int]$Retries = 3)
    $last = $null
    for ($i = 1; $i -le $Retries; $i++) {
        try {
            return Invoke-RestMethod -Uri $Url -Headers @{ "User-Agent" = $script:UA } -TimeoutSec 90
        } catch {
            $last = $_
            if ($i -lt $Retries) { Start-Sleep -Seconds (2 * $i) }
        }
    }
    throw "Failed to fetch $Url : $($last.Exception.Message)"
}

function New-Directory([string]$Path) {
    if (-not (Test-Path $Path)) { New-Item -ItemType Directory -Force -Path $Path | Out-Null }
}

function Link-Or-Copy([string]$Source, [string]$Destination) {
    $dir = Split-Path -Parent $Destination
    New-Directory $dir
    if (Test-Path $Destination) { return }
    if ("MCPortableDownloader" -as [type]) {
        if ([MCPortableDownloader]::TryLink($Source, $Destination)) { return }
    }
    try {
        New-Item -ItemType HardLink -Path $Destination -Value $Source -ErrorAction Stop | Out-Null
    } catch {
        Copy-Item -LiteralPath $Source -Destination $Destination -Force
    }
}

function Get-MavenPath([string]$Name) {
    $ext = "jar"
    $n = $Name
    if ($n -match "@(.+)$") { $ext = $Matches[1]; $n = $n.Substring(0, $n.Length - $Matches[0].Length) }
    $parts = $n.Split(":")
    $group = $parts[0]; $artifact = $parts[1]; $version = $parts[2]
    $classifier = $null
    if ($parts.Count -ge 4) { $classifier = $parts[3] }
    $file = if ($classifier) { "$artifact-$version-$classifier.$ext" } else { "$artifact-$version.$ext" }
    return ($group.Replace(".", "/") + "/" + $artifact + "/" + $version + "/" + $file)
}

function Get-OfflineUuid([string]$Name) {
    $md5 = [System.Security.Cryptography.MD5]::Create()
    $hash = $md5.ComputeHash([System.Text.Encoding]::UTF8.GetBytes("OfflinePlayer:" + $Name))
    $md5.Dispose()
    $hash[6] = ($hash[6] -band 0x0F) -bor 0x30
    $hash[8] = ($hash[8] -band 0x3F) -bor 0x80
    $hex = ($hash | ForEach-Object { $_.ToString("x2") }) -join ""
    return ("{0}-{1}-{2}-{3}-{4}" -f $hex.Substring(0, 8), $hex.Substring(8, 4), $hex.Substring(12, 4), $hex.Substring(16, 4), $hex.Substring(20, 12))
}

# --------------------------------------------------------------------------
# parallel downloader (compiled once, keeps the build fast on ~5k asset files)
# --------------------------------------------------------------------------
function Initialize-Downloader {
    if ("MCPortableDownloader" -as [type]) { return }
    $code = @"
using System;
using System.Collections.Concurrent;
using System.Collections.Generic;
using System.IO;
using System.Net.Http;
using System.Security.Cryptography;
using System.Threading;
using System.Threading.Tasks;

public static class MCPortableDownloader
{
    private static readonly HttpClient Client = CreateClient();
    private static HttpClient CreateClient()
    {
        HttpClient c = new HttpClient();
        c.Timeout = TimeSpan.FromMinutes(60);
        c.DefaultRequestHeaders.UserAgent.ParseAdd("MinecraftPortableBuilder/2.0");
        return c;
    }

    public static int Done;
    public static int Total;
    public static string LastError = "";
    public static int Failed;

    [System.Runtime.InteropServices.DllImport("kernel32.dll", CharSet = System.Runtime.InteropServices.CharSet.Unicode, SetLastError = true)]
    private static extern bool CreateHardLinkW(string fileName, string existingFileName, IntPtr securityAttributes);

    public static bool TryLink(string existing, string link)
    {
        try
        {
            if (File.Exists(link)) { return true; }
            return CreateHardLinkW(link, existing, IntPtr.Zero);
        }
        catch
        {
            return false;
        }
    }

    /// <summary>Hard-links (falls back to copying) many files in one native call.</summary>
    public static void LinkAll(string[] sources, string[] destinations)
    {
        for (int i = 0; i < sources.Length; i++)
        {
            string dest = destinations[i];
            string dir = Path.GetDirectoryName(dest);
            if (!string.IsNullOrEmpty(dir)) { Directory.CreateDirectory(dir); }
            if (File.Exists(dest)) { continue; }
            if (!CreateHardLinkW(dest, sources[i], IntPtr.Zero))
            {
                File.Copy(sources[i], dest, true);
            }
        }
    }

    private static string Sha1(string path)
    {
        using (FileStream fs = File.OpenRead(path))
        using (SHA1 sha = SHA1.Create())
        {
            return BitConverter.ToString(sha.ComputeHash(fs)).Replace("-", "").ToLowerInvariant();
        }
    }

    private static void DownloadOne(string url, string dest, string sha1)
    {
        if (File.Exists(dest) && (string.IsNullOrEmpty(sha1) || string.Equals(Sha1(dest), sha1, StringComparison.OrdinalIgnoreCase)))
        {
            return;
        }
        string dir = Path.GetDirectoryName(dest);
        if (!string.IsNullOrEmpty(dir)) { Directory.CreateDirectory(dir); }
        string tmp = dest + ".part";
        Exception last = null;
        for (int attempt = 0; attempt < 3; attempt++)
        {
            try
            {
                using (CancellationTokenSource cts = new CancellationTokenSource(TimeSpan.FromSeconds(180)))
                using (HttpResponseMessage resp = Client.GetAsync(url, cts.Token).GetAwaiter().GetResult())
                {
                    resp.EnsureSuccessStatusCode();
                    using (Stream src = resp.Content.ReadAsStreamAsync().GetAwaiter().GetResult())
                    using (FileStream fs = new FileStream(tmp, FileMode.Create, FileAccess.Write, FileShare.None, 1 << 16))
                    {
                        src.CopyTo(fs);
                    }
                }
                if (!string.IsNullOrEmpty(sha1) && !string.Equals(Sha1(tmp), sha1, StringComparison.OrdinalIgnoreCase))
                {
                    throw new Exception("SHA1 mismatch");
                }
                if (File.Exists(dest)) { File.Delete(dest); }
                File.Move(tmp, dest);
                return;
            }
            catch (Exception ex)
            {
                last = ex;
                try { if (File.Exists(tmp)) { File.Delete(tmp); } } catch { }
                Thread.Sleep(800 * (attempt + 1));
            }
        }
        throw new Exception(url + " -> " + (last == null ? "unknown error" : last.Message));
    }

    public static void Run(string[] urls, string[] dests, string[] shas, int workers)
    {
        Total = urls.Length;
        Done = 0;
        Failed = 0;
        LastError = "";
        if (urls.Length == 0) { return; }

        int threadCount = Math.Min(Math.Max(1, workers), urls.Length);
        ConcurrentQueue<int> queue = new ConcurrentQueue<int>();
        for (int i = 0; i < urls.Length; i++) { queue.Enqueue(i); }

        Thread[] threads = new Thread[threadCount];
        for (int t = 0; t < threadCount; t++)
        {
            threads[t] = new Thread(delegate()
            {
                int idx;
                while (queue.TryDequeue(out idx))
                {
                    try
                    {
                        DownloadOne(urls[idx], dests[idx], shas[idx]);
                    }
                    catch (Exception ex)
                    {
                        Interlocked.Increment(ref Failed);
                        lock (typeof(MCPortableDownloader))
                        {
                            if (LastError.Length == 0) { LastError = ex.Message; }
                        }
                    }
                    finally
                    {
                        int done = Interlocked.Increment(ref Done);
                        if (done % 250 == 0 || done == Total)
                        {
                            Console.Write("\r      downloaded {0}/{1} files ...", done, Total);
                        }
                    }
                }
            });
            threads[t].IsBackground = true;
            threads[t].Start();
        }
        for (int t = 0; t < threadCount; t++) { threads[t].Join(); }
        Console.WriteLine();
    }
}
"@
    Add-Type -TypeDefinition $code -ReferencedAssemblies "System.Net.Http" -ErrorAction Stop
}

function Invoke-Downloads {
    param(
        [object[]]$Items,
        [string]$Label
    )
    if ($Items.Count -eq 0) { return }
    Initialize-Downloader
    $urls = New-Object string[] $Items.Count
    $dests = New-Object string[] $Items.Count
    $shas = New-Object string[] $Items.Count
    for ($i = 0; $i -lt $Items.Count; $i++) {
        $urls[$i] = $Items[$i].url
        $dests[$i] = $Items[$i].dest
        $shas[$i] = $Items[$i].sha1
    }
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    Write-Info ("{0} files, {1} parallel workers" -f $Items.Count, [int]$script:Config.workers)
    [MCPortableDownloader]::Run($urls, $dests, $shas, [int]$script:Config.workers)
    $sw.Stop()
    if ([MCPortableDownloader]::Failed -gt 0) {
        throw ("{0} download(s) failed. First error: {1}" -f [MCPortableDownloader]::Failed, [MCPortableDownloader]::LastError)
    }
    Write-Ok ("{0}: {1} files in {2:N1}s" -f $Label, $Items.Count, $sw.Elapsed.TotalSeconds)
}

# --------------------------------------------------------------------------
# Minecraft / Fabric resolution
# --------------------------------------------------------------------------
function Test-LibraryAllowed {
    param($Library)
    if (-not $Library.rules) { return $true }
    $allowed = $false
    foreach ($rule in $Library.rules) {
        $match = $true
        if ($rule.os) {
            if ($rule.os.name -and $rule.os.name -ne "windows") { $match = $false }
            if ($rule.os.arch) {
                if ($rule.os.arch -eq "x86") { $match = $false }
                if ($rule.os.arch -eq "arm64") { $match = $false }
            }
            if ($rule.os.versionRange) {
                $winVer = [version]"10.0.22631"
                if ($rule.os.versionRange.min -and $winVer -lt [version]$rule.os.versionRange.min) { $match = $false }
                if ($rule.os.versionRange.max -and $winVer -ge [version]$rule.os.versionRange.max) { $match = $false }
            }
        }
        if ($rule.features) {
            foreach ($p in $rule.features.PSObject.Properties) {
                if ($p.Value -eq $true) { $match = $false }
            }
        }
        if ($match) {
            if ($rule.action -eq "allow") { $allowed = $true }
            elseif ($rule.action -eq "disallow") { return $false }
        }
    }
    return $allowed
}

function Resolve-Minecraft {
    $manifest = Get-Json "https://piston-meta.mojang.com/mc/game/version_manifest_v2.json"
    if ($Minecraft -eq "latest") {
        $versionId = $manifest.latest.$Channel
        Write-Info ("channel '{0}' -> {1}" -f $Channel, $versionId)
    } else {
        $versionId = $Minecraft
    }
    $entry = $manifest.versions | Where-Object { $_.id -eq $versionId } | Select-Object -First 1
    if (-not $entry) { throw "Minecraft version '$versionId' was not found in the official manifest." }
    $json = Get-Json $entry.url
    return @{
        id        = $json.id
        type      = $json.type
        releaseAt = ([datetime]$entry.releaseTime).ToString("yyyy-MM-dd")
        json      = $json
        url       = $entry.url
    }
}

function Resolve-Fabric {
    param([string]$MinecraftVersion)
    $list = Get-Json ("https://meta.fabricmc.net/v2/versions/loader/" + $MinecraftVersion)
    # Windows PowerShell returns JSON arrays as a single pipeline object; normalise.
    if ($list -isnot [array]) { $list = @($list) }
    if ($list.Count -eq 1 -and $list[0] -is [array]) { $list = $list[0] }
    if (-not $list -or $list.Count -eq 0) { throw "Fabric has no loader for Minecraft $MinecraftVersion." }
    if ($Fabric -eq "latest") {
        $pick = $list | Where-Object { $_.loader.stable } | Select-Object -First 1
        if (-not $pick) { $pick = $list | Select-Object -First 1 }
    } else {
        $pick = $list | Where-Object { $_.loader.version -eq $Fabric } | Select-Object -First 1
        if (-not $pick) { throw "Fabric Loader '$Fabric' does not support Minecraft $MinecraftVersion." }
    }
    $loaderVersion = [string]$pick.loader.version
    $profileUrl = "https://meta.fabricmc.net/v2/versions/loader/$MinecraftVersion/$loaderVersion/profile/json"
    $profile = Get-Json $profileUrl
    return @{
        version = $loaderVersion
        profile = $profile
        url     = $profileUrl
    }
}

# --------------------------------------------------------------------------
# assets / java
# --------------------------------------------------------------------------
function Resolve-Assets {
    param($VersionJson, [string]$CacheRoot)
    $indexInfo = $VersionJson.assetIndex
    $index = Get-Json $indexInfo.url
    $objects = New-Object 'System.Collections.Generic.Dictionary[string,long]'
    foreach ($p in $index.objects.PSObject.Properties) {
        $h = $p.Value.hash
        if ($h -and -not $objects.ContainsKey($h)) { $objects[$h] = [long]$p.Value.size }
    }
    $items = New-Object System.Collections.ArrayList
    foreach ($h in $objects.Keys) {
        $sub = $h.Substring(0, 2)
        [void]$items.Add(@{
            url  = "https://resources.download.minecraft.net/$sub/$h"
            dest = (Join-Path (Join-Path $CacheRoot "assets\objects") ($sub + "\" + $h))
            sha1 = $h
        })
    }
    return @{
        indexId  = $indexInfo.id
        indexUrl = $indexInfo.url
        indexJson = $index
        objects  = $objects
        items    = $items
        totalBytes = ($objects.Values | Measure-Object -Sum).Sum
    }
}

function Get-JavaRuntime {
    param([int]$Major, [string]$CacheRoot, [string]$PackageDir)
    $zip = Join-Path $CacheRoot ("jre-{0}.zip" -f $Major)
    New-Directory $CacheRoot
    if (-not (Test-Path $zip)) {
        $url = "https://api.adoptium.net/v3/binary/latest/$Major/ga/windows/x64/jre/hotspot/normal/eclipse?project=jdk"
        Write-Info "downloading JRE $Major from Adoptium ..."
        Invoke-WebRequest -Uri $url -OutFile $zip -UseBasicParsing -MaximumRedirection 10 -TimeoutSec 600
    }
    $extractDir = Join-Path $CacheRoot ("jre-{0}-extract" -f $Major)
    if (-not (Test-Path $extractDir)) {
        New-Directory $extractDir
        Expand-Archive -LiteralPath $zip -DestinationPath $extractDir -Force
    }
    $exe = Get-ChildItem $extractDir -Recurse -Filter "javaw.exe" -File | Select-Object -First 1
    if (-not $exe) { throw "The downloaded Java runtime does not contain javaw.exe." }
    $javaHome = Split-Path -Parent (Split-Path -Parent $exe.FullName)
    $target = Join-Path $PackageDir "runtime\jre"
    if (Test-Path $target) { Remove-Item $target -Recurse -Force }
    New-Directory (Split-Path -Parent $target)
    Copy-Item -LiteralPath $javaHome -Destination $target -Recurse -Force
    # java -version writes to stderr; route it through cmd so PowerShell does not treat it as an error.
    $javaExe = Join-Path $target "bin\java.exe"
    $versionLine = ""
    try {
        $versionLine = (& cmd.exe /c "`"$javaExe`" -version 2>&1" 2>$null | Select-Object -First 1 | Out-String).Trim()
    } catch { }
    $javaVer = ""
    if ($versionLine -match '"([^"]+)"') { $javaVer = $Matches[1] }
    if (-not $javaVer) { $javaVer = [string]$Major }
    return @{
        path  = $target
        bytes = ((Get-ChildItem $target -Recurse -File | Measure-Object Length -Sum).Sum)
        line  = $javaVer
    }
}

# --------------------------------------------------------------------------
# package assembly
# --------------------------------------------------------------------------
function Get-ClasspathRelative {
    param([string]$PackageDir, [string]$ClientJarRelative)
    $libRoot = Join-Path $PackageDir "libraries"
    $jars = @(Get-ChildItem $libRoot -Recurse -File -Filter "*.jar" |
        Where-Object { $_.Name -notmatch '-natives-' } |
        Sort-Object FullName)
    $list = @()
    foreach ($j in $jars) { $list += $j.FullName.Substring($PackageDir.Length).TrimStart('\') }
    $list += $ClientJarRelative
    return ($list -join ";")
}

function Render-Template {
    param([string]$Path, [hashtable]$Tokens, [string]$Destination, [switch]$Ascii)
    $text = [System.IO.File]::ReadAllText($Path, [System.Text.Encoding]::UTF8)
    foreach ($k in $Tokens.Keys) {
        $text = $text.Replace($k, [string]$Tokens[$k])
    }
    $text = $text.Replace("`r`n", "`n").Replace("`n", "`r`n")
    if ($Ascii) {
        [System.IO.File]::WriteAllText($Destination, $text, [System.Text.Encoding]::ASCII)
    } else {
        [System.IO.File]::WriteAllText($Destination, $text, (New-Object System.Text.UTF8Encoding($true)))
    }
}

function Write-Utf8File {
    param([string]$Path, [string]$Text)
    $encoding = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText($Path, $Text, $encoding)
}

function New-ZipPackage {
    param([string]$SourceDir, [string]$ZipPath)
    Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem
    if (Test-Path $ZipPath) { Remove-Item $ZipPath -Force }
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    $base = Split-Path -Parent $SourceDir.TrimEnd('\')
    $fs = [System.IO.File]::Create($ZipPath)
    try {
        $zip = New-Object System.IO.Compression.ZipArchive($fs, [System.IO.Compression.ZipArchiveMode]::Create)
        try {
            foreach ($dir in Get-ChildItem $SourceDir -Recurse -Directory -Force) {
                $rel = $dir.FullName.Substring($base.Length + 1).Replace('\', '/')
                $hasChild = (Get-ChildItem $dir.FullName -Force -ErrorAction SilentlyContinue | Measure-Object).Count -gt 0
                if (-not $hasChild) { [void]$zip.CreateEntry($rel + "/") }
            }
            foreach ($file in Get-ChildItem $SourceDir -Recurse -File -Force) {
                $rel = $file.FullName.Substring($base.Length + 1).Replace('\', '/')
                $entry = $zip.CreateEntry($rel, [System.IO.Compression.CompressionLevel]::Fastest)
                $out = $entry.Open()
                $in = [System.IO.File]::Open($file.FullName, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite)
                try { $in.CopyTo($out) } finally { $in.Dispose(); $out.Dispose() }
            }
        } finally {
            $zip.Dispose()
        }
    } finally {
        $fs.Dispose()
    }
    $sw.Stop()
    $size = (Get-Item $ZipPath).Length
    return @{ path = $ZipPath; bytes = $size; seconds = $sw.Elapsed.TotalSeconds }
}

# --------------------------------------------------------------------------
# GitHub publishing
# --------------------------------------------------------------------------
function Get-GitHubToken {
    param($Config)
    $envName = [string]$Config.tokenEnv
    if ($envName) {
        $value = [Environment]::GetEnvironmentVariable($envName)
        if ($value) { return $value }
    }
    if ($Config.token) { return [string]$Config.token }

    try {
        $input = "protocol=https`nhost=github.com`n`n"
        $lines = $input | & git credential fill 2>$null
        foreach ($line in $lines) {
            if ($line -like "password=*") { return $line.Substring(9) }
        }
    } catch { }
    return $null
}

function Get-GitHubRepo {
    param($Config)
    if ($Config.repo) { return [string]$Config.repo }
    try {
        $url = & git -C $script:RepoRoot remote get-url origin 2>$null
        if ($url -match "github\.com[:/](?<name>[^/]+/[^/.]+?)(\.git)?$") { return $Matches["name"] }
    } catch { }
    return $null
}

function Get-GitHubError {
    param($ErrorRecord)
    try {
        $resp = $ErrorRecord.Exception.Response
        if ($resp) {
            $stream = $resp.GetResponseStream()
            if ($stream) {
                $reader = New-Object System.IO.StreamReader($stream)
                $body = $reader.ReadToEnd()
                $reader.Dispose()
                return ("HTTP {0}: {1}" -f [int]$resp.StatusCode, $body)
            }
        }
    } catch { }
    return $ErrorRecord.Exception.Message
}

function Publish-Release {
    param(
        $Config,
        [string]$Tag,
        [string]$ReleaseName,
        [string]$Body,
        [string]$AssetPath,
        [bool]$IsDraft
    )
    $token = Get-GitHubToken $Config
    if (-not $token) { throw "No GitHub token. Set the GITHUB_TOKEN environment variable, or add 'token' to build/config.json." }
    $repo = Get-GitHubRepo $Config
    if (-not $repo) { throw "GitHub repository is unknown. Set 'repo' in build/config.json (owner/name)." }
    Write-Info "repository: $repo"

    $headers = @{
        "Authorization"        = "Bearer $token"
        "User-Agent"           = $script:UA
        "Accept"               = "application/vnd.github+json"
        "X-GitHub-Api-Version" = "2022-11-28"
    }
    $api = "https://api.github.com/repos/$repo"

    $release = $null
    try {
        $release = Invoke-RestMethod -Uri "$api/releases/tags/$([uri]::EscapeDataString($Tag))" -Headers $headers -TimeoutSec 60
        Write-Info "release '$Tag' already exists, updating it"
    } catch {
        $release = $null
    }

    if (-not $release) {
        $payload = @{
            tag_name         = $Tag
            name             = $ReleaseName
            body             = $Body
            draft            = $IsDraft
            prerelease       = $false
            target_commitish = "main"
        } | ConvertTo-Json -Depth 4
        try {
            $release = Invoke-RestMethod -Uri "$api/releases" -Method Post -Headers $headers -Body ([System.Text.Encoding]::UTF8.GetBytes($payload)) -ContentType "application/json; charset=utf-8" -TimeoutSec 60
        } catch {
            throw ("Failed to create release '{0}': {1}" -f $Tag, (Get-GitHubError $_))
        }
        Write-Ok "created release $Tag"
    }

    $assetName = Split-Path -Leaf $AssetPath
    $assetNameNormalized = $assetName -replace ' ', '.'
    $assets = Invoke-RestMethod -Uri "$api/releases/$($release.id)/assets" -Headers $headers -TimeoutSec 60
    foreach ($asset in @($assets)) {
        if ($asset.name -eq $assetName -or $asset.name -eq $assetNameNormalized) {
            Write-Info "replacing existing asset $($asset.name)"
            Invoke-RestMethod -Uri "$api/releases/assets/$($asset.id)" -Method Delete -Headers $headers -TimeoutSec 60 | Out-Null
        }
    }

    $uploadUrl = "https://uploads.github.com/repos/$repo/releases/$($release.id)/assets?name=$([uri]::EscapeDataString($assetName))"
    $size = (Get-Item $AssetPath).Length
    Write-Info ("uploading {0} ({1}) ..." -f $assetName, (Format-Size $size))
    $sw = [System.Diagnostics.Stopwatch]::StartNew()

    $curl = Get-Command curl.exe -ErrorAction SilentlyContinue
    if ($curl) {
        $respFile = Join-Path $env:TEMP ("gh-upload-" + [guid]::NewGuid().ToString("N") + ".json")
        & curl.exe -sS --fail-with-body -o $respFile --request POST --upload-file $AssetPath `
            -H "Authorization: Bearer $token" `
            -H "Content-Type: application/zip" `
            -H "X-GitHub-Api-Version: 2022-11-28" `
            "$uploadUrl"
        if ($LASTEXITCODE -ne 0) {
            $detail = ""
            if (Test-Path $respFile) { $detail = Get-Content $respFile -Raw -ErrorAction SilentlyContinue }
            Remove-Item $respFile -Force -ErrorAction SilentlyContinue
            throw ("Upload failed (curl exit code {0}): {1}" -f $LASTEXITCODE, $detail)
        }
        Remove-Item $respFile -Force -ErrorAction SilentlyContinue
    } else {
        Invoke-RestMethod -Uri $uploadUrl -Method Post -Headers $headers -InFile $AssetPath -ContentType "application/zip" -TimeoutSec 3600 | Out-Null
    }
    $sw.Stop()
    $speed = $size / [Math]::Max(1, $sw.Elapsed.TotalSeconds)
    Write-Ok ("uploaded in {0:N1}s ({1}/s)" -f $sw.Elapsed.TotalSeconds, (Format-Size $speed))

    $pageUrl = "https://github.com/$repo/releases/tag/$Tag"
    Write-Ok "release: $pageUrl"
    return $pageUrl
}

# ==========================================================================
# main
# ==========================================================================
$started = Get-Date
$script:Config = Get-BuilderConfig
if ($Workers -gt 0) { $script:Config.workers = $Workers }
if ($Upload) { $script:Config.upload = $true }
if ($Draft) { $script:Config.draft = $true }

Write-Host ""
Write-Host "  Minecraft Portable Builder" -ForegroundColor Green
Write-Host "  ==========================" -ForegroundColor DarkGreen
Write-Info ("repository : " + $script:RepoRoot)
Write-Info ("cache      : " + $script:CacheDir)

try {
    Write-Step "Resolving Minecraft version"
    $mc = Resolve-Minecraft
    $versionJson = $mc.json
    Write-Ok ("Minecraft {0} ({1}, {2})" -f $mc.id, $mc.type, $mc.releaseAt)

    Write-Step "Resolving Fabric Loader"
    $fabricInfo = Resolve-Fabric $mc.id
    Write-Ok ("Fabric Loader {0}" -f $fabricInfo.version)

    $assetIndexId = [string]$versionJson.assetIndex.id
    $versionName = "fabric-loader-$($fabricInfo.version)-$($mc.id)"
    $mainClass = [string]$fabricInfo.profile.mainClass
    $javaMajor = 8
    if ($versionJson.javaVersion -and $versionJson.javaVersion.majorVersion) { $javaMajor = [int]$versionJson.javaVersion.majorVersion }

    Write-Step "Preparing workspace"
    if ($OutputDir) {
        $outRoot = $OutputDir
        if (-not [System.IO.Path]::IsPathRooted($outRoot)) { $outRoot = Join-Path $script:RepoRoot $outRoot }
    } else {
        $outRoot = Join-Path $script:RepoRoot ([string]$script:Config.outputDir)
    }
    New-Directory $outRoot
    New-Directory $script:CacheDir
    $pkgName = "Minecraft $($mc.id)"
    $pkgDir = Join-Path $outRoot $pkgName
    if (Test-Path $pkgDir) { Remove-Item $pkgDir -Recurse -Force }
    New-Directory $pkgDir
    Write-Ok ("output: " + $pkgDir)

    Write-Step "Building download plan"
    $libItems = New-Object System.Collections.ArrayList
    $seen = @{}
    function Add-LibraryItem {
        param([string]$Path, [string]$Url, [string]$Sha1)
        $key = $Path.ToLowerInvariant()
        if ($seen.ContainsKey($key)) { return }
        $seen[$key] = $true
        [void]$libItems.Add(@{
            url  = $Url
            dest = (Join-Path (Join-Path $script:CacheDir "libraries") $Path)
            sha1 = $Sha1
        })
    }
    foreach ($lib in $versionJson.libraries) {
        if (-not (Test-LibraryAllowed $lib)) { continue }
        $art = $lib.downloads.artifact
        if ($art) {
            if ($art.path -match '-natives-windows-(arm64|x86)') { continue }
            Add-LibraryItem $art.path $art.url $art.sha1
        }
        if ($lib.downloads.classifiers) {
            foreach ($c in $lib.downloads.classifiers.PSObject.Properties) {
                if ($c.Name -match 'windows' -and $c.Name -notmatch 'arm64|x86') {
                    Add-LibraryItem $c.Value.path $c.Value.url $c.Value.sha1
                }
            }
        }
        if ($lib.natives -and $lib.natives.windows) {
            $cls = ([string]$lib.natives.windows).Replace('${arch}', '64')
            $c = $lib.downloads.classifiers.$cls
            if ($c) { Add-LibraryItem $c.path $c.url $c.sha1 }
        }
    }
    $fabricRepo = "https://maven.fabricmc.net/"
    foreach ($lib in $fabricInfo.profile.libraries) {
        $path = Get-MavenPath $lib.name
        $base = $fabricRepo
        if ($lib.url) { $base = ([string]$lib.url).TrimEnd('/') + "/" }
        Add-LibraryItem $path ($base + $path) ([string]$lib.sha1)
    }
    Write-Ok ("{0} libraries" -f $libItems.Count)

    $assets = Resolve-Assets $versionJson (Join-Path $script:CacheDir "assets-cache")
    Write-Ok ("{0} asset objects ({1})" -f $assets.objects.Count, (Format-Size $assets.totalBytes))

    # client jar
    $clientJarRel = "versions\$($mc.id)\$($mc.id).jar"
    $clientItem = @{
        url  = $versionJson.downloads.client.url
        dest = (Join-Path $script:CacheDir ("client\" + $mc.id + ".jar"))
        sha1 = $versionJson.downloads.client.sha1
    }

    Write-Step "Downloading game files"
    $all = New-Object System.Collections.ArrayList
    foreach ($i in $libItems) { [void]$all.Add($i) }
    foreach ($i in $assets.items) { [void]$all.Add($i) }
    [void]$all.Add($clientItem)
    $totalBytes = 0
    foreach ($i in $all) { if (Test-Path $i.dest) { $totalBytes += (Get-Item $i.dest).Length } }
    Write-Info ("{0} files, cached {1}" -f $all.Count, (Format-Size $totalBytes))
    Invoke-Downloads -Items $all.ToArray() -Label "downloads"

    Write-Step "Downloading Java runtime"
    $java = Get-JavaRuntime $javaMajor $script:CacheDir $pkgDir
    Write-Ok ("Java runtime: {0} ({1})" -f $java.line, (Format-Size $java.bytes))

    Write-Step "Assembling portable package"
    # client jar
    $clientTarget = Join-Path $pkgDir $clientJarRel
    New-Directory (Split-Path -Parent $clientTarget)
    Copy-Item -LiteralPath $clientItem.dest -Destination $clientTarget -Force
    Invoke-WebRequest -Uri $mc.url -OutFile (Join-Path $pkgDir ("versions\$($mc.id)\$($mc.id).json")) -UseBasicParsing -TimeoutSec 120

    # libraries
    Initialize-Downloader
    $libCache = Join-Path $script:CacheDir "libraries"
    $libCount = $libItems.Count
    if ($libCount -gt 0) {
        $srcs = New-Object string[] $libCount
        $dsts = New-Object string[] $libCount
        $idx = 0
        foreach ($i in $libItems) {
            $rel = $i.dest.Substring($libCache.Length).TrimStart('\')
            $srcs[$idx] = $i.dest
            $dsts[$idx] = Join-Path $pkgDir ("libraries\" + $rel)
            $idx++
        }
        [MCPortableDownloader]::LinkAll($srcs, $dsts)
    }

    # assets
    $assetObjects = Join-Path $pkgDir "assets\objects"
    $assetCacheRoot = Join-Path $script:CacheDir "assets-cache\assets\objects"
    $assetCount = $assets.objects.Count
    if ($assetCount -gt 0) {
        $srcs = New-Object string[] $assetCount
        $dsts = New-Object string[] $assetCount
        $idx = 0
        foreach ($h in $assets.objects.Keys) {
            $sub = $h.Substring(0, 2)
            $srcs[$idx] = Join-Path $assetCacheRoot ($sub + "\" + $h)
            $dsts[$idx] = Join-Path $assetObjects ($sub + "\" + $h)
            $idx++
        }
        [MCPortableDownloader]::LinkAll($srcs, $dsts)
    }
    New-Directory (Join-Path $pkgDir "assets\indexes")
    $indexTarget = Join-Path $pkgDir ("assets\indexes\" + $assets.indexId + ".json")
    Invoke-WebRequest -Uri $versionJson.assetIndex.url -OutFile $indexTarget -UseBasicParsing -TimeoutSec 120

    # natives
    $nativesDir = Join-Path $pkgDir "natives\java"
    New-Directory $nativesDir
    foreach ($d in @("jna", "lwjgl", "netty")) { New-Directory (Join-Path $pkgDir ("natives\" + $d)) }
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $nativeJars = @(Get-ChildItem (Join-Path $pkgDir "libraries") -Recurse -File -Filter "*.jar" |
        Where-Object { $_.Name -match '-natives-windows' -and $_.Name -notmatch 'arm64|x86' })
    $nativeCount = 0
    foreach ($jar in $nativeJars) {
        $zip = [System.IO.Compression.ZipFile]::OpenRead($jar.FullName)
        try {
            foreach ($entry in $zip.Entries) {
                if ($entry.Name -eq "" -or $entry.Name -notmatch '\.dll$') { continue }
                $target = Join-Path $nativesDir $entry.Name
                [System.IO.Compression.ZipFileExtensions]::ExtractToFile($entry, $target, $true)
                $nativeCount++
            }
        } finally {
            $zip.Dispose()
        }
    }
    Write-Ok ("{0} native libraries from {1} jars" -f $nativeCount, $nativeJars.Count)

    # launcher
    $csc = Join-Path $env:WINDIR "Microsoft.NET\Framework64\v4.0.30319\csc.exe"
    if (-not (Test-Path $csc)) { $csc = Join-Path $env:WINDIR "Microsoft.NET\Framework\v4.0.30319\csc.exe" }
    if (-not (Test-Path $csc)) { throw "C# compiler (csc.exe) not found - .NET Framework 4.x is required to build the launcher." }
    $exePath = Join-Path $pkgDir "Minecraft.exe"
    & $csc /nologo /target:winexe /platform:anycpu /optimize+ "/win32icon:$script:LauncherDir\app.ico" "/out:$exePath" "$script:LauncherDir\Launcher.cs" /r:System.Windows.Forms.dll /r:System.Drawing.dll | Out-Null
    if ($LASTEXITCODE -ne 0 -or -not (Test-Path $exePath)) { throw "Failed to compile the launcher." }
    Write-Ok ("launcher: {0}" -f (Format-Size (Get-Item $exePath).Length))

    # portable.json
    $buildDate = (Get-Date).ToString("yyyy-MM-dd")
    $portable = [ordered]@{
        minecraft       = $mc.id
        fabric          = $fabricInfo.version
        assetIndex      = $assetIndexId
        versionName     = $versionName
        mainClass       = $mainClass
        launcherVersion = $script:LauncherVersion
        javaMajor       = [string]$javaMajor
        buildDate       = $buildDate
    }
    $portableText = $portable | ConvertTo-Json
    Write-Utf8File (Join-Path $pkgDir "portable.json") ($portableText + "`r`n")

    # readmes + run.bat
    $tokens = @{
        "{{MC}}"            = [string]$mc.id
        "{{MC_DATE}}"       = [string]$mc.releaseAt
        "{{MC_TYPE}}"       = $(if ($mc.type -eq "release") { "正式版" } else { [string]$mc.type })
        "{{FABRIC}}"        = [string]$fabricInfo.version
        "{{JAVA_MAJOR}}"    = [string]$javaMajor
        "{{JAVA_VER}}"      = [string]$java.line
        "{{ASSET_INDEX}}"   = [string]$assetIndexId
        "{{LAUNCHER}}"      = [string]$script:LauncherVersion
        "{{BUILD_DATE}}"    = [string]$buildDate
        "{{VERSION_NAME}}"  = [string]$versionName
        "{{UUID}}"          = (Get-OfflineUuid "Player")
        "{{CLASSPATH}}"     = (Get-ClasspathRelative $pkgDir $clientJarRel)
    }
    Render-Template (Join-Path $script:Templates "ReadMe.zh.txt") $tokens (Join-Path $pkgDir "ReadMe!.txt")
    Render-Template (Join-Path $script:Templates "ReadMe.en.txt") $tokens (Join-Path $pkgDir "ReadMe (English).txt")
    Render-Template (Join-Path $script:Templates "Run.bat.template") $tokens (Join-Path $pkgDir "Run.bat") -Ascii

    # empty game folders
    foreach ($d in @("game\mods", "game\saves", "game\resourcepacks")) { New-Directory (Join-Path $pkgDir $d) }

    $pkgFiles = @(Get-ChildItem $pkgDir -Recurse -File -Force)
    $pkgBytes = ($pkgFiles | Measure-Object Length -Sum).Sum
    Write-Ok ("package: {0} files, {1}" -f $pkgFiles.Count, (Format-Size $pkgBytes))

    Write-Step "Packing archive"
    if ($NoZip) {
        Write-Warn "skipped (-NoZip)"
        $zipResult = $null
    } else {
        $zipPath = Join-Path $outRoot ($pkgName + ".zip")
        $zipResult = New-ZipPackage $pkgDir $zipPath
        Write-Ok ("{0} ({1}) in {2:N1}s" -f $zipResult.path, (Format-Size $zipResult.bytes), $zipResult.seconds)
    }

    Write-Step "Publishing to GitHub (optional)"
    $shouldUpload = (-not $NoUpload) -and ([bool]$script:Config.upload)
    if (-not $shouldUpload) {
        Write-Warn "upload skipped"
    } elseif (-not $zipResult) {
        Write-Warn "upload skipped (no archive)"
    } else {
        $tag = ([string]$script:Config.releaseTag).Replace("{0}", [string]$mc.id)
        $sha256 = (Get-FileHash $zipResult.path -Algorithm SHA256).Hash.ToLowerInvariant()
        $bodyLines = @(
            ("Minecraft {0} 便携版 / Portable" -f $mc.id),
            "",
            ("- Minecraft: {0} ({1})" -f $mc.id, $mc.type),
            ("- Fabric Loader: {0}" -f $fabricInfo.version),
            ("- Java: Temurin {0} (bundled, x64)" -f $java.line),
            ("- Launcher: {0} (bilingual)" -f $script:LauncherVersion),
            ("- Build date: {0}" -f $buildDate),
            "",
            ("解压后双击 Minecraft.exe 即可游玩。Extract and run Minecraft.exe."),
            "",
            ("SHA256: {0}" -f $sha256)
        )
        $releaseName = "Minecraft $($mc.id) Portable (Fabric $($fabricInfo.version))"
        $page = Publish-Release -Config $script:Config -Tag $tag -ReleaseName $releaseName -Body ($bodyLines -join "`n") -AssetPath $zipResult.path -IsDraft ([bool]$script:Config.draft)
    }

    $elapsed = (Get-Date) - $started
    Write-Host ""
    Write-Host ("  Done in {0:N1} minutes." -f $elapsed.TotalMinutes) -ForegroundColor Green
    Write-Info ("package : " + $pkgDir)
    if ($zipResult) { Write-Info ("archive : " + $zipResult.path) }
    if ($page) { Write-Info ("release : " + $page) }
    Write-Host ""
    exit 0
}
catch {
    Write-Host ""
    Write-Host ("  BUILD FAILED: " + $_.Exception.Message) -ForegroundColor Red
    Write-Host ($_.ScriptStackTrace) -ForegroundColor DarkGray
    Write-Host ""
    exit 1
}
