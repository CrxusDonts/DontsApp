// Only compiled inside the test bundle. It inherits the host's sandbox and project grant.
// Forward the test pipe untouched to the actual signed client, with a fixed working directory.
#include <errno.h>
#include <libgen.h>
#include <limits.h>
#include <mach-o/dyld.h>
#include <spawn.h>
#include <stdio.h>
#include <sys/wait.h>
#include <unistd.h>

int main(void) {
  char path[PATH_MAX], client[PATH_MAX];
  uint32_t length = sizeof path;
  if (_NSGetExecutablePath(path, &length) || chdir(PROJECT_DIR)) return 50;
  int written = snprintf(client, sizeof client, "%s/../../../DontsShell.app/Contents/MacOS/DontsShell",
                         dirname(path));
  if (written <= 0 || written >= (int)sizeof client) return 51;
  char *args[] = {client, NULL};
  char *env[] = {"LANG=en_US.UTF-8", "PATH=/usr/bin:/bin", "AGENT_TEST_ENV=synthetic", NULL};
  unsigned char mode;
  if (read(STDIN_FILENO, &mode, 1) != 1) return 54;
  if (mode) {
    // The signed host will be the direct parent instead of the expected helper.
    execve(client, args, env);
    return 55;
  }
  pid_t pid;
  int status;
  if (posix_spawn(&pid, client, NULL, NULL, args, env)) return 52;
  while (waitpid(pid, &status, 0) < 0)
    if (errno != EINTR) return 53;
  return WIFEXITED(status) ? WEXITSTATUS(status) : 128 + WTERMSIG(status);
}
