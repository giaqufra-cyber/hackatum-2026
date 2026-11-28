# App icon and splash

`app_logo_source.webp` is the logo artwork: a low-poly tree on a cream background, as a
rounded-square icon with a baked-in frame and shadow.

`make_logo_assets.py` turns it into every icon and splash image. Platforms round icons
themselves, so it first rebuilds a full-bleed square (cream gradient sampled from the
artwork and extended everywhere, the inside of the rounded square laid on top with a soft
edge), then renders each canvas as the same scene at some zoom:

| Output | Canvas | Used for |
|---|---|---|
| `icon_1024` (also `app_icon_1024.png` here) | 1024×1024 | iOS AppIcon, Android legacy `ic_launcher`, web `Icon-192/512`, favicon |
| `adaptive_1536` | 1536×1536 | Android 8+ `mipmap-*/ic_launcher_background.png` (108 dp, 25% mask margin) |
| `maskable_1280` | 1280×1280 | web `Icon-maskable-*` (80% safe zone) |
| `splash_portrait` | 1440×3200 | Android `drawable-nodpi/splash.png`, iOS `LaunchImage` (cropped), `assets/splash/portrait.jpg`, `web/splash/portrait.jpg` |
| `splash_landscape` | 2560×1440 | `assets/splash/landscape.jpg`, `web/splash/landscape.jpg` |

    conda run -n hackatum2026 python frontend/assets/icon/make_logo_assets.py <out_dir>

then downscale each output to the platform sizes (e.g. ffmpeg, lanczos). The background
colour `#F3EFE3` is also set in `android/.../values/colors.xml` (`splash_background`), the
iOS `LaunchScreen.storyboard`, `web/index.html`, `web/manifest.json` and
`lib/widgets/splash.dart`.
