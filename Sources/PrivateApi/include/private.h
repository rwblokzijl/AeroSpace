#ifndef private_header_h
#define private_header_h

#import <ApplicationServices/ApplicationServices.h>
#import <Carbon/Carbon.h>

// Potential alternative 1?
// func allWindowsOnCurrentMacOsSpace() {
//     let options = CGWindowListOption(arrayLiteral: .excludeDesktopElements, .optionOnScreenOnly)
//     let windowsListInfo = CGWindowListCopyWindowInfo(options, CGWindowID(0))
//     let infoList = windowsListInfo as! [[String:Any]]
//     let windows = infoList.filter { $0["kCGWindowLayer"] as! Int == 0 }
//     print(windows.count)
//     for window in windows {
//             print(window)
//             print("Name: \(window["kCGWindowOwnerName"].unsafelyUnwrapped)")
//             print("PID: \(window["kCGWindowOwnerPID"].unsafelyUnwrapped)")
//             print("window ID: \(window["kCGWindowNumber"])")
//             print("---")
//     }
// }
//
// Alternative 2:
// @_silgen_name("_AXUIElementGetWindow")
// @discardableResult
// func _AXUIElementGetWindow(_ axUiElement: AXUIElement, _ id: inout CGWindowID) -> AXError
AXError _AXUIElementGetWindow(AXUIElementRef element, uint32_t *identifier);
CGError _SLPSSetFrontProcessWithOptions(ProcessSerialNumber *psn, uint32_t identifier, uint32_t mode);
CGError SLPSSetFrontProcessWithOptionsCompat(ProcessSerialNumber *psn, uint32_t identifier, uint32_t mode);
bool SLPSPostEventRecordToCompatAvailable(void);
bool MakeKeyWindowCompat(ProcessSerialNumber *psn, uint32_t identifier);
bool FocusWindowWithoutRaiseCompat(
    ProcessSerialNumber *windowPsn,
    uint32_t windowIdentifier,
    ProcessSerialNumber *focusedWindowPsn,
    uint32_t focusedWindowIdentifier
);
OSStatus GetProcessForPIDCompat(pid_t pid, ProcessSerialNumber *psn);

#endif
