# Vitrine Build Guide

## Prerequisites

```bash
# Install dependencies
brew install make ldid dpkg zsign libimobiledevice
curl -LsSf https://astral.sh/uv/install.sh | sh
export PATH="$HOME/.local/bin:$PATH"
uv tool install 'cyan @ git+https://github.com/asdfzxcvbn/pyzule-rw'

# Install Theos
git clone --depth=1 https://theos.dev ~/theos
```

## Build Steps

1. Place decrypted Spotify IPA in `ipa/` folder:
   ```bash
   cp /path/to/Spotify.ipa ipa/Spotify_9.1.78.ipa
   ```

2. Build:
   ```bash
   cd /Users/moh/vitrine
   export PATH="$HOME/.local/bin:$PATH"
   make release
   ```

3. Output: `out/vitrine-X.Y.Z.ipa`

## Sign with Signulous

Upload `out/vitrine-X.Y.Z.ipa` to Signulous, download signed IPA, install on iPhone.

## Notes

- Supported Spotify versions: 9.1.78, 9.1.88, 9.1.90, 9.2.0, 9.2.2, 9.2.4
- First build extracts flags (~1 minute)
- Total build time: 3-5 minutes after dependencies installed
