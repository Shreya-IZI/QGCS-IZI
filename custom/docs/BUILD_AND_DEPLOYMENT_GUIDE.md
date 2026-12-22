# IZI GCS — Build, Packaging & Deployment Guide

**Document ID:** IZI-GCS-BLD-001  
**Version:** 1.0.0  
**Toolchain:** CMake, Ninja, Qt 6.11.1, GStreamer 1.28.4, MSVC 2022 (Windows), GCC/Docker Ubuntu 22.04 (Linux)  
**Organization:** IZI Venture Private Limited  
**Date:** 2026-12-15  

---

## 1. Repository & Custom Build Integration

IZI GCS builds directly from the QGroundControl repository with the `custom/` overlay enabled via [CMakeLists.txt](file:///home/izi-system/Shreya/QGCS/qgroundcontrol/CMakeLists.txt) and [custom/CMakeLists.txt](file:///home/izi-system/Shreya/QGCS/qgroundcontrol/custom/CMakeLists.txt).

### Build Variants
- **Standard / Chandipur Build:** Produces `IZI_GCS.exe` (Windows) or `QGroundControl-x86_64.AppImage` (Linux).
- **Tethered Build (`IZI_PRODUCT_TETHERED`):** Enables `custom/src/tether/` (`SafeTManager`, `TetherPlugin`) and tether CSV logging columns.

---

## 2. Linux Build & Packaging (Ubuntu 22.04 Docker)

The recommended reproducible Linux build uses the project's Ubuntu 22.04 Docker environment so the resulting AppImage runs on Ubuntu 22.04+ and Getac Linux units without `GLIBC` mismatches:

```bash
cd /home/izi-system/Shreya/QGCS/qgroundcontrol
BUILD_DIR=/home/izi-system/Shreya/QGCS/qgroundcontrol/build-ubuntu2204 ./deploy/docker/run-docker.sh ubuntu-2204
```

### Outputs
- **AppImage:** `build-ubuntu2204/QGroundControl-x86_64.AppImage`
- **Debian Package:** `build-ubuntu2204/qgroundcontrol_*_amd64.deb`

### Running Locally
```bash
./build-ubuntu2204/QGroundControl-x86_64.AppImage
```

---

## 3. Windows Build & Packaging (Getac x64 / ARM64)

Windows installers are built automatically via GitHub Actions ([.github/workflows/windows.yml](file:///home/izi-system/Shreya/QGCS/qgroundcontrol/.github/workflows/windows.yml) and `custom-build.yml`) using MSVC 2022 + Qt 6.11.1 + GStreamer + NSIS:

- **Intel / AMD64 Getac Laptops & Tablets:** `IZI_GCS-Chandipur-installer-Intel-x64.exe` (or `IZI_GCS-Tethered-installer-AMD64.exe` for tethered builds)
- **ARM64 Windows Tablets:** `IZI_GCS-Chandipur-installer-ARM64-Native.exe`

### Windows Installation Verification
The CI pipeline installs the generated `.exe` silently to a temporary directory and verifies:
1. `<install_dir>\bin\IZI_GCS.exe` exists and launches cleanly.
2. All required Qt 6, QML, and GStreamer DLLs/plugins are bundled.
3. No Qt Creator or external SDK installation is required on the target Getac machine.

---

## 4. Developer Lint & Test Commands (`just`)

```bash
just configure          # CMake configure (pulls submodules if needed)
just build              # Incremental build
just test               # Run CTest suite (Unit|Integration)
just lint               # Pre-commit checks (clang-format, qmllint, ruff, etc.)
just check              # Combined lint + test gate
```

---

## 5. Field Deployment Checklist (Getac Unit)

1. Copy the latest Windows `.exe` installer (or Linux `.AppImage`) to the Getac unit.
2. Install / mark executable (`chmod +x QGroundControl-x86_64.AppImage` on Linux).
3. Copy pre-cached offline map packages (`.qct`/`.db`/`.tif`) to the local storage folder and import via **Settings → Offline Maps**.
4. Configure static Ethernet LAN IP (if using pMDDL/Gremsy VIO/UDP LAN output) and verify Windows/Linux firewall allows UDP ports `14550`, `14551`, `5600`, `14445`, and RTSP `554`.
5. Launch `IZI_GCS` and run a quick bench check against the Acceptance Test Plan (`ACCEPTANCE_TEST_PLAN.md`).
