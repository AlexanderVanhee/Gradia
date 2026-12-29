#include <libintl.h>
#include <locale.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <systemd/sd-bus.h>

#define _(s) dgettext (GETTEXT_PACKAGE, s)
#define PORTAL "org.freedesktop.portal.Desktop"
#define PORTAL_PATH "/org/freedesktop/portal/desktop"
#define SHORTCUTS "org.freedesktop.portal.GlobalShortcuts"
#define DAEMON_NAME APP_ID ".Daemon"
#define DAEMON_PATH "/be/alexandervanhee/gradia/Daemon"

static sd_bus *bus;
static int running = 1, screenshot, overlay;

static const char *
lookup (sd_bus_message *m, const char *key)
{
  const char *k, *sig, *value = NULL;

  if (sd_bus_message_enter_container (m, 'a', "{sv}") < 0)
    return NULL;
  while (sd_bus_message_enter_container (m, 'e', "sv") > 0)
    {
      sd_bus_message_read (m, "s", &k);
      if (value == NULL && strcmp (k, key) == 0 && sd_bus_message_peek_type (m, NULL, &sig) >= 0 &&
          (*sig == 's' || *sig == 'o') && sd_bus_message_enter_container (m, 'v', sig) >= 0)
        {
          sd_bus_message_read_basic (m, *sig, &value);
          sd_bus_message_exit_container (m);
        }
      else
        sd_bus_message_skip (m, "v");
      sd_bus_message_exit_container (m);
    }
  return value;
}

static int
open_session_bus (sd_bus **out)
{
  const char *address = getenv ("DBUS_SESSION_BUS_ADDRESS");
  struct sockaddr_un sa = { .sun_family = AF_UNIX };
  int fd;

  if (address == NULL || strncmp (address, "unix:path=", 10) != 0 || strchr (address, '%'))
    return sd_bus_open_user (out);
  snprintf (sa.sun_path, sizeof sa.sun_path, "%.*s", (int) strcspn (address + 10, ","), address + 10);
  if ((fd = socket (AF_UNIX, SOCK_STREAM | SOCK_CLOEXEC, 0)) < 0)
    return -1;
  if (connect (fd, (struct sockaddr *) &sa, sizeof sa) < 0 || sd_bus_new (out) < 0)
    {
      close (fd);
      return -1;
    }
  if (sd_bus_set_fd (*out, fd, fd) < 0 || sd_bus_set_bus_client (*out, 1) < 0 || sd_bus_start (*out) < 0)
    return -1;
  return 0;
}

static void
bind_shortcuts (const char *session)
{
  sd_bus_message *m = NULL;

  if (sd_bus_message_new_method_call (bus, &m, PORTAL, PORTAL_PATH, SHORTCUTS, "BindShortcuts") < 0)
    return;
  sd_bus_message_append (m, "o", session);
  sd_bus_message_open_container (m, 'a', "(sa{sv})");
  if (screenshot)
    {
      sd_bus_message_append (m, "(sa{sv})", "screenshot", 2, "description", "s", _("Take an Interactive Screenshot"),
                             "preferred_trigger", "s", "<Control><Shift>Print");
      sd_bus_message_append (m, "(sa{sv})", "screenshot-full", 2, "description", "s", _("Take a Full Screen Screenshot"),
                             "preferred_trigger", "s", "<Control><Alt>Print");
    }
  if (overlay)
    sd_bus_message_append (m, "(sa{sv})", "screenshot-overlay", 2, "description", "s", _("Annotate the Screen"),
                           "preferred_trigger", "s", "<Control>Print");
  sd_bus_message_close_container (m);
  sd_bus_message_append (m, "sa{sv}", "", 1, "handle_token", "s", "gd_bind");
  sd_bus_send (bus, m, NULL);
  sd_bus_message_unref (m);
}

static int
on_response (sd_bus_message *m, void *data, sd_bus_error *error)
{
  const char *token = strrchr (sd_bus_message_get_path (m), '/') + 1, *value;
  uint32_t response;

  if (sd_bus_message_read (m, "u", &response) < 0 || response != 0)
    return 0;
  if (strcmp (token, "gd_session") == 0 && (value = lookup (m, "session_handle")))
    bind_shortcuts (value);
  return 0;
}

static int
on_activated (sd_bus_message *m, void *data, sd_bus_error *error)
{
  const char *session, *id, *token, *mode = "--screenshot=FULL";
  uint64_t timestamp;

  if (sd_bus_message_read (m, "ost", &session, &id, &timestamp) < 0 || fork () != 0)
    return 0;
  signal (SIGCHLD, SIG_DFL);
  if ((token = lookup (m, "activation_token")))
    setenv ("XDG_ACTIVATION_TOKEN", token, 1);
  if (strcmp (id, "screenshot") == 0)
    mode = "--screenshot=INTERACTIVE";
  else if (strcmp (id, "screenshot-overlay") == 0)
    mode = "--screenshot=OVERLAY";
  execl (BINDIR "/gradia", "gradia", mode, NULL);
  _exit (127);
}

static int
on_set_shortcuts (sd_bus_message *m, void *data, sd_bus_error *error)
{
  int new_screenshot, new_overlay, r;

  if ((r = sd_bus_message_read (m, "bb", &new_screenshot, &new_overlay)) < 0)
    return r;
  running = new_screenshot == screenshot && new_overlay == overlay;
  screenshot = new_screenshot;
  overlay = new_overlay;
  return sd_bus_reply_method_return (m, NULL);
}

static const sd_bus_vtable vtable[] = {
  SD_BUS_VTABLE_START (0),
  SD_BUS_METHOD ("SetShortcuts", "bb", "", on_set_shortcuts, 0),
  SD_BUS_VTABLE_END
};

int
main (int argc, char **argv)
{
  char match[256], *sender;
  const char *unique;

  setlocale (LC_ALL, "");
  bindtextdomain (GETTEXT_PACKAGE, LOCALE_DIR);
  signal (SIGCHLD, SIG_IGN);

  screenshot = argc == 1;
  for (int i = 1; i < argc; i++)
    {
      screenshot |= strcmp (argv[i], "--screenshot") == 0;
      overlay |= strcmp (argv[i], "--overlay") == 0;
    }

  if (open_session_bus (&bus) < 0 || sd_bus_get_unique_name (bus, &unique) < 0)
    return 1;
  if (sd_bus_request_name (bus, DAEMON_NAME, 0) < 0)
    return 0;

  sender = strdup (unique + 1);
  for (char *p = sender; *p; p++)
    if (*p == '.')
      *p = '_';
  snprintf (match, sizeof match, "type='signal',interface='org.freedesktop.portal.Request',member='Response',"
                                 "path_namespace='" PORTAL_PATH "/request/%s'", sender);
  free (sender);

  sd_bus_add_object_vtable (bus, NULL, DAEMON_PATH, DAEMON_NAME, vtable, NULL);
  if (access ("/.flatpak-info", F_OK) != 0)
    sd_bus_call_method (bus, PORTAL, PORTAL_PATH, "org.freedesktop.host.portal.Registry", "Register", NULL, NULL,
                        "sa{sv}", APP_ID, 0);
  sd_bus_add_match (bus, NULL, match, on_response, NULL);
  sd_bus_match_signal (bus, NULL, PORTAL, PORTAL_PATH, SHORTCUTS, "Activated", on_activated, NULL);
  if (screenshot || overlay)
    sd_bus_call_method (bus, PORTAL, PORTAL_PATH, SHORTCUTS, "CreateSession", NULL, NULL, "a{sv}", 2,
                        "handle_token", "s", "gd_session", "session_handle_token", "s", "gd");

  while (running)
    {
      int r = sd_bus_process (bus, NULL);
      if (r < 0)
        break;
      if (r == 0)
        sd_bus_wait (bus, UINT64_MAX);
    }
  sd_bus_release_name (bus, DAEMON_NAME);
  sd_bus_flush_close_unref (bus);
  /* Shortcuts can only be bound once per session, so start over with the new ones */
  if (!running && (screenshot || overlay))
    execl (BINDIR "/gradia-daemon", "gradia-daemon", screenshot ? "--screenshot" : "--overlay",
           overlay ? "--overlay" : NULL, NULL);
  return 0;
}
