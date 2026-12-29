#import "AppDelegate.h"
#import "QNFFileCreator.h"
#import "../Shared/QNFTemplateCatalog.h"
#import <ApplicationServices/ApplicationServices.h>

static NSString *const kLaunchAgentLabel = @"com.quicknewfile.app";

@interface AppDelegate () <NSWindowDelegate, NSTextFieldDelegate>
@property (nonatomic, strong) NSStatusItem *statusItem;
@property (nonatomic, strong) NSMenuItem *autoRenameItem;
@property (nonatomic, strong) NSMenuItem *accessibilityItem;
@property (nonatomic, strong) NSMenuItem *openAfterCreateItem;
@property (nonatomic, strong) NSMenuItem *launchAtLoginItem;
@property (nonatomic, strong) NSMenuItem *memoryItem;
@property (nonatomic, strong) dispatch_source_t dirMonitorSource;
@property (nonatomic, assign) int dirFD;

// Ephemeral instant-rename panel (allocated on demand, released on close)
@property (nonatomic, strong, nullable) NSPanel *renamePanel;
@property (nonatomic, strong, nullable) NSTextField *renameField;
@property (nonatomic, strong, nullable) NSURL *pendingRenameFileURL;
@property (nonatomic, strong, nullable) NSRunningApplication *previousFrontApp;
@end

@implementation AppDelegate

- (void)applicationDidFinishLaunching:(NSNotification *)notification {
    [[NSUserDefaults standardUserDefaults] registerDefaults:@{
        kQNFAutoRenameDefaultsKey: @YES,
        kQNFOpenAfterCreateDefaultsKey: @NO,
    }];
    [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];
    [self setupStatusItem];
    [QNFFileCreator refreshAndSyncTemplates];
    [self startWatchingTemplatesDirectory];
    [self ensureFinderExtensionEnabled];
}

- (void)dealloc {
    [self stopWatchingTemplatesDirectory];
}

- (void)application:(NSApplication *)application openURLs:(NSArray<NSURL *> *)urls {
    for (NSURL *url in urls) {
        [self handleIncomingURL:url];
    }
}

#pragma mark - Status Bar Menu (极简低内存菜单栏)

- (void)setupStatusItem {
    self.statusItem = [[NSStatusBar systemStatusBar] statusItemWithLength:NSVariableStatusItemLength];
    NSImage *icon = [NSImage imageWithSystemSymbolName:@"doc.badge.plus" accessibilityDescription:@"QuickNewFile"];
    if (icon) {
        icon.template = YES;
        self.statusItem.button.image = icon;
    } else {
        self.statusItem.button.title = @"+文件";
    }
    self.statusItem.button.toolTip = @"QuickNewFile - Finder 右键新建文档";

    NSMenu *menu = [[NSMenu alloc] initWithTitle:@"QuickNewFile"];
    menu.delegate = self;

    NSMenuItem *header = [[NSMenuItem alloc] initWithTitle:@"QuickNewFile（Finder 右键新建文档）" action:nil keyEquivalent:@""];
    header.enabled = NO;
    [menu addItem:header];
    [menu addItem:[NSMenuItem separatorItem]];

    NSMenuItem *enableExt = [[NSMenuItem alloc] initWithTitle:@"打开系统设置启用 Finder 扩展..."
                                                      action:@selector(openFinderExtensionSettings:)
                                               keyEquivalent:@""];
    enableExt.target = self;
    [menu addItem:enableExt];

    NSMenuItem *openTemplates = [[NSMenuItem alloc] initWithTitle:@"打开自定义模板目录..."
                                                          action:@selector(openTemplatesDirectory:)
                                                   keyEquivalent:@""];
    openTemplates.target = self;
    [menu addItem:openTemplates];

    NSMenuItem *refreshItem = [[NSMenuItem alloc] initWithTitle:@"刷新并同步模板"
                                                         action:@selector(refreshTemplatesAction:)
                                                  keyEquivalent:@"r"];
    refreshItem.target = self;
    [menu addItem:refreshItem];

    [menu addItem:[NSMenuItem separatorItem]];

    self.autoRenameItem = [[NSMenuItem alloc] initWithTitle:@"生成后立即重命名"
                                                     action:@selector(toggleAutoRename:)
                                              keyEquivalent:@""];
    self.autoRenameItem.target = self;
    [menu addItem:self.autoRenameItem];

    self.accessibilityItem = [[NSMenuItem alloc] initWithTitle:@"授权 Finder 原地重命名（辅助功能）..."
                                                        action:@selector(requestAccessibilityAction:)
                                                 keyEquivalent:@""];
    self.accessibilityItem.target = self;
    [menu addItem:self.accessibilityItem];

    self.openAfterCreateItem = [[NSMenuItem alloc] initWithTitle:@"创建后自动打开文档"
                                                          action:@selector(toggleOpenAfterCreate:)
                                                   keyEquivalent:@""];
    self.openAfterCreateItem.target = self;
    [menu addItem:self.openAfterCreateItem];

    self.launchAtLoginItem = [[NSMenuItem alloc] initWithTitle:@"开机自动启动"
                                                        action:@selector(toggleLaunchAtLogin:)
                                                 keyEquivalent:@""];
    self.launchAtLoginItem.target = self;
    [menu addItem:self.launchAtLoginItem];

    [menu addItem:[NSMenuItem separatorItem]];

    self.memoryItem = [[NSMenuItem alloc] initWithTitle:@"内存占用: 计算中..." action:nil keyEquivalent:@""];
    self.memoryItem.enabled = NO;
    [menu addItem:self.memoryItem];

    [menu addItem:[NSMenuItem separatorItem]];

    NSMenuItem *quitItem = [[NSMenuItem alloc] initWithTitle:@"退出 QuickNewFile"
                                                      action:@selector(terminate:)
                                               keyEquivalent:@"q"];
    quitItem.target = NSApp;
    [menu addItem:quitItem];

    self.statusItem.menu = menu;
}

- (void)menuWillOpen:(NSMenu *)menu {
    BOOL autoRename = [[NSUserDefaults standardUserDefaults] boolForKey:kQNFAutoRenameDefaultsKey];
    self.autoRenameItem.state = autoRename ? NSControlStateValueOn : NSControlStateValueOff;

    BOOL axTrusted = AXIsProcessTrusted();
    self.accessibilityItem.title = axTrusted
        ? @"Finder 原地重命名（已授权辅助功能）"
        : @"授权 Finder 原地重命名（辅助功能）...";
    self.accessibilityItem.state = axTrusted ? NSControlStateValueOn : NSControlStateValueOff;

    BOOL openAfter = [[NSUserDefaults standardUserDefaults] boolForKey:kQNFOpenAfterCreateDefaultsKey];
    self.openAfterCreateItem.state = openAfter ? NSControlStateValueOn : NSControlStateValueOff;
    self.launchAtLoginItem.state = [self isLaunchAgentInstalled] ? NSControlStateValueOn : NSControlStateValueOff;

    double memMB = [QNFFileCreator currentResidentMemoryMB];
    self.memoryItem.title = [NSString stringWithFormat:@"当前内存占用: %.1f MB", memMB];
}

#pragma mark - URL Handling

- (void)handleIncomingURL:(NSURL *)url {
    if (![url.scheme.lowercaseString isEqualToString:kQNFURLScheme]) return;

    NSURLComponents *components = [NSURLComponents componentsWithURL:url resolvingAgainstBaseURL:NO];
    NSMutableDictionary<NSString *, NSString *> *params = [NSMutableDictionary dictionary];
    for (NSURLQueryItem *item in components.queryItems) {
        if (item.name && item.value) {
            params[item.name] = item.value;
        }
    }

    NSString *action = components.host.lowercaseString;
    if ([action isEqualToString:@"create"]) {
        NSString *dir = params[@"dir"];
        NSString *ext = params[@"ext"] ?: @"txt";
        NSString *name = params[@"name"] ?: @"untitled";
        NSString *templatePath = params[@"templatePath"];
        NSError *error = nil;
        NSURL *created = [QNFFileCreator createFileInDirectory:dir
                                                    baseName:name
                                                   extension:ext
                                          customTemplatePath:templatePath
                                                       error:&error];
        if (!created) {
            if (error) [self showErrorAlert:error.localizedDescription];
            return;
        }

        [self handlePostCreateBehaviorForURL:created];
    } else if ([action isEqualToString:@"prompt"]) {
        NSString *dir = params[@"dir"];
        [self promptForCustomFilenameInDirectory:dir];
    } else if ([action isEqualToString:@"templates"]) {
        [self openTemplatesDirectory:nil];
    }
}

#pragma mark - Instant Rename (生成即重命名)

- (void)handlePostCreateBehaviorForURL:(NSURL *)fileURL {
    BOOL autoRename = [[NSUserDefaults standardUserDefaults] boolForKey:kQNFAutoRenameDefaultsKey];
    if (!autoRename) {
        [self revealAndMaybeOpenURL:fileURL];
        return;
    }

    if (AXIsProcessTrusted()) {
        [self triggerFinderInlineRenameForURL:fileURL];
    } else {
        [self showInstantRenamePanelForURL:fileURL];
    }
}

- (void)triggerFinderInlineRenameForURL:(NSURL *)fileURL {
    dispatch_async(dispatch_get_main_queue(), ^{
        [[NSWorkspace sharedWorkspace] activateFileViewerSelectingURLs:@[fileURL]];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.18 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            CGEventRef keyDown = CGEventCreateKeyboardEvent(NULL, (CGKeyCode)36, true);
            CGEventRef keyUp = CGEventCreateKeyboardEvent(NULL, (CGKeyCode)36, false);
            if (keyDown && keyUp) {
                CGEventPost(kCGHIDEventTap, keyDown);
                CGEventPost(kCGHIDEventTap, keyUp);
            }
            if (keyDown) CFRelease(keyDown);
            if (keyUp) CFRelease(keyUp);
        });
    });
}

- (void)showInstantRenamePanelForURL:(NSURL *)fileURL {
    dispatch_async(dispatch_get_main_queue(), ^{
        [self dismissRenamePanelRestoreFocus:NO];

        self.previousFrontApp = [[NSWorkspace sharedWorkspace] frontmostApplication];
        self.pendingRenameFileURL = fileURL;

        NSString *ext = fileURL.pathExtension;
        NSString *stem = ext.length > 0 ? fileURL.URLByDeletingPathExtension.lastPathComponent : fileURL.lastPathComponent;
        NSString *extBadgeText = ext.length > 0 ? [@"." stringByAppendingString:ext] : @"";

        CGFloat width = 370.0;
        CGFloat height = 84.0;
        NSPoint mouse = [NSEvent mouseLocation];
        NSScreen *screen = [NSScreen mainScreen];
        for (NSScreen *s in [NSScreen screens]) {
            if (NSPointInRect(mouse, s.frame)) {
                screen = s;
                break;
            }
        }
        NSRect vis = screen ? screen.visibleFrame : NSMakeRect(0, 0, 1280, 800);
        CGFloat originX = fmin(fmax(mouse.x - width * 0.5, NSMinX(vis) + 12.0), NSMaxX(vis) - width - 12.0);
        CGFloat originY = fmin(fmax(mouse.y - height * 0.5, NSMinY(vis) + 12.0), NSMaxY(vis) - height - 12.0);

        NSPanel *panel = [[NSPanel alloc] initWithContentRect:NSMakeRect(originX, originY, width, height)
                                                    styleMask:(NSWindowStyleMaskTitled | NSWindowStyleMaskClosable)
                                                      backing:NSBackingStoreBuffered
                                                        defer:NO];
        panel.title = @"重命名新建文档";
        panel.level = NSFloatingWindowLevel;
        panel.releasedWhenClosed = NO;
        panel.delegate = self;

        NSView *content = panel.contentView;
        NSTextField *field = [[NSTextField alloc] initWithFrame:NSMakeRect(14, 44, extBadgeText.length > 0 ? 270 : 342, 24)];
        field.stringValue = stem ?: @"";
        field.font = [NSFont systemFontOfSize:13.0];
        field.delegate = self;
        [content addSubview:field];

        if (extBadgeText.length > 0) {
            NSTextField *extLabel = [NSTextField labelWithString:extBadgeText];
            extLabel.frame = NSMakeRect(288, 46, 68, 20);
            extLabel.font = [NSFont monospacedSystemFontOfSize:12.5 weight:NSFontWeightMedium];
            extLabel.textColor = [NSColor secondaryLabelColor];
            extLabel.lineBreakMode = NSLineBreakByTruncatingTail;
            [content addSubview:extLabel];
        }

        NSButton *okBtn = [NSButton buttonWithTitle:@"确定" target:self action:@selector(confirmRenameAction:)];
        okBtn.frame = NSMakeRect(282, 10, 74, 26);
        okBtn.keyEquivalent = @"\r";
        [content addSubview:okBtn];

        NSButton *cancelBtn = [NSButton buttonWithTitle:@"保持默认" target:self action:@selector(cancelRenameAction:)];
        cancelBtn.frame = NSMakeRect(190, 10, 86, 26);
        cancelBtn.keyEquivalent = @"\033";
        [content addSubview:cancelBtn];

        self.renamePanel = panel;
        self.renameField = field;

        [NSApp activateIgnoringOtherApps:YES];
        [panel makeKeyAndOrderFront:nil];
        [panel makeFirstResponder:field];
        [field selectText:nil];
    });
}

- (void)confirmRenameAction:(id)sender {
    NSURL *targetURL = self.pendingRenameFileURL;
    NSString *newStem = self.renameField.stringValue ?: @"";
    [self dismissRenamePanelRestoreFocus:YES];

    if (!targetURL) return;
    NSError *error = nil;
    NSURL *finalURL = [QNFFileCreator renameFileAtURL:targetURL toStem:newStem error:&error];
    if (!finalURL) {
        if (error) [self showErrorAlert:error.localizedDescription];
        return;
    }
    [self revealAndMaybeOpenURL:finalURL];
}

- (void)cancelRenameAction:(id)sender {
    NSURL *targetURL = self.pendingRenameFileURL;
    [self dismissRenamePanelRestoreFocus:YES];
    if (targetURL) {
        [self revealAndMaybeOpenURL:targetURL];
    }
}

- (BOOL)control:(NSControl *)control textView:(NSTextView *)textView doCommandBySelector:(SEL)commandSelector {
    if (commandSelector == @selector(cancelOperation:)) {
        [self cancelRenameAction:nil];
        return YES;
    }
    return NO;
}

- (void)windowWillClose:(NSNotification *)notification {
    if (notification.object == self.renamePanel) {
        self.renamePanel = nil;
        self.renameField = nil;
        self.pendingRenameFileURL = nil;
        if (self.previousFrontApp && ![self.previousFrontApp.bundleIdentifier isEqualToString:kQNFHostBundleIdentifier]) {
            [self.previousFrontApp activateWithOptions:0];
        }
        self.previousFrontApp = nil;
    }
}

- (void)dismissRenamePanelRestoreFocus:(BOOL)restoreFocus {
    NSPanel *panel = self.renamePanel;
    NSRunningApplication *prev = self.previousFrontApp;
    self.renamePanel = nil;
    self.renameField = nil;
    self.pendingRenameFileURL = nil;
    self.previousFrontApp = nil;

    if (panel) {
        panel.delegate = nil;
        [panel orderOut:nil];
        [panel close];
    }
    if (restoreFocus && prev && ![prev.bundleIdentifier isEqualToString:kQNFHostBundleIdentifier]) {
        [prev activateWithOptions:0];
    }
}

- (void)revealAndMaybeOpenURL:(NSURL *)fileURL {
    dispatch_async(dispatch_get_main_queue(), ^{
        NSString *parentPath = fileURL.URLByDeletingLastPathComponent.path;
        NSString *desktopPath = [NSHomeDirectory() stringByAppendingPathComponent:@"Desktop"];
        if (![parentPath isEqualToString:desktopPath]) {
            [[NSWorkspace sharedWorkspace] activateFileViewerSelectingURLs:@[fileURL]];
        }
        BOOL openAfter = [[NSUserDefaults standardUserDefaults] boolForKey:kQNFOpenAfterCreateDefaultsKey];
        if (openAfter) {
            [[NSWorkspace sharedWorkspace] openURL:fileURL];
        }
    });
}

- (void)promptForCustomFilenameInDirectory:(nullable NSString *)dirPath {
    if (dirPath.length == 0) return;

    dispatch_async(dispatch_get_main_queue(), ^{
        NSRunningApplication *prev = [[NSWorkspace sharedWorkspace] frontmostApplication];
        [NSApp activateIgnoringOtherApps:YES];

        NSAlert *alert = [[NSAlert alloc] init];
        alert.messageText = @"新建自定义文件";
        alert.informativeText = @"请输入完整文件名及后缀（例如：notes.docx、app.js、README.md、.env）：";
        [alert addButtonWithTitle:@"创建"];
        [alert addButtonWithTitle:@"取消"];

        NSTextField *input = [[NSTextField alloc] initWithFrame:NSMakeRect(0, 0, 300, 24)];
        input.stringValue = @"untitled.txt";
        alert.accessoryView = input;
        alert.window.initialFirstResponder = input;

        NSModalResponse response = [alert runModal];
        if (response == NSAlertFirstButtonReturn) {
            NSError *error = nil;
            NSURL *created = [QNFFileCreator createCustomNamedFile:input.stringValue
                                                       inDirectory:dirPath
                                                             error:&error];
            if (created) {
                [self revealAndMaybeOpenURL:created];
            } else if (error) {
                [self showErrorAlert:error.localizedDescription];
            }
        }
        if (prev && ![prev.bundleIdentifier isEqualToString:kQNFHostBundleIdentifier]) {
            [prev activateWithOptions:0];
        }
    });
}

- (void)showErrorAlert:(NSString *)message {
    dispatch_async(dispatch_get_main_queue(), ^{
        [NSApp activateIgnoringOtherApps:YES];
        NSAlert *alert = [[NSAlert alloc] init];
        alert.alertStyle = NSAlertStyleWarning;
        alert.messageText = @"创建文档失败";
        alert.informativeText = message ?: @"未知错误";
        [alert addButtonWithTitle:@"确定"];
        [alert runModal];
    });
}

#pragma mark - Menu Actions

- (void)openFinderExtensionSettings:(id)sender {
    NSURL *url = [NSURL URLWithString:@"x-apple.systempreferences:com.apple.ExtensionsPreferences"];
    if (![[NSWorkspace sharedWorkspace] openURL:url]) {
        [[NSWorkspace sharedWorkspace] openURL:[NSURL fileURLWithPath:@"/System/Applications/System Settings.app"]];
    }
}

- (void)openTemplatesDirectory:(id)sender {
    NSURL *dir = [QNFFileCreator userTemplatesDirectoryURL];
    [[NSWorkspace sharedWorkspace] openURL:dir];
}

- (void)refreshTemplatesAction:(id)sender {
    [QNFFileCreator refreshAndSyncTemplates];
}

- (void)toggleAutoRename:(id)sender {
    BOOL current = [[NSUserDefaults standardUserDefaults] boolForKey:kQNFAutoRenameDefaultsKey];
    [[NSUserDefaults standardUserDefaults] setBool:!current forKey:kQNFAutoRenameDefaultsKey];
}

- (void)requestAccessibilityAction:(id)sender {
    NSDictionary *options = @{(__bridge NSString *)kAXTrustedCheckOptionPrompt: @YES};
    AXIsProcessTrustedWithOptions((__bridge CFDictionaryRef)options);
}

- (void)toggleOpenAfterCreate:(id)sender {
    BOOL current = [[NSUserDefaults standardUserDefaults] boolForKey:kQNFOpenAfterCreateDefaultsKey];
    [[NSUserDefaults standardUserDefaults] setBool:!current forKey:kQNFOpenAfterCreateDefaultsKey];
}

#pragma mark - Launch Agent (无额外 Helper 进程，零内存开销)

- (NSURL *)launchAgentURL {
    NSArray<NSURL *> *libs = [[NSFileManager defaultManager] URLsForDirectory:NSLibraryDirectory inDomains:NSUserDomainMask];
    NSURL *launchAgents = [libs.firstObject URLByAppendingPathComponent:@"LaunchAgents" isDirectory:YES];
    return [launchAgents URLByAppendingPathComponent:[NSString stringWithFormat:@"%@.plist", kLaunchAgentLabel]];
}

- (BOOL)isLaunchAgentInstalled {
    return [[NSFileManager defaultManager] fileExistsAtPath:[self launchAgentURL].path];
}

- (void)toggleLaunchAtLogin:(id)sender {
    NSURL *plistURL = [self launchAgentURL];
    NSFileManager *fm = [NSFileManager defaultManager];

    if ([fm fileExistsAtPath:plistURL.path]) {
        [fm removeItemAtURL:plistURL error:nil];
        return;
    }

    NSURL *dir = [plistURL URLByDeletingLastPathComponent];
    [fm createDirectoryAtURL:dir withIntermediateDirectories:YES attributes:nil error:nil];

    NSString *execPath = [[NSBundle mainBundle] executablePath];
    if (execPath.length == 0) return;

    NSDictionary *plist = @{
        @"Label": kLaunchAgentLabel,
        @"ProgramArguments": @[execPath],
        @"RunAtLoad": @YES,
        @"KeepAlive": @NO,
    };
    [plist writeToURL:plistURL atomically:YES];
}

#pragma mark - Finder Extension Auto-Enable Helper

- (void)ensureFinderExtensionEnabled {
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        NSString *pluginPath = [[NSBundle mainBundle].builtInPlugInsPath
            stringByAppendingPathComponent:@"QuickNewFileExtension.appex"];
        if ([[NSFileManager defaultManager] fileExistsAtPath:pluginPath]) {
            NSTask *addTask = [[NSTask alloc] init];
            addTask.executableURL = [NSURL fileURLWithPath:@"/usr/bin/pluginkit"];
            addTask.arguments = @[@"-a", pluginPath];
            [addTask launchAndReturnError:nil];
            [addTask waitUntilExit];

            NSTask *useTask = [[NSTask alloc] init];
            useTask.executableURL = [NSURL fileURLWithPath:@"/usr/bin/pluginkit"];
            useTask.arguments = @[@"-e", @"use", @"-i", kQNFExtensionBundleIdentifier];
            [useTask launchAndReturnError:nil];
            [useTask waitUntilExit];
        }
    });
}

#pragma mark - Directory Watcher (事件驱动监听模板目录，0% CPU 轮询)

- (void)startWatchingTemplatesDirectory {
    NSURL *dir = [QNFFileCreator userTemplatesDirectoryURL];
    self.dirFD = open(dir.path.fileSystemRepresentation, O_EVTONLY);
    if (self.dirFD < 0) return;

    dispatch_queue_t queue = dispatch_get_global_queue(QOS_CLASS_UTILITY, 0);
    self.dirMonitorSource = dispatch_source_create(DISPATCH_SOURCE_TYPE_VNODE,
                                                   (uintptr_t)self.dirFD,
                                                   DISPATCH_VNODE_WRITE,
                                                   queue);
    if (!self.dirMonitorSource) {
        close(self.dirFD);
        self.dirFD = -1;
        return;
    }

    __weak typeof(self) weakSelf = self;
    dispatch_source_set_event_handler(self.dirMonitorSource, ^{
        [QNFFileCreator refreshAndSyncTemplates];
    });
    dispatch_source_set_cancel_handler(self.dirMonitorSource, ^{
        if (weakSelf.dirFD >= 0) {
            close(weakSelf.dirFD);
            weakSelf.dirFD = -1;
        }
    });
    dispatch_resume(self.dirMonitorSource);
}

- (void)stopWatchingTemplatesDirectory {
    if (self.dirMonitorSource) {
        dispatch_source_cancel(self.dirMonitorSource);
        self.dirMonitorSource = nil;
    }
}

@end
