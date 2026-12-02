#!/bin/zsh
# Ask for the admin password once per login session for the Bluetooth packet logger
# (com.apple.PacketLogger.HCI): the credential is shared and cached until logout/restart, so RemoteVoice
# prompts only on its first start after login. Other programs in the same session can then also obtain the
# right without a prompt. Undo with: sudo zsh auth-require-password.sh
#
# A fully password-less rule does not work: bluetoothd re-checks the right from RemoteVoice's external
# authorization form and only accepts it when it carries a real authenticated credential.
# Run: sudo zsh auth-once-per-login.sh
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
	<key>shared</key><true/>
	<key>timeout</key><integer>2147483647</integer>
	<key>comment</key><string>RemoteVoice: admin password once per login session.</string>
</dict>
</plist>
PLIST
security authorizationdb write com.apple.PacketLogger.HCI < "$RULE"
rm -f "$RULE"
security authorizationdb read com.apple.PacketLogger.HCI 2>/dev/null | plutil -p - | grep -E 'authenticate-user|shared|timeout'
echo "PacketLogger: admin password once per login. Restart RemoteVoice."
