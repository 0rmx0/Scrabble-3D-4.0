# qscrabble

Scrabble3D is a Qt 6/QML Scrabble game with 2D and 3D boards.

Icons from https://thenounproject.com

## Install

- Windows: download the versioned `Scrabble3D-*-Windows-x64-Setup.exe` installer and run it.
- Linux: download the versioned `Scrabble3D-*-Linux-x86_64.AppImage`, make it executable with `chmod +x`, then run it. The AppImage includes the required Qt libraries.

## Build from source

Install Qt 6 with Qt Quick, QML and Qt Quick 3D, then run an out-of-source build:

```sh
mkdir -p /tmp/scrabble3d-build && cd /tmp/scrabble3d-build
qmake6 /path/to/QScrabble.pro
make -j2
```

The release automation pins Qt 6.10.2. See `packaging/README.md` for the Windows installer and Linux AppImage build instructions.
