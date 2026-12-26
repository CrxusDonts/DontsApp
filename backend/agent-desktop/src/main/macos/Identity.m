#import "Shell.h"
#import <Security/Security.h>
#include <unistd.h>

// 绑定当前包的具体签名。正式签名还要同 Team，临时签名也不能只凭同名标识建立连接。
static NSDictionary *information(SecStaticCodeRef code) {
  CFDictionaryRef info = NULL;
  if (SecCodeCopySigningInformation(code, kSecCSSigningInformation, &info) != errSecSuccess)
    return nil;
  return CFBridgingRelease(info);
}

NSString *DAPeerRequirement(NSURL *url, NSString *identifier) {
  SecStaticCodeRef peer = NULL;
  if (SecStaticCodeCreateWithPath((__bridge CFURLRef)url, kSecCSDefaultFlags, &peer))
    return nil;
  NSDictionary *signedPeer = information(peer);
  CFRelease(peer);
  if (![signedPeer[(__bridge id)kSecCodeInfoIdentifier] isEqualToString:identifier]) return nil;
  NSData *hash = signedPeer[(__bridge id)kSecCodeInfoUnique];
  if (hash.length != 20) return nil;
  SecCodeRef selfCode = NULL;
  if (SecCodeCopySelf(kSecCSDefaultFlags, &selfCode)) return nil;
  NSDictionary *local = information(selfCode);
  CFRelease(selfCode);
  if (!local) return nil;
  NSString *team = local[(__bridge id)kSecCodeInfoTeamIdentifier];
  NSString *other = signedPeer[(__bridge id)kSecCodeInfoTeamIdentifier];
  if ((team || other) && ![team isEqualToString:other]) return nil;
  const unsigned char *bytes = hash.bytes;
  NSMutableString *hex = [NSMutableString stringWithCapacity:40];
  for (NSUInteger i = 0; i < hash.length; i++) [hex appendFormat:@"%02x", bytes[i]];
  return [NSString stringWithFormat:@"identifier \"%@\" and cdhash H\"%@\"%@", identifier, hex,
          team ? @" and anchor apple generic" : @""];
}

BOOL DAIsAgentParent(void) {
  pid_t pid = getppid();
  if (pid <= 1) return NO;
  NSURL *helpers = NSBundle.mainBundle.bundleURL.URLByDeletingLastPathComponent;
  NSURL *agent = [helpers URLByAppendingPathComponent:@"donts-agent"];
  NSString *requirement = DAPeerRequirement(agent, DA_AGENT);
  SecRequirementRef check = NULL;
  if (!requirement || SecRequirementCreateWithString((__bridge CFStringRef)requirement,
                                                       kSecCSDefaultFlags, &check)) return NO;
  NSDictionary *attributes = @{(__bridge id)kSecGuestAttributePid : @(pid)};
  SecCodeRef parent = NULL;
  BOOL valid = !SecCodeCopyGuestWithAttributes(NULL, (__bridge CFDictionaryRef)attributes,
                                             kSecCSDefaultFlags, &parent) &&
               !SecCodeCheckValidity(parent, kSecCSDefaultFlags, check) && pid == getppid();
  if (parent) CFRelease(parent);
  CFRelease(check);
  return valid;
}
