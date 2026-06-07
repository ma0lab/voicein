.PHONY: build deploy clean

APP_NAME = VoiceIn
APP_BUNDLE = dist/VoiceIn.app
INSTALL_PATH = /Applications/VoiceIn.app

build:
	bash scripts/build.sh

deploy: build
	@echo "Installing $(APP_NAME)..."
	rm -rf $(INSTALL_PATH)
	cp -r $(APP_BUNDLE) $(INSTALL_PATH)
	@echo "Installed to $(INSTALL_PATH)"
	open $(INSTALL_PATH)

clean:
	swift package clean
	rm -rf dist/
