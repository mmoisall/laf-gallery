#!/usr/bin/env bash
# macOS에서 실행: 서명 없는 IPA를 만든다(클라우드 맥/맥미니용).
#
#   bash tool/make_ios_ipa.sh
#
# 결과: build/LAF-Gallery-unsigned.ipa
#   -> KravaSign 등에서 서명하거나, SideStore/SideInstaller로 그대로 설치.

set -euo pipefail

flutter pub get
flutter test
flutter build ios --release --no-codesign

rm -rf build/ipa
mkdir -p build/ipa/Payload
cp -R build/ios/iphoneos/Runner.app build/ipa/Payload/
( cd build/ipa && zip -qry ../LAF-Gallery-unsigned.ipa Payload )

echo "IPA: build/LAF-Gallery-unsigned.ipa"
ls -lh build/LAF-Gallery-unsigned.ipa
