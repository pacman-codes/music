# Deferred iOS installation blocker — 2026-11-29

User chose to postpone iPhone troubleshooting and focus on LAIN app development.

## Observed on Windows
- AltServer 1.8.04; iTunes 12.4.3.1; Apple Mobile Device Support 9.3.0.15; Bonjour 3.1.0.1; Apple Application Support x86 4.3.2.
- Get-Service listed Apple Mobile Device, Bonjour Service, and iPod Service as Running.
- Get-PnpDevice showed Apple Mobile Device USB Driver and Apple iPhone with status OK.
- Get-AppxPackage returned no Apple packages; classic uninstall list did not show iCloud.
- Restart-Service -DisplayName "Apple Mobile Device Service" failed (name not found).
- Restart-Service -Name "Apple Mobile Device" also failed despite the earlier listing; exact SCM identity unresolved.
- Restart-Service -Name "Bonjour Service" succeeded.

## When resumed
Inspect the exact service identity via Get-CimInstance Win32_Service; check current AltStore Windows installation prerequisites at https://faq.altstore.io/altstore-classic/how-to-install-altstore-windows. Update legacy iTunes and install compatible iCloud if required. Do not remove individual Apple components blindly. Verify iPhone trust, AltServer device discovery, and installation on device.

No further Windows actions requested now. iOS signing/install and device playback are not yet verified.
