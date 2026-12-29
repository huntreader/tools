#import <Cocoa/Cocoa.h>
#import <FinderSync/FinderSync.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import <os/log.h>
#import <pwd.h>
#import "../Shared/QNFTemplateCatalog.h"

static const NSInteger kQNFTemplateTagBase = 1000;

@interface FinderSync : FIFinderSync
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSImage *> *iconCache;
@property (nonatomic, copy) NSArray<QNFTemplateItem *> *renderedTemplates;
@property (nonatomic, strong, nullable) NSURL *lastTargetDirURL;
@end

@implementation FinderSync

- (instancetype)init {
    self = [super init];
    if (self) {
        _iconCache = [NSMutableDictionary dictionaryWithCapacity:16];
        _renderedTemplates = @[];
        [self updateMonitoredVolumes];

        NSNotificationCenter *wsCenter = [[NSWorkspace sharedWorkspace] notificationCenter];
        [wsCenter addObserver:self
                     selector:@selector(updateMonitoredVolumes)
                         name:NSWorkspaceDidMountNotification
                       object:nil];
        [wsCenter addObserver:self
                     selector:@selector(updateMonitoredVolumes)
                         name:NSWorkspaceDidUnmountNotification
                       object:nil];

        [[NSDistributedNotificationCenter defaultCenter] addObserver:self
                                                            selector:@selector(handleTemplatesSyncNotification:)
                                                                name:kQNFTemplatesSyncNotification
                                                              object:nil
                                                  suspensionBehavior:NSNotificationSuspensionBehaviorDeliverImmediately];
    }
    return self;
}

- (void)dealloc {
    [[[NSWorkspace sharedWorkspace] notificationCenter] removeObserver:self];
    [[NSDistributedNotificationCenter defaultCenter] removeObserver:self];
}

- (void)updateMonitoredVolumes {
    // Pattern from nikgrbn/finder-menu: monitor all non-hidden mounted volumes so local and external drives work.
    NSMutableSet<NSURL *> *urls = [NSMutableSet set];
    NSArray<NSURL *> *volumes = [[NSFileManager defaultManager]
        mountedVolumeURLsIncludingResourceValuesForKeys:nil
                                               options:NSVolumeEnumerationSkipHiddenVolumes];
    if (volumes.count > 0) {
        [urls addObjectsFromArray:volumes];
    } else {
        [urls addObject:[NSURL fileURLWithPath:@"/"]];
    }
    [FIFinderSyncController defaultController].directoryURLs = urls;
}

- (void)handleTemplatesSyncNotification:(NSNotification *)note {
    NSArray *templates = note.userInfo[@"templates"];
    if ([templates isKindOfClass:[NSArray class]] && templates.count > 0) {
        [[NSUserDefaults standardUserDefaults] setObject:templates forKey:kQNFSavedCatalogDefaultsKey];
        [self.iconCache removeAllObjects];
    }
}

#pragma mark - Toolbar Icon

- (NSString *)toolbarItemName {
    return @"新建文档";
}

- (NSString *)toolbarItemToolTip {
    return @"在当前目录新建文档";
}

- (NSImage *)toolbarItemImage {
    NSImage *img = [NSImage imageWithSystemSymbolName:@"doc.badge.plus" accessibilityDescription:@"新建文档"];
    if (img) {
        img.template = YES;
        return img;
    }
    return [NSImage imageNamed:NSImageNameAddTemplate];
}

#pragma mark - Context Menu (一级菜单 + 二级文档类型子菜单)

- (NSMenu *)menuForMenuKind:(FIMenuKind)menuKind {
    switch (menuKind) {
        case FIMenuKindContextualMenuForContainer:
        case FIMenuKindContextualMenuForItems:
        case FIMenuKindToolbarItemMenu:
            break;
        default:
            return nil;
    }

    // Snapshot target folder while Finder's contextual menu context is active.
    self.lastTargetDirURL = [self resolveTargetDirectoryURL];

    NSMenu *submenu = [self buildTemplatesSubmenu];
    if (menuKind == FIMenuKindToolbarItemMenu) {
        return submenu;
    }

    NSMenu *rootMenu = [[NSMenu alloc] initWithTitle:@""];
    NSMenuItem *parentItem = [[NSMenuItem alloc] initWithTitle:@"新建文档" action:nil keyEquivalent:@""];
    NSImage *parentIcon = [[NSBundle bundleForClass:[self class]] imageForResource:@"MenuIcon"];
    if (parentIcon) {
        parentIcon = [parentIcon copy];
        parentIcon.size = NSMakeSize(16, 16);
        parentIcon.template = NO;
        parentItem.image = parentIcon;
    } else {
        NSImage *fallbackIcon = [NSImage imageWithSystemSymbolName:@"doc.badge.plus" accessibilityDescription:@"新建文档"];
        if (fallbackIcon) {
            fallbackIcon.template = YES;
            parentItem.image = fallbackIcon;
        }
    }
    parentItem.submenu = submenu;
    [rootMenu addItem:parentItem];
    return rootMenu;
}

- (NSMenu *)buildTemplatesSubmenu {
    NSMenu *submenu = [[NSMenu alloc] initWithTitle:@"新建文档"];
    NSArray<QNFTemplateItem *> *templates = [QNFTemplateCatalog loadActiveTemplates];

    NSMutableArray<QNFTemplateItem *> *docs = [NSMutableArray array];
    NSMutableArray<QNFTemplateItem *> *codes = [NSMutableArray array];
    NSMutableArray<QNFTemplateItem *> *customs = [NSMutableArray array];
    NSMutableArray<QNFTemplateItem *> *rendered = [NSMutableArray arrayWithCapacity:templates.count];

    for (QNFTemplateItem *item in templates) {
        if (!item.enabled) continue;
        if ([item.category isEqualToString:@"code"]) {
            [codes addObject:item];
        } else if ([item.category isEqualToString:@"custom"]) {
            [customs addObject:item];
        } else {
            [docs addObject:item];
        }
    }

    [self appendTemplateItems:docs toMenu:submenu renderedList:rendered];

    if (docs.count > 0 && codes.count > 0) {
        [submenu addItem:[NSMenuItem separatorItem]];
    }
    [self appendTemplateItems:codes toMenu:submenu renderedList:rendered];

    if (customs.count > 0) {
        [submenu addItem:[NSMenuItem separatorItem]];
        [self appendTemplateItems:customs toMenu:submenu renderedList:rendered];
    }

    self.renderedTemplates = rendered;

    [submenu addItem:[NSMenuItem separatorItem]];

    NSMenuItem *customPromptItem = [[NSMenuItem alloc] initWithTitle:@"自定义文件名..."
                                                              action:@selector(createCustomFileAction:)
                                                       keyEquivalent:@""];
    customPromptItem.target = self;
    NSImage *editIcon = [NSImage imageWithSystemSymbolName:@"square.and.pencil" accessibilityDescription:@"自定义"];
    if (editIcon) {
        editIcon.template = YES;
        customPromptItem.image = editIcon;
    }
    [submenu addItem:customPromptItem];

    NSMenuItem *openTemplatesItem = [[NSMenuItem alloc] initWithTitle:@"管理/添加模板..."
                                                               action:@selector(openTemplatesAction:)
                                                        keyEquivalent:@""];
    openTemplatesItem.target = self;
    NSImage *folderIcon = [NSImage imageWithSystemSymbolName:@"folder.badge.gearshape" accessibilityDescription:@"管理模板"];
    if (folderIcon) {
        folderIcon.template = YES;
        openTemplatesItem.image = folderIcon;
    }
    [submenu addItem:openTemplatesItem];

    return submenu;
}

- (void)appendTemplateItems:(NSArray<QNFTemplateItem *> *)items
                       toMenu:(NSMenu *)menu
                 renderedList:(NSMutableArray<QNFTemplateItem *> *)renderedList {
    for (QNFTemplateItem *tmpl in items) {
        NSInteger idx = (NSInteger)renderedList.count;
        [renderedList addObject:tmpl];

        NSMenuItem *menuItem = [[NSMenuItem alloc] initWithTitle:tmpl.title
                                                          action:@selector(createFromTemplateAction:)
                                                   keyEquivalent:@""];
        menuItem.target = self;
        // FinderSync XPC menu serialization strips non-plist representedObject instances, so identify by tag + title.
        menuItem.tag = kQNFTemplateTagBase + idx;
        menuItem.image = [self iconForExtension:tmpl.fileExtension];
        [menu addItem:menuItem];
    }
}

- (NSImage *)iconForExtension:(NSString *)ext {
    NSString *key = ext.lowercaseString ?: @"txt";
    NSImage *cached = self.iconCache[key];
    if (cached) {
        return cached;
    }

    NSImage *icon = nil;
    UTType *utType = [UTType typeWithFilenameExtension:key];
    if (utType) {
        icon = [[NSWorkspace sharedWorkspace] iconForContentType:utType];
    }
    if (!icon) {
        icon = [NSImage imageWithSystemSymbolName:@"doc" accessibilityDescription:key];
    }
    if (icon) {
        NSImage *resized = [icon copy];
        resized.size = NSMakeSize(16, 16);
        if (self.iconCache.count < 48) {
            self.iconCache[key] = resized;
        }
        return resized;
    }
    return nil;
}

#pragma mark - Template & Directory Resolution

- (nullable QNFTemplateItem *)templateForMenuItem:(NSMenuItem *)sender {
    NSInteger idx = sender.tag - kQNFTemplateTagBase;
    if (idx >= 0 && idx < (NSInteger)self.renderedTemplates.count) {
        return self.renderedTemplates[(NSUInteger)idx];
    }

    NSString *title = sender.title;
    if (title.length > 0) {
        for (QNFTemplateItem *item in self.renderedTemplates) {
            if ([item.title isEqualToString:title]) {
                return item;
            }
        }
        for (QNFTemplateItem *item in [QNFTemplateCatalog loadActiveTemplates]) {
            if ([item.title isEqualToString:title]) {
                return item;
            }
        }
    }
    return nil;
}

- (nullable NSURL *)realDesktopURL {
    struct passwd *pw = getpwuid(getuid());
    if (pw && pw->pw_dir) {
        NSString *home = [NSString stringWithUTF8String:pw->pw_dir];
        return [NSURL fileURLWithPath:[home stringByAppendingPathComponent:@"Desktop"] isDirectory:YES];
    }
    return nil;
}

- (nullable NSURL *)resolveTargetDirectoryURL {
    FIFinderSyncController *controller = [FIFinderSyncController defaultController];
    NSArray<NSURL *> *selected = [controller selectedItemURLs];
    NSURL *targeted = [controller targetedURL];

    if (selected.count == 1) {
        NSURL *single = selected.firstObject;
        NSNumber *isDir = nil;
        NSNumber *isPkg = nil;
        [single getResourceValue:&isDir forKey:NSURLIsDirectoryKey error:nil];
        [single getResourceValue:&isPkg forKey:NSURLIsPackageKey error:nil];
        if ([isDir boolValue] && ![isPkg boolValue]) {
            return single;
        }
        if (targeted) {
            return targeted;
        }
        return [single URLByDeletingLastPathComponent];
    }

    if (targeted) {
        return targeted;
    }
    if (selected.count > 0) {
        return [selected.firstObject URLByDeletingLastPathComponent];
    }
    return nil;
}

- (nullable NSURL *)effectiveTargetDirectoryURL {
    return [self resolveTargetDirectoryURL] ?: self.lastTargetDirURL ?: [self realDesktopURL];
}

#pragma mark - Actions

- (void)createFromTemplateAction:(NSMenuItem *)sender {
    QNFTemplateItem *tmpl = [self templateForMenuItem:sender];
    if (!tmpl) {
        os_log_error(OS_LOG_DEFAULT, "QuickNewFileExtension: could not resolve template for item title=%{public}@ tag=%ld", sender.title, (long)sender.tag);
        return;
    }

    NSURL *targetDir = [self effectiveTargetDirectoryURL];
    if (!targetDir) {
        os_log_error(OS_LOG_DEFAULT, "QuickNewFileExtension: could not resolve target directory");
        return;
    }

    NSURLComponents *components = [[NSURLComponents alloc] init];
    components.scheme = kQNFURLScheme;
    components.host = @"create";

    NSMutableArray<NSURLQueryItem *> *queryItems = [NSMutableArray arrayWithArray:@[
        [NSURLQueryItem queryItemWithName:@"dir" value:targetDir.path],
        [NSURLQueryItem queryItemWithName:@"ext" value:tmpl.fileExtension],
        [NSURLQueryItem queryItemWithName:@"name" value:tmpl.defaultName],
    ]];
    if (tmpl.templatePath.length > 0) {
        [queryItems addObject:[NSURLQueryItem queryItemWithName:@"templatePath" value:tmpl.templatePath]];
    }
    components.queryItems = queryItems;

    [self dispatchActionURL:components.URL activatesHost:NO];
}

- (void)createCustomFileAction:(NSMenuItem *)sender {
    NSURL *targetDir = [self effectiveTargetDirectoryURL];
    if (!targetDir) return;

    NSURLComponents *components = [[NSURLComponents alloc] init];
    components.scheme = kQNFURLScheme;
    components.host = @"prompt";
    components.queryItems = @[
        [NSURLQueryItem queryItemWithName:@"dir" value:targetDir.path],
    ];
    [self dispatchActionURL:components.URL activatesHost:YES];
}

- (void)openTemplatesAction:(NSMenuItem *)sender {
    NSURLComponents *components = [[NSURLComponents alloc] init];
    components.scheme = kQNFURLScheme;
    components.host = @"templates";
    [self dispatchActionURL:components.URL activatesHost:NO];
}

- (void)dispatchActionURL:(nullable NSURL *)url activatesHost:(BOOL)activatesHost {
    if (!url) return;
    NSWorkspaceOpenConfiguration *config = [NSWorkspaceOpenConfiguration configuration];
    config.activates = activatesHost;
    config.addsToRecentItems = NO;

    [[NSWorkspace sharedWorkspace] openURL:url
                             configuration:config
                         completionHandler:^(NSRunningApplication * _Nullable app, NSError * _Nullable error) {
        if (error) {
            os_log_error(OS_LOG_DEFAULT, "QuickNewFileExtension: openURL config failed: %{public}@", error.localizedDescription);
            dispatch_async(dispatch_get_main_queue(), ^{
                [[NSWorkspace sharedWorkspace] openURL:url];
            });
        }
    }];
}

@end
