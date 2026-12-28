# Omri's Repository

Personal jailbreak repository for Sileo / Zebra — Hebrew localizations, tweaks, and apps.

**Source:** https://korel2000.github.io/omrirepo/

## What's included

### Localization
Full Hebrew translation packs for various apps and tweaks.

### Tweaks / Apps
Ready-to-install tweaks and apps via Sileo (some are recommended to install through TrollStore).

## Add in Sileo
1. Sources → Edit → +  
2. Add: `https://korel2000.github.io/omrirepo/`  
3. Refresh

## Notes
- **Localization** packages replace language files (usually `en.lproj`) and do not create a separate Hebrew folder.
- Full apps packaged from IPA may crash if installed via Sileo — prefer **TrollStore** when available.
- After installing a translation: fully close the app / Respring if needed.

## Maintainer
Omri Guez · Korel2000

## Copyright
© Omri Guez. Do not upload his tweaks and translations to another repository without written permission. See [COPYRIGHT.md](COPYRIGHT.md).

## Repository layout
- `debs/` – rootless packages (older versions are in the git history)
- `debs-rootful/` – rootful packages
- `depictions/`, `icons/`, `banners/` – Sileo package pages and icons
- `tools/build_site.py` – completes the package index and builds the website
- `tools/catalog.py` – texts for the website, in Hebrew and English (optional for new packages)
- `tools/draw_icons.py` – draws icons for packages that have none

The package index and the website list are generated automatically on every push to `main`.

## License & credit

The source here is **source-available, not open source**. You may read it and
build it for your own personal use, but you may not redistribute, republish, or
repackage it, and the credit to **Omri Guez** must stay intact in the source
files and in each package. See [LICENSE](LICENSE) for the full terms.
