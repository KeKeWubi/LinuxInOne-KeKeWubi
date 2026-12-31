// 可可五笔 Linux 版（IBus 引擎）程序入口
//
// 与上游 ibus-rime 的差异只在「外壳」：
//   - 引擎名 keke、总线名 im.kekewubi.KeKeWuBi、组件描述中文
//   - 用户目录 ~/.config/keke-wubi（不占用官方 ibus-rime 的 ~/.config/ibus/rime）
//   - 共享数据目录为随包分发的 /usr/share/keke-wubi/rime-data，不用发行版的 rime-data
//   - 新增 --build 之类的离线部署入口，供安装后自检与无桌面环境预编译
// 输入法的核心行为（方案、词库、lua）全部来自 Rime 配置，不在这里。

#include "rime_config.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <signal.h>
#include <glib.h>
#include <glib-object.h>
#include <glib/gstdio.h>
#include <ibus.h>
#include <libnotify/notify.h>
#include <rime_api.h>
#include "rime_engine.h"
#include "rime_settings.h"
#include <locale.h>

#define DISTRIBUTION_NAME "可可五笔"
#define DISTRIBUTION_CODE_NAME "keke-wubi"
#define DISTRIBUTION_VERSION KEKE_WUBI_VERSION

// 见 rime_engine.c 同名宏：编译基线是 ibus 1.5.26，较新的属性按可用性降级
#if IBUS_CHECK_VERSION(1, 5, 27)
#define KEKE_IBUS_HAS_FOCUS_ID 1
#endif

#define KEKE_ENGINE_NAME "keke"
#define KEKE_BUS_NAME "im.kekewubi.KeKeWuBi"
#define KEKE_APP_NAME "rime.keke"

RimeApi *rime_api = NULL;

// 用户目录解析：--user-dir > 环境变量 > ~/.config/ibus/rime
//
// 默认跟着 ibus 生态随大流（官方 ibus-rime 也是这个位置）：老用户把原来
// 的 Rime 配置、自造词直接放在这里，装完就能用。若同时装着官方 ibus-rime，
// 两者会共用同一份用户目录（各自的共享数据不同，候选不受影响，只是切换时
// 会互相触发重新部署）；想彻底隔离就设 KEKE_WUBI_USER_DATA_DIR。
static void resolve_user_data_dir(char *out, size_t size, const char *override) {
  if (override && *override) {
    g_strlcpy(out, override, size);
    return;
  }
  const char *env = g_getenv("KEKE_WUBI_USER_DATA_DIR");
  if (env && *env) {
    g_strlcpy(out, env, size);
    return;
  }
  gchar *path = g_build_filename(g_get_user_config_dir(), "ibus", "rime", NULL);
  g_strlcpy(out, path, size);
  g_free(path);
}

static void show_message(const char* summary, const char* details) {
  NotifyNotification* notice = notify_notification_new(summary, details, NULL);
  notify_notification_show(notice, NULL);
  g_object_unref(notice);
}

static void notification_handler(void* context_object,
                                 RimeSessionId session_id,
                                 const char* message_type,
                                 const char* message_value) {
  if (!strcmp(message_type, "deploy")) {
    if (!strcmp(message_value, "start")) {
      show_message("可可五笔正在部署…", NULL);
    }
    else if (!strcmp(message_value, "success")) {
      show_message("可可五笔已就绪", NULL);
      ibus_rime_load_settings();
    }
    else if (!strcmp(message_value, "failure")) {
      show_message("可可五笔部署出错",
                   "详见 /tmp/rime.keke.* 里的日志");
    }
    return;
  }
}

static void fill_traits(RimeTraits *traits) {
  traits->shared_data_dir = KEKE_WUBI_SHARED_DATA_DIR;
  traits->distribution_name = DISTRIBUTION_NAME;
  traits->distribution_code_name = DISTRIBUTION_CODE_NAME;
  traits->distribution_version = DISTRIBUTION_VERSION;
  traits->app_name = KEKE_APP_NAME;
}

void ibus_rime_start(gboolean full_check, const char *user_dir_override) {
  char user_data_dir[1024] = {0};
  resolve_user_data_dir(user_data_dir, sizeof(user_data_dir), user_dir_override);
  if (!g_file_test(user_data_dir, G_FILE_TEST_IS_DIR)) {
    g_mkdir_with_parents(user_data_dir, 0700);
  }
  RIME_STRUCT(RimeTraits, ibus_rime_traits);
  fill_traits(&ibus_rime_traits);
  ibus_rime_traits.user_data_dir = user_data_dir;

  rime_api->initialize(&ibus_rime_traits);
  if (rime_api->start_maintenance((Bool)full_check)) {
    // 同步前端配置：共享目录里的 keke_rime.yaml 变了就覆盖用户目录那份
    rime_api->deploy_config_file("keke_rime.yaml", "config_version");
  }
}

void ibus_rime_stop() {
  if (rime_api) {
    rime_api->finalize();
  }
}

// 离线部署：不起 ibus，直接把随包方案编译进用户目录。
// CI 自检、安装脚本预编译、以及用户排查「装完没字」都用它。
static int keke_deploy(const char *shared_dir, const char *user_dir) {
  char user_data_dir[1024] = {0};
  resolve_user_data_dir(user_data_dir, sizeof(user_data_dir), user_dir);
  if (!g_file_test(user_data_dir, G_FILE_TEST_IS_DIR)) {
    g_mkdir_with_parents(user_data_dir, 0700);
  }

  RIME_STRUCT(RimeTraits, traits);
  fill_traits(&traits);
  if (shared_dir && *shared_dir) {
    traits.shared_data_dir = shared_dir;
  }
  traits.user_data_dir = user_data_dir;

  printf("可可五笔部署\n  shared_data_dir: %s\n  user_data_dir: %s\n  version: %s\n",
         traits.shared_data_dir, user_data_dir, DISTRIBUTION_VERSION);
  fflush(stdout);

  rime_api->setup(&traits);
  rime_api->initialize(&traits);
  Bool ok = rime_api->start_maintenance(True);
  rime_api->join_maintenance_thread();
  rime_api->finalize();

  printf("部署结束: %s\n", ok ? "成功" : "未执行/失败");
  return ok ? 0 : 1;
}

static void ibus_disconnect_cb(IBusBus *bus, gpointer user_data) {
  g_debug("bus disconnected");
  ibus_quit();
}

// Create the engine with has-focus-id set, so that the daemon reports which
// input context gains and loses focus (FocusInId/FocusOutId) instead of only
// that *something* was focused. The engine needs that identity to end the
// composition when the focus moves to another input field, and not to mistake
// a repeated focus of the same context for a focus change.
static IBusEngine *
create_engine_cb (IBusFactory *factory, const gchar *engine_name,
                  gpointer user_data)
{
  static guint id = 0;
  gchar *object_path;
  IBusEngine *engine;

  if (g_strcmp0(engine_name, KEKE_ENGINE_NAME) != 0) {
    return NULL;
  }
  object_path = g_strdup_printf("/org/freedesktop/IBus/Engine/KeKeWuBi/%u", ++id);
  engine = g_object_new(IBUS_TYPE_RIME_ENGINE,
                        "engine-name", engine_name,
                        "object-path", object_path,
                        "connection",
                        ibus_service_get_connection(IBUS_SERVICE(factory)),
#ifdef KEKE_IBUS_HAS_FOCUS_ID
                        "has-focus-id", TRUE,
#endif
                        NULL);
  g_free(object_path);
  return engine;
}

static void rime_with_ibus() {
  ibus_init();
  IBusBus *bus = ibus_bus_new();
  g_object_ref_sink(bus);

  if (!ibus_bus_is_connected(bus)) {
    g_warning("not connected to ibus");
    exit(0);
  }

  g_signal_connect(bus, "disconnected", G_CALLBACK(ibus_disconnect_cb), NULL);

  IBusFactory *factory = ibus_factory_new(ibus_bus_get_connection(bus));
  g_object_ref_sink(factory);

  ibus_factory_add_engine(factory, KEKE_ENGINE_NAME, IBUS_TYPE_RIME_ENGINE);
  g_signal_connect(factory, "create-engine",
                   G_CALLBACK(create_engine_cb), NULL);
  if (!ibus_bus_request_name(bus, KEKE_BUS_NAME, 0)) {
    g_error("error requesting bus name");
    exit(1);
  }

  if (!notify_init(DISTRIBUTION_CODE_NAME)) {
    g_error("notify_init failed");
    exit(1);
  }
  rime_api->set_notification_handler(notification_handler, NULL);

  RIME_STRUCT(RimeTraits, ibus_rime_traits);
  fill_traits(&ibus_rime_traits);
  rime_api->setup(&ibus_rime_traits);

  gboolean full_check = FALSE;
  ibus_rime_start(full_check, NULL);
  ibus_rime_load_settings();

  ibus_main();

  ibus_rime_stop();
  notify_uninit();

  g_object_unref(factory);
  g_object_unref(bus);
}

static void sigterm_cb(int sig) {
  // Notify the main program to exit.
  ibus_quit();
}

static void print_usage(void) {
  printf("可可五笔 %s（IBus 引擎）\n"
         "用法：ibus-engine-keke [选项]\n"
         "  --ibus                由 ibus 启动时传入，正常常驻\n"
         "  --build               离线部署：把随包方案编译到用户目录后退出\n"
         "  --user-dir <目录>      覆盖用户目录（默认 $XDG_CONFIG_HOME/keke-wubi）\n"
         "  --shared-dir <目录>    覆盖共享数据目录（默认 %s）\n"
         "  --version             打印版本号\n"
         "  --help                打印本说明\n",
         DISTRIBUTION_VERSION, KEKE_WUBI_SHARED_DATA_DIR);
}

int main(int argc, char** argv) {
  setlocale(LC_ALL, "");

  const char *user_dir_opt = NULL;
  const char *shared_dir_opt = NULL;
  gboolean do_build = FALSE;

  for (int i = 1; i < argc; ++i) {
    const char *arg = argv[i];
    if (!strcmp(arg, "--build")) {
      do_build = TRUE;
    } else if (!strcmp(arg, "--user-dir") && i + 1 < argc) {
      user_dir_opt = argv[++i];
    } else if (!strcmp(arg, "--shared-dir") && i + 1 < argc) {
      shared_dir_opt = argv[++i];
    } else if (!strcmp(arg, "--version") || !strcmp(arg, "-v")) {
      printf("可可五笔 %s\n", DISTRIBUTION_VERSION);
      return 0;
    } else if (!strcmp(arg, "--help") || !strcmp(arg, "-h")) {
      print_usage();
      return 0;
    }
    // 其余参数（--ibus、--daemonize、--replace 等）交给上游流程忽略
  }

  signal(SIGTERM, sigterm_cb);
  signal(SIGINT, sigterm_cb);

  rime_api = rime_get_api();
  if (do_build) {
    return keke_deploy(shared_dir_opt, user_dir_opt);
  }
  rime_with_ibus();
  return 0;
}
