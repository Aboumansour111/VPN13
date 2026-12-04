# VPN13 logo and Android launcher icon

The logo is a woven «شمسه» — two interlaced squares forming an eight-point
star in gold strapwork on deep teal — around a Persian-arch portal with a
keyhole (a secure gateway). It is authored as vector geometry:

- `assets/icon/source/*.py` generate every file (Python 3 + `shapely`, `cairosvg`, `Pillow`).
- `assets/icon/source/vpn13_logo_master.svg` — full-bleed master; `vpn13_mark*.svg` — transparent mark (dark / light theme gold).
- `assets/icon/vpn13_icon_1024.png` — 1024 px master raster.
- `assets/icon/vpn13_mark.png`, `vpn13_mark_light.png` — in-app mark (header, login, splash).

Android resources are committed directly under `android/app/src/main/res`:

- `mipmap-anydpi-v26/ic_launcher.xml`, `ic_launcher_round.xml` — adaptive icon (background + foreground + vector monochrome layer for Android 13 themed icons).
- `drawable-*/ic_launcher_foreground.png`, `ic_launcher_background.png` — adaptive layers (mark inside the 66 dp safe zone).
- `drawable/ic_launcher_monochrome.xml` — themed-icon layer (vector).
- `mipmap-*/ic_launcher.png`, `ic_launcher_round.png` — legacy icons for Android 6–7.1.
- `drawable/ic_stat_vpn13.xml` — white status-bar glyph for the VPN notification.
- `drawable-*/splash_mark.png` — mark on the native launch screen.

To regenerate after editing the geometry, adjust the paths at the top of
`build_assets.py` and run it. The `flutter_launcher_icons` config in
`pubspec.yaml` points at the same artwork but CI no longer runs it, so the
committed resources (including the vector monochrome layer) are what ships.
