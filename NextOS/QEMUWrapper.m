// QEMUWrapper.m
// Thin wrapper around embedded QEMU static library for iOS

#import "QEMUWrapper.h"
#include <pthread.h>
#include <stdlib.h>
#include <string.h>
#include <setjmp.h>
#include <unistd.h>

// QEMU internal functions we call directly
extern void qemu_init(int argc, char **argv);
extern int qemu_main_loop(void);
extern void qemu_cleanup(int status);

static bool qemu_running = false;
static bool qemu_was_initialized = false;

// Thread-local jmp_buf for intercepting QEMU's exit() calls
static __thread jmp_buf exit_jmpbuf;
static __thread bool exit_jmpbuf_ready = false;

// Override exit() — QEMU calls this on fatal errors.
// We longjmp back to the QEMU thread entry point instead of killing the app.
void exit(int status) {
    if (exit_jmpbuf_ready) {
        exit_jmpbuf_ready = false;
        longjmp(exit_jmpbuf, status ? status : 1);
    }
    // Not in QEMU context — do real exit (shouldn't happen normally)
    _exit(status);
}

// Single-threaded entry point: init + main loop on the SAME thread.
// This keeps BQL ownership consistent — qemu_init acquires BQL, qemu_main_loop releases it.
// Must be called from its own pthread.
int qemu_wrapper_run(int argc, char **argv)
{
    if (qemu_running) {
        return -1;
    }
    if (qemu_was_initialized) {
        return -2;
    }

    if (setjmp(exit_jmpbuf) == 0) {
        exit_jmpbuf_ready = true;
        qemu_running = true;
        qemu_was_initialized = true;
        qemu_init(argc, argv);
        int status = qemu_main_loop();
        qemu_cleanup(status);
    }
    // Arrive here either normally or via longjmp from exit()
    exit_jmpbuf_ready = false;
    qemu_running = false;
    return 0;
}

void qemu_wrapper_stop(void)
{
    extern void qemu_system_shutdown_request(void);
    if (qemu_running) {
        qemu_system_shutdown_request();
    }
}

bool qemu_wrapper_is_running(void)
{
    return qemu_running;
}

bool qemu_wrapper_was_initialized(void)
{
    return qemu_was_initialized;
}
