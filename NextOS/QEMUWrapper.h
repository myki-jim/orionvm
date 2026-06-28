// QEMUWrapper.h
// Bridging header for embedded QEMU static library on iOS

#ifndef QEMUWrapper_h
#define QEMUWrapper_h

#include <stdint.h>
#include <stdbool.h>

// Run QEMU: init + main loop on the calling pthread.
// Both qemu_init and qemu_main_loop execute on the same thread,
// keeping BQL ownership consistent. Blocks until VM exits.
int qemu_wrapper_run(int argc, char **argv);

// Request QEMU to shut down gracefully.
void qemu_wrapper_stop(void);

// Returns true if QEMU is currently running.
bool qemu_wrapper_is_running(void);

// Returns true if QEMU has ever been initialized in this process.
// Once true, qemu_wrapper_run() will refuse subsequent calls (returns -2).
// App must be killed from app switcher to run a new VM.
bool qemu_wrapper_was_initialized(void);

#endif /* QEMUWrapper_h */
