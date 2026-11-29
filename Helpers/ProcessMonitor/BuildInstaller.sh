#!/bin/bash
# Builds a local installer as the current user. Only Installer.app requests administrator authorization.
set -euo pipefail
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
app=${1:?Pass Vitals.app}
output=${2:?Pass an output directory}
mode=${3:-install}
service=com.gd182.Vitals.ProcessMonitor
[[ "$mode" == install || "$mode" == remove ]] || exit 64
[[ -d "$app" && -d "$output" ]] || exit 66
codesign --verify --deep --strict "$app"
helper="$app/Contents/Library/HelperTools/VitalsProcessHelper"
[[ -x "$helper" ]] || exit 66
stage=$(mktemp -d "$output/staging.XXXXXX")
trap 'rm -rf "$stage"' EXIT
mkdir -p "$stage/root/Library/PrivilegedHelperTools" "$stage/root/Library/LaunchDaemons" "$stage/scripts"

if [[ "$mode" == install ]]; then
    requirement=""
    for architecture in arm64 x86_64; do
        info=$(codesign -d --arch "$architecture" --verbose=4 "$app" 2>&1) || continue
        hash=$(echo "$info" | sed -n 's/^CDHash=//p')
        [[ "$hash" =~ ^[a-f0-9]{40}$ ]] || exit 65
        [[ -z "$requirement" ]] || requirement+=" or "
        requirement+="cdhash H\"$hash\""
    done
    [[ -n "$requirement" ]] || exit 65
    printf '%s\n' "$requirement" > "$stage/root/Library/PrivilegedHelperTools/$service.clients"
    cp "$helper" "$stage/root/Library/PrivilegedHelperTools/$service"
    chmod 755 "$stage/root/Library/PrivilegedHelperTools/$service"
    chmod 644 "$stage/root/Library/PrivilegedHelperTools/$service.clients"
    cat > "$stage/root/Library/LaunchDaemons/$service.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>Label</key><string>com.gd182.Vitals.ProcessMonitor</string>
<key>ProgramArguments</key><array><string>/Library/PrivilegedHelperTools/com.gd182.Vitals.ProcessMonitor</string></array>
<key>MachServices</key><dict><key>com.gd182.Vitals.ProcessMonitor</key><true/></dict>
<key>UserName</key><string>root</string>
<key>AssociatedBundleIdentifiers</key><array><string>com.gd182.Vitals</string></array>
<key>ProcessType</key><string>Adaptive</string>
</dict></plist>
PLIST
    chmod 644 "$stage/root/Library/LaunchDaemons/$service.plist"
    cat > "$stage/scripts/preinstall" <<'PRE'
#!/bin/bash
set -euo pipefail
[[ "$3" == / ]] || exit 64
# Reject redirected or writable system destinations before copying any privileged payload.
for dir in /Library /Library/PrivilegedHelperTools /Library/LaunchDaemons; do
    [[ ! -L "$dir" ]] || exit 77
    if [[ ! -e "$dir" && "$dir" != /Library ]]; then /bin/mkdir -m 755 "$dir"; fi
    [[ -d "$dir" ]] || exit 77
    [[ "$(/usr/bin/stat -f %u "$dir")" == 0 ]] || exit 77
    mode=$(/usr/bin/stat -f %OLp "$dir")
    (( (8#$mode & 0022) == 0 )) || exit 77
    permissions=$(/bin/ls -lde "$dir")
    [[ "${permissions:0:11}" != *+* ]] || exit 77
done
for file in /Library/PrivilegedHelperTools/com.gd182.Vitals.ProcessMonitor /Library/PrivilegedHelperTools/com.gd182.Vitals.ProcessMonitor.clients /Library/LaunchDaemons/com.gd182.Vitals.ProcessMonitor.plist; do
    [[ ! -L "$file" ]] || exit 77
    if [[ -e "$file" ]]; then
        [[ -f "$file" && "$(/usr/bin/stat -f %u "$file")" == 0 && "$(/usr/bin/stat -f %l "$file")" == 1 ]] || exit 77
        mode=$(/usr/bin/stat -f %OLp "$file")
        (( (8#$mode & 0022) == 0 )) || exit 77
        permissions=$(/bin/ls -le "$file")
        [[ "${permissions:0:11}" != *+* ]] || exit 77
    fi
done
/bin/launchctl bootout system/com.gd182.Vitals.ProcessMonitor 2>/dev/null || true
PRE
    cat > "$stage/scripts/postinstall" <<'POST'
#!/bin/bash
set -euo pipefail
[[ "$3" == / ]] || exit 64
/bin/launchctl bootstrap system /Library/LaunchDaemons/com.gd182.Vitals.ProcessMonitor.plist
POST
else
    cat > "$stage/scripts/postinstall" <<'REMOVE'
#!/bin/bash
set -euo pipefail
[[ "$3" == / ]] || exit 64
/bin/launchctl bootout system/com.gd182.Vitals.ProcessMonitor 2>/dev/null || true
# Remove only these three fixed service files; leave the app and user preferences intact.
/bin/rm -f /Library/LaunchDaemons/com.gd182.Vitals.ProcessMonitor.plist /Library/PrivilegedHelperTools/com.gd182.Vitals.ProcessMonitor /Library/PrivilegedHelperTools/com.gd182.Vitals.ProcessMonitor.clients
REMOVE
fi
chmod 755 "$stage/scripts/"*
package="$output/Vitals-Process-Access-$mode.pkg"
if [[ "$mode" == install ]]; then
    pkgbuild --root "$stage/root" --ownership recommended --scripts "$stage/scripts" \
        --identifier "$service.install" --version 1 --install-location / "$package" >&2
else
    pkgbuild --nopayload --scripts "$stage/scripts" \
        --identifier "$service.remove" --version 1 "$package" >&2
fi
printf '%s\n' "$package"
