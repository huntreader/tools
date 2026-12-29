#import <Foundation/Foundation.h>
#import "../Sources/Shared/QNFTemplateCatalog.h"
#import "../Sources/App/QNFFileCreator.h"

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        NSFileManager *fm = [NSFileManager defaultManager];
        NSString *tmpDir = [NSTemporaryDirectory() stringByAppendingPathComponent:[[NSUUID UUID] UUIDString]];
        NSError *err = nil;
        assert([fm createDirectoryAtPath:tmpDir withIntermediateDirectories:YES attributes:nil error:&err]);

        // 1. Default catalog sanity
        NSArray<QNFTemplateItem *> *defaults = [QNFTemplateCatalog defaultBuiltInTemplates];
        assert(defaults.count >= 14);

        // 2. Create txt, md, js, docx, xlsx, pptx, sh
        NSArray *cases = @[
            @[@"新建文本文档", @"txt"],
            @[@"新建Markdown", @"md"],
            @[@"index", @"js"],
            @[@"新建Word文档", @"docx"],
            @[@"新建Excel表格", @"xlsx"],
            @[@"新建演示文稿", @"pptx"],
            @[@"script", @"sh"],
        ];
        NSString *resTemplates = [NSString stringWithFormat:@"%@/Resources/Templates",
            [[NSFileManager defaultManager] currentDirectoryPath]];

        for (NSArray *pair in cases) {
            NSString *tmplPath = [NSString stringWithFormat:@"%@/template.%@", resTemplates, pair[1]];
            NSURL *url = [QNFFileCreator createFileInDirectory:tmpDir
                                                      baseName:pair[0]
                                                     extension:pair[1]
                                            customTemplatePath:tmplPath
                                                         error:&err];
            assert(url != nil);
            assert([fm fileExistsAtPath:url.path]);
        }

        // 3. Duplicate conflict auto-increment
        NSString *docxTmpl = [NSString stringWithFormat:@"%@/template.docx", resTemplates];
        NSURL *dup = [QNFFileCreator createFileInDirectory:tmpDir
                                                  baseName:@"新建Word文档"
                                                 extension:@"docx"
                                        customTemplatePath:docxTmpl
                                                     error:&err];
        assert(dup != nil);
        assert([dup.lastPathComponent isEqualToString:@"新建Word文档 2.docx"]);

        // 4. Custom filename including dotfiles and path traversal sanitization
        NSURL *dotEnv = [QNFFileCreator createCustomNamedFile:@".env" inDirectory:tmpDir error:&err];
        assert(dotEnv != nil);
        assert([dotEnv.lastPathComponent isEqualToString:@".env"]);

        NSURL *sanitized = [QNFFileCreator createCustomNamedFile:@"../evil/name.js" inDirectory:tmpDir error:&err];
        assert(sanitized != nil);
        assert([sanitized.URLByDeletingLastPathComponent.path isEqualToString:tmpDir]);

        // 5. Executable bit on .sh
        NSDictionary *attrs = [fm attributesOfItemAtPath:[tmpDir stringByAppendingPathComponent:@"script.sh"] error:nil];
        assert(([attrs[NSFilePosixPermissions] unsignedShortValue] & 0100) != 0);

        // 6. Instant rename behavior (stem, duplicate extension stripping, collision handling)
        NSURL *renamed = [QNFFileCreator renameFileAtURL:dup toStem:@"项目周报.docx" error:&err];
        assert(renamed != nil);
        assert([renamed.lastPathComponent isEqualToString:@"项目周报.docx"]);
        assert([fm fileExistsAtPath:renamed.path]);
        assert(![fm fileExistsAtPath:dup.path]);

        NSURL *anotherDocx = [QNFFileCreator createFileInDirectory:tmpDir
                                                          baseName:@"临时"
                                                         extension:@"docx"
                                                customTemplatePath:docxTmpl
                                                             error:&err];
        NSURL *renamedCollision = [QNFFileCreator renameFileAtURL:anotherDocx toStem:@"项目周报" error:&err];
        assert(renamedCollision != nil);
        assert([renamedCollision.lastPathComponent isEqualToString:@"项目周报 2.docx"]);

        // 7. Memory sanity (< 50 MB)
        double memMB = [QNFFileCreator currentResidentMemoryMB];
        printf("Test process RSS memory: %.2f MB\n", memMB);
        assert(memMB > 0.0 && memMB < 50.0);

        [fm removeItemAtPath:tmpDir error:nil];
        printf("All QNFFileCreator tests PASSED.\n");
    }
    return 0;
}
