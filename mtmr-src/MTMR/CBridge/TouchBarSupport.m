//
//  TouchBarSupport.m
//  MTMR
//
//  Created by Anton Palgunov on 08/04/2018.
//  Copyright © 2018 Anton Palgunov. All rights reserved.
//

#import "TouchBarSupport.h"
#import <IOKit/hidsystem/ev_keymap.h>

@implementation MediaKeys

static io_connect_t get_event_driver(void)
{
    static io_connect_t driver = IO_OBJECT_NULL;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        io_service_t service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching(kIOHIDSystemClass));
        if (service == IO_OBJECT_NULL) return;
        if (IOServiceOpen(service, mach_task_self(), kIOHIDParamConnectType, &driver) != KERN_SUCCESS)
            driver = IO_OBJECT_NULL;
        IOObjectRelease(service);
    });
    return driver;
}


static void HIDReleaseAuxKey( const UInt8 auxKeyCode )
{
    io_connect_t driver = get_event_driver();
    if (driver == IO_OBJECT_NULL) return;
    NXEventData   event;
    kern_return_t kr;
    IOGPoint      loc = { 0, 0 };
    
    // Key press event
    UInt32 evtInfo = auxKeyCode << 16 | NX_KEYDOWN << 8;
    bzero(&event, sizeof(NXEventData));
    event.compound.subType = NX_SUBTYPE_AUX_CONTROL_BUTTONS;
    event.compound.misc.L[0] = evtInfo;
    kr = IOHIDPostEvent( driver, NX_SYSDEFINED, loc, &event, kNXEventDataVersion, 0, FALSE );
    if (kr != KERN_SUCCESS) return;
    
    // Key release event
    evtInfo = auxKeyCode << 16 | NX_KEYUP << 8;
    bzero(&event, sizeof(NXEventData));
    event.compound.subType = NX_SUBTYPE_AUX_CONTROL_BUTTONS;
    event.compound.misc.L[0] = evtInfo;
    kr = IOHIDPostEvent( driver, NX_SYSDEFINED, loc, &event, kNXEventDataVersion, 0, FALSE );
    if (kr != KERN_SUCCESS) return;
}

+ (void)HIDPostAuxKey: (UInt8)keyCode {
    HIDReleaseAuxKey(keyCode);
}

@end
