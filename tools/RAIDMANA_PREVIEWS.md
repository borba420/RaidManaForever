# Raid Mana Forever development previews

On Windows, run from the repository root:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tools/render_raidmana_preview.ps1 -Mode main
powershell -NoProfile -ExecutionPolicy Bypass -File tools/render_raidmana_preview.ps1 -Mode options
powershell -NoProfile -ExecutionPolicy Bypass -File tools/render_raidmana_preview.ps1 -Mode roles
```

The Lua harness loads the actual addon against a small mocked roster and captures frame geometry and styles. The PowerShell renderer uses Windows System.Drawing to produce `output/raidmana-preview-<mode>.png` and matching JSON. It uses the existing Fengari runner and requires no additional package dependencies.

These are approximate development previews, not game screenshots: fonts and icons differ, UI scaling is not fully emulated, and they do not validate game restrictions or server-side chat. The tools and their outputs are excluded from addon packages.
