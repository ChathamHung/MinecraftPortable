================================================================
        Minecraft {{MC}} Portable  ·  Fabric Loader {{FABRIC}}
================================================================

VERSIONS
  Minecraft        {{MC}} ({{MC_TYPE}}, {{MC_DATE}})
  Fabric Loader    {{FABRIC}} (latest stable build for {{MC}})
  Java             Eclipse Temurin OpenJDK {{JAVA_VER}} LTS (bundled, no install needed)
  Mods             None pre-installed (clean vanilla + Fabric)

FEATURES
  * No installation, no administrator rights. Extract and play.
  * The whole folder can live on a USB stick or external drive.
  * Bundled Java {{JAVA_MAJOR}} runtime - works even if Java is not installed.
  * Fabric is already integrated; drop Fabric mods into game\mods.
  * No optimisation/performance mods were added - pure vanilla behaviour.


----------------------------------------------------------------
1. QUICK START
----------------------------------------------------------------
  1) Double-click Minecraft.exe
  2) Enter a player name (letters, digits and underscore only, 1-16 characters)
  3) Choose the memory size (4 GB by default, adjust to your system)
  4) Click "Play"

  The launcher detects your system language automatically: Chinese systems
  get the Chinese UI, everything else gets English. You can switch at any
  time with the "中文" / "English" link in the bottom-right corner; the
  choice is remembered.

  On first launch the game language is set to match the launcher
  (Chinese or English). You can change it later in Options -> Language.
  The first start also builds the asset index and takes longer
  (about 10-60 seconds), so please be patient.


----------------------------------------------------------------
2. PLAYER NAME AND OFFLINE UUID
----------------------------------------------------------------
  This portable build uses offline login; it does not contact Microsoft.

  * The launcher derives a stable offline UUID from the player name.
    The same name always produces the same UUID, so single-player worlds
    and server whitelists stay consistent.
  * Pick a name and keep it; changing the name produces a new UUID.
  * Run.bat (fallback script) has the name and UUID hard-coded (Player).
    To use another name, use Minecraft.exe, which derives the UUID for you.


----------------------------------------------------------------
3. MEMORY
----------------------------------------------------------------
  Pick the amount in Minecraft.exe; the setting is stored in launcher.ini.

  Guidelines:
    8 GB of system RAM      3 - 4 GB
    16 GB or more           4 - 6 GB
  Too little (1 GB) may stutter; too much takes memory away from the OS.


----------------------------------------------------------------
4. FOLDER LAYOUT
----------------------------------------------------------------
  Minecraft.exe        GUI launcher (recommended)
  Run.bat              Fallback / debug launcher (command line)
  launcher.ini         Saved player name, memory and language
  ReadMe!.txt          Chinese readme
  ReadMe (English).txt This English readme

  game\              Minecraft game directory
      saves\              worlds
      options.txt         video / controls / language settings
      resourcepacks\      resource packs
      screenshots\        screenshots
      mods\               Fabric mods (currently empty)

  assets\             game assets (sounds, languages, textures)
  libraries\          game and Fabric dependencies
  versions\{{MC}}\      client jar and version metadata
  runtime\jre\        bundled Java {{JAVA_MAJOR}} runtime
  natives\            Windows native libraries (LWJGL / SDL / OpenAL)
  logs\latest.log     log of the most recent run (check this first)


----------------------------------------------------------------
5. MULTIPLAYER
----------------------------------------------------------------
  * Single-player and LAN ("Open to LAN") work normally.
  * You can join offline-mode servers (no Mojang authentication).
  * Servers with online-mode=true will reject this client; that is an
    inherent limitation of offline login.
  * Minecraft Realms requires a genuine account and is not available here.


----------------------------------------------------------------
6. INSTALLING FABRIC MODS
----------------------------------------------------------------
  1) Download Fabric mods built for Minecraft {{MC}} (.jar files)
  2) Put them into game\mods\
  3) Most mods also need Fabric API built for {{MC}} - put it in mods\ too
  4) Restart the game

  Note: this package ships with no mods at all, including no performance
  mods, so you can build your own setup from a clean base.


----------------------------------------------------------------
7. FAQ
----------------------------------------------------------------
  Q: Double-click does nothing, or the window flashes and closes?
     A: Make sure you extracted the whole folder (do not copy just the exe),
        then check logs\latest.log for the error.

  Q: I get a graphics/renderer error.
     A: Minecraft {{MC}} uses Vulkan by default. Update your GPU driver, or
        switch the graphics API to OpenGL in Options -> Video Settings.

  Q: The launcher says the game is already running.
     A: Another launcher or game instance is still open. Check the taskbar
        or end Minecraft.exe / javaw.exe in Task Manager.

  Q: Antivirus flags the launcher.
     A: It is a small locally compiled executable without a code-signing
        certificate, which sometimes triggers false positives. Add the
        folder to your trusted list, or start the game with Run.bat.

  Q: Can the folder be in a path with spaces or non-ASCII characters?
     A: Yes, the launcher handles it. Keep the path reasonably short to
        stay under the Windows 260-character path limit.

  Q: Do my worlds survive moving to another PC?
     A: Yes. Copy the whole folder; worlds live in game\saves.

  Q: The log shows 401, "Failed to fetch user properties" or Realms errors.
     A: Normal for offline login. They do not affect single-player or LAN.

  Q: The log says "Mappings not present!".
     A: Normal Fabric message on {{MC}}; it does not affect the game or mods.

  Q: An accessibility onboarding screen appears on the first launch.
     A: That is the vanilla first-run prompt - click "Continue" / "继续".

  Q: The launcher is in English but I want Chinese.
     A: Click "中文" in the bottom-right corner. The choice is saved.

  Q: The launcher is in Chinese but I want English.
     A: Click "English" in the bottom-right corner. The choice is saved.


----------------------------------------------------------------
8. TECHNICAL DETAILS
----------------------------------------------------------------
  The launch command is equivalent to:

    runtime\jre\bin\javaw.exe
      -XX:StackShadowPages=32
      --enable-native-access=ALL-UNNAMED
      --add-exports java.base/jdk.internal.misc=ALL-UNNAMED
      -Xmx4G
      -Djava.library.path=natives\java
      -cp "libraries\...;versions\{{MC}}\{{MC}}.jar"
      net.fabricmc.loader.impl.launch.knot.KnotClient
      --username <name> --version {{VERSION_NAME}}
      --gameDir game --assetsDir assets --assetIndex {{ASSET_INDEX}}
      --uuid <offline UUID> --accessToken 0 ...

  See Run.bat for the full, readable parameter list.


----------------------------------------------------------------
9. BUILD INFO
----------------------------------------------------------------
  Build date       {{BUILD_DATE}}
  Game files       Mojang official release (downloaded from piston-meta)
  Mod loader       Fabric Loader {{FABRIC}} (from https://meta.fabricmc.net)
  Asset index      assets index {{ASSET_INDEX}}
  Java runtime     Temurin {{JAVA_VER}} JRE (x64)
  Launcher         {{LAUNCHER}}, bilingual (auto-detect system language)

  Disclaimer: this portable build is intended for personal use,
  offline single-player and playing with friends.
  Please support the real game: https://www.minecraft.net
================================================================

----------------------------------------------------------------
GitHub repository:
  https://github.com/ChathamHung/MinecraftPortable
----------------------------------------------------------------
