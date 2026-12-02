import Foundation
import Security

var a: AuthorizationRef?
print("main thread, nil env:", AuthorizationCreate(nil, nil, [], &a))
var b: AuthorizationRef?
print("main thread, empty env:", AuthorizationCreate(nil, nil, AuthorizationFlags(rawValue: 0), &b))
var c: AuthorizationRef?
let rc = AuthorizationCreate(nil, nil, [.interactionAllowed, .extendRights, .preAuthorize], &c)
print("with flags:", rc)
print("rights get:", "com.apple.PacketLogger.HCI".withCString { var d: CFDictionary?; return AuthorizationRightGet($0, &d) })
print("session:", ProcessInfo.processInfo.environment["SECURITYSESSIONID"] ?? "-")
