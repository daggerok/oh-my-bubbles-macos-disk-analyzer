# Works from any folder: make -C <repo> run
ROOT := $(patsubst %/,%,$(dir $(abspath $(lastword $(MAKEFILE_LIST)))))

.PHONY: build test app install run smoke uninstall clean

build:
	cd "$(ROOT)" && swift build

test:
	cd "$(ROOT)" && swift test

app:
	"$(ROOT)/scripts/bundle.sh"

install: app
	"$(ROOT)/scripts/install.sh"

run: install
	"$(ROOT)/scripts/ohmybubble"

smoke:
	"$(ROOT)/scripts/smoke.sh"

uninstall:
	rm -rf "$(HOME)/Applications/Oh my Bubble.app"
	rm -f "$(HOME)/.local/bin/ohmybubble"

clean:
	rm -rf "$(ROOT)/.build" "$(ROOT)/dist"
