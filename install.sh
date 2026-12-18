#!/bin/sh
set -eu
umask 022

source_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
destination=
interval=5
set_interval=0

usage() {
    printf '%s\n' 'Usage: sh install.sh [--interval 1|2|3|4|5|6|10|12|15|20|30|60] [--destdir /path]'
}

while [ "$#" -gt 0 ]; do
    case "$1" in
        --interval)
            [ "$#" -ge 2 ] || { usage >&2; exit 2; }
            interval=$2
            set_interval=1
            shift 2
            ;;
        --destdir)
            [ "$#" -ge 2 ] || { usage >&2; exit 2; }
            destination=$2
            case "$destination" in /*) ;; *) usage >&2; exit 2 ;; esac
            destination=${destination%/}
            [ -n "$destination" ] || { usage >&2; exit 2; }
            shift 2
            ;;
        --help|-h) usage; exit 0 ;;
        *) usage >&2; exit 2 ;;
    esac
done

case "$interval" in
    1) minute='*' ;;
    2|3|4|5|6|10|12|15|20|30) minute="*/$interval" ;;
    60) minute=0 ;;
    *) usage >&2; exit 2 ;;
esac

install_dependencies() {
    set --
    command -v xray >/dev/null 2>&1 || set -- "$@" xray-core
    command -v curl >/dev/null 2>&1 || set -- "$@" curl
    command -v jq >/dev/null 2>&1 || set -- "$@" jq
    command -v flock >/dev/null 2>&1 || set -- "$@" flock
    [ -s /etc/ssl/certs/ca-certificates.crt ] || set -- "$@" ca-bundle
    [ "$#" -gt 0 ] || return 0

    if command -v apk >/dev/null 2>&1; then
        apk add "$@"
    elif command -v opkg >/dev/null 2>&1; then
        opkg update
        opkg install "$@"
    else
        echo 'No supported package manager (apk or opkg).' >&2
        exit 1
    fi
}

if [ -z "$destination" ]; then
    if [ "$(id -u)" != 0 ] || [ ! -r /etc/openwrt_release ]; then
        echo 'Run this installer as root on OpenWrt.' >&2
        exit 1
    fi
    if [ ! -d /www/luci-static/resources ] || [ ! -x /etc/init.d/rpcd ] ||
        [ ! -x /etc/init.d/cron ]; then
        echo 'LuCI, rpcd and cron must be installed first.' >&2
        exit 1
    fi
    install_dependencies
fi

install_file() {
    target=$destination$2
    parent=$(dirname "$target")
    mkdir -p "$parent"
    temporary=$(mktemp "$parent/.xray-checker.XXXXXX")
    if ! cp "$1" "$temporary" || ! chmod "$3" "$temporary" || ! mv -f "$temporary" "$target"; then
        rm -f "$temporary"
        return 1
    fi
}

for file in config.jq vless.jq xray-config.jq; do
    install_file "$source_dir/bin/$file" "/usr/lib/xray-checker/$file" 644
done
install_file "$source_dir/bin/xray-checker" /usr/lib/xray-checker/xray-checker 755
install_file "$source_dir/install-latest.sh" /usr/lib/xray-checker/install-latest.sh 755
mkdir -p "$destination/usr/bin"
ln -sfn ../lib/xray-checker/xray-checker "$destination/usr/bin/xray-checker"

mkdir -p "$destination/etc/xray-checker"
chmod 700 "$destination/etc/xray-checker"
if [ ! -e "$destination/etc/xray-checker/config.conf" ] &&
    [ ! -e "$destination/etc/xray-checker/config.json" ]; then
    install_file "$source_dir/config.example.conf" /etc/xray-checker/config.conf 600
fi

install_file "$source_dir/root/usr/libexec/rpcd/xray-checker" /usr/libexec/rpcd/xray-checker 755
for path in usr/share/luci/menu.d/luci-app-xray-checker.json \
    usr/share/rpcd/acl.d/luci-app-xray-checker.json \
    www/luci-static/resources/view/status/xray-checker.js; do
    install_file "$source_dir/root/$path" "/$path" 644
done

mkdir -p "$destination/etc/crontabs"
crontab=$destination/etc/crontabs/root
marker='# xray-checker managed'
if [ "$set_interval" -eq 1 ] || ! grep -Fq "$marker" "$crontab" 2>/dev/null; then
    temporary=$(mktemp "$destination/etc/crontabs/.xray-checker.XXXXXX")
    if [ -f "$crontab" ]; then
        awk -v marker="$marker" 'index($0, marker) == 0' "$crontab" >"$temporary"
    fi
    printf '%s * * * * /usr/bin/xray-checker --run %s\n' "$minute" "$marker" >>"$temporary"
    chmod 600 "$temporary"
    mv -f "$temporary" "$crontab"
fi

if [ -z "$destination" ]; then
    rm -f /tmp/luci-indexcache*
    /etc/init.d/rpcd restart
    /etc/init.d/cron enable
    /etc/init.d/cron restart
fi

install_file "$source_dir/bin/VERSION" /usr/lib/xray-checker/VERSION 644
printf '%s\n' "Xray Checker $(cat "$source_dir/bin/VERSION") installed." \
    'Configure /etc/xray-checker/config.conf, then run xray-checker --validate and xray-checker --run.'
