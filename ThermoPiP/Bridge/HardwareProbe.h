#ifndef HardwareProbe_h
#define HardwareProbe_h

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Snapshot returned by dynamic IOKit probe. Fields are negative / nil when sandbox blocks private APIs.
@interface TPHardwareSnapshot : NSObject
@property (nonatomic, assign) double batteryTemperatureC;      // < 0 if unavailable
@property (nonatomic, assign) double maxDieTemperatureC;       // < 0 if unavailable
@property (nonatomic, assign) double averageDieTemperatureC;   // < 0 if unavailable
@property (nonatomic, assign) double chargerWatts;             // < 0 if unavailable
@property (nonatomic, assign) double batteryAmperageMA;        // 0 if unavailable
@property (nonatomic, assign) double batteryVoltageV;          // < 0 if unavailable
@property (nonatomic, assign) NSInteger cycleCount;            // < 0 if unavailable
@property (nonatomic, assign) BOOL iokitAvailable;
@property (nonatomic, assign) BOOL hidThermalAvailable;
@property (nonatomic, strong) NSDictionary<NSString *, NSNumber *> *sensors;
@end

/// Safely probes IOKit at runtime via dlopen/dlsym so the binary links without private frameworks
/// and gracefully falls back on standard sideloaded (sandboxed) iOS installations.
@interface TPHardwareProbe : NSObject
+ (TPHardwareSnapshot *)readSnapshot;
+ (double)readSystemCPUUsage;          // 0.0 ... 100.0, or -1 if failed
+ (uint64_t)readAppMemoryBytes;        // phys_footprint in bytes
+ (uint64_t)readTotalMemoryBytes;      // NSProcessInfo physicalMemory
+ (double)readSystemMemoryUsedRatio;   // 0.0 ... 1.0
@end

NS_ASSUME_NONNULL_END

#endif /* HardwareProbe_h */
