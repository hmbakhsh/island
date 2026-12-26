# just install     build Island.app into ~/Applications, link `island` and `notch`, start at login
# just uninstall   undo all of that (keeps your history in ~/.local/state/notch)
# just run         run a debug build in the foreground
# Releases: ./release.sh X.Y.Z (CI builds it; see install.sh for installing one)

default:
    @just --list

build:
    swift build -c release

# Source builds are versioned dev-…, so they never update themselves from releases.
app:
    VERSION="dev-$(git describe --tags --always --dirty)" ./scripts/build.sh

install: app
    FROM=build/Island.app ./install.sh

uninstall:
    ./install.sh --uninstall

run:
    swift run Island

# Redraw docs/images from invented data (needs a Chromium browser and cwebp)
screenshots:
    ./scripts/screenshots.sh

clean:
    rm -rf .build build
