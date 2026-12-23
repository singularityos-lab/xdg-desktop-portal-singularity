/* PipeWire */
/* SPDX-FileCopyrightText: Copyright © 2018 Wim Taymans */
/* SPDX-License-Identifier: MIT */

#ifndef PIPEWIRE_H
#define PIPEWIRE_H

#include "../spa/support/plugin.h"

// IWYU pragma: begin_exports
#include "array.h"
#include "client.h"
#include "conf.h"
#include "context.h"
#include "device.h"
#include "buffers.h"
#include "core.h"
#include "factory.h"
#include "keys.h"
#include "log.h"
#include "loop.h"
#include "link.h"
#include "main-loop.h"
#include "map.h"
#include "mem.h"
#include "module.h"
#include "node.h"
#include "properties.h"
#include "proxy.h"
#include "permission.h"
#include "protocol.h"
#include "port.h"
#include "stream.h"
#include "filter.h"
#include "thread-loop.h"
#include "data-loop.h"
#include "timer-queue.h"
#include "type.h"
#include "utils.h"
#include "version.h"
// IWYU pragma: end_exports

#ifdef __cplusplus
extern "C" {
#endif

/** \defgroup pw_pipewire Initialization
 * Initializing PipeWire and loading SPA modules.
 */

/**
 * \addtogroup pw_pipewire
 * \{
 */
void
pw_init(int *argc, char **argv[]);

void pw_deinit(void);

bool
pw_debug_is_category_enabled(const char *name);

const char *
pw_get_application_name(void);

const char *
pw_get_prgname(void);

const char *
pw_get_user_name(void);

const char *
pw_get_host_name(void);

const char *
pw_get_client_name(void);

bool pw_check_option(const char *option, const char *value);

enum pw_direction
pw_direction_reverse(enum pw_direction direction);

int pw_set_domain(const char *domain);
const char *pw_get_domain(void);

uint32_t pw_get_support(struct spa_support *support, uint32_t max_support);

struct spa_handle *pw_load_spa_handle(const char *lib,
		const char *factory_name,
		const struct spa_dict *info,
		uint32_t n_support,
		const struct spa_support support[]);

int pw_unload_spa_handle(struct spa_handle *handle);

/**
 * \}
 */

#ifdef __cplusplus
}
#endif

#endif /* PIPEWIRE_H */
