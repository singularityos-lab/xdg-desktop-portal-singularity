#pragma once
#include <stdint.h>
#include <stdbool.h>

typedef struct ScreencastBackend ScreencastBackend;
typedef struct ScreencastCapture ScreencastCapture;

#define SCREENCAST_SOURCE_MONITOR 1u
#define SCREENCAST_SOURCE_WINDOW 2u

/* Milliseconds before a frame that failed is asked for again. */
#define SCREENCAST_RETRY_MS 100

typedef void (*ScreencastSourceFound)(void *user, uint32_t type,
                                      const char *id, const char *label,
                                      const char *app_id);

/* Create a backend: connects to Wayland display and PipeWire.
 * Returns NULL on failure (no compositor / no PipeWire daemon). */
ScreencastBackend *screencast_backend_new(void);

/* Destroy the shared manager and any captures that remain. */
void screencast_backend_free(ScreencastBackend *backend);

uint32_t screencast_backend_get_available_source_types(
    ScreencastBackend *backend);

/* The caller polls both descriptors and hands over the poll events; false
 * means that the descriptor is not to be polled again. */
int screencast_backend_wayland_fd(ScreencastBackend *backend);
bool screencast_backend_wayland_ready(ScreencastBackend *backend,
                                      uint32_t condition);
int screencast_backend_pipewire_fd(ScreencastBackend *backend);
bool screencast_backend_pipewire_ready(ScreencastBackend *backend,
                                       uint32_t condition);

/* Tells whether a frame failed; the caller asks for it again later. */
bool screencast_backend_wants_retry(ScreencastBackend *backend);
void screencast_backend_retry(ScreencastBackend *backend);

bool screencast_backend_is_healthy(ScreencastBackend *backend);

/* Calls found for every screen and window of the requested types. */
void screencast_backend_list_sources(ScreencastBackend *backend,
                                     uint32_t requested_types,
                                     ScreencastSourceFound found,
                                     void *user);

/* Create an independently owned capture for the named output. */
ScreencastCapture *screencast_backend_create_capture(
    ScreencastBackend *backend,
    uint32_t source_type,
    const char *source_id,
    bool paint_cursors);

/* Stop and free one capture. Both operations are idempotent. */
void screencast_capture_stop(ScreencastCapture *capture);
void screencast_capture_free(ScreencastCapture *capture);

/* Returns the PipeWire node id for the stream, or SPA_ID_INVALID (0xffffffff)
 * if not yet available. */
uint32_t screencast_capture_get_node_id(ScreencastCapture *capture);

/* True after a terminal Wayland, PipeWire, constraint, or allocation error. */
bool screencast_capture_has_failed(ScreencastCapture *capture);
