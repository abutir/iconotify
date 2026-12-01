PREFIX ?= $(HOME)/.local/bin

.PHONY: build install package uninstall clean

build:
	swift build -c release

install: build
	mkdir -p "$(PREFIX)"
	install -m 755 .build/release/iconotify "$(PREFIX)/iconotify"
	"$(PREFIX)/iconotify" __install-app

package:
	scripts/package.sh

uninstall:
	rm -f "$(PREFIX)/iconotify"
	rm -rf "$(HOME)/Applications/Icon Notify.app" "$(HOME)/Applications/iconotify.app"

clean:
	swift package clean
	rm -rf dist
