#import "QNFTemplateCatalog.h"

NSString *const kQNFHostBundleIdentifier = @"com.quicknewfile.app";
NSString *const kQNFExtensionBundleIdentifier = @"com.quicknewfile.app.finder-extension";
NSString *const kQNFURLScheme = @"quicknewfile";
NSString *const kQNFTemplatesSyncNotification = @"com.quicknewfile.templatesDidChange";
NSString *const kQNFSavedCatalogDefaultsKey = @"QNFActiveTemplates";
NSString *const kQNFOpenAfterCreateDefaultsKey = @"QNFOpenAfterCreate";
NSString *const kQNFAutoRenameDefaultsKey = @"QNFAutoRenameOnCreate";

@implementation QNFTemplateItem

- (instancetype)initWithDictionary:(NSDictionary *)dict {
    self = [super init];
    if (self) {
        _title = [dict[@"title"] isKindOfClass:[NSString class]] ? [dict[@"title"] copy] : @"";
        _fileExtension = [dict[@"ext"] isKindOfClass:[NSString class]] ? [dict[@"ext"] copy] : @"txt";
        _defaultName = [dict[@"defaultName"] isKindOfClass:[NSString class]] ? [dict[@"defaultName"] copy] : @"untitled";
        _category = [dict[@"category"] isKindOfClass:[NSString class]] ? [dict[@"category"] copy] : @"document";
        _templatePath = [dict[@"templatePath"] isKindOfClass:[NSString class]] ? [dict[@"templatePath"] copy] : nil;
        NSNumber *enabledNum = dict[@"enabled"];
        _enabled = enabledNum ? [enabledNum boolValue] : YES;
    }
    return self;
}

- (NSDictionary *)toDictionary {
    NSMutableDictionary *dict = [NSMutableDictionary dictionaryWithCapacity:6];
    dict[@"title"] = self.title ?: @"";
    dict[@"ext"] = self.fileExtension ?: @"txt";
    dict[@"defaultName"] = self.defaultName ?: @"untitled";
    dict[@"category"] = self.category ?: @"document";
    dict[@"enabled"] = @(self.enabled);
    if (self.templatePath.length > 0) {
        dict[@"templatePath"] = self.templatePath;
    }
    return dict;
}

@end

@implementation QNFTemplateCatalog

+ (NSArray<QNFTemplateItem *> *)defaultBuiltInTemplates {
    NSArray<NSDictionary *> *specs = @[
        // Documents
        @{@"title": @"文本文档 (.txt)",       @"ext": @"txt",  @"defaultName": @"新建文本文档",     @"category": @"document", @"enabled": @YES},
        @{@"title": @"Markdown (.md)",        @"ext": @"md",   @"defaultName": @"新建Markdown",     @"category": @"document", @"enabled": @YES},
        @{@"title": @"Word 文档 (.docx)",     @"ext": @"docx", @"defaultName": @"新建Word文档",     @"category": @"document", @"enabled": @YES},
        @{@"title": @"Excel 表格 (.xlsx)",    @"ext": @"xlsx", @"defaultName": @"新建Excel表格",    @"category": @"document", @"enabled": @YES},
        @{@"title": @"PowerPoint (.pptx)",    @"ext": @"pptx", @"defaultName": @"新建演示文稿",     @"category": @"document", @"enabled": @YES},
        @{@"title": @"富文本 (.rtf)",         @"ext": @"rtf",  @"defaultName": @"新建富文本文档",   @"category": @"document", @"enabled": @YES},
        // Code & Config
        @{@"title": @"JavaScript (.js)",      @"ext": @"js",   @"defaultName": @"index",            @"category": @"code",     @"enabled": @YES},
        @{@"title": @"TypeScript (.ts)",      @"ext": @"ts",   @"defaultName": @"index",            @"category": @"code",     @"enabled": @YES},
        @{@"title": @"Python (.py)",          @"ext": @"py",   @"defaultName": @"main",             @"category": @"code",     @"enabled": @YES},
        @{@"title": @"JSON (.json)",          @"ext": @"json", @"defaultName": @"data",             @"category": @"code",     @"enabled": @YES},
        @{@"title": @"HTML (.html)",          @"ext": @"html", @"defaultName": @"index",            @"category": @"code",     @"enabled": @YES},
        @{@"title": @"CSS (.css)",            @"ext": @"css",  @"defaultName": @"style",            @"category": @"code",     @"enabled": @YES},
        @{@"title": @"Shell 脚本 (.sh)",      @"ext": @"sh",   @"defaultName": @"script",           @"category": @"code",     @"enabled": @YES},
        @{@"title": @"YAML (.yml)",           @"ext": @"yml",  @"defaultName": @"config",           @"category": @"code",     @"enabled": @YES},
    ];
    return [self deserializeTemplates:specs];
}

+ (NSArray<NSDictionary *> *)serializeTemplates:(NSArray<QNFTemplateItem *> *)items {
    NSMutableArray<NSDictionary *> *out = [NSMutableArray arrayWithCapacity:items.count];
    for (QNFTemplateItem *item in items) {
        [out addObject:[item toDictionary]];
    }
    return out;
}

+ (NSArray<QNFTemplateItem *> *)deserializeTemplates:(NSArray<NSDictionary *> *)dicts {
    NSMutableArray<QNFTemplateItem *> *out = [NSMutableArray arrayWithCapacity:dicts.count];
    for (NSDictionary *dict in dicts) {
        if ([dict isKindOfClass:[NSDictionary class]]) {
            [out addObject:[[QNFTemplateItem alloc] initWithDictionary:dict]];
        }
    }
    return out;
}

+ (NSArray<QNFTemplateItem *> *)loadActiveTemplates {
    NSArray *saved = [[NSUserDefaults standardUserDefaults] arrayForKey:kQNFSavedCatalogDefaultsKey];
    if ([saved isKindOfClass:[NSArray class]] && saved.count > 0) {
        NSArray<QNFTemplateItem *> *items = [self deserializeTemplates:saved];
        if (items.count > 0) {
            return items;
        }
    }
    return [self defaultBuiltInTemplates];
}

+ (void)saveActiveTemplates:(NSArray<QNFTemplateItem *> *)items {
    NSArray<NSDictionary *> *serialized = [self serializeTemplates:items];
    [[NSUserDefaults standardUserDefaults] setObject:serialized forKey:kQNFSavedCatalogDefaultsKey];
}

@end
