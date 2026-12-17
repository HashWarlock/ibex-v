#ifndef IBEX_LINKED_DLOPEN_H
#define IBEX_LINKED_DLOPEN_H

#include "ibex_linked.h"
#include <dlfcn.h>
#include <limits.h>
#include <pthread.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>

/* Keep successful loads alive for the lifetime of the process. Session copies,
   other host threads and Rust's TLS destructors can outlive an individual VM. */
static pthread_once_t ibex_linked_once = PTHREAD_ONCE_INIT;
static char ibex_linked_problem[512];
static __typeof__(&ibex_linked_open) ibex_linked_open_ptr;
static __typeof__(&ibex_linked_turn) ibex_linked_turn_ptr;
static __typeof__(&ibex_linked_close) ibex_linked_close_ptr;

static void ibex_linked_resolve(void) {
    static const char lib[] = "libibex_linked.so";
    char path[PATH_MAX + sizeof lib];
    ssize_t n = readlink("/proc/self/exe", path, PATH_MAX);
    if (n < 1 || n >= PATH_MAX || path[0] != '/') {
        strcpy(ibex_linked_problem, "cannot locate executable to load libibex_linked.so");
        return;
    }
    path[n] = 0;
    strcpy(strrchr(path, '/') + 1, lib);
    /* Reject dynamic linker token expansion. Do not search the CWD or PATH. */
    if (strchr(path, '$')) {
        strcpy(ibex_linked_problem, "cannot load libibex_linked.so from a path containing $");
        return;
    }
    void *handle = dlopen(path, RTLD_NOW | RTLD_LOCAL);
    if (!handle) {
        const char *why = dlerror();
        snprintf(ibex_linked_problem, sizeof ibex_linked_problem,
                 "cannot load sibling libibex_linked.so: %s", why ? why : "unknown error");
        return;
    }
    uint32_t (*abi)(void) = dlsym(handle, "ibex_linked_abi");
    ibex_linked_open_ptr = dlsym(handle, "ibex_linked_open");
    ibex_linked_turn_ptr = dlsym(handle, "ibex_linked_turn");
    ibex_linked_close_ptr = dlsym(handle, "ibex_linked_close");
    if (!abi || abi() != 1 || !ibex_linked_open_ptr ||
        !ibex_linked_turn_ptr || !ibex_linked_close_ptr) {
        strcpy(ibex_linked_problem, "incompatible libibex_linked.so (expected ABI 1)");
        dlclose(handle);
    }
}

static const char *ibex_linked_load(void) {
    if (pthread_once(&ibex_linked_once, ibex_linked_resolve) != 0)
        return "cannot initialize the linked runtime loader";
    return ibex_linked_problem[0] ? ibex_linked_problem : NULL;
}

#define ibex_linked_open  (*ibex_linked_open_ptr)
#define ibex_linked_turn  (*ibex_linked_turn_ptr)
#define ibex_linked_close (*ibex_linked_close_ptr)
#endif
