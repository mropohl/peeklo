import AppKit

@main
enum LoginItemChecks {
    static func main() {
        func event(_ id: AEEventID) -> NSAppleEventDescriptor {
            NSAppleEventDescriptor(eventClass: kCoreEventClass, eventID: id,
                                   targetDescriptor: nil, returnID: AEReturnID(kAutoGenerateReturnID),
                                   transactionID: AETransactionID(kAnyTransactionID))
        }

        precondition(!LoginItem.isLoginLaunch(nil))
        let open = event(kAEOpenApplication)
        precondition(!LoginItem.isLoginLaunch(open))
        let login = NSAppleEventDescriptor(enumCode: keyAELaunchedAsLogInItem)
        open.setParam(login, forKeyword: keyAEPropData)
        precondition(LoginItem.isLoginLaunch(open))
        let direct = event(kAEOpenApplication)
        direct.setParam(NSAppleEventDescriptor(boolean: true), forKeyword: keyAELaunchedAsLogInItem)
        precondition(LoginItem.isLoginLaunch(direct))
        let reopen = event(kAEReopenApplication)
        reopen.setParam(login, forKeyword: keyAEPropData)
        precondition(!LoginItem.isLoginLaunch(reopen))
        print("Login launch checks passed")
    }
}
