#!/bin/bash
# Copies the shared design (colours, fonts, logo, widgets, charts) from EcoSafar Drive into the
# Admin app, so both apps always look the same. Run from the repository root.
set -e
mkdir -p admin/lib/core admin/lib/ui/widgets admin/assets
cp lib/core/theme.dart lib/core/format.dart admin/lib/core/
cp lib/ui/widgets/kit.dart lib/ui/widgets/charts.dart admin/lib/ui/widgets/
rm -rf admin/assets/brand admin/assets/fonts
cp -r assets/brand assets/fonts admin/assets/
echo "admin app synced"
