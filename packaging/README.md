# Release packaging

The release build produces two x86-64 artifacts:

- `Scrabble3D-<version>-Windows-x64-Setup.exe`: an Inno Setup installer with Qt, QML modules and the Schannel TLS backend.
- `Scrabble3D-<version>-Linux-x86_64.AppImage`: an AppImage with Qt, QML modules and Qt Quick 3D.

The version is read from `version.h`. Both artifacts have a `.sha256` sidecar file. `LICENSE`, `README.md` and a generated `SOURCE.txt` are included; `SOURCE.txt` identifies the source repository and exact commit used by CI. The Linux job also uploads a `*-deploy.log` file with linuxdeploy's dependency diagnostics.

## Pinned tools

CI uses Qt 6.10.2 and aqtinstall 3.3.0, with the `qtquick3d`, `qtshadertools` and `qtquicktimeline` modules on both platforms. The Windows job uses MSVC 2022 x64 and Inno Setup 7.1.1. The Linux job uses Ubuntu 22.04 as its build baseline.

The AppImage tools and the type2 runtime use `continuous` download URLs, but their SHA-256 hashes are pinned in `packaging/linux/build-appimage.sh`. The runtime is passed explicitly with `--runtime-file`, so appimagetool does not download an unverified copy. A hash mismatch stops the build. Review a new tool version before updating its URL and hash. Inno Setup uses an immutable release tag and a pinned hash in `packaging/windows/build-installer.ps1`.

## Build the AppImage locally

Install Git, a C++17 compiler, qmake, curl, patchelf, linuxdeploy's runtime dependencies and Xvfb. Set `QT_ROOT` to a Qt `gcc_64` prefix containing Qt Quick 3D, Shader Tools and Quick Timeline, then run:

```sh
export QT_ROOT=/path/to/Qt/6.10.2/gcc_64
export OUTPUT_DIR=/tmp/scrabble3d-artifacts
export SMOKE_TEST=1
bash packaging/linux/build-appimage.sh
```

The script builds out of source in a temporary directory, downloads and verifies the packaging tools, creates the AppImage and writes its checksum. Set `TOOLS_DIR` to reuse previously downloaded tool images; their hashes are still verified. The smoke test starts the AppImage for 20 seconds with isolated settings and without external Qt library or QML import paths. It uses Xvfb when available, otherwise the current `DISPLAY`.

An AppImage built on a newer workstation is only a local test artifact. Use the Ubuntu 22.04 CI job for the distribution baseline.

## Build the Windows installer locally

Install Git and Qt 6.10.2 for `win64_msvc2022_64` with the `qtquick3d`, `qtshadertools` and `qtquicktimeline` modules. Start an **x64 Native Tools Command Prompt for Visual Studio 2022**, then run:

```bat
set QT_ROOT=C:\Qt\6.10.2\msvc2022_64
set SMOKE_TEST=1
powershell -NoLogo -ExecutionPolicy Bypass -File packaging\windows\build-installer.ps1 -OutputDir C:\temp\scrabble3d-artifacts
```

The script forces a release qmake/nmake build, stages the executable, invokes `windeployqt --qmldir`, removes the OpenSSL backend, requires the Schannel backend and checks the Quick3D/Shader Tools/Quick Timeline DLLs. It downloads and verifies Inno Setup, compiles `Scrabble3D.iss` and optionally performs a silent installation test.

## Run the CI workflow

After pushing the release branch with explicit authorization:

1. Open **Actions** in the GitHub repository.
2. Select **Build release artifacts**.
3. Choose **Run workflow**.
4. Download the `Scrabble3D-Windows-x64` and `Scrabble3D-Linux-x86_64` artifacts after both jobs pass.

The workflow is manual-only. It does not create tags, publish a GitHub release or modify the project's update configuration.

## Verify artifacts

On Linux:

```sh
sha256sum -c Scrabble3D-4.0.14-Linux-x86_64.AppImage.sha256
```

On Windows, compare the sidecar value with:

```powershell
(Get-FileHash .\Scrabble3D-4.0.14-Windows-x64-Setup.exe -Algorithm SHA256).Hash
```

Before public distribution, also perform manual GUI tests on clean Windows and Linux machines, including 2D/3D play, save/load and an HTTPS download. CI checks packaging and startup, not every end-user workflow.

## Pre-publication checklist

- Resolve the compiler warning in `move::getPosition()` (`move.cpp:426-448`): an invalid dimension with placed letters can return an uninitialized `aResult`.
- No code-signing identity is configured. Windows SmartScreen and unsigned AppImage warnings are expected until signing is added.
- Compare the new Inno Setup `AppId` with any previously distributed installer. A different ID can cause side-by-side installations instead of an upgrade.
- Review Qt/LGPL obligations and third-party asset licenses, including the Noun Project icons mentioned in `README.md`. Keep the GPLv3 license and exact source information with the artifacts.
- The in-app update notification uses the static itch.io link in `version.h`; it does not download application binaries. Publishing a GitHub release alone does not update that notification or the remote `Scrabble3D.conf`.
- Confirm that the Schannel backend can establish HTTPS connections on a clean Windows machine. SSL errors must not be ignored.
