#!/bin/bash
# Vitrine Build Script
# Usage: ./build.sh /path/to/Spotify.ipa

set -e

echo "=== Vitrine Build ==="

# Check arguments
if [ -z "$1" ]; then
    echo "Usage: $0 /path/to/Spotify.ipa"
    exit 1
fi

# Setup PATH
export PATH="$HOME/.local/bin:$PATH"

# Copy IPA
cp "$1" ipa/Spotify_9.1.78.ipa
echo "✓ IPA copied"

# Build
cd /Users/moh/vitrine
make release
echo "✓ Build complete: out/vitrine-*.ipa"
