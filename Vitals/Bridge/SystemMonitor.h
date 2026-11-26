

#ifndef SystemMonitor_h
#define SystemMonitor_h

#import <Foundation/Foundation.h>

typedef struct {
    uint64_t totalBytes;
    uint64_t usedBytes;
    float   usedPercent;
    uint64_t appBytes;
    uint64_t wiredBytes;
    uint64_t compressedBytes;
    uint64_t cachedBytes;
    uint8_t available;
} ObjCMemoryUsage;

typedef struct {
    float total;
    float user;
    float system;
    float idle;
} ObjCCPUUsage;

typedef struct {
    int pid;
    const char *name;
    double value;
} ObjCProcessInfo;

typedef struct {
    ObjCCPUUsage average;
    ObjCCPUUsage *perCore;
    int coreCount;
} ObjCCPUStatsResult;

typedef NS_ENUM(NSInteger, ObjCGPUReadState) {
    ObjCGPUReadStateUnavailable = 0,
    ObjCGPUReadStateAvailable,
    ObjCGPUReadStateReadFailed,
    ObjCGPUReadStateInvalidData,
};

typedef struct {
    float utilization;
    float renderUtilization;
    float tilerUtilization;
    float aneUtilization;
    uint64_t vramUsed;
    uint64_t vramTotal;
    ObjCGPUReadState utilizationState;
    ObjCGPUReadState renderUtilizationState;
    ObjCGPUReadState tilerUtilizationState;
    ObjCGPUReadState aneUtilizationState;
    ObjCGPUReadState vramUsedState;
    ObjCGPUReadState vramTotalState;
} ObjCGPUUsage;

typedef struct {
    uint64_t totalBytes;
    uint64_t usedBytes;
    BOOL available;
} ObjCSwapUsage;

typedef NS_ENUM(NSInteger, ObjCMemoryPressure) {
    ObjCMemoryPressureUnknown = 0,
    ObjCMemoryPressureNormal,
    ObjCMemoryPressureWarning,
    ObjCMemoryPressureCritical,
};

@interface SystemMonitor : NSObject
- (double)cpuUsage;
- (ObjCCPUStatsResult)cpuStats;
- (ObjCMemoryUsage)memoryUsage;
- (ObjCMemoryPressure)memoryPressure;
- (ObjCGPUUsage)gpuUsage;
- (ObjCSwapUsage)swapUsage;
- (NSArray *)topProcessesByCPU;
- (NSArray *)topProcessesByRAM;
- (void)resetProcessCPUHistory;
- (void)update;
@end

#endif /* SystemMonitor_h */
