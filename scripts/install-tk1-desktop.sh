#!/bin/bash
# Run inside the armhf rootfs. On NVIDIA, run after the L4T overlay.
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive
case "${1:?expected nvidia or mainline}" in
  nvidia)
    apt-get update
    drivers=(xserver-xorg-video-fbdev xserver-xorg-input-evdev xserver-xorg-legacy)
    ;;
  mainline)
    drivers=(xserver-xorg-video-nouveau xserver-xorg-input-libinput libpam-systemd)
    ;;
  *) exit 2 ;;
esac
apt-get install -y --no-install-recommends \
  "${drivers[@]}" xserver-xorg-core xinit xauth x11-xserver-utils dbus-x11 fonts-dejavu-core \
  xfce4-session xfwm4 xfce4-panel xfdesktop4 xfce4-settings thunar xfce4-terminal

if [[ $1 == nvidia ]]; then
  # L4T 21.8 rejects Bookworm's Xorg video ABI 25.2. The BSP can also
  # relink xorg.conf and libglx.so on boot. Use the board config directly
  # and keep the legacy GLX module out of the framebuffer session.
  install -d /etc/X11/xorg.conf.d
  rm -f /etc/X11/xorg.conf.d/20-nvidia.conf
  cat > /etc/X11/xorg.conf.jetson-tk1 <<'XORG'
Section "Module"
  Disable "glx"
EndSection

Section "Device"
  Identifier "TK1 HDMI"
  Driver "fbdev"
  Option "fbdev" "/dev/fb1"
EndSection

Section "Screen"
  Identifier "HDMI"
  Device "TK1 HDMI"
  DefaultDepth 24
  SubSection "Display"
    Depth 24
    Modes "1280x720"
  EndSubSection
EndSection
XORG
  ln -sfn xorg.conf.jetson-tk1 /etc/X11/xorg.conf

  # Tegra's legacy framebuffer needs privileged VT and input access.
  cat > /etc/X11/Xwrapper.config <<'WRAPPER'
allowed_users=console
needs_root_rights=yes
WRAPPER
fi

cat > /home/debian/.xinitrc <<'SESSION'
#!/bin/sh
exec dbus-run-session -- startxfce4
SESSION
chown debian:debian /home/debian/.xinitrc
chmod 0755 /home/debian/.xinitrc
for tool in Xorg startx startxfce4 dbus-run-session xfce4-session xfwm4; do
  command -v "$tool" >/dev/null
done
if [[ $1 == nvidia ]]; then
  test -u /usr/lib/xorg/Xorg.wrap
  test -s /usr/lib/xorg/modules/drivers/fbdev_drv.so
  test -s /usr/lib/xorg/modules/input/evdev_drv.so
else
  test -s /usr/lib/xorg/modules/drivers/nouveau_drv.so
  test -s /usr/lib/xorg/modules/input/libinput_drv.so
fi
apt-get clean
rm -rf /var/lib/apt/lists/*
