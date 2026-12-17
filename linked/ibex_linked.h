#ifndef IBEX_LINKED_H
#define IBEX_LINKED_H
#include <stddef.h>
#include <stdint.h>

/* One session per handle, confined to the opening OS thread. Copies alias.
   Input buffers are borrowed only during a call. Zero signals open failure. */
uint64_t ibex_linked_open(const uint8_t *ibc, size_t len, uint64_t fuel,
                          uint64_t timeout_ms, uint32_t heap_mib, int64_t now_ms,
                          uint64_t seed);

/* op 0 initializes the module and optionally calls name. op 1 calls name.
   op 2 calls name and returns a double on success instead of JSON.
   op 3 is op 0 with the realm included. op 4 and 5 return the realm as
   JSON and human-readable text respectively, without executing a module.
   The return value is an Expo exit code, or negative on ABI/lifecycle errors.
   Supply all three output pointers. JSON is read-only, length-delimited UTF-8
   borrowed until the next turn or close on this handle. */
int32_t ibex_linked_turn(uint64_t handle, uint32_t op, const uint8_t *name,
                         size_t name_len, uint8_t **json, size_t *json_len,
                         double *number);
void ibex_linked_close(uint64_t handle);
#endif
