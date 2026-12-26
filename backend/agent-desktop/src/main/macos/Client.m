#import "Shell.h"
#include <arpa/inet.h>
#include <fcntl.h>
#include <limits.h>
#include <sys/stat.h>
#include <unistd.h>

// 命令只经过匿名管道。单个数据包读完后，父进程关闭写端意味着本次授权已撤销。
static BOOL readExact(void *data, size_t length) {
  while (length) {
    ssize_t n = read(STDIN_FILENO, data, length);
    if (n < 0 && errno == EINTR) continue;
    if (n <= 0) return NO;
    data = (char *)data + n;
    length -= n;
  }
  return YES;
}

static BOOL readText(char *buffer, uint32_t bound) {
  uint32_t length;
  if (!readExact(&length, sizeof length)) return NO;
  length = ntohl(length);
  if (!length || length > bound || !readExact(buffer, length) || memchr(buffer, 0, length))
    return NO;
  buffer[length] = 0;
  return [NSString stringWithUTF8String:buffer] != nil;
}

static xpc_object_t readRequest(void) {
  uint64_t ids[2];
  uint32_t seconds;
  char root[PATH_MAX], command[DA_MAX_COMMAND + 1];
  if (!readExact(ids, sizeof ids) || !readExact(&seconds, sizeof seconds) ||
      !readText(root, sizeof root - 1) || !readText(command, DA_MAX_COMMAND)) return nil;
  seconds = ntohl(seconds);
  if (seconds == 0 || seconds > DA_MAX_SECONDS) return nil;
  int fd = open(".", O_DIRECTORY | O_RDONLY | O_CLOEXEC);
  if (fd == -1) return nil;
  struct stat st, out;
  char actual[PATH_MAX];
  xpc_object_t msg = nil;
  if (fstat(fd, &st) == 0 && S_ISDIR(st.st_mode) &&
      (uint32_t)st.st_dev == (uint32_t)CFSwapInt64BigToHost(ids[0]) &&
      st.st_ino == CFSwapInt64BigToHost(ids[1]) && fcntl(fd, F_GETPATH, actual) == 0 &&
      strcmp(root, actual) == 0 && fstat(STDOUT_FILENO, &out) == 0 && S_ISFIFO(out.st_mode)) {
    msg = xpc_dictionary_create_empty();
    xpc_dictionary_set_fd(msg, "directory", fd);
    xpc_dictionary_set_fd(msg, "output", STDOUT_FILENO);
    xpc_dictionary_set_string(msg, "root", root);
    xpc_dictionary_set_string(msg, "command", command);
    xpc_dictionary_set_int64(msg, "seconds", seconds);
  }
  close(fd);
  return msg;
}

int main(int argc, const char **argv) {
  @autoreleasepool {
    if (argc != 1 || !DAIsAgentParent()) return 65;
    NSURL *url = [NSBundle.mainBundle.bundleURL
        URLByAppendingPathComponent:@"Contents/XPCServices/DontsShellWorker.xpc"];
    NSString *signedService = DAPeerRequirement(url, @DA_SERVICE);
    if (!signedService) return 66;
    xpc_object_t request = readRequest();
    if (!request) return 67;
    dispatch_source_t end = dispatch_source_create(DISPATCH_SOURCE_TYPE_READ, STDIN_FILENO, 0,
                                                  dispatch_get_global_queue(QOS_CLASS_DEFAULT, 0));
    if (!end) return 68;
    dispatch_source_set_event_handler(end, ^{ _exit(69); });
    dispatch_resume(end);
    xpc_connection_t worker = xpc_connection_create(DA_SERVICE, NULL);
    if (!worker || xpc_connection_set_peer_code_signing_requirement(worker, signedService.UTF8String))
      return 70;
    xpc_connection_set_event_handler(worker, ^(xpc_object_t event) {});
    xpc_connection_resume(worker);
    xpc_object_t reply = xpc_connection_send_message_with_reply_sync(worker, request);
    dispatch_source_cancel(end);
    if (xpc_get_type(reply) != XPC_TYPE_DICTIONARY ||
        xpc_dictionary_get_value(reply, "status") == nil ||
        xpc_get_type(xpc_dictionary_get_value(reply, "status")) != XPC_TYPE_INT64) return 71;
    int64_t status = xpc_dictionary_get_int64(reply, "status");
    if (status == DA_TIMEOUT) return 72;
    if (status == DA_DENIED) return 73;
    if (status < 0 || status > 255) return 74;
    // Shell 的两个输出流都接到 stdout 管道。只有这里能在控制管道发送退出码。
    return dprintf(STDERR_FILENO, "exit=%lld\n", status) > 0 ? 0 : 75;
  }
}
