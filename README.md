# Game Monitor for Acer PredatorSense

A lightweight Windows tray app built for Acer Predator laptops that use PredatorSense. It can switch CoolBoost, GPU presets, and keyboard lighting when your selected games start and exit. The monitoring panel shows CPU and NVIDIA GPU load while you play. The panel shows GPU temperature and the session's minimum and maximum. It uses a standalone window, so use borderless mode if exclusive fullscreen covers it.

## Install

Clone the repository and run `.Install.ps1` in Windows PowerShell. The installer builds the WinForms app with Windows' .NET Framework compiler and adds a per-user Startup shortcut. The GPU readings require `nvidia-smi` from the NVIDIA driver.

Right-click the tray icon, choose **Manage games**, and add the actual game executables. Press **Ctrl + Alt + F10** while a listed game is in the foreground. The app samples hardware only while a listed game is running.

## Optional Acer settings

Run `.Install.ps1 -Acer` on a fresh install to enable PredatorSense automation. Tested on a Predator Helios 300 PH315-52 with PredatorSense v3. Other Acer versions are unverified. The monitor works independently of Acer hardware.

Setup reads the registered Acer app and queries its controls once. It keeps detected lighting profiles and available GPU preset controls in small local files. **Game settings** uses that cache. If you add an Acer lighting profile, exit Game Monitor, close your games, run `Watch.ps1 -Discover` in the install folder, and reopen Game Monitor. Run discovery with the preferred idle lighting profile selected.

The watcher opens PredatorSense as needed and asks Acer's own controls to apply your selected settings. When the last game exits it selects Normal, turns CoolBoost off, and restores the lighting profile captured during setup. Extreme requires a supported GPU, AC power, and enough battery charge. CoolBoost requires Auto fan mode. Fan RPM and CPU temperature are currently unavailable.

## Remove

Close any listed games and wait for the watcher to restore the idle settings. Exit the tray app, delete **Game Monitor Community** from your Startup folder, and remove the **PredatorSense Game Watcher** task if you installed the Acer option. App files and preferences are in `%LOCALAPPDATA%\Game Monitor Community`.

MIT licensed. Independent of Acer and NVIDIA.
