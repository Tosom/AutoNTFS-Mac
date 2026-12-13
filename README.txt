AutoNTFS Mac — Universal Package (Apple Silicon + Intel)
========================================================

Configured target: Universal (Apple Silicon + Intel x86_64)
External drives only: Yes
Safe ntfsfix repair: Enabled
Ignore Windows hibernation file: Disabled
Visible in Finder and Desktop: Yes
macOS notifications: Enabled
Optional menu bar icon: Included (/Applications/AutoNTFS.app)
Excluded volumes: BOOTCAMP, Windows

HOW TO INSTALL (ONE-TIME SETUP PER MAC)
---------------------------------------
1. Unzip this package on your Mac.
2. If macOS blocks the script when double-clicking (Gatekeeper), open Terminal
   inside the extracted folder and run:

     xattr -dr com.apple.quarantine . && chmod +x *.command && ./Instalar-AutoNTFS.command

   (Or Right-click Instalar-AutoNTFS.command -> Open).

3. At the end of the installer:
   - Press Enter when asked to open "Full Disk Access" and Finder: both windows
     will open with "bash" and "ntfs-3g" selected so you can drag them into the
     Full Disk Access list and enable them.
   - On Intel Macs: if this is your first time using macFUSE, go to
     System Settings -> Privacy & Security -> click "Allow" next to
     Benjamin Fleischer and restart your Mac once.

4. On Apple Silicon Macs (M1-M4):
   - If this is your first time using macFUSE, shut down your Mac, hold the power
     button until "Options" appears, go to Utilities -> Startup Security Utility
     -> Reduced Security -> check "Allow user management of kernel extensions
     from identified developers".
   - Restart and approve Benjamin Fleischer in Privacy & Security if prompted.
   - Make sure to complete the Full Disk Access step (bash + ntfs-3g).

5. RESTART & USAGE:
   - Once all steps are complete, RESTART your Mac so macFUSE and permissions
     take effect.
   - Whenever you plug in an NTFS drive, wait a few seconds (2-5 s): macOS
     mounts it read-only first, and AutoNTFS automatically remounts it with
     full read/write support (a notification will appear when ready).

After that, you do NOT need to open any app manually.

UNINSTALL
---------
Run Desinstalar-AutoNTFS.command at any time to remove the background service
and restore standard macOS behavior.
