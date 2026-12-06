# Works from any folder: make -C <repo> run
ROOT := $(patsubst %/,%,$(dir $(abspath $(lastword $(MAKEFILE_LIST)))))

.PHONY: build test app install run smoke memcheck icon uninstall clean

build:
	cd "$(ROOT)" && swift build

test:
	cd "$(ROOT)" && swift test

app:
	"$(ROOT)/scripts/bundle.sh"

install: app
	"$(ROOT)/scripts/install.sh"

run: install
	"$(ROOT)/scripts/oh-my-bubbles"

smoke:
	"$(ROOT)/scripts/smoke.sh"

# the app on a made-up big folder: fails when its memory peak or the time of a quit during a scan is over the limit
memcheck:
	"$(ROOT)/scripts/memcheck.sh"

# draws Resources/AppIcon.icns again (only after a change of scripts/make-icon.swift)
icon:
	"$(ROOT)/scripts/make-icon.sh"

uninstall:
	rm -rf "$(HOME)/Applications/Oh my Bubbles.app"
	rm -f "$(HOME)/.local/bin/oh-my-bubbles" "$(HOME)/.local/bin/ohmybubbles"

clean:
	rm -rf "$(ROOT)/.build" "$(ROOT)/dist"
