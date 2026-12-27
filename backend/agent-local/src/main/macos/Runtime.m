#import "Shell.h"
#import <Security/Security.h>
#include <sys/stat.h>
#include <unistd.h>

// 仅在获准使用对应工具链之后查找。安装目录固定，不解释命令，不运行登录 Shell，
// 不读取 PATH、版本管理器配置、项目提示或外部提供的程序路径。
static BOOL installationPath(NSString *path, BOOL directory) {
  if (!path.isAbsolutePath || [path containsString:@":"] ||
      [path rangeOfCharacterFromSet:NSCharacterSet.controlCharacterSet].location != NSNotFound)
    return NO;
  const char *raw = path.fileSystemRepresentation;
  char canonical[PATH_MAX];
  struct stat st;
  if (!raw || !realpath(raw, canonical) || strcmp(raw, canonical) || lstat(raw, &st) ||
      (st.st_uid != 0 && st.st_uid != geteuid()) || (st.st_mode & S_IWOTH))
    return NO;
  return directory ? S_ISDIR(st.st_mode)
                   : (S_ISREG(st.st_mode) && st.st_nlink == 1 && !access(raw, X_OK));
}

static BOOL signedTool(NSString *path, SecRequirementRef requirement) {
  if (!installationPath(path, NO)) return NO;
  SecStaticCodeRef code = NULL;
  NSURL *url = [NSURL fileURLWithPath:path isDirectory:NO];
  if (SecStaticCodeCreateWithPath((__bridge CFURLRef)url, kSecCSDefaultFlags, &code)) return NO;
  BOOL valid = SecStaticCodeCheckValidity(code, kSecCSDefaultFlags, requirement) == errSecSuccess;
  CFRelease(code);
  return valid;
}

static BOOL separate(NSString *base, NSString *project) {
  return ![base isEqual:project] && ![base hasPrefix:[project stringByAppendingString:@"/"]] &&
         ![project hasPrefix:[base stringByAppendingString:@"/"]];
}

static NSString *findInstallation(DAStage stage, NSString *project, SecRequirementRef requirement) {
  BOOL java = stage == DAJava;
  NSArray<NSString *> *bases = java
      ? @[[NSHomeDirectory() stringByAppendingPathComponent:@"Library/Java/JavaVirtualMachines"],
          @"/Library/Java/JavaVirtualMachines"]
      : @[[NSHomeDirectory() stringByAppendingPathComponent:@".nvm/versions/node"]];
  for (NSString *base in bases) {
    if (!separate(base, project) || !installationPath(base, YES)) continue;
    NSArray *names = [NSFileManager.defaultManager contentsOfDirectoryAtPath:base error:nil];
    names = [names sortedArrayUsingComparator:^NSComparisonResult(NSString *left, NSString *right) {
      return [right compare:left options:NSNumericSearch];
    }];
    for (NSString *name in names) {
      if ([name hasPrefix:@"."] || (!java && ![name hasPrefix:@"v"])) continue;
      NSString *install = [base stringByAppendingPathComponent:name];
      if (java) {
        NSString *home = [install stringByAppendingPathComponent:@"Contents/Home"];
        if (installationPath(home, YES) &&
            signedTool([home stringByAppendingPathComponent:@"bin/java"], requirement) &&
            signedTool([home stringByAppendingPathComponent:@"bin/javac"], requirement))
          return home;
      } else {
        NSString *node = [install stringByAppendingPathComponent:@"bin/node"];
        if (signedTool(node, requirement)) return node;
      }
    }
  }
  NSString *node = @"/usr/local/bin/node";
  if (!java && separate(@"/usr/local/bin", project) && signedTool(node, requirement)) return node;
  return nil;
}

NSString *DAFindRuntime(DAStage stage, NSString *root) {
  if (stage != DAJava && stage != DANode) return nil;
  SecRequirementRef requirement = NULL;
  if (SecRequirementCreateWithString(CFSTR("anchor apple generic"), kSecCSDefaultFlags,
                                     &requirement))
    return nil;
  NSString *runtime = findInstallation(stage, root, requirement);
  CFRelease(requirement);
  return runtime;
}
