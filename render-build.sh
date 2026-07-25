#!/usr/bin/env bash
set -e

# Install Flutter SDK if not already cached from a previous build
if [ ! -d "flutter" ]; then
  git clone https://github.com/flutter/flutter.git -b stable --depth 1
fi
export PATH="$PATH:`pwd`/flutter/bin"

flutter --version

# Generate the web/ platform folder if it's missing from the repo
if [ ! -d "web" ]; then
  echo "web/ folder not found — running flutter create to scaffold it"
  flutter create . --platforms=web
fi

flutter pub get
flutter build web --release
