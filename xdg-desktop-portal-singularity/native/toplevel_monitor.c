#define _GNU_SOURCE
#include "toplevel_monitor.h"

#include <errno.h>
#include <poll.h>
#include <stdlib.h>
#include <string.h>

#include <wayland-client.h>

#include "ext-foreign-toplevel-list-v1-client-protocol.h"

typedef struct Toplevel {
    struct Toplevel *next;
    ToplevelMonitor *monitor;
    struct ext_foreign_toplevel_handle_v1 *handle;
    char *app_id;
    char *pending_app_id;
} Toplevel;

struct ToplevelMonitor {
    struct wl_display *display;
    struct wl_registry *registry;
    struct ext_foreign_toplevel_list_v1 *list;
    Toplevel *toplevels;
    bool changed;
};

static void
toplevel_free(Toplevel *toplevel)
{
    if (toplevel->handle != NULL)
        ext_foreign_toplevel_handle_v1_destroy(toplevel->handle);
    free(toplevel->app_id);
    free(toplevel->pending_app_id);
    free(toplevel);
}

static void
handle_closed(void *data, struct ext_foreign_toplevel_handle_v1 *handle)
{
    Toplevel *toplevel = data;
    ToplevelMonitor *monitor = toplevel->monitor;
    (void) handle;
    for (Toplevel **link = &monitor->toplevels; *link != NULL; link = &(*link)->next) {
        if (*link != toplevel)
            continue;
        *link = toplevel->next;
        toplevel_free(toplevel);
        break;
    }
    monitor->changed = true;
}

static void
handle_done(void *data, struct ext_foreign_toplevel_handle_v1 *handle)
{
    Toplevel *toplevel = data;
    (void) handle;
    if (toplevel->pending_app_id == NULL)
        return;
    if (toplevel->app_id != NULL && strcmp(toplevel->app_id, toplevel->pending_app_id) == 0) {
        free(toplevel->pending_app_id);
        toplevel->pending_app_id = NULL;
        return;
    }
    free(toplevel->app_id);
    toplevel->app_id = toplevel->pending_app_id;
    toplevel->pending_app_id = NULL;
    toplevel->monitor->changed = true;
}

static void
handle_title(void *data, struct ext_foreign_toplevel_handle_v1 *handle, const char *title)
{
    (void) data;
    (void) handle;
    (void) title;
}

static void
handle_app_id(void *data, struct ext_foreign_toplevel_handle_v1 *handle, const char *app_id)
{
    Toplevel *toplevel = data;
    (void) handle;
    free(toplevel->pending_app_id);
    toplevel->pending_app_id = strdup(app_id);
}

static void
handle_identifier(void *data, struct ext_foreign_toplevel_handle_v1 *handle, const char *identifier)
{
    (void) data;
    (void) handle;
    (void) identifier;
}

static const struct ext_foreign_toplevel_handle_v1_listener handle_listener = {
    .closed = handle_closed,
    .done = handle_done,
    .title = handle_title,
    .app_id = handle_app_id,
    .identifier = handle_identifier,
};

static void
list_toplevel(void *data, struct ext_foreign_toplevel_list_v1 *list,
              struct ext_foreign_toplevel_handle_v1 *handle)
{
    ToplevelMonitor *monitor = data;
    (void) list;
    Toplevel *toplevel = calloc(1, sizeof(*toplevel));
    if (toplevel == NULL) {
        ext_foreign_toplevel_handle_v1_destroy(handle);
        return;
    }
    toplevel->monitor = monitor;
    toplevel->handle = handle;
    Toplevel **last = &monitor->toplevels;
    while (*last != NULL)
        last = &(*last)->next;
    *last = toplevel;
    ext_foreign_toplevel_handle_v1_add_listener(handle, &handle_listener, toplevel);
}

static void
list_finished(void *data, struct ext_foreign_toplevel_list_v1 *list)
{
    ToplevelMonitor *monitor = data;
    (void) list;
    if (monitor->list != NULL)
        ext_foreign_toplevel_list_v1_destroy(monitor->list);
    monitor->list = NULL;
}

static const struct ext_foreign_toplevel_list_v1_listener list_listener = {
    .toplevel = list_toplevel,
    .finished = list_finished,
};

static void
registry_global(void *data, struct wl_registry *registry, uint32_t name,
                const char *interface, uint32_t version)
{
    ToplevelMonitor *monitor = data;
    if (strcmp(interface, ext_foreign_toplevel_list_v1_interface.name) != 0 || monitor->list != NULL)
        return;
    monitor->list = wl_registry_bind(registry, name, &ext_foreign_toplevel_list_v1_interface,
                                     version < 1 ? version : 1);
    ext_foreign_toplevel_list_v1_add_listener(monitor->list, &list_listener, monitor);
}

static void
registry_global_remove(void *data, struct wl_registry *registry, uint32_t name)
{
    (void) data;
    (void) registry;
    (void) name;
}

static const struct wl_registry_listener registry_listener = {
    .global = registry_global,
    .global_remove = registry_global_remove,
};

void
toplevel_monitor_disconnect(ToplevelMonitor *monitor)
{
    while (monitor->toplevels != NULL) {
        Toplevel *toplevel = monitor->toplevels;
        monitor->toplevels = toplevel->next;
        toplevel_free(toplevel);
    }
    if (monitor->list != NULL)
        ext_foreign_toplevel_list_v1_destroy(monitor->list);
    if (monitor->registry != NULL)
        wl_registry_destroy(monitor->registry);
    if (monitor->display != NULL)
        wl_display_disconnect(monitor->display);
    monitor->list = NULL;
    monitor->registry = NULL;
    monitor->display = NULL;
}

int
toplevel_monitor_fd(ToplevelMonitor *monitor)
{
    return wl_display_get_fd(monitor->display);
}

static bool
read_events(ToplevelMonitor *monitor)
{
    while (wl_display_prepare_read(monitor->display) != 0) {
        if (wl_display_dispatch_pending(monitor->display) < 0)
            return false;
    }
    if (wl_display_read_events(monitor->display) < 0 ||
        wl_display_dispatch_pending(monitor->display) < 0)
        return false;
    return wl_display_flush(monitor->display) >= 0 || errno == EAGAIN;
}

bool
toplevel_monitor_ready(ToplevelMonitor *monitor, uint32_t condition)
{
    if (!(condition & (POLLERR | POLLHUP | POLLNVAL)) && read_events(monitor))
        return true;
    toplevel_monitor_disconnect(monitor);
    monitor->changed = true;
    return false;
}

bool
toplevel_monitor_take_changed(ToplevelMonitor *monitor)
{
    bool changed = monitor->changed;
    monitor->changed = false;
    return changed;
}

ToplevelMonitor *
toplevel_monitor_new(void)
{
    return calloc(1, sizeof(ToplevelMonitor));
}

void
toplevel_monitor_free(ToplevelMonitor *monitor)
{
    if (monitor == NULL)
        return;
    toplevel_monitor_disconnect(monitor);
    free(monitor);
}

bool
toplevel_monitor_is_connected(ToplevelMonitor *monitor)
{
    return monitor->display != NULL && monitor->list != NULL;
}

bool
toplevel_monitor_connect(ToplevelMonitor *monitor)
{
    if (monitor->display != NULL)
        return monitor->list != NULL;
    monitor->display = wl_display_connect(NULL);
    if (monitor->display == NULL)
        return false;
    monitor->registry = wl_display_get_registry(monitor->display);
    wl_registry_add_listener(monitor->registry, &registry_listener, monitor);
    if (wl_display_roundtrip(monitor->display) < 0 || monitor->list == NULL ||
        wl_display_roundtrip(monitor->display) < 0) {
        toplevel_monitor_disconnect(monitor);
        return false;
    }
    return true;
}

static bool
listed_before(ToplevelMonitor *monitor, Toplevel *toplevel)
{
    for (Toplevel *other = monitor->toplevels; other != toplevel; other = other->next) {
        if (other->app_id != NULL && strcmp(other->app_id, toplevel->app_id) == 0)
            return true;
    }
    return false;
}

void
toplevel_monitor_list_app_ids(ToplevelMonitor *monitor, ToplevelFound found, void *user)
{
    for (Toplevel *toplevel = monitor->toplevels; toplevel != NULL; toplevel = toplevel->next) {
        if (toplevel->app_id == NULL || toplevel->app_id[0] == '\0')
            continue;
        if (!listed_before(monitor, toplevel))
            found(user, toplevel->app_id);
    }
}
