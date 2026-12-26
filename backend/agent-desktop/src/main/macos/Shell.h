#import <Foundation/Foundation.h>
#import <xpc/xpc.h>

// 只有应用内的 Agent → 沙箱客户端 → 私有 XPC 服务可走这条通道。
#define DA_CLIENT @"com.ddonts.dontsapp.flutter.shell"
#define DA_SERVICE "com.ddonts.dontsapp.flutter.shell.worker"
#define DA_AGENT @"com.ddonts.dontsapp.flutter.agent"
#define DA_MAX_COMMAND (4096 * 4)
#define DA_MAX_SECONDS 120
enum {
  DA_UNKNOWN = -1,
  DA_DENIED = -2,
  DA_TIMEOUT = -3,
  DA_CANCELLED = -4,
  DA_NO_REPO = -5,
  DA_NO_RUNTIME = -6
};

// 仅前四种可从管道接收。准备 Git 视图仅由服务内部调用。
typedef NS_ENUM(uint32_t, DAStage) {
  DAProject = 0,
  DAQueryGit = 1,
  DAJava = 2,
  DANode = 3,
  DAPrepareGit = 4
};
NSString *DAFindRuntime(DAStage stage, NSString *root);

NSString *DAPeerRequirement(NSURL *url, NSString *identifier);
BOOL DAIsAgentParent(void);
int DAExecute(xpc_object_t message, BOOL (^cancelled)(void));
