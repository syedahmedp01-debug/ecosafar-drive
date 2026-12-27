#!/bin/bash
# Copies what EcoSafar Drive and the Admin app must have in common: the brand images, the fonts and
# the BMS protocol. The Admin app has its own look (admin/lib/core, admin/lib/ui), so a redesign of
# the driver app does not change it. Run from the repository root.
set -e
mkdir -p admin/assets admin/lib/bms
cp lib/core/qr.dart admin/lib/core/           # QR codes, for the battery passport
cp lib/bms/jk_protocol.dart admin/lib/bms/   # BMS settings, limits and cell data, same as the car's app
rm -rf admin/assets/brand admin/assets/fonts
cp -r assets/brand assets/fonts admin/assets/
cp admin/brand/assets/*.png admin/assets/brand/   # the Admin app has its own logo (admin/brand/make_logo.js)
echo "admin app synced"
