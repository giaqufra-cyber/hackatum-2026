# App icon, splash and login background

One scene everywhere: the low-poly tree from the logo artwork in front of the Munich sky
(sky gradient, warm sunlight, hazy skyline with Olympiaturm and Frauenkirche).

- `app_logo_source.webp`: logo artwork (tree on cream inside a rounded-square frame).
  The tree is cut out of it automatically.
- `render_background.html` + `skyline_wide.svg`: the sky background, rendered per canvas.
- `make_logo_assets.py`: cuts out the tree, renders each background with headless Edge
  and composites the tree on top.

All canvases share one layout in 1024×1024 design units (the background's coordinates);
each is a window onto it, set in `CANVASES`:

| Output | Canvas | Used for |
|---|---|---|
| `icon_1024` (also `app_icon_1024.png` here) | 1024×1024 | iOS AppIcon, Android legacy `ic_launcher`, web `Icon-192/512`, favicon |
| `adaptive_1536` | 1536×1536 | Android 8+ `mipmap-*/ic_launcher_background.png` (108 dp, 25% mask margin) |
| `maskable_1280` | 1280×1280 | web `Icon-maskable-*` (80% safe zone) |
| `splash_portrait` | 1440×3200 | Android `drawable-nodpi/splash.png`, iOS `LaunchImage` (cropped), `assets/splash/portrait.jpg`, `web/splash/portrait.jpg` |
| `splash_landscape` | 2560×1440 | `assets/splash/landscape.jpg` (splash and wide login), `web/splash/landscape.jpg` |
| `login_portrait` | 1440×3200 | `assets/splash/login_portrait.jpg` (login page, tree lower on the screen) |

    conda run -n hackatum2026 python frontend/assets/icon/make_logo_assets.py <out_dir>

(needs numpy, ffmpeg and Microsoft Edge; set `EDGE` if Edge is not in the default place),
then downscale each output to the platform sizes (e.g. ffmpeg, lanczos; JPEG quality 3 for
the splash JPGs). The sky colour `#CFEBF7` is also set in `android/.../values/colors.xml`
(`splash_background`), the iOS `LaunchScreen.storyboard`, `web/index.html`,
`web/manifest.json` and `lib/widgets/splash.dart`.

The artwork uses Munich's landmarks only, not the official city emblem (Münchner Kindl) or
the "Landeshauptstadt München" logo, which need the city's permission.
