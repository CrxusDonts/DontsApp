#import "Shell.h"
#import "Policy.h"
#include <fcntl.h>
#include <spawn.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <unistd.h>

// 此服务没有通用启动接口。根目录来源是已打开的目录描述符，输出只允许管道。
// 不允许调用方指定程序、策略、网络权限、临时路径、环境变量或要停止的进程号。
static NSString *authorizedDirectory(int fd, const char *expected) {
  char path[PATH_MAX];
  struct stat opened, current;
  if (!expected || fstat(fd, &opened) || !S_ISDIR(opened.st_mode) ||
      fcntl(fd, F_GETPATH, path) || strcmp(path, expected) || lstat(path, &current) ||
      !S_ISDIR(current.st_mode) || opened.st_dev != current.st_dev ||
      opened.st_ino != current.st_ino) return nil;
  NSString *root = [NSString stringWithUTF8String:path];
  NSArray<NSString *> *parts = root.pathComponents;
  if (parts.count < 3 || [root.lastPathComponent hasPrefix:@"."] ||
      ([parts[1] isEqual:@"Users"] && parts.count <= 3) ||
      [root hasPrefix:@"/System/"] || [root hasPrefix:@"/private/etc/"]) return nil;
  NSString *home = NSHomeDirectory();
  if ([home isEqual:root] || [home hasPrefix:[root stringByAppendingString:@"/"]] ||
      [root hasPrefix:[home stringByAppendingString:@"/Library/"]]) return nil;
  return root;
}

static NSString *temporaryDirectory(void) {
  char name[PATH_MAX], target[PATH_MAX];
  NSString *pattern = [NSTemporaryDirectory() stringByAppendingPathComponent:@"donts-shell.XXXXXXXX"];
  if (![pattern getFileSystemRepresentation:name maxLength:sizeof name] || !mkdtemp(name)) return nil;
  if (!realpath(name, target)) {
    rmdir(name);
    return nil;
  }
  return [NSString stringWithUTF8String:target];
}

static int run(pid_t pid, int64_t seconds, BOOL (^cancelled)(void)) {
  uint64_t end = clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW) + seconds * NSEC_PER_SEC;
  int result = DA_UNKNOWN;
  for (;;) {
    // 先观察再回收。保留前台进程号直到对属于该次调用的进程组完成清理。
    siginfo_t info = {};
    if (waitid(P_PID, pid, &info, WEXITED | WNOWAIT | WNOHANG)) {
      if (errno == EINTR) continue;
      if (errno == ECHILD) return DA_UNKNOWN;
      break;
    }
    if (info.si_pid == pid) {
      result = info.si_code == CLD_EXITED ? info.si_status : 128 + info.si_status;
      break;
    }
    if (cancelled()) break;
    if (clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW) >= end) {
      result = DA_TIMEOUT;
      break;
    }
    usleep(15000);
  }
  killpg(pid, SIGKILL);
  int status;
  while (waitpid(pid, &status, 0) < 0) {
    if (errno != EINTR) return DA_UNKNOWN;
  }
  return result;
}

static int start(int directory, int output, NSString *root, NSString *temp, const char *command,
                 int64_t seconds, BOOL (^cancelled)(void)) {
  // 正则从实际目录深度开始，避免误拦项目上层隐藏目录。规则与 Java 文件工具同源。
  NSMutableString *privatePattern = [NSMutableString stringWithString:@"PRIVATE=^"];
  for (NSUInteger i = 1; i < root.pathComponents.count; i++) [privatePattern appendString:@"/[^/]+"];
  [privatePattern appendString:@DA_PRIVATE];
  NSString *home = [temp stringByAppendingPathComponent:@"home"];
  NSString *cache = [temp stringByAppendingPathComponent:@"cache"];
  if (mkdir(home.fileSystemRepresentation, 0700) || mkdir(cache.fileSystemRepresentation, 0700))
    return DA_DENIED;
  NSString *rootParam = [@"ROOT=" stringByAppendingString:root];
  NSString *tempParam = [@"TEMP=" stringByAppendingString:temp];
  NSString *homeEnv = [@"HOME=" stringByAppendingString:home];
  NSString *tmpEnv = [NSString stringWithFormat:@"TMPDIR=%@/", temp];
  NSString *cacheEnv = [@"CLANG_MODULE_CACHE_PATH=" stringByAppendingString:cache];
  const char *args[] = {"/usr/bin/sandbox-exec", "-D", rootParam.UTF8String,
                        "-D", tempParam.UTF8String, "-D", privatePattern.UTF8String,
                        "-p", DA_POLICY, "/bin/sh", "-P", "-c", command, NULL};
  const char *env[] = {
    "PATH=/Library/Developer/CommandLineTools/usr/bin:/usr/bin:/bin", "LANG=en_US.UTF-8",
    "SHELLOPTS=physical", "DEVELOPER_DIR=/Library/Developer/CommandLineTools",
    "SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX.sdk", "MACOSX_DEPLOYMENT_TARGET=14.4",
    "PYTHONDONTWRITEBYTECODE=1", "PYTHONNOUSERSITE=1", "GIT_CONFIG_NOSYSTEM=1", "GIT_TERMINAL_PROMPT=0",
    "GIT_OPTIONAL_LOCKS=0", homeEnv.UTF8String, tmpEnv.UTF8String, cacheEnv.UTF8String, NULL};
  posix_spawnattr_t attr;
  posix_spawn_file_actions_t actions;
  if (posix_spawnattr_init(&attr)) return DA_DENIED;
  if (posix_spawn_file_actions_init(&actions)) {
    posix_spawnattr_destroy(&attr);
    return DA_DENIED;
  }
  sigset_t empty;
  sigemptyset(&empty);
  pid_t pid = -1;
  short flags = POSIX_SPAWN_CLOEXEC_DEFAULT | POSIX_SPAWN_SETSID | POSIX_SPAWN_SETSIGMASK;
  int failed = posix_spawnattr_setflags(&attr, flags) ||
               posix_spawnattr_setsigmask(&attr, &empty) ||
               posix_spawn_file_actions_addfchdir_np(&actions, directory) ||
               posix_spawn_file_actions_addopen(&actions, STDIN_FILENO, "/dev/null", O_RDONLY, 0) ||
               posix_spawn_file_actions_adddup2(&actions, output, STDOUT_FILENO) ||
               posix_spawn_file_actions_adddup2(&actions, output, STDERR_FILENO) ||
               cancelled() ||
               posix_spawn(&pid, args[0], &actions, &attr, (char *const *)args, (char *const *)env);
  posix_spawn_file_actions_destroy(&actions);
  posix_spawnattr_destroy(&attr);
  return failed ? DA_DENIED : run(pid, seconds, cancelled);
}

int DAExecute(xpc_object_t msg, BOOL (^cancelled)(void)) {
  const char *command = xpc_dictionary_get_string(msg, "command");
  int64_t seconds = xpc_dictionary_get_int64(msg, "seconds");
  if (seconds < 1 || seconds > DA_MAX_SECONDS || !command || !*command ||
      strlen(command) > DA_MAX_COMMAND || cancelled()) return DA_DENIED;
  int directory = xpc_dictionary_dup_fd(msg, "directory");
  int output = xpc_dictionary_dup_fd(msg, "output");
  int result = DA_DENIED;
  struct stat out;
  if (directory >= 0 && output >= 0 && !fstat(output, &out) && S_ISFIFO(out.st_mode)) {
    NSString *root = authorizedDirectory(directory, xpc_dictionary_get_string(msg, "root"));
    NSString *temp = root ? temporaryDirectory() : nil;
    if (temp) {
      result = start(directory, output, root, temp, command, seconds, cancelled);
      [NSFileManager.defaultManager removeItemAtPath:temp error:nil];
    }
  }
  if (directory >= 0) close(directory);
  if (output >= 0) close(output);
  return result;
}
