#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

FOUNDATION_EXPORT NSString *const kQNFHostBundleIdentifier;
FOUNDATION_EXPORT NSString *const kQNFExtensionBundleIdentifier;
FOUNDATION_EXPORT NSString *const kQNFURLScheme;
FOUNDATION_EXPORT NSString *const kQNFTemplatesSyncNotification;
FOUNDATION_EXPORT NSString *const kQNFSavedCatalogDefaultsKey;
FOUNDATION_EXPORT NSString *const kQNFOpenAfterCreateDefaultsKey;
FOUNDATION_EXPORT NSString *const kQNFAutoRenameDefaultsKey;

@interface QNFTemplateItem : NSObject

@property (nonatomic, copy) NSString *title;          // Menu display title, e.g. "Word 文档 (.docx)"
@property (nonatomic, copy) NSString *fileExtension;  // Extension without dot, e.g. "docx"
@property (nonatomic, copy) NSString *defaultName;    // Default base name without dot, e.g. "新建Word文档"
@property (nonatomic, copy) NSString *category;       // "document", "code", or "custom"
@property (nonatomic, copy, nullable) NSString *templatePath; // Optional custom absolute path
@property (nonatomic, assign) BOOL enabled;

- (instancetype)initWithDictionary:(NSDictionary *)dict;
- (NSDictionary *)toDictionary;

@end

@interface QNFTemplateCatalog : NSObject

/// Built-in templates inspired by mariusgm/newfile, weaiw/QuickRightMenu, and GarfieldFluffJr/MacNewFile.
+ (NSArray<QNFTemplateItem *> *)defaultBuiltInTemplates;

/// Serializes templates array to property-list-safe dictionaries.
+ (NSArray<NSDictionary *> *)serializeTemplates:(NSArray<QNFTemplateItem *> *)items;

/// Deserializes templates array from saved dictionaries.
+ (NSArray<QNFTemplateItem *> *)deserializeTemplates:(NSArray<NSDictionary *> *)dicts;

/// Resolves the active templates list from defaults (or defaults to built-in catalog).
+ (NSArray<QNFTemplateItem *> *)loadActiveTemplates;

/// Saves active templates list to standard user defaults.
+ (void)saveActiveTemplates:(NSArray<QNFTemplateItem *> *)items;

@end

NS_ASSUME_NONNULL_END
