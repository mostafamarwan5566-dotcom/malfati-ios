#import "MalfatiRAR.h"
#import <UnrarKit/URKArchive.h>
#import <UnrarKit/URKFileInfo.h>

@implementation MalfatiRAR

+ (nullable URKArchive *)archiveAtURL:(NSURL *)url password:(nullable NSString *)password error:(NSError **)error
{
    if (password.length > 0) {
        return [[URKArchive alloc] initWithURL:url password:password error:error];
    }
    return [[URKArchive alloc] initWithURL:url error:error];
}

+ (nullable NSArray<NSDictionary<NSString *, id> *> *)listEntriesAtURL:(NSURL *)url
                                                               password:(nullable NSString *)password
                                                                  error:(NSError **)error
{
    URKArchive *archive = [self archiveAtURL:url password:password error:error];
    if (!archive) {
        return nil;
    }
    NSArray<URKFileInfo *> *infos = [archive listFileInfo:error];
    if (!infos) {
        return nil;
    }
    NSMutableArray<NSDictionary<NSString *, id> *> *result = [NSMutableArray arrayWithCapacity:infos.count];
    for (URKFileInfo *info in infos) {
        NSMutableDictionary<NSString *, id> *entry = [NSMutableDictionary dictionary];
        entry[@"name"] = info.filename ?: @"";
        entry[@"size"] = @(info.uncompressedSize);
        entry[@"compressedSize"] = @(info.compressedSize);
        entry[@"isDirectory"] = @(info.isDirectory);
        entry[@"encrypted"] = @(info.isEncryptedWithPassword);
        if (info.timestamp) {
            entry[@"modified"] = @(info.timestamp.timeIntervalSince1970);
        }
        [result addObject:entry];
    }
    return result;
}

+ (BOOL)extractArchiveAtURL:(NSURL *)url
                 toDirectory:(NSURL *)destination
                    password:(nullable NSString *)password
                    progress:(nullable void (^)(double fraction))progress
                       error:(NSError **)error
{
    URKArchive *archive = [self archiveAtURL:url password:password error:error];
    if (!archive) {
        return NO;
    }
    return [archive extractFilesTo:destination.path
                         overwrite:YES
                          progress:^(URKFileInfo *currentFile, CGFloat percentArchiveDecompressed) {
        if (progress) {
            // UnrarKit reports a 0...1 fraction; stay tolerant of 0...100 too.
            double fraction = (double)percentArchiveDecompressed;
            if (fraction > 1.0) {
                fraction /= 100.0;
            }
            if (fraction < 0) fraction = 0;
            if (fraction > 1) fraction = 1;
            progress(fraction);
        }
    }
                             error:error];
}

+ (nullable NSData *)extractEntryNamed:(NSString *)name
                        fromArchiveURL:(NSURL *)url
                              password:(nullable NSString *)password
                                 error:(NSError **)error
{
    URKArchive *archive = [self archiveAtURL:url password:password error:error];
    if (!archive) {
        return nil;
    }
    return [archive extractDataFromFile:name error:error];
}

+ (BOOL)isPasswordProtectedArchiveAtURL:(NSURL *)url
{
    NSError *error = nil;
    URKArchive *archive = [[URKArchive alloc] initWithURL:url error:&error];
    if (!archive) {
        return NO;
    }
    return [archive isPasswordProtected];
}

@end
