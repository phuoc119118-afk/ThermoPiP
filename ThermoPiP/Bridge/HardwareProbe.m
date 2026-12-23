#import "HardwareProbe.h"
#import <dlfcn.h>
#import <mach/mach.h>
#import <mach/processor_info.h>
#import <mach/mach_host.h>
#import <CoreFoundation/CoreFoundation.h>

@implementation TPHardwareSnapshot
- (instancetype)init {
    self = [super init];
    if (self) {
        _batteryTemperatureC = -1.0;
        _maxDieTemperatureC = -1.0;
        _averageDieTemperatureC = -1.0;
        _chargerWatts = -1.0;
        _batteryAmperageMA = 0.0;
        _batteryVoltageV = -1.0;
        _cycleCount = -1;
        _iokitAvailable = NO;
        _hidThermalAvailable = NO;
        _sensors = @{};
    }
    return self;
}
@end

// Private IOKit / IOHID function signatures loaded dynamically at runtime
typedef mach_port_t tp_io_object_t;
typedef tp_io_object_t tp_io_service_t;
typedef void *tp_IOHIDEventSystemClientRef;
typedef void *tp_IOHIDServiceClientRef;
typedef void *tp_IOHIDEventRef;

typedef CFMutableDictionaryRef (*fn_IOServiceMatching)(const char *name);
typedef tp_io_service_t (*fn_IOServiceGetMatchingService)(mach_port_t mainPort, CFDictionaryRef matching);
typedef kern_return_t (*fn_IORegistryEntryCreateCFProperties)(tp_io_object_t entry, CFMutableDictionaryRef *properties, CFAllocatorRef allocator, uint32_t options);
typedef kern_return_t (*fn_IOObjectRelease)(tp_io_object_t object);

typedef tp_IOHIDEventSystemClientRef (*fn_IOHIDEventSystemClientCreate)(CFAllocatorRef allocator);
typedef int (*fn_IOHIDEventSystemClientSetMatching)(tp_IOHIDEventSystemClientRef client, CFDictionaryRef match);
typedef CFArrayRef (*fn_IOHIDEventSystemClientCopyServices)(tp_IOHIDEventSystemClientRef client);
typedef CFTypeRef (*fn_IOHIDServiceClientCopyProperty)(tp_IOHIDServiceClientRef service, CFStringRef key);
typedef tp_IOHIDEventRef (*fn_IOHIDServiceClientCopyEvent)(tp_IOHIDServiceClientRef service, int64_t type, int32_t options, int64_t timeout);
typedef double (*fn_IOHIDEventGetFloatValue)(tp_IOHIDEventRef event, int32_t field);

// IOHIDEventType & field constants
static const int64_t kTPHIDEventTypeTemperature = 15;
static const int32_t kTPHIDEventFieldTemperatureLevel = (15 << 16);

static void *tp_iokit_handle = NULL;
static dispatch_once_t tp_iokit_once;

static fn_IOServiceMatching p_IOServiceMatching = NULL;
static fn_IOServiceGetMatchingService p_IOServiceGetMatchingService = NULL;
static fn_IORegistryEntryCreateCFProperties p_IORegistryEntryCreateCFProperties = NULL;
static fn_IOObjectRelease p_IOObjectRelease = NULL;

static fn_IOHIDEventSystemClientCreate p_IOHIDEventSystemClientCreate = NULL;
static fn_IOHIDEventSystemClientSetMatching p_IOHIDEventSystemClientSetMatching = NULL;
static fn_IOHIDEventSystemClientCopyServices p_IOHIDEventSystemClientCopyServices = NULL;
static fn_IOHIDServiceClientCopyProperty p_IOHIDServiceClientCopyProperty = NULL;
static fn_IOHIDServiceClientCopyEvent p_IOHIDServiceClientCopyEvent = NULL;
static fn_IOHIDEventGetFloatValue p_IOHIDEventGetFloatValue = NULL;

static void tp_load_iokit(void) {
    dispatch_once(&tp_iokit_once, ^{
        tp_iokit_handle = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_LAZY);
        if (!tp_iokit_handle) { return; }

        p_IOServiceMatching = (fn_IOServiceMatching)dlsym(tp_iokit_handle, "IOServiceMatching");
        p_IOServiceGetMatchingService = (fn_IOServiceGetMatchingService)dlsym(tp_iokit_handle, "IOServiceGetMatchingService");
        p_IORegistryEntryCreateCFProperties = (fn_IORegistryEntryCreateCFProperties)dlsym(tp_iokit_handle, "IORegistryEntryCreateCFProperties");
        p_IOObjectRelease = (fn_IOObjectRelease)dlsym(tp_iokit_handle, "IOObjectRelease");

        p_IOHIDEventSystemClientCreate = (fn_IOHIDEventSystemClientCreate)dlsym(tp_iokit_handle, "IOHIDEventSystemClientCreate");
        p_IOHIDEventSystemClientSetMatching = (fn_IOHIDEventSystemClientSetMatching)dlsym(tp_iokit_handle, "IOHIDEventSystemClientSetMatching");
        p_IOHIDEventSystemClientCopyServices = (fn_IOHIDEventSystemClientCopyServices)dlsym(tp_iokit_handle, "IOHIDEventSystemClientCopyServices");
        p_IOHIDServiceClientCopyProperty = (fn_IOHIDServiceClientCopyProperty)dlsym(tp_iokit_handle, "IOHIDServiceClientCopyProperty");
        p_IOHIDServiceClientCopyEvent = (fn_IOHIDServiceClientCopyEvent)dlsym(tp_iokit_handle, "IOHIDServiceClientCopyEvent");
        p_IOHIDEventGetFloatValue = (fn_IOHIDEventGetFloatValue)dlsym(tp_iokit_handle, "IOHIDEventGetFloatValue");
    });
}

// Previous CPU ticks for delta calculation
static processor_info_array_t tp_prev_cpu_info = NULL;
static mach_msg_type_number_t tp_num_prev_cpu_info = 0;
static NSLock *tp_cpu_lock = nil;

@implementation TPHardwareProbe

+ (void)initialize {
    if (self == [TPHardwareProbe class]) {
        tp_cpu_lock = [[NSLock alloc] init];
    }
}

+ (TPHardwareSnapshot *)readSnapshot {
    tp_load_iokit();
    TPHardwareSnapshot *snapshot = [[TPHardwareSnapshot alloc] init];

    // 1. Try IOPMPowerSource / AppleSmartBattery for real battery temp & wattage
    if (p_IOServiceMatching && p_IOServiceGetMatchingService && p_IORegistryEntryCreateCFProperties && p_IOObjectRelease) {
        CFMutableDictionaryRef matching = p_IOServiceMatching("IOPMPowerSource");
        if (matching) {
            tp_io_service_t service = p_IOServiceGetMatchingService(0, matching);
            if (service) {
                CFMutableDictionaryRef props = NULL;
                kern_return_t kr = p_IORegistryEntryCreateCFProperties(service, &props, kCFAllocatorDefault, 0);
                if (kr == KERN_SUCCESS && props) {
                    NSDictionary *dict = (__bridge_transfer NSDictionary *)props;
                    NSNumber *tempNum = dict[@"Temperature"];
                    if (tempNum && [tempNum isKindOfClass:[NSNumber class]]) {
                        double c = [tempNum doubleValue] / 100.0;
                        // Filter sane physical battery range (0°C .. 90°C)
                        if (c > 0.0 && c < 90.0) {
                            snapshot.batteryTemperatureC = c;
                            snapshot.iokitAvailable = YES;
                        }
                    }
                    NSNumber *voltageMV = dict[@"Voltage"];
                    if (voltageMV && [voltageMV isKindOfClass:[NSNumber class]]) {
                        snapshot.batteryVoltageV = [voltageMV doubleValue] / 1000.0;
                    }
                    NSNumber *amp = dict[@"Amperage"];
                    if (amp && [amp isKindOfClass:[NSNumber class]]) {
                        snapshot.batteryAmperageMA = [amp doubleValue];
                    }
                    NSNumber *cycle = dict[@"CycleCount"];
                    if (cycle && [cycle isKindOfClass:[NSNumber class]]) {
                        snapshot.cycleCount = [cycle integerValue];
                    }
                    NSDictionary *adapter = dict[@"AdapterDetails"];
                    if (adapter && [adapter isKindOfClass:[NSDictionary class]]) {
                        NSNumber *watts = adapter[@"Watts"];
                        if (watts && [watts isKindOfClass:[NSNumber class]]) {
                            snapshot.chargerWatts = [watts doubleValue];
                        }
                    }
                }
                p_IOObjectRelease(service);
            }
        }
    }

    // 2. Try IOHIDEventSystemClient (PrimaryUsagePage: 0xff00, PrimaryUsage: 5) for PMU/SoC sensors
    if (p_IOHIDEventSystemClientCreate && p_IOHIDEventSystemClientSetMatching &&
        p_IOHIDEventSystemClientCopyServices && p_IOHIDServiceClientCopyProperty &&
        p_IOHIDServiceClientCopyEvent && p_IOHIDEventGetFloatValue) {
        tp_IOHIDEventSystemClientRef client = p_IOHIDEventSystemClientCreate(kCFAllocatorDefault);
        if (client) {
            NSDictionary *match = @{
                @"PrimaryUsagePage": @(0xff00),
                @"PrimaryUsage": @(5)
            };
            p_IOHIDEventSystemClientSetMatching(client, (__bridge CFDictionaryRef)match);
            CFArrayRef services = p_IOHIDEventSystemClientCopyServices(client);
            if (services) {
                CFIndex count = CFArrayGetCount(services);
                NSMutableDictionary<NSString *, NSNumber *> *sensorMap = [NSMutableDictionary dictionary];
                double maxTemp = -1.0;
                double sumTemp = 0.0;
                NSInteger validCount = 0;

                for (CFIndex i = 0; i < count; i++) {
                    tp_IOHIDServiceClientRef svc = (tp_IOHIDServiceClientRef)CFArrayGetValueAtIndex(services, i);
                    if (!svc) { continue; }

                    CFTypeRef nameRef = p_IOHIDServiceClientCopyProperty(svc, CFSTR("Product"));
                    NSString *name = nil;
                    if (nameRef) {
                        if (CFGetTypeID(nameRef) == CFStringGetTypeID()) {
                            name = (__bridge_transfer NSString *)nameRef;
                        } else {
                            CFRelease(nameRef);
                        }
                    }
                    if (!name) {
                        name = [NSString stringWithFormat:@"Sensor %ld", (long)i];
                    }

                    tp_IOHIDEventRef event = p_IOHIDServiceClientCopyEvent(svc, kTPHIDEventTypeTemperature, 0, 0);
                    if (event) {
                        double value = p_IOHIDEventGetFloatValue(event, kTPHIDEventFieldTemperatureLevel);
                        CFRelease(event);
                        if (value > 5.0 && value < 130.0) {
                            sensorMap[name] = @(value);
                            if (value > maxTemp) { maxTemp = value; }
                            sumTemp += value;
                            validCount++;
                        }
                    }
                }
                CFRelease(services);

                if (validCount > 0) {
                    snapshot.hidThermalAvailable = YES;
                    snapshot.iokitAvailable = YES;
                    snapshot.maxDieTemperatureC = maxTemp;
                    snapshot.averageDieTemperatureC = sumTemp / (double)validCount;
                    snapshot.sensors = [sensorMap copy];
                }
            }
            CFRelease(client);
        }
    }

    return snapshot;
}

+ (double)readSystemCPUUsage {
    [tp_cpu_lock lock];
    natural_t numCPUs = 0;
    processor_info_array_t cpuInfo = NULL;
    mach_msg_type_number_t numCPUInfo = 0;

    kern_return_t kr = host_processor_info(mach_host_self(), PROCESSOR_CPU_LOAD_INFO, &numCPUs, &cpuInfo, &numCPUInfo);
    if (kr != KERN_SUCCESS || !cpuInfo || numCPUs == 0) {
        [tp_cpu_lock unlock];
        return -1.0;
    }

    double usagePercent = 0.0;
    if (tp_prev_cpu_info && tp_num_prev_cpu_info == numCPUInfo) {
        double totalInUse = 0.0;
        double totalTicks = 0.0;
        for (natural_t i = 0; i < numCPUs; i++) {
            NSInteger base = (NSInteger)(CPU_STATE_MAX * i);
            double userDiff = (double)((uint32_t)cpuInfo[base + CPU_STATE_USER] - (uint32_t)tp_prev_cpu_info[base + CPU_STATE_USER]);
            double sysDiff = (double)((uint32_t)cpuInfo[base + CPU_STATE_SYSTEM] - (uint32_t)tp_prev_cpu_info[base + CPU_STATE_SYSTEM]);
            double niceDiff = (double)((uint32_t)cpuInfo[base + CPU_STATE_NICE] - (uint32_t)tp_prev_cpu_info[base + CPU_STATE_NICE]);
            double idleDiff = (double)((uint32_t)cpuInfo[base + CPU_STATE_IDLE] - (uint32_t)tp_prev_cpu_info[base + CPU_STATE_IDLE]);
            double inUse = userDiff + sysDiff + niceDiff;
            double total = inUse + idleDiff;
            totalInUse += inUse;
            totalTicks += total;
        }
        if (totalTicks > 0.0) {
            usagePercent = (totalInUse / totalTicks) * 100.0;
        }
    }

    if (tp_prev_cpu_info) {
        vm_size_t prevSize = sizeof(integer_t) * tp_num_prev_cpu_info;
        vm_deallocate(mach_task_self(), (vm_address_t)tp_prev_cpu_info, prevSize);
    }
    tp_prev_cpu_info = cpuInfo;
    tp_num_prev_cpu_info = numCPUInfo;

    [tp_cpu_lock unlock];
    return MIN(100.0, MAX(0.0, usagePercent));
}

+ (uint64_t)readAppMemoryBytes {
    task_vm_info_data_t info;
    mach_msg_type_number_t count = TASK_VM_INFO_COUNT;
    kern_return_t kr = task_info(mach_task_self(), TASK_VM_INFO, (task_info_t)&info, &count);
    if (kr == KERN_SUCCESS) {
        return info.phys_footprint;
    }
    return 0;
}

+ (uint64_t)readTotalMemoryBytes {
    return [NSProcessInfo processInfo].physicalMemory;
}

+ (double)readSystemMemoryUsedRatio {
    vm_statistics64_data_t vmStats;
    mach_msg_type_number_t count = HOST_VM_INFO64_COUNT;
    kern_return_t kr = host_statistics64(mach_host_self(), HOST_VM_INFO64, (host_info64_t)&vmStats, &count);
    if (kr != KERN_SUCCESS) { return 0.0; }

    vm_size_t pageSize = 0;
    host_page_size(mach_host_self(), &pageSize);
    double active = (double)(vmStats.active_count + vmStats.wire_count + vmStats.compressor_page_count) * (double)pageSize;
    double total = (double)[NSProcessInfo processInfo].physicalMemory;
    if (total <= 0.0) { return 0.0; }
    return MIN(1.0, MAX(0.0, active / total));
}

@end
