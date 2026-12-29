#import <Foundation/Foundation.h>
#import "../Shared/QNFTemplateCatalog.h"

NS_ASSUME_NONNULL_BEGIN

@interface QNFFileCreator : NSObject

+ (NSURL *)userTemplatesDirectoryURL;

/// Scans built-in templates and user custom templates folder, persists, and broadcasts sync notification.
+ (NSArray<QNFTemplateItem *> *)refreshAndSyncTemplates;

/// Creates a unique file in targetDir and returns its URL (nil on error).
+ (nullable NSURL *)createFileInDirectory:(NSString *)targetDir
                                 baseName:(NSString *)baseName
                                extension:(NSString *)extension
                       customTemplatePath:(nullable NSString *)customTemplatePath
                                    error:(NSError * _Nullable * _Nullable)error;

/// Parses a user-entered filename (e.g. "app.js", ".env", "README.md") and creates it uniquely.
+ (nullable NSURL *)createCustomNamedFile:(NSString *)rawFilename
                              inDirectory:(NSString *)targetDir
                                    error:(NSError * _Nullable * _Nullable)error;

/// Renames an existing file URL to a new stem while preserving its extension and avoiding collisions.
+ (nullable NSURL *)renameFileAtURL:(NSURL *)fileURL
                             toStem:(NSString *)newStem
                              error:(NSError * _Nullable * _Nullable)error;

/// Returns current process resident memory size in megabytes.
+ (double)currentResidentMemoryMB;

@end

NS_ASSUME_NONNULL_END
