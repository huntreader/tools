#import "QNFFileCreator.h"
#import <AppKit/AppKit.h>
#import <mach/mach.h>

@implementation QNFFileCreator

+ (NSURL *)userTemplatesDirectoryURL {
    NSArray<NSURL *> *appSupport = [[NSFileManager defaultManager]
        URLsForDirectory:NSApplicationSupportDirectory
               inDomains:NSUserDomainMask];
    NSURL *base = appSupport.firstObject ?: [NSURL fileURLWithPath:NSHomeDirectory()];
    NSURL *dir = [[base URLByAppendingPathComponent:@"QuickNewFile" isDirectory:YES]
        URLByAppendingPathComponent:@"Templates" isDirectory:YES];

    NSFileManager *fm = [NSFileManager defaultManager];
    if (![fm fileExistsAtPath:dir.path]) {
        [fm createDirectoryAtURL:dir withIntermediateDirectories:YES attributes:nil error:nil];
    }
    return dir;
}

+ (NSArray<QNFTemplateItem *> *)refreshAndSyncTemplates {
    NSMutableArray<QNFTemplateItem *> *result = [[QNFTemplateCatalog defaultBuiltInTemplates] mutableCopy];
    NSURL *userDir = [self userTemplatesDirectoryURL];

    NSArray<NSURL *> *files = [[NSFileManager defaultManager]
        contentsOfDirectoryAtURL:userDir
      includingPropertiesForKeys:@[NSURLIsRegularFileKey]
                         options:NSDirectoryEnumerationSkipsHiddenFiles
                           error:nil];

    NSArray<NSURL *> *sortedFiles = [files sortedArrayUsingComparator:^NSComparisonResult(NSURL *a, NSURL *b) {
        return [a.lastPathComponent localizedStandardCompare:b.lastPathComponent];
    }];

    for (NSURL *fileURL in sortedFiles) {
        NSNumber *isReg = nil;
        [fileURL getResourceValue:&isReg forKey:NSURLIsRegularFileKey error:nil];
        if (![isReg boolValue]) continue;

        NSString *ext = fileURL.pathExtension.lowercaseString;
        NSString *stem = fileURL.URLByDeletingPathExtension.lastPathComponent;
        if (ext.length == 0 || stem.length == 0) continue;
        // Files named "template.<ext>" act as overrides for built-in templates rather than duplicate menu entries.
        if ([stem isEqualToString:@"template"]) continue;

        QNFTemplateItem *custom = [[QNFTemplateItem alloc] init];
        custom.title = [NSString stringWithFormat:@"%@ (.%@)", stem, ext];
        custom.fileExtension = ext;
        custom.defaultName = stem;
        custom.category = @"custom";
        custom.templatePath = fileURL.path;
        custom.enabled = YES;
        [result addObject:custom];
    }

    [QNFTemplateCatalog saveActiveTemplates:result];
    NSArray<NSDictionary *> *serialized = [QNFTemplateCatalog serializeTemplates:result];
    [[NSDistributedNotificationCenter defaultCenter]
        postNotificationName:kQNFTemplatesSyncNotification
                      object:nil
                    userInfo:@{@"templates": serialized}
          deliverImmediately:YES];

    return result;
}

+ (NSString *)sanitizeComponent:(NSString *)raw fallback:(NSString *)fallback {
    NSString *trimmed = [raw stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    trimmed = [trimmed stringByReplacingOccurrencesOfString:@"/" withString:@"-"];
    trimmed = [trimmed stringByReplacingOccurrencesOfString:@":" withString:@"-"];
    if (trimmed.length == 0 || [trimmed isEqualToString:@"."] || [trimmed isEqualToString:@".."]) {
        return fallback;
    }
    return trimmed;
}

+ (NSURL *)uniqueDestinationURLInDirectory:(NSURL *)dirURL
                                  baseName:(NSString *)baseName
                                 extension:(NSString *)extension {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *extSuffix = extension.length > 0 ? [@"." stringByAppendingString:extension] : @"";

    NSURL *candidate = [dirURL URLByAppendingPathComponent:[baseName stringByAppendingString:extSuffix]];
    if (![fm fileExistsAtPath:candidate.path]) {
        return candidate;
    }

    for (NSUInteger index = 2; index < 10000; index++) {
        NSString *numbered = [NSString stringWithFormat:@"%@ %lu%@", baseName, (unsigned long)index, extSuffix];
        candidate = [dirURL URLByAppendingPathComponent:numbered];
        if (![fm fileExistsAtPath:candidate.path]) {
            return candidate;
        }
    }

    NSString *uuid = [[NSUUID UUID].UUIDString substringToIndex:6];
    return [dirURL URLByAppendingPathComponent:[NSString stringWithFormat:@"%@-%@%@", baseName, uuid, extSuffix]];
}

+ (nullable NSURL *)bundledTemplateURLForExtension:(NSString *)extension {
    if (extension.length == 0) return nil;
    NSString *templateName = [NSString stringWithFormat:@"template.%@", extension.lowercaseString];

    // Allow user overrides via ~/Library/Application Support/QuickNewFile/Templates/template.<ext>
    NSURL *userOverride = [[self userTemplatesDirectoryURL] URLByAppendingPathComponent:templateName];
    if ([[NSFileManager defaultManager] fileExistsAtPath:userOverride.path]) {
        return userOverride;
    }

    NSString *resPath = [[NSBundle mainBundle] resourcePath];
    if (!resPath) return nil;
    NSString *fullPath = [[resPath stringByAppendingPathComponent:@"Templates"] stringByAppendingPathComponent:templateName];
    if ([[NSFileManager defaultManager] fileExistsAtPath:fullPath]) {
        return [NSURL fileURLWithPath:fullPath];
    }
    return nil;
}

+ (nullable NSURL *)createFileInDirectory:(NSString *)targetDir
                                 baseName:(NSString *)baseName
                                extension:(NSString *)extension
                       customTemplatePath:(nullable NSString *)customTemplatePath
                                    error:(NSError * _Nullable * _Nullable)error {
    @autoreleasepool {
        if (targetDir.length == 0) {
            if (error) {
                *error = [NSError errorWithDomain:@"QuickNewFile" code:1 userInfo:@{NSLocalizedDescriptionKey: @"目标文件夹路径为空"}];
            }
            return nil;
        }

        NSURL *dirURL = [NSURL fileURLWithPath:targetDir isDirectory:YES];
        BOOL isDir = NO;
        NSFileManager *fm = [NSFileManager defaultManager];
        if (![fm fileExistsAtPath:dirURL.path isDirectory:&isDir] || !isDir) {
            if (error) {
                *error = [NSError errorWithDomain:@"QuickNewFile" code:2 userInfo:@{NSLocalizedDescriptionKey: @"目标路径不是有效文件夹"}];
            }
            return nil;
        }

        NSString *safeBase = [self sanitizeComponent:baseName fallback:@"untitled"];
        NSString *safeExt = [extension stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@". \t\n"]];
        safeExt = [safeExt stringByReplacingOccurrencesOfString:@"/" withString:@""];

        NSURL *destURL = [self uniqueDestinationURLInDirectory:dirURL baseName:safeBase extension:safeExt];

        NSURL *sourceTemplateURL = nil;
        if (customTemplatePath.length > 0 && [fm fileExistsAtPath:customTemplatePath]) {
            sourceTemplateURL = [NSURL fileURLWithPath:customTemplatePath];
        } else {
            sourceTemplateURL = [self bundledTemplateURLForExtension:safeExt];
        }

        BOOL success = NO;
        if (sourceTemplateURL) {
            success = [fm copyItemAtURL:sourceTemplateURL toURL:destURL error:error];
        } else {
            success = [[NSData data] writeToURL:destURL options:NSDataWritingAtomic error:error];
        }

        if (!success) {
            return nil;
        }

        // Preserve clean permissions; make .sh scripts executable for developer convenience.
        if ([safeExt.lowercaseString isEqualToString:@"sh"]) {
            [fm setAttributes:@{NSFilePosixPermissions: @(0755)} ofItemAtPath:destURL.path error:nil];
        }

        return destURL;
    }
}

+ (nullable NSURL *)createCustomNamedFile:(NSString *)rawFilename
                              inDirectory:(NSString *)targetDir
                                    error:(NSError * _Nullable * _Nullable)error {
    NSString *trimmed = [rawFilename stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    trimmed = [trimmed stringByReplacingOccurrencesOfString:@"/" withString:@"-"];
    if (trimmed.length == 0 || [trimmed isEqualToString:@"."] || [trimmed isEqualToString:@".."]) {
        if (error) {
            *error = [NSError errorWithDomain:@"QuickNewFile" code:3 userInfo:@{NSLocalizedDescriptionKey: @"文件名无效"}];
        }
        return nil;
    }

    // Support dotfiles like ".env" or ".gitignore" where pathExtension is empty.
    if ([trimmed hasPrefix:@"."] && [trimmed rangeOfString:@"." options:NSBackwardsSearch].location == 0) {
        return [self createFileInDirectory:targetDir
                                  baseName:trimmed
                                 extension:@""
                        customTemplatePath:nil
                                     error:error];
    }

    NSString *ext = trimmed.pathExtension;
    NSString *base = ext.length > 0 ? trimmed.stringByDeletingPathExtension : trimmed;
    return [self createFileInDirectory:targetDir
                              baseName:base
                             extension:ext
                    customTemplatePath:nil
                                 error:error];
}

+ (nullable NSURL *)renameFileAtURL:(NSURL *)fileURL
                             toStem:(NSString *)newStem
                              error:(NSError * _Nullable * _Nullable)error {
    if (!fileURL) return nil;

    NSString *trimmed = [newStem stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (trimmed.length == 0) {
        return fileURL;
    }

    NSString *ext = fileURL.pathExtension;
    if (ext.length > 0) {
        NSString *dotExt = [@"." stringByAppendingString:ext];
        if (trimmed.length > dotExt.length &&
            [[trimmed lowercaseString] hasSuffix:[dotExt lowercaseString]]) {
            trimmed = [trimmed substringToIndex:(trimmed.length - dotExt.length)];
        }
    }

    NSString *safeStem = [self sanitizeComponent:trimmed fallback:fileURL.URLByDeletingPathExtension.lastPathComponent];
    NSString *currentFullName = fileURL.lastPathComponent;
    NSString *targetName = ext.length > 0 ? [NSString stringWithFormat:@"%@.%@", safeStem, ext] : safeStem;

    if ([targetName isEqualToString:currentFullName]) {
        return fileURL;
    }

    NSURL *parentDir = [fileURL URLByDeletingLastPathComponent];
    NSURL *destURL = [self uniqueDestinationURLInDirectory:parentDir baseName:safeStem extension:ext];
    if (![[NSFileManager defaultManager] moveItemAtURL:fileURL toURL:destURL error:error]) {
        return nil;
    }
    return destURL;
}

+ (double)currentResidentMemoryMB {
    struct mach_task_basic_info info;
    mach_msg_type_number_t count = MACH_TASK_BASIC_INFO_COUNT;
    kern_return_t kr = task_info(mach_task_self(), MACH_TASK_BASIC_INFO, (task_info_t)&info, &count);
    if (kr == KERN_SUCCESS) {
        return (double)info.resident_size / (1024.0 * 1024.0);
    }
    return 0.0;
}

@end
