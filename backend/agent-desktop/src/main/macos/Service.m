#import "Shell.h"
#include <unistd.h>

// 一条连接只受理一个请求。仅本连接的撤销或断线能够中止它，不接受外部任务号。
@interface DAShellSession : NSObject
@property(atomic) BOOL cancelled;
@property(nonatomic) BOOL started;
@end

@implementation DAShellSession
@end

static NSString *signedClient;

static void acceptClient(xpc_connection_t peer) {
  if (xpc_connection_set_peer_code_signing_requirement(peer, signedClient.UTF8String)) {
    xpc_connection_cancel(peer);
    return;
  }
  DAShellSession *session = [DAShellSession new];
  xpc_connection_set_event_handler(peer, ^(xpc_object_t msg) {
    if (session.started && xpc_get_type(msg) == XPC_TYPE_DICTIONARY &&
        xpc_dictionary_get_bool(msg, "cancel")) {
      session.cancelled = YES;
      return;
    }
    if (xpc_get_type(msg) != XPC_TYPE_DICTIONARY || session.started) {
      session.cancelled = YES;
      if (msg != XPC_ERROR_CONNECTION_INVALID) xpc_connection_cancel(peer);
      return;
    }
    session.started = YES;
    xpc_object_t reply = xpc_dictionary_create_reply(msg);
    if (!reply || xpc_connection_get_euid(peer) != geteuid()) {
      xpc_connection_cancel(peer);
      return;
    }
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
      @autoreleasepool {
        int status = DAExecute(msg, ^BOOL {
          return session.cancelled;
        });
        xpc_dictionary_set_int64(reply, "status", session.cancelled ? DA_CANCELLED : status);
        xpc_connection_send_message(peer, reply);
      }
    });
  });
  xpc_connection_resume(peer);
}

int main(void) {
  @autoreleasepool {
    NSURL *client = NSBundle.mainBundle.bundleURL;
    for (int i = 0; i < 3; i++) client = client.URLByDeletingLastPathComponent;
    signedClient = DAPeerRequirement(client, DA_CLIENT);
    if (!signedClient) return 64;
  }
  xpc_main(acceptClient);
}
