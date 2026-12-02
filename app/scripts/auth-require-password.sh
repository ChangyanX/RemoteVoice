#!/bin/zsh
# Restore the strict rule: an administrator password is required every time the Bluetooth packet logger
# is used (not cached, not shared). Run: sudo zsh auth-require-password.sh
set -e
RULE=$(mktemp)
cat > "$RULE" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>class</key><string>user</string>
	<key>group</key><string>admin</string>
	<key>authenticate-user</key><true/>
	<key>allow-root</key><true/>
	<key>shared</key><false/>
	<key>timeout</key><integer>0</integer>
	<key>comment</key><string>RemoteVoice: admin password required each time.</string>
</dict>
</plist>
PLIST
security authorizationdb write com.apple.PacketLogger.HCI < "$RULE"
rm -f "$RULE"
echo "PacketLogger: admin password required every time again."
