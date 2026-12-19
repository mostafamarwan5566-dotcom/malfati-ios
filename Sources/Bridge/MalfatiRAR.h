#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Thin Objective-C++ wrapper around UnrarKit for read-only RAR support.
@interface MalfatiRAR : NSObject

+ (nullable NSArray<NSDictionary<NSString *, id> *> *)listEntriesAtURL:(NSURL *)url
                                                               password:(nullable NSString *)password
                                                                  error:(NSError **)error
    NS_SWIFT_NAME(listEntries(at:password:));

+ (BOOL)extractArchiveAtURL:(NSURL *)url
                toDirectory:(NSURL *)destination
                   password:(nullable NSString *)password
                   progress:(nullable void (^)(double fraction))progress
                      error:(NSError **)error
    NS_SWIFT_NAME(extractArchive(at:to:password:progress:));

+ (nullable NSData *)extractEntryNamed:(NSString *)name
                        fromArchiveURL:(NSURL *)url
                              password:(nullable NSString *)password
                                 error:(NSError **)error
    NS_SWIFT_NAME(extractEntry(named:fromArchiveAt:password:));

+ (BOOL)isPasswordProtectedArchiveAtURL:(NSURL *)url
    NS_SWIFT_NAME(isPasswordProtectedArchive(at:));

@end

NS_ASSUME_NONNULL_END
