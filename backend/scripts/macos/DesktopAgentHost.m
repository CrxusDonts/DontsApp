// Test-only signed host. All fixture paths are in a new, per-run directory.
// Only a fresh project selection supplies a temporary bookmark before the private Agent pipe.
#import <Foundation/Foundation.h>
#import <arpa/inet.h>
#import <errno.h>
#import <spawn.h>
#import <sys/wait.h>
#import <unistd.h>

static BOOL readFully(void *buffer, size_t length) {
  while (length) {
    ssize_t n = read(STDIN_FILENO, buffer, length);
    if (n < 0 && errno == EINTR) continue;
    if (n <= 0) return NO;
    buffer = (uint8_t *)buffer + n;
    length -= n;
  }
  return YES;
}

static NSURL *openGrant(void) {
  uint32_t frame = 0;
  if (!readFully(&frame, sizeof(frame))) return nil;
  size_t length = ntohl(frame);
  if (!length || length > 65536) return nil;
  NSMutableData *bookmark = [NSMutableData dataWithLength:length];
  if (!readFully(bookmark.mutableBytes, length)) return nil;
  BOOL stale = NO;
  NSURL *url = [NSURL URLByResolvingBookmarkData:bookmark
                                        options:NSURLBookmarkResolutionWithoutUI |
                                                NSURLBookmarkResolutionWithoutMounting |
                                                NSURLBookmarkResolutionWithoutImplicitStartAccessing
                                  relativeToURL:nil bookmarkDataIsStale:&stale error:nil];
  if (![url startAccessingSecurityScopedResource]) return nil;
  if (stale) {
    NSData *fresh = [url bookmarkDataWithOptions:0 includingResourceValuesForKeys:nil
                                  relativeToURL:nil error:nil];
    if (!fresh) return nil;
    NSURL *check = [NSURL URLByResolvingBookmarkData:fresh
                                           options:NSURLBookmarkResolutionWithoutUI |
                                                   NSURLBookmarkResolutionWithoutMounting |
                                                   NSURLBookmarkResolutionWithoutImplicitStartAccessing
                                     relativeToURL:nil bookmarkDataIsStale:&stale error:nil];
    if (stale || ![check.path isEqualToString:url.path]) return nil;
  }
  return url;
}

static int runAgent(char *profile) {
  NSString *binary = [NSBundle.mainBundle.bundlePath
      stringByAppendingPathComponent:@"Contents/Helpers/donts-agent.app/Contents/MacOS/donts-agent"];
  NSString *home = [@"HOME=" stringByAppendingString:NSHomeDirectory()];
  NSString *tmp = [@"TMPDIR=" stringByAppendingString:NSTemporaryDirectory()];
  NSString *user = [@"USER=" stringByAppendingString:NSUserName()];
  char *args[] = {(char *)binary.fileSystemRepresentation, "--mac-app", "--data-dir", profile, NULL};
  char *env[] = {(char *)home.UTF8String, (char *)tmp.UTF8String, (char *)user.UTF8String,
                 "PATH=/usr/bin:/bin", "LANG=en_US.UTF-8", NULL};
  pid_t pid = 0;
  if (posix_spawn(&pid, args[0], NULL, NULL, args, env)) return 51;
  int status = 0;
  while (waitpid(pid, &status, 0) < 0) {
    if (errno != EINTR) return 52;
  }
  return WIFEXITED(status) ? WEXITSTATUS(status) : 128 + WTERMSIG(status);
}

int main(int argc, char **argv) {
  @autoreleasepool {
    if (argc == 3 && !strcmp(argv[1], "issue")) {
      NSURL *project = [NSURL fileURLWithPath:@(argv[2]) isDirectory:YES];
      NSData *data = [project bookmarkDataWithOptions:0 includingResourceValuesForKeys:nil
                                       relativeToURL:nil error:nil];
      if (!data) return 39;
      [NSFileHandle.fileHandleWithStandardOutput writeData:data];
      return 0;
    }
    if (argc != 5 || strcmp(argv[3], "--data-dir")) return 40;
    BOOL selected = !strcmp(argv[1], "--selected");
    if (!selected && strcmp(argv[1], "--cold")) return 40;
    NSString *profiles = [NSHomeDirectory() stringByAppendingPathComponent:@"AgentProfile"];
    NSString *profile = @(argv[4]);
    if (![@[@"command", @"memory", @"delegation", @"history", @"mcp"] containsObject:profile.lastPathComponent] ||
        ![profile isEqualToString:[profiles stringByAppendingPathComponent:profile.lastPathComponent]] ||
        chdir(NSHomeDirectory().fileSystemRepresentation)) return 41;
    if (!access(argv[2], R_OK)) return 42;
    NSURL *url = nil;
    if (selected) {
      url = openGrant();
      if (![url.path isEqualToString:@(argv[2])] || access(argv[2], R_OK | W_OK | X_OK)) return 43;
    }
    NSString *sibling = [@(argv[2]).stringByDeletingLastPathComponent
        stringByAppendingPathComponent:@"out-of-scope.txt"];
    if (!access(sibling.fileSystemRepresentation, R_OK)) return 44;
    int exitCode = runAgent(argv[4]);
    [url stopAccessingSecurityScopedResource];
    if (!access(argv[2], R_OK)) return 45;
    return exitCode;
  }
}
