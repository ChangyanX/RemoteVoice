// Test: does AuthorizationCopyRights("com.apple.PacketLogger.HCI") return, and how fast?
import Foundation
import Security

setvbuf(stdout, nil, _IOLBF, 0)
var auth: AuthorizationRef?
print("create:", AuthorizationCreate(nil, nil, [], &auth))
let t = Date()
print("calling AuthorizationCopyRights on main thread (a password dialog should appear)…")
let status = "com.apple.PacketLogger.HCI".withCString { name -> OSStatus in
    var item = AuthorizationItem(name: name, valueLength: 0, value: nil, flags: 0)
    return withUnsafeMutablePointer(to: &item) { p in
        var rights = AuthorizationRights(count: 1, items: p)
        return AuthorizationCopyRights(auth!, &rights, nil, [.interactionAllowed, .extendRights, .preAuthorize], nil)
    }
}
print(String(format: "copyRights status=%d after %.1f s", status, Date().timeIntervalSince(t)))
