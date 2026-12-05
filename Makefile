# Works from any folder: make -C <repo> run
ROOT := $(patsubst %/,%,$(dir $(abspath $(lastword $(MAKEFILE_LIST)))))

.PHONY: build test app install run smoke icon uninstall clean

build:
	cd "$(ROOT)" && swift build

test:
	cd "$(ROOT)" && swift test

app:
	"$(ROOT)/scripts/bundle.sh"

install: app
	"$(ROOT)/scripts/install.sh"

run: install
	"$(ROOT)/scripts/ohmybubbles"

smoke:
	"$(ROOT)/scripts/smoke.sh"

# draws Resources/AppIcon.icns again (only after a change of scripts/make-icon.swift)
icon:
	"$(ROOT)/scripts/make-icon.sh"

uninstall:
	rm -rf "$(HOME)/Applications/Oh my Bubbles.app"
	rm -f "$(HOME)/.local/bin/ohmybubbles"
	rm -rf "$(HOME)/Applications/Oh my Bubble.app"
	rm -f "$(HOME)/.local/bin/ohmybubble"

clean:
	rm -rf "$(ROOT)/.build" "$(ROOT)/dist"
