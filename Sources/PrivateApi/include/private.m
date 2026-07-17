// This file exists purely because xcode doesn't like header only targets, SPM is fine with them
#import "private.h"
#import <dlfcn.h>
#import <pthread.h>
#import <stdlib.h>
#import <string.h>

typedef CGError (*SLPSSetFrontProcessWithOptionsFunc)(ProcessSerialNumber *psn, uint32_t identifier, uint32_t mode);
typedef CGError (*SLPSPostEventRecordToFunc)(ProcessSerialNumber *psn, uint8_t *bytes);

static SLPSPostEventRecordToFunc postEventRecordToFunction = NULL;
static pthread_once_t postEventRecordToOnce = PTHREAD_ONCE_INIT;
static SLPSSetFrontProcessWithOptionsFunc setFrontProcessWithOptionsFunction = NULL;
static pthread_once_t setFrontProcessWithOptionsOnce = PTHREAD_ONCE_INIT;

static void resolvePostEventRecordToOnce(void) {
    postEventRecordToFunction = (SLPSPostEventRecordToFunc)dlsym(RTLD_DEFAULT, "SLPSPostEventRecordTo");
}

static SLPSPostEventRecordToFunc resolvePostEventRecordTo(void) {
    pthread_once(&postEventRecordToOnce, resolvePostEventRecordToOnce);
    return postEventRecordToFunction;
}

static void resolveSetFrontProcessWithOptionsOnce(void) {
    setFrontProcessWithOptionsFunction = (SLPSSetFrontProcessWithOptionsFunc)dlsym(RTLD_DEFAULT, "_SLPSSetFrontProcessWithOptions");
}

CGError SLPSSetFrontProcessWithOptionsCompat(ProcessSerialNumber *psn, uint32_t identifier, uint32_t mode) {
    pthread_once(&setFrontProcessWithOptionsOnce, resolveSetFrontProcessWithOptionsOnce);
    return setFrontProcessWithOptionsFunction ? setFrontProcessWithOptionsFunction(psn, identifier, mode) : kCGErrorFailure;
}

bool SLPSPostEventRecordToCompatAvailable(void) {
    return resolvePostEventRecordTo() != NULL;
}

bool MakeKeyWindowCompat(ProcessSerialNumber *psn, uint32_t identifier) {
    SLPSPostEventRecordToFunc function = resolvePostEventRecordTo();
    if (!function) { return false; }

    uint8_t *bytes = (uint8_t *) malloc(0xf8);
    memset(bytes, 0, 0xf8);

    bytes[0x04] = 0xf8;
    bytes[0x3a] = 0x10;
    memcpy(bytes + 0x3c, &identifier, sizeof(uint32_t));
    memset(bytes + 0x20, 0xFF, 0x10);

    bytes[0x08] = 0x01;
    CGError firstPost = function(psn, bytes);

    bytes[0x08] = 0x02;
    CGError secondPost = function(psn, bytes);

    free(bytes);
    return firstPost == kCGErrorSuccess && secondPost == kCGErrorSuccess;
}

bool FocusWindowWithoutRaiseCompat(
    ProcessSerialNumber *windowPsn,
    uint32_t windowIdentifier,
    ProcessSerialNumber *focusedWindowPsn,
    uint32_t focusedWindowIdentifier
) {
    SLPSPostEventRecordToFunc function = resolvePostEventRecordTo();
    if (!function) { return false; }

    Boolean sameProcess = false;
    SameProcess(windowPsn, focusedWindowPsn, &sameProcess);
    if (!sameProcess) { return false; }

    uint8_t *bytes = (uint8_t *) malloc(0xf8);
    memset(bytes, 0, 0xf8);
    bytes[0x04] = 0xf8;
    bytes[0x08] = 0x0d;

    bytes[0x8a] = 0x02;
    memcpy(bytes + 0x3c, &focusedWindowIdentifier, sizeof(uint32_t));
    CGError firstPost = function(focusedWindowPsn, bytes);
    if (firstPost != kCGErrorSuccess) {
        free(bytes);
        return false;
    }

    usleep(10000);

    bytes[0x8a] = 0x01;
    memcpy(bytes + 0x3c, &windowIdentifier, sizeof(uint32_t));
    CGError secondPost = function(windowPsn, bytes);

    free(bytes);
    return secondPost == kCGErrorSuccess;
}

OSStatus GetProcessForPIDCompat(pid_t pid, ProcessSerialNumber *psn) {
    return GetProcessForPID(pid, psn);
}
