#pragma once

#include <stdbool.h>
#include <stdint.h>

typedef struct ToplevelMonitor ToplevelMonitor;
typedef void (*ToplevelFound)(void *user, const char *app_id);

ToplevelMonitor *toplevel_monitor_new(void);
void toplevel_monitor_free(ToplevelMonitor *monitor);
bool toplevel_monitor_is_connected(ToplevelMonitor *monitor);

/* Connects to the compositor; the caller then polls the descriptor. */
bool toplevel_monitor_connect(ToplevelMonitor *monitor);
void toplevel_monitor_disconnect(ToplevelMonitor *monitor);
int toplevel_monitor_fd(ToplevelMonitor *monitor);

/* Handles the poll events; false means that the connection is gone. */
bool toplevel_monitor_ready(ToplevelMonitor *monitor, uint32_t condition);

/* Tells once whether the open windows changed since the last time. */
bool toplevel_monitor_take_changed(ToplevelMonitor *monitor);

/* Calls found once for every application with an open window. */
void toplevel_monitor_list_app_ids(ToplevelMonitor *monitor,
                                   ToplevelFound found, void *user);
