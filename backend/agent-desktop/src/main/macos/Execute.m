#import "Shell.h"
#import "Policy.h"
#include <fcntl.h>
#include <libproc.h>
#include <spawn.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <unistd.h>

// 此服务没有通用启动接口。根目录来源是已打开的目录描述符，输出只允许管道。
// 不允许调用方指定程序、策略、网络权限、临时路径、环境变量或要停止的进程号。
static NSString *authorizedDirectory(int fd, const char *expected) {
  char path[PATH_MAX];
  struct stat opened, current;
  if (!expected || fstat(fd, &opened) || !S_ISDIR(opened.st_mode) || fcntl(fd, F_GETPATH, path) ||
      strcmp(path, expected) || lstat(path, &current) || !S_ISDIR(current.st_mode) ||
      opened.st_dev != current.st_dev || opened.st_ino != current.st_ino)
    return nil;
  NSString *root = [NSString stringWithUTF8String:path];
  NSArray<NSString *> *parts = root.pathComponents;
  if (parts.count < 3 || [root.lastPathComponent hasPrefix:@"."] ||
      ([parts[1] isEqual:@"Users"] && parts.count <= 3) || [root hasPrefix:@"/System/"] ||
      [root hasPrefix:@"/private/etc/"])
    return nil;
  NSString *home = NSHomeDirectory();
  NSString *library = [home stringByAppendingPathComponent:@"Library"];
  if ([home isEqual:root] || [home hasPrefix:[root stringByAppendingString:@"/"]] ||
      [root isEqual:library] || [root hasPrefix:[library stringByAppendingString:@"/"]])
    return nil;
  return root;
}

static NSString *temporaryDirectory(void) {
  char name[PATH_MAX], target[PATH_MAX];
  NSString *pattern =
      [NSTemporaryDirectory() stringByAppendingPathComponent:@"donts-shell.XXXXXXXX"];
  if (![pattern getFileSystemRepresentation:name maxLength:sizeof name] || !mkdtemp(name))
    return nil;
  if (!realpath(name, target)) {
    rmdir(name);
    return nil;
  }
  return [NSString stringWithUTF8String:target];
}

// Darwin 对只剩待回收组长的进程组发信号会返回 EPERM。核实确实只剩组长才可忽略。
static BOOL onlyExitedLeader(pid_t pid) {
  pid_t members[2] = {};
  siginfo_t info = {};
  return !waitid(P_PID, pid, &info, WEXITED | WNOWAIT | WNOHANG) && info.si_pid == pid &&
         proc_listpgrppids(pid, members, sizeof members) == 1 && members[0] == pid;
}

static int stopAndReap(pid_t pid, int result) {
  if (killpg(pid, SIGKILL) < 0 && errno != ESRCH && !(errno == EPERM && onlyExitedLeader(pid)))
    result = DA_UNKNOWN;
  uint64_t end = clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW) + NSEC_PER_SEC;
  do {
    if (onlyExitedLeader(pid)) {
      pid_t reaped = waitpid(pid, NULL, WNOHANG);
      if (reaped == pid) return result;
      if (reaped < 0 && errno != EINTR) return DA_UNKNOWN;
    }
    usleep(5000);
  } while (clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW) < end);
  // 极端情况下内核尚未让前台进程退出。避免阻塞回执或积累僵尸进程。
  dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
    while (waitpid(pid, NULL, 0) < 0 && errno == EINTR) {
    }
  });
  return DA_UNKNOWN;
}

static int run(pid_t pid, int directory, NSString *root, uint64_t end, BOOL (^cancelled)(void)) {
  uint64_t nextCheck = 0;
  int result = DA_UNKNOWN;
  for (;;) {
    // 先观察再回收。保留前台进程号直到对属于该次调用的进程组完成清理。
    siginfo_t info = {};
    if (waitid(P_PID, pid, &info, WEXITED | WNOWAIT | WNOHANG)) {
      if (errno == EINTR) continue;
      if (errno == ECHILD) return DA_UNKNOWN;
      break;
    }
    uint64_t now = clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW);
    if (cancelled()) break;
    if (now >= nextCheck || info.si_pid == pid) {
      @autoreleasepool {
        if (!authorizedDirectory(directory, root.UTF8String)) break;
      }
      nextCheck = now + 100 * NSEC_PER_MSEC;
    }
    if (info.si_pid == pid) {
      result = info.si_code == CLD_EXITED ? info.si_status : 128 + info.si_status;
      break;
    }
    if (now >= end) {
      result = DA_TIMEOUT;
      break;
    }
    usleep(15000);
  }
  return stopAndReap(pid, result);
}

static NSArray<NSString *> *environment(NSString *root, NSString *temp, DAStage stage,
                                        NSString *runtime) {
  NSString *path = @"/Library/Developer/CommandLineTools/usr/bin:/usr/bin:/bin";
  if (stage == DAQueryGit) path = [NSString stringWithFormat:@"%@/bin:%@", temp, path];
  if (stage == DAJava) path = [NSString stringWithFormat:@"%@/bin:%@", runtime, path];
  if (stage == DANode)
    path = [NSString stringWithFormat:@"%@:%@", runtime.stringByDeletingLastPathComponent, path];
  NSMutableArray *values = [@[
    [@"PATH=" stringByAppendingString:path], @"LANG=en_US.UTF-8", @"SHELLOPTS=physical",
    @"DEVELOPER_DIR=/Library/Developer/CommandLineTools",
    @"SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX.sdk",
    @"MACOSX_DEPLOYMENT_TARGET=14.4", @"PYTHONDONTWRITEBYTECODE=1", @"PYTHONNOUSERSITE=1",
    @"GIT_CONFIG_NOSYSTEM=1", @"GIT_CONFIG_GLOBAL=/dev/null", @"GIT_TERMINAL_PROMPT=0",
    @"GIT_OPTIONAL_LOCKS=0", [NSString stringWithFormat:@"HOME=%@/home", temp],
    [NSString stringWithFormat:@"TMPDIR=%@/", temp],
    [NSString stringWithFormat:@"TMPPREFIX=%@/zsh", temp],
    [NSString stringWithFormat:@"CLANG_MODULE_CACHE_PATH=%@/cache", temp]
  ] mutableCopy];
  if (stage == DAJava) [values addObject:[@"JAVA_HOME=" stringByAppendingString:runtime]];
  if (stage == DAQueryGit || stage == DAPrepareGit) {
    [values addObjectsFromArray:@[
      [NSString stringWithFormat:@"GIT_DIR=%@/git", temp],
      [@"GIT_WORK_TREE=" stringByAppendingString:root],
      [@"GIT_CEILING_DIRECTORIES=" stringByAppendingString:root], @"GIT_NO_REPLACE_OBJECTS=1"
    ]];
  }
  return values;
}

static int start(int directory, int output, NSString *root, NSString *temp, const char *command,
                 uint64_t deadline, BOOL (^cancelled)(void), DAStage stage) {
  if (clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW) >= deadline) return DA_TIMEOUT;
  if (cancelled() || !authorizedDirectory(directory, root.UTF8String)) return DA_DENIED;
  // 正则从实际目录深度开始，避免误拦项目上层隐藏目录。规则与 Java 文件工具同源。
  NS_VALID_UNTIL_END_OF_SCOPE NSMutableString *privatePattern =
      [NSMutableString stringWithString:@"PRIVATE=^"];
  for (NSUInteger i = 1; i < root.pathComponents.count; i++)
    [privatePattern appendString:@"/[^/]+"];
  [privatePattern appendString:@DA_PRIVATE];
  NS_VALID_UNTIL_END_OF_SCOPE NSString *rootParam = [@"ROOT=" stringByAppendingString:root];
  NS_VALID_UNTIL_END_OF_SCOPE NSString *tempParam = [@"TEMP=" stringByAppendingString:temp];
  NSString *runtime = @"/dev/null";
  if (stage == DAJava || stage == DANode) {
    runtime = DAFindRuntime(stage, root);
    if (!runtime) return DA_NO_RUNTIME;
  }
  NS_VALID_UNTIL_END_OF_SCOPE NSString *runtimeParam =
      [@"RUNTIME=" stringByAppendingString:runtime];
  const char *policy;
  switch (stage) {
    case DAProject:
      policy = DA_POLICY;
      break;
    case DAJava:
      policy = DA_POLICY DA_JAVA;
      break;
    case DANode:
      policy = DA_POLICY DA_NODE;
      break;
    case DAPrepareGit:
      policy = DA_POLICY DA_GIT_READ;
      command = DA_GIT_PREPARE;
      break;
    case DAQueryGit:
      policy = DA_POLICY DA_GIT_READ DA_GIT_LOCK;
      break;
    default:
      return DA_DENIED;
  }
  const char *args[] = {"/usr/bin/sandbox-exec",
                        "-D",
                        rootParam.UTF8String,
                        "-D",
                        tempParam.UTF8String,
                        "-D",
                        privatePattern.UTF8String,
                        "-D",
                        runtimeParam.UTF8String,
                        "-p",
                        policy,
                        "/bin/sh",
                        "-P",
                        "-c",
                        command,
                        NULL};
  NS_VALID_UNTIL_END_OF_SCOPE NSArray<NSString *> *values = environment(root, temp, stage, runtime);
  const char *env[32] = {};
  if (values.count >= sizeof env / sizeof *env) return DA_DENIED;
  for (NSUInteger i = 0; i < values.count; i++) env[i] = values[i].UTF8String;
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
               posix_spawn_file_actions_adddup2(&actions, output, STDERR_FILENO) || cancelled() ||
               clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW) >= deadline ||
               !authorizedDirectory(directory, root.UTF8String) ||
               posix_spawn(&pid, args[0], &actions, &attr, (char *const *)args, (char *const *)env);
  posix_spawn_file_actions_destroy(&actions);
  posix_spawnattr_destroy(&attr);
  return failed ? DA_DENIED : run(pid, directory, root, deadline, cancelled);
}

static int execute(int directory, int output, NSString *root, NSString *temp, xpc_object_t msg,
                   BOOL (^cancelled)(void)) {
  if ([temp hasPrefix:[root stringByAppendingString:@"/"]] ||
      [root hasPrefix:[temp stringByAppendingString:@"/"]])
    return DA_DENIED;
  NSString *home = [temp stringByAppendingPathComponent:@"home"];
  NSString *cache = [temp stringByAppendingPathComponent:@"cache"];
  if (mkdir(home.fileSystemRepresentation, 0700) || mkdir(cache.fileSystemRepresentation, 0700))
    return DA_DENIED;
  uint64_t deadline = clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW) +
                      xpc_dictionary_get_int64(msg, "seconds") * NSEC_PER_SEC;
  DAStage stage = (DAStage)xpc_dictionary_get_uint64(msg, "stage");
  if (stage == DAQueryGit) {
    // 仅固定脚本能准备只读视图。两次沙箱共享截止时间，准备失败不执行用户命令。
    int prepared = start(directory, output, root, temp, NULL, deadline, cancelled, DAPrepareGit);
    if (prepared != 0) return prepared < 0 ? prepared : DA_NO_REPO;
  }
  return start(directory, output, root, temp, xpc_dictionary_get_string(msg, "command"), deadline,
               cancelled, stage);
}

int DAExecute(xpc_object_t msg, BOOL (^cancelled)(void)) {
  const char *command = xpc_dictionary_get_string(msg, "command");
  int64_t seconds = xpc_dictionary_get_int64(msg, "seconds");
  xpc_object_t stage = xpc_dictionary_get_value(msg, "stage");
  if (!stage || xpc_get_type(stage) != XPC_TYPE_UINT64 || xpc_uint64_get_value(stage) > DANode ||
      seconds < 1 || seconds > DA_MAX_SECONDS || !command || !*command ||
      strlen(command) > DA_MAX_COMMAND || cancelled())
    return DA_DENIED;
  int directory = xpc_dictionary_dup_fd(msg, "directory");
  int output = xpc_dictionary_dup_fd(msg, "output");
  int result = DA_DENIED;
  struct stat out;
  if (directory >= 0 && output >= 0 && !fstat(output, &out) && S_ISFIFO(out.st_mode)) {
    NSString *root = authorizedDirectory(directory, xpc_dictionary_get_string(msg, "root"));
    NSString *temp = root ? temporaryDirectory() : nil;
    if (temp) {
      result = execute(directory, output, root, temp, msg, cancelled);
      [NSFileManager.defaultManager removeItemAtPath:temp error:nil];
    }
  }
  if (directory >= 0) close(directory);
  if (output >= 0) close(output);
  return result;
}
