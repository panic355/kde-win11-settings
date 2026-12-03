# System-wide install, used by distro packages (packaging/arch/PKGBUILD):
#   make install DESTDIR=/tmp/pkg PREFIX=/usr
# For a personal install in your home folder use ./install.sh instead.
PREFIX  ?= /usr
DESTDIR ?=
APPDIR  := $(PREFIX)/share/kde-win11-settings
APP     := org.qt-project.kde-win11-settings

.PHONY: install check

install:
	install -d $(DESTDIR)$(APPDIR) $(DESTDIR)$(PREFIX)/bin
	cp -r --no-preserve=ownership main.qml Theme.qml Shell.qml Desktop.qml components pages icons bridge helpers $(DESTDIR)$(APPDIR)/
	install -m 755 kde-win11-settings $(DESTDIR)$(APPDIR)/kde-win11-settings
	find $(DESTDIR)$(APPDIR) -name __pycache__ -prune -exec rm -rf {} +
	rm -f $(DESTDIR)$(APPDIR)/bridge/kde-win11-settings-controller.service $(DESTDIR)$(APPDIR)/icons/make_icon.py
	find $(DESTDIR)$(APPDIR) -type d -exec chmod 755 {} +
	find $(DESTDIR)$(APPDIR) -type f ! -name kde-win11-settings -exec chmod 644 {} +
	ln -sf ../share/kde-win11-settings/kde-win11-settings $(DESTDIR)$(PREFIX)/bin/kde-win11-settings
	install -Dm 644 icons/$(APP).svg $(DESTDIR)$(PREFIX)/share/icons/hicolor/scalable/apps/$(APP).svg
	install -Dm 644 packaging/$(APP).desktop $(DESTDIR)$(PREFIX)/share/applications/$(APP).desktop
	install -d $(DESTDIR)$(PREFIX)/share/plasma/wallpapers/org.kde.win11settings.video
	cp -r --no-preserve=ownership wallpaper-plugin/. $(DESTDIR)$(PREFIX)/share/plasma/wallpapers/org.kde.win11settings.video/
	install -d $(DESTDIR)$(PREFIX)/lib/systemd/user
	sed 's|@APPDIR@|$(APPDIR)|' bridge/kde-win11-settings-controller.service > $(DESTDIR)$(PREFIX)/lib/systemd/user/kde-win11-settings-controller.service
	chmod 644 $(DESTDIR)$(PREFIX)/lib/systemd/user/kde-win11-settings-controller.service

check:
	tests/run.sh
