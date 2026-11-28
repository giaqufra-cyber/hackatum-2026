# App icon and splash

All artwork is one scene: the real in-app tree model (Aesculus, tree id 18, spring look,
no weather, no blossoms) in front of a hazy low-poly Munich skyline (Olympiaturm,
Frauenkirche) on a warm sky gradient.

- `make_icon_models.py` builds plain tree models from the backend's `stylize.py`
  (turns off blossoms and ground flowers; the backend itself is unchanged).
- `skyline_wide.svg` is the background skyline layer (wide, with built-in fade).
- `render_scene.html` lays out sky, skyline and the model in `<model-viewer>`.
  The scene uses 1024×1024 design units; `?w=&h=` set the canvas in px, `?s=` the zoom,
  `?cx=&cy=` the design point at the canvas centre.

| Output | Canvas | Query | Used for |
|---|---|---|---|
| `app_icon_1024.png` | 1024×1024 | `s=1.21&cx=512&cy=562` | iOS AppIcon, Android legacy `ic_launcher`, web icons, favicon |
| adaptive background | 1536×1536 | same | Android 8+ `mipmap-*/ic_launcher_background.png` (108 dp, 25% mask margin) |
| maskable | 1280×1280 | same | web `Icon-maskable-*` (80% safe zone) |
| portrait splash | 1440×3200 | `s=1.62&cx=512&cy=560` | Android `drawable-nodpi/splash.png`, iOS `LaunchImage`, `assets/splash/portrait.jpg`, `web/splash/portrait.jpg` |
| landscape splash | 2560×1440 | `s=1.72&cx=512&cy=560` | `assets/splash/landscape.jpg`, `web/splash/landscape.jpg` |

To re-create:

1. From `backend/`: `conda run -n hackatum2026 python ../frontend/assets/icon/make_icon_models.py <out_dir>`
   (the scene uses `plain_aesculus_18.glb`).
2. Copy `render_scene.html` and `skyline_wide.svg` into `<out_dir>`, serve it over HTTP and screenshot each canvas, e.g.
   `msedge --headless=new --enable-unsafe-swiftshader --use-angle=swiftshader --force-device-scale-factor=1 --virtual-time-budget=20000 --window-size=1024,1024 --screenshot=app_icon_1024.png "http://localhost:<port>/render_scene.html?w=1024&h=1024&s=1.21&cx=512&cy=562"`
3. Downscale / crop to the platform sizes (e.g. with ffmpeg, lanczos).

Note: the artwork uses Munich's landmarks only, not the official city emblem (Münchner
Kindl) or the "Landeshauptstadt München" logo, which need the city's permission.
