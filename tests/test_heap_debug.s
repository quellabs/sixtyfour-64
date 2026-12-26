; The allocator's stress test (test_heap.s) once more, with the debug
; build's allocator (docs/plan.md, "A build that shows mistakes"): every
; allocation moves what may move and sends out or throws away what may
; go, and the calls go through the debug build's wrappers, which check
; the heap before and after each. Exits as test_heap does, or with 10
; when the heap check stopped it, 11 when a mem_lock with no room gave the
; wrapper's address for the call, 12 when no mem_lock was stopped at all
; (with this seed one is, within the test's 800 rounds).
;
; links: memory kext ../ext/reu zp debug
; defines: DEBUG SEED=1

        .include "test_heap.s"
