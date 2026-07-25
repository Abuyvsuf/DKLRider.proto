#!/usr/bin/env bash
set -e

# Install Flutter SDK if not already cached from a previous build
if [ ! -d "flutter" ]; then
  git clone https://github.com/flutter/flutter.git -b stable --depth 1
fi
export PATH="$PATH:`pwd`/flutter/bin"

flutter --version
flutter pub get
flutter build web --release
