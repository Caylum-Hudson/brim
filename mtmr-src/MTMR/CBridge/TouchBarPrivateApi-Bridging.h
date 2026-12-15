//
//  TouchBarPrivateApi-Bridging.h
//  MTMR
//
//  Created by Anton Palgunov on 18/03/2018.
//  Copyright © 2018 Anton Palgunov. All rights reserved.
//

#import "TouchBarPrivateApi.h"
#import "TouchBarSupport.h"
#import <Carbon/Carbon.h>
#import "CBBlueLightClient.h"


NS_ASSUME_NONNULL_BEGIN

CF_EXPORT CFTypeRef _Nullable MTActuatorCreateFromDeviceID(UInt64 deviceID);
CF_EXPORT IOReturn MTActuatorOpen(CFTypeRef actuatorRef);
CF_EXPORT IOReturn MTActuatorClose(CFTypeRef actuatorRef);
CF_EXPORT IOReturn MTActuatorActuate(CFTypeRef actuatorRef, SInt32 actuationID, UInt32 arg1, Float32 arg2, Float32 arg3);

NS_ASSUME_NONNULL_END
