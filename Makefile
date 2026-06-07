.PHONY: build deploy clean

APP_NAME  = VoiceIn
APP_BUNDLE  = dist/VoiceIn.app
INSTALL_PATH = /Applications/VoiceIn.app
BUNDLE_ID  = com.maolab.VoiceIn

build:
	bash scripts/build.sh

deploy: build
	@echo "Installing $(APP_NAME)..."
	rm -rf $(INSTALL_PATH)
	cp -r $(APP_BUNDLE) $(INSTALL_PATH)
	@echo "Installed to $(INSTALL_PATH)"
	tccutil reset Accessibility $(BUNDLE_ID)
	-pkill -x $(APP_NAME)
	sleep 1
	open $(INSTALL_PATH)

clean:
	swift package clean
	rm -rf dist/
