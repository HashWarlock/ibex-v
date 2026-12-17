/*
 * Linux release CLI only. Skip the empty collection during initialization.
 * Keep V's ordinary thread-aware allocator, root discovery and tracing.
 * Embedding the V module never links this object.
 */
extern void GC_set_dont_precollect(int);
extern void __real_v_gc_init(void);

void __wrap_v_gc_init(void) {
    GC_set_dont_precollect(1);
    __real_v_gc_init();
}
